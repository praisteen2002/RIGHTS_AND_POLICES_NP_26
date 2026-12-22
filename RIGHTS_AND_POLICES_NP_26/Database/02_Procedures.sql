/* =====================================================================================================
   Rights & Policies - stored procedures (run after 01_Schema.sql)

     rp.usp_GetOrCreateCombo   hierarchy dropdown choices  -> ComboId          (POST /Data/Combo)
     rp.usp_SaveRights         save every changed right of a screen in ONE INSERT (POST /Data/SaveRights)
     rp.usp_GetRights          a scope's rights for one module: own value, inherited value, effective value
                               (GET /Data/Rights; for an employee this is their effective rights)
   ===================================================================================================== */

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- A list of ids (hierarchy value ids picked in the dropdowns).
CREATE TYPE rp.IdList AS TABLE (Id INT NOT NULL PRIMARY KEY);
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_GetOrCreateCombo - the cascading dropdowns' choice (e.g. Bangalore + HR) as a ComboId.
   Hierarchies left at ALL are simply not in @ValueIds. At most one value per hierarchy.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_GetOrCreateCombo
    @CorporateId INT,
    @ValueIds    rp.IdList READONLY,
    @ComboId     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Values TABLE (ValueId INT PRIMARY KEY, HierarchyId INT NOT NULL);
    INSERT @Values (ValueId, HierarchyId)
    SELECT v.ValueId, v.HierarchyId
    FROM @ValueIds i
    JOIN rp.HierarchyValue v ON v.ValueId = i.Id
    JOIN rp.Hierarchy h      ON h.HierarchyId = v.HierarchyId AND h.CorporateId = @CorporateId;

    IF NOT EXISTS (SELECT 1 FROM @Values)
        THROW 50010, 'Choose at least one hierarchy value.', 1;
    IF (SELECT COUNT(*) FROM @Values) <> (SELECT COUNT(*) FROM @ValueIds)
        THROW 50011, 'A chosen value does not belong to this corporate.', 1;
    IF EXISTS (SELECT 1 FROM @Values GROUP BY HierarchyId HAVING COUNT(*) > 1)
        THROW 50012, 'Choose one value per hierarchy.', 1;

    DECLARE @Key VARCHAR(200) =
        STUFF((SELECT ',' + CAST(ValueId AS VARCHAR(12)) FROM @Values ORDER BY ValueId FOR XML PATH('')), 1, 1, '');

    BEGIN TRAN;
        SELECT @ComboId = ComboId
        FROM rp.HierarchyCombo WITH (UPDLOCK, HOLDLOCK)
        WHERE CorporateId = @CorporateId AND ValueKey = @Key;

        IF @ComboId IS NULL
        BEGIN
            INSERT rp.HierarchyCombo (CorporateId, ValueKey, ValueCount)
            VALUES (@CorporateId, @Key, (SELECT COUNT(*) FROM @Values));
            SET @ComboId = SCOPE_IDENTITY();

            INSERT rp.HierarchyComboValue (ComboId, HierarchyId, ValueId)
            SELECT @ComboId, HierarchyId, ValueId FROM @Values;
        END
    COMMIT;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_SaveRights - saves everything the user changed on the rights screen for one scope.

     @ScopeCode  'Group' | 'Corporate' | 'Combo' | 'Employee'
     @TargetId   GroupId / CorporateId / ComboId / EmployeeId
     @ModuleId   optional: when given, every right in @Rights must be on that module's tab
     @Rights     one row per changed right (see rp.RightValueList)

   Inside one transaction: the old rows of those rights are removed (and copied to rp.RightValueLog), then
   ONE INSERT ... SELECT writes all the new values. Nothing is saved if any row is invalid.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_SaveRights
    @ScopeCode VARCHAR(20),
    @TargetId  INT,
    @ModuleId  TINYINT = NULL,
    @Rights    rp.RightValueList READONLY,
    @UserId    INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @ScopeTypeId TINYINT = (SELECT ScopeTypeId FROM rp.ScopeType WHERE ScopeCode = @ScopeCode);
    IF @ScopeTypeId IS NULL
        THROW 50001, 'Scope must be Group, Corporate, Combo or Employee.', 1;

    IF NOT EXISTS (
        SELECT 1 WHERE (@ScopeTypeId = 1 AND EXISTS (SELECT 1 FROM rp.[Group]        WHERE GroupId     = @TargetId))
                    OR (@ScopeTypeId = 2 AND EXISTS (SELECT 1 FROM rp.Corporate      WHERE CorporateId = @TargetId))
                    OR (@ScopeTypeId = 3 AND EXISTS (SELECT 1 FROM rp.HierarchyCombo WHERE ComboId     = @TargetId))
                    OR (@ScopeTypeId = 4 AND EXISTS (SELECT 1 FROM rp.Employee       WHERE EmployeeId  = @TargetId)))
        THROW 50002, 'The group, corporate, hierarchy or employee was not found.', 1;

    /* ---- Check every row first: nothing is written when one is wrong ---- */
    DECLARE @Error NVARCHAR(400);

    SELECT TOP (1) @Error = N'Unknown right: ' + i.RightCode + N'.'
    FROM @Rights i LEFT JOIN rp.[Right] r ON r.RightCode = i.RightCode AND r.IsActive = 1
    WHERE r.RightId IS NULL;

    IF @Error IS NULL AND @ModuleId IS NOT NULL
        SELECT TOP (1) @Error = N'"' + r.RightName + N'" is not on this module''s tab.'
        FROM @Rights i JOIN rp.[Right] r ON r.RightCode = i.RightCode
        WHERE r.ModuleId <> @ModuleId
          AND NOT EXISTS (SELECT 1 FROM rp.RightModule m WHERE m.RightId = r.RightId AND m.ModuleId = @ModuleId);

    IF @Error IS NULL AND @ScopeTypeId IN (3, 4)
        SELECT TOP (1) @Error = N'"' + r.RightName + N'" can only be set for a group or corporate.'
        FROM @Rights i JOIN rp.[Right] r ON r.RightCode = i.RightCode
        WHERE r.AllowsExceptions = 0 AND i.IsEnabled IS NOT NULL;

    IF @Error IS NULL
        SELECT TOP (1) @Error = N'"' + r.RightName + N'" can''t be reset and given settings in the same save.'
        FROM @Rights i JOIN rp.[Right] r ON r.RightCode = i.RightCode
        WHERE i.IsEnabled IS NULL AND i.SettingsJson IS NOT NULL;

    IF @Error IS NULL
        SELECT TOP (1) @Error = N'"' + r.RightName + N'" has no settings.'
        FROM @Rights i JOIN rp.[Right] r ON r.RightCode = i.RightCode
        WHERE i.SettingsJson IS NOT NULL AND r.HasSettings = 0;

    IF @Error IS NULL
        SELECT TOP (1) @Error = N'The settings of "' + r.RightName + N'" are not valid JSON.'
        FROM @Rights i JOIN rp.[Right] r ON r.RightCode = i.RightCode
        WHERE i.SettingsJson IS NOT NULL AND ISJSON(i.SettingsJson) = 0;

    IF @Error IS NOT NULL
        THROW 50003, @Error, 1;

    DECLARE @Inserted INT = 0, @Removed INT = 0;

    BEGIN TRAN;

        /* ---- The scope row (created the first time something is set for this group / corporate / ...) ---- */
        DECLARE @ScopeId INT = (
            SELECT ScopeId FROM rp.ConfigScope WITH (UPDLOCK, HOLDLOCK)
            WHERE ScopeTypeId = @ScopeTypeId AND TargetId = @TargetId);

        IF @ScopeId IS NULL AND EXISTS (SELECT 1 FROM @Rights WHERE IsEnabled IS NOT NULL)
        BEGIN
            INSERT rp.ConfigScope (ScopeTypeId, GroupId, CorporateId, ComboId, EmployeeId)
            VALUES (@ScopeTypeId,
                    CASE WHEN @ScopeTypeId = 1 THEN @TargetId END,
                    CASE WHEN @ScopeTypeId = 2 THEN @TargetId END,
                    CASE WHEN @ScopeTypeId = 3 THEN @TargetId END,
                    CASE WHEN @ScopeTypeId = 4 THEN @TargetId END);
            SET @ScopeId = SCOPE_IDENTITY();
        END

        IF @ScopeId IS NOT NULL
        BEGIN
            /* ---- Remove the current values of the rights being saved; keep a copy in the log ---- */
            DELETE v
            OUTPUT deleted.ScopeId, deleted.RightId, deleted.ModuleId, deleted.IsEnabled, deleted.SettingsJson,
                   deleted.UpdatedBy, deleted.UpdatedOn, @UserId
              INTO rp.RightValueLog (ScopeId, RightId, ModuleId, OldIsEnabled, OldSettingsJson,
                                     OldUpdatedBy, OldUpdatedOn, ChangedBy)
            FROM rp.RightValue v
            JOIN rp.[Right] r ON r.RightId = v.RightId
            JOIN @Rights i    ON i.RightCode = r.RightCode
            WHERE v.ScopeId = @ScopeId;
            SET @Removed = @@ROWCOUNT;

            /* ---- ONE insert for every right that is set ON or OFF ---- */
            INSERT rp.RightValue (ScopeId, RightId, ModuleId, IsEnabled, SettingsJson, UpdatedBy)
            SELECT @ScopeId, r.RightId, r.ModuleId, i.IsEnabled, i.SettingsJson, @UserId
            FROM @Rights i
            JOIN rp.[Right] r ON r.RightCode = i.RightCode
            WHERE i.IsEnabled IS NOT NULL;
            SET @Inserted = @@ROWCOUNT;
        END

    COMMIT;

    SELECT @ScopeId AS ScopeId, @Inserted AS SavedCount,
           (SELECT COUNT(*) FROM @Rights WHERE IsEnabled IS NULL) AS ResetCount, @Removed AS ReplacedCount;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_GetRights - the rights of one module for one scope, as the screen shows them.

   Inheritance chain (first scope that has a value wins):
     Employee   -> matching hierarchy combinations (most specific first) -> Corporate -> Group -> default
     Combo      -> broader combinations of the same corporate             -> Corporate -> Group -> default
     Corporate  -> Group -> default
     Group      -> default
   "Most specific" = more hierarchy values; ties go to the one reaching the later hierarchy, then newest.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_GetRights
    @ScopeCode VARCHAR(20),
    @TargetId  INT,
    @ModuleId  TINYINT = NULL     -- NULL = every module
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ScopeTypeId TINYINT = (SELECT ScopeTypeId FROM rp.ScopeType WHERE ScopeCode = @ScopeCode);
    IF @ScopeTypeId IS NULL
        THROW 50001, 'Scope must be Group, Corporate, Combo or Employee.', 1;

    DECLARE @CorporateId INT, @GroupId INT;
    IF @ScopeTypeId = 1 SET @GroupId = @TargetId;
    IF @ScopeTypeId = 2 SET @CorporateId = @TargetId;
    IF @ScopeTypeId = 3 SELECT @CorporateId = CorporateId FROM rp.HierarchyCombo WHERE ComboId = @TargetId;
    IF @ScopeTypeId = 4 SELECT @CorporateId = CorporateId FROM rp.Employee WHERE EmployeeId = @TargetId;
    IF @GroupId IS NULL SELECT @GroupId = GroupId FROM rp.Corporate WHERE CorporateId = @CorporateId;
    IF @GroupId IS NULL
        THROW 50002, 'The group, corporate, hierarchy or employee was not found.', 1;

    /* ---- The chain of scopes to look in, nearest first (Depth 0 = the scope itself) ---- */
    DECLARE @Chain TABLE (Depth INT NOT NULL, ScopeTypeId TINYINT NOT NULL, TargetId INT NOT NULL);

    INSERT @Chain VALUES (0, @ScopeTypeId, @TargetId);

    IF @ScopeTypeId = 4          -- combinations the employee matches
        INSERT @Chain (Depth, ScopeTypeId, TargetId)
        SELECT 100 + ROW_NUMBER() OVER (ORDER BY x.ValueCount DESC, MAX(h.SortOrder) DESC, x.ComboId DESC), 3, x.ComboId
        FROM rp.HierarchyCombo x
        JOIN rp.HierarchyComboValue cv ON cv.ComboId = x.ComboId
        JOIN rp.Hierarchy h            ON h.HierarchyId = cv.HierarchyId
        LEFT JOIN rp.EmployeeHierarchyValue ev ON ev.EmployeeId = @TargetId AND ev.ValueId = cv.ValueId
        WHERE x.CorporateId = @CorporateId
        GROUP BY x.ComboId, x.ValueCount
        HAVING SUM(CASE WHEN ev.ValueId IS NULL THEN 0 ELSE 1 END) = COUNT(*);

    IF @ScopeTypeId = 3          -- broader combinations (a strict subset of this one's values)
        INSERT @Chain (Depth, ScopeTypeId, TargetId)
        SELECT 100 + ROW_NUMBER() OVER (ORDER BY y.ValueCount DESC, MAX(h.SortOrder) DESC, y.ComboId DESC), 3, y.ComboId
        FROM rp.HierarchyCombo y
        JOIN rp.HierarchyCombo x       ON x.ComboId = @TargetId
        JOIN rp.HierarchyComboValue yv ON yv.ComboId = y.ComboId
        JOIN rp.Hierarchy h            ON h.HierarchyId = yv.HierarchyId
        LEFT JOIN rp.HierarchyComboValue xv ON xv.ComboId = x.ComboId AND xv.ValueId = yv.ValueId
        WHERE y.CorporateId = @CorporateId AND y.ComboId <> x.ComboId AND y.ValueCount < x.ValueCount
        GROUP BY y.ComboId, y.ValueCount
        HAVING SUM(CASE WHEN xv.ValueId IS NULL THEN 0 ELSE 1 END) = COUNT(*);

    IF @ScopeTypeId >= 3 INSERT @Chain VALUES (900, 2, @CorporateId);
    IF @ScopeTypeId >= 2 INSERT @Chain VALUES (950, 1, @GroupId);

    /* ---- Each right of the module with its own, inherited and effective value ---- */
    WITH Found AS
    (
        SELECT c.Depth, s.ScopeTypeId, v.RightId, v.IsEnabled, v.SettingsJson, v.UpdatedOn
        FROM @Chain c
        JOIN rp.ConfigScope s ON s.ScopeTypeId = c.ScopeTypeId AND s.TargetId = c.TargetId
        JOIN rp.RightValue v  ON v.ScopeId = s.ScopeId
    )
    SELECT  r.RightId, r.RightCode, r.ModuleId, m.ModuleCode, cat.CategoryName, r.RightName, r.Description,
            r.AllowsExceptions, r.HasSettings, r.DefaultOn,
            own.IsEnabled                                       AS OwnIsEnabled,
            own.SettingsJson                                    AS OwnSettingsJson,
            inh.IsEnabled                                       AS InheritedIsEnabled,
            inh.SettingsJson                                    AS InheritedSettingsJson,
            COALESCE(st.ScopeName, N'Default')                  AS InheritedFrom,
            COALESCE(own.IsEnabled, inh.IsEnabled, r.DefaultOn) AS IsEnabled,
            -- NULL = the field defaults from rp.RightField.DefaultJson
            CASE WHEN own.IsEnabled IS NOT NULL THEN own.SettingsJson ELSE inh.SettingsJson END AS SettingsJson,
            own.UpdatedOn
    FROM rp.[Right] r
    JOIN rp.Module m          ON m.ModuleId = r.ModuleId
    JOIN rp.RightCategory cat ON cat.CategoryId = r.CategoryId
    OUTER APPLY (SELECT f.IsEnabled, f.SettingsJson, f.UpdatedOn FROM Found f WHERE f.RightId = r.RightId AND f.Depth = 0) own
    OUTER APPLY (SELECT TOP (1) f.IsEnabled, f.SettingsJson, f.ScopeTypeId FROM Found f
                 WHERE f.RightId = r.RightId AND f.Depth > 0 ORDER BY f.Depth) inh
    LEFT JOIN rp.ScopeType st ON st.ScopeTypeId = inh.ScopeTypeId
    WHERE r.IsActive = 1
      AND (@ModuleId IS NULL OR r.ModuleId = @ModuleId
           OR EXISTS (SELECT 1 FROM rp.RightModule rm WHERE rm.RightId = r.RightId AND rm.ModuleId = @ModuleId))
    ORDER BY cat.SortOrder, r.SortOrder;
END
GO
