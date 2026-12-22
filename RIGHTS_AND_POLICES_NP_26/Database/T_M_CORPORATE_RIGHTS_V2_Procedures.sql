/* =====================================================================================================
   Procedures for dbo.T_M_CORPORATE_RIGHTS_V2          (run T_M_CORPORATE_RIGHTS_V2.sql first; SQL 2016 SP1+)
   -----------------------------------------------------------------------------------------------------
   usp_SaveCorporateRights  saves ONE product tab for ONE "who" - one DELETE + ONE INSERT.
   usp_GetCorporateRights   loads a product tab (or all products) for one "who", with inheritance.

   "Who" is given the same way in both:
       group default      @GroupId
       corporate          @GroupId, @ClientId
       hierarchy          @GroupId, @ClientId, @Levels ('30564,0,0,0')
       specific employee  @GroupId, @ClientId, @EmpId ('U001923')   (+ @EmpMailId when saving)
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* -----------------------------------------------------------------------------------------------------
   usp_SaveCorporateRights
   -----------------------------------------------------------------------------------------------------
   @RightsJson = every right that is SET on the tab; a right left out is reset (inherits again).
       [ { "moduleId": "AIR_SEARCH",       "value": { "domMulticity": true } },
         { "moduleId": "TRF_AIR",          "value": "Y" },
         { "moduleId": "AIR_ALLOW_REBOOK", "value": "N" } ]
       "value" -> CPR_RIGHTS_VALUE:  "N" = OFF,  "Y" = ON,  {...} = ON with these settings
       An empty array [] resets the whole tab.

   Created by / created date are kept for rights that were already set; updated by / updated date
   change only when a right's value really changed.
   Returns one row: Added, Changed, Unchanged, Reset.
   ----------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_SaveCorporateRights
    @GroupId    VARCHAR(20),
    @BranchId   VARCHAR(20)    = NULL,
    @ClientId   VARCHAR(20)    = '',
    @Levels     VARCHAR(400)   = '',
    @LevelText  NVARCHAR(1000) = NULL,
    @EmpId      VARCHAR(20)    = '',
    @EmpMailId  NVARCHAR(256)  = NULL,
    @ProductId  VARCHAR(30),
    @RightsJson NVARCHAR(MAX),
    @User       VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- Treat NULL as "not given".
    SELECT @GroupId   = LTRIM(RTRIM(ISNULL(@GroupId, ''))),
           @ClientId  = LTRIM(RTRIM(ISNULL(@ClientId, ''))),
           @Levels    = REPLACE(ISNULL(@Levels, ''), ' ', ''),
           @EmpId     = LTRIM(RTRIM(ISNULL(@EmpId, ''))),
           @BranchId  = NULLIF(LTRIM(RTRIM(@BranchId)), ''),
           @EmpMailId = NULLIF(LTRIM(RTRIM(@EmpMailId)), N''),
           @LevelText = NULLIF(LTRIM(RTRIM(@LevelText)), N'');

    ---------------------------------------------------------------- check the "who" and the product
    IF @GroupId = ''
        THROW 50201, 'Group id is required.', 1;
    IF @Levels <> '' AND @EmpId <> ''
        THROW 50202, 'Give hierarchy levels or an employee id, not both.', 1;
    IF @ClientId = '' AND (@Levels <> '' OR @EmpId <> '' OR @BranchId IS NOT NULL)
        THROW 50203, 'Client id is required for a branch, a hierarchy or an employee.', 1;
    IF @Levels <> '' AND (ISJSON(N'[' + @Levels + N']') = 0 OR @Levels LIKE '%[^0-9,]%')
        THROW 50204, 'Hierarchy levels must be whole numbers separated by commas, e.g. 30564,0,0,0.', 1;
    IF @Levels = ''
        SET @LevelText = NULL;
    IF @EmpMailId IS NOT NULL AND @EmpId = ''
        THROW 50207, 'Employee email is only saved for a specific employee: give the employee id too.', 1;
    IF @EmpMailId NOT LIKE '_%@_%._%' OR @EmpMailId LIKE '% %'
        THROW 50208, 'Employee email is not valid.', 1;
    IF ISNULL(@ProductId, '') NOT LIKE '[A-Z]%' COLLATE Latin1_General_BIN
       OR @ProductId LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN
        THROW 50205, 'Product id must be a code in capital letters, e.g. AIR.', 1;
    IF ISNULL(@User, '') = ''
        THROW 50206, 'User is required.', 1;

    ---------------------------------------------------------------- read and check the rights
    IF ISJSON(@RightsJson) = 0 OR LEFT(LTRIM(@RightsJson), 1) <> '['
        THROW 50210, 'Rights must be a JSON array: [{"moduleId":"AIR_SEARCH","value":"Y"}].', 1;

    -- value is either text ("Y" / "N") or settings ({...} / [...]).
    DECLARE @New TABLE (ModuleId VARCHAR(100), RightsValue NVARCHAR(MAX));
    INSERT @New (ModuleId, RightsValue)
    SELECT j.moduleId, ISNULL(j.valueJson, UPPER(LTRIM(RTRIM(j.valueText))))
    FROM OPENJSON(@RightsJson) r
    CROSS APPLY OPENJSON(r.value)
         WITH (moduleId VARCHAR(100) '$.moduleId', valueText NVARCHAR(4000) '$.value', valueJson NVARCHAR(MAX) '$.value' AS JSON) j;

    DECLARE @Bad VARCHAR(400);
    IF EXISTS (SELECT 1 FROM @New WHERE ModuleId IS NULL)
        THROW 50211, 'Every right needs a moduleId.', 1;

    SELECT @Bad = STUFF((SELECT ', ' + ModuleId FROM @New
                         WHERE ModuleId NOT LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                            OR ModuleId LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN
                         FOR XML PATH('')), 1, 2, '');
    IF @Bad IS NOT NULL
    BEGIN
        SET @Bad = 'Module ids must be codes in capital letters, e.g. AIR_SEARCH. Wrong: ' + @Bad;
        THROW 50212, @Bad, 1;
    END

    SELECT @Bad = STUFF((SELECT ', ' + ModuleId FROM @New GROUP BY ModuleId HAVING COUNT(*) > 1
                         FOR XML PATH('')), 1, 2, '');
    IF @Bad IS NOT NULL
    BEGIN
        SET @Bad = 'A right is listed more than once: ' + @Bad;
        THROW 50213, @Bad, 1;
    END

    SELECT @Bad = STUFF((SELECT ', ' + ModuleId FROM @New
                         WHERE ISNULL(RightsValue, N'') NOT IN (N'Y', N'N')
                           AND LEFT(ISNULL(RightsValue, N''), 1) NOT IN (N'{', N'[')
                         FOR XML PATH('')), 1, 2, '');
    IF @Bad IS NOT NULL
    BEGIN
        SET @Bad = 'value must be "Y" (ON), "N" (OFF) or the settings {...}. Missing or wrong for: ' + @Bad;
        THROW 50214, @Bad, 1;
    END

    ---------------------------------------------------------------- save: one DELETE + ONE INSERT
    DECLARE @Old TABLE (ModuleId VARCHAR(100) PRIMARY KEY, RightsValue NVARCHAR(MAX),
                        CreatedBy VARCHAR(50), CreatedDate DATETIME, UpdatedBy VARCHAR(50), UpdatedDate DATETIME);
    DECLARE @Now DATETIME = GETDATE();

    BEGIN TRAN;

    DELETE dbo.T_M_CORPORATE_RIGHTS_V2 WITH (HOLDLOCK)        -- HOLDLOCK: two saves of the same tab wait for each other
    OUTPUT deleted.CPR_MODULE_ID, deleted.CPR_RIGHTS_VALUE,
           deleted.CPR_CREATED_BY, deleted.CPR_CREATED_DATE, deleted.CPR_UPDATED_BY, deleted.CPR_UPDATED_DATE INTO @Old
    WHERE CPR_GROUP_ID = @GroupId AND CPR_CLIENT_ID = @ClientId AND CPR_PRODUCT_ID = @ProductId
      AND CPR_LEVELS = @Levels AND CPR_EMP_ID = @EmpId;

    INSERT dbo.T_M_CORPORATE_RIGHTS_V2
        (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID, CPR_PRODUCT_ID, CPR_MODULE_ID,
         CPR_RIGHTS_VALUE, CPR_CREATED_BY, CPR_CREATED_DATE, CPR_UPDATED_BY, CPR_UPDATED_DATE)
    SELECT @GroupId, @BranchId, @ClientId, @Levels, @LevelText, @EmpId, @EmpMailId, @ProductId, n.ModuleId,
           n.RightsValue,
           ISNULL(o.CreatedBy, @User), ISNULL(o.CreatedDate, @Now),
           CASE WHEN c.Changed = 1 THEN @User ELSE o.UpdatedBy   END,
           CASE WHEN c.Changed = 1 THEN @Now  ELSE o.UpdatedDate END
    FROM @New n
    LEFT JOIN @Old o ON o.ModuleId = n.ModuleId
    CROSS APPLY (SELECT CASE WHEN o.ModuleId IS NOT NULL
                              AND o.RightsValue <> n.RightsValue THEN 1 ELSE 0 END AS Changed) c;

    COMMIT;

    SELECT Added     = (SELECT COUNT(*) FROM @New n WHERE NOT EXISTS (SELECT 1 FROM @Old o WHERE o.ModuleId = n.ModuleId)),
           Changed   = (SELECT COUNT(*) FROM @New n JOIN @Old o ON o.ModuleId = n.ModuleId
                        WHERE o.RightsValue <> n.RightsValue),
           Unchanged = (SELECT COUNT(*) FROM @New n JOIN @Old o ON o.ModuleId = n.ModuleId
                        WHERE o.RightsValue = n.RightsValue),
           [Reset]   = (SELECT COUNT(*) FROM @Old o WHERE NOT EXISTS (SELECT 1 FROM @New n WHERE n.ModuleId = o.ModuleId));
END
GO

/* -----------------------------------------------------------------------------------------------------
   usp_GetCorporateRights
   -----------------------------------------------------------------------------------------------------
   One row per right that is set anywhere up the chain for this "who":
       OwnValue         set right here (NULL = not set here)
       InheritedValue   what it would be without its own row, and InheritedFrom
       RightsValue      the final value (own, else inherited): N = OFF, Y = ON, {...} = ON with settings
   A right with no row at all is not returned: the screen uses the right's default.

   Inheritance: Employee > Hierarchy > Corporate > Group.
     * For an employee, pass @EmpLevels = the employee's own hierarchy value ids, in hierarchy order
       ('30564,12,40,7'). A hierarchy row applies when each of its values is 0 (ALL) or equals the
       employee's value. When several apply, the one with the most specific values wins, then the newest.
     * A hierarchy inherits from the broader hierarchies that cover it ('30564,0,0,0' covers
       '30564,12,0,0'), then the corporate, then the group.
   @ProductId NULL = all products (e.g. checking an employee's rights at booking time).
   ----------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetCorporateRights
    @GroupId    VARCHAR(20),
    @ClientId   VARCHAR(20)  = '',
    @Levels     VARCHAR(400) = '',
    @EmpId      VARCHAR(20)  = '',
    @EmpLevels  VARCHAR(400) = '',
    @ProductId  VARCHAR(30)  = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT @GroupId   = LTRIM(RTRIM(ISNULL(@GroupId, ''))),
           @ClientId  = LTRIM(RTRIM(ISNULL(@ClientId, ''))),
           @Levels    = REPLACE(ISNULL(@Levels, ''), ' ', ''),
           @EmpId     = LTRIM(RTRIM(ISNULL(@EmpId, ''))),
           @EmpLevels = REPLACE(ISNULL(@EmpLevels, ''), ' ', ''),
           @ProductId = NULLIF(LTRIM(RTRIM(@ProductId)), '');

    IF @GroupId = ''
        THROW 50201, 'Group id is required.', 1;
    IF @Levels <> '' AND @EmpId <> ''
        THROW 50202, 'Give hierarchy levels or an employee id, not both.', 1;
    IF @ClientId = '' AND (@Levels <> '' OR @EmpId <> '')
        THROW 50203, 'Client id is required for a hierarchy or an employee.', 1;

    -- The hierarchy values to match against: the hierarchy itself, or the employee's own values.
    DECLARE @Target VARCHAR(400) = CASE WHEN @EmpId <> '' THEN @EmpLevels ELSE @Levels END;
    IF @Target <> '' AND (ISJSON(N'[' + @Target + N']') = 0 OR @Target LIKE '%[^0-9,]%')
        THROW 50204, 'Hierarchy levels must be whole numbers separated by commas, e.g. 30564,0,0,0.', 1;

    DECLARE @Pos TABLE (Ord INT PRIMARY KEY, Val BIGINT);
    IF @Target <> ''
        INSERT @Pos (Ord, Val)
        SELECT CAST([key] AS INT), CAST(value AS BIGINT) FROM OPENJSON(N'[' + @Target + N']');

    ;WITH Rows AS
    (   -- every row of this group (and corporate) that could apply, from the primary key
        SELECT r.*
        FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
        WHERE r.CPR_GROUP_ID = @GroupId
          AND r.CPR_CLIENT_ID IN ('', @ClientId)
          AND (@ProductId IS NULL OR r.CPR_PRODUCT_ID = @ProductId)
          AND (r.CPR_EMP_ID = '' OR r.CPR_EMP_ID = @EmpId)
    ),
    Hier AS
    (   -- each hierarchy choice of the corporate: does it cover @Target, and how specific is it
        SELECT h.CPR_LEVELS,
               Specific = SUM(CASE WHEN CAST(j.value AS BIGINT) <> 0 THEN 1 ELSE 0 END),
               Misses   = SUM(CASE WHEN CAST(j.value AS BIGINT) <> 0
                                    AND (p.Val IS NULL OR p.Val <> CAST(j.value AS BIGINT)) THEN 1 ELSE 0 END)
        FROM (SELECT DISTINCT CPR_LEVELS FROM Rows WHERE CPR_LEVELS <> '') h
        CROSS APPLY OPENJSON(N'[' + h.CPR_LEVELS + N']') j
        LEFT JOIN @Pos p ON p.Ord = CAST(j.[key] AS INT)
        GROUP BY h.CPR_LEVELS
    ),
    Cand AS
    (
        SELECT r.CPR_PRODUCT_ID, r.CPR_MODULE_ID, r.CPR_RIGHTS_VALUE,
               r.CPR_CREATED_BY, r.CPR_CREATED_DATE, r.CPR_UPDATED_BY, r.CPR_UPDATED_DATE,
               IsOwn = CASE WHEN r.CPR_CLIENT_ID = @ClientId AND r.CPR_LEVELS = @Levels AND r.CPR_EMP_ID = @EmpId
                            THEN 1 ELSE 0 END,
               Lvl   = CASE WHEN r.CPR_EMP_ID <> '' THEN 1 WHEN r.CPR_LEVELS <> '' THEN 2
                            WHEN r.CPR_CLIENT_ID <> '' THEN 3 ELSE 4 END,
               Spec  = ISNULL(h.Specific, 0),
               Source = CASE WHEN r.CPR_EMP_ID <> '' THEN 'EMPLOYEE'
                             WHEN r.CPR_LEVELS <> '' THEN 'HIERARCHY ' + r.CPR_LEVELS
                             WHEN r.CPR_CLIENT_ID <> '' THEN 'CORPORATE'
                             ELSE 'GROUP' END,
               SourceText = r.CPR_LEVEL_TEXT
        FROM Rows r
        LEFT JOIN Hier h ON h.CPR_LEVELS = r.CPR_LEVELS
        WHERE r.CPR_LEVELS = ''                                    -- group, corporate, the employee
           OR r.CPR_LEVELS = @Levels                               -- the hierarchy itself
           OR (@Target <> '' AND h.Misses = 0)                     -- a hierarchy that covers it
    ),
    Own AS (SELECT * FROM Cand WHERE IsOwn = 1),
    Inh AS (SELECT *, Rn = ROW_NUMBER() OVER (PARTITION BY CPR_PRODUCT_ID, CPR_MODULE_ID
                                              ORDER BY Lvl, Spec DESC, ISNULL(CPR_UPDATED_DATE, CPR_CREATED_DATE) DESC)
            FROM Cand WHERE IsOwn = 0),
    Keys AS (SELECT DISTINCT CPR_PRODUCT_ID, CPR_MODULE_ID FROM Cand)
    SELECT k.CPR_PRODUCT_ID                                  AS ProductId,
           k.CPR_MODULE_ID                                   AS ModuleId,
           o.CPR_RIGHTS_VALUE                                AS OwnValue,
           i.CPR_RIGHTS_VALUE                                AS InheritedValue,
           i.Source                                          AS InheritedFrom,
           i.SourceText                                      AS InheritedFromText,
           ISNULL(o.CPR_RIGHTS_VALUE, i.CPR_RIGHTS_VALUE)    AS RightsValue,
           o.CPR_CREATED_BY AS CreatedBy, o.CPR_CREATED_DATE AS CreatedDate,
           o.CPR_UPDATED_BY AS UpdatedBy, o.CPR_UPDATED_DATE AS UpdatedDate
    FROM Keys k
    LEFT JOIN Own o ON o.CPR_PRODUCT_ID = k.CPR_PRODUCT_ID AND o.CPR_MODULE_ID = k.CPR_MODULE_ID
    LEFT JOIN Inh i ON i.CPR_PRODUCT_ID = k.CPR_PRODUCT_ID AND i.CPR_MODULE_ID = k.CPR_MODULE_ID AND i.Rn = 1
    ORDER BY k.CPR_PRODUCT_ID, k.CPR_MODULE_ID;
END
GO

/* -----------------------------------------------------------------------------------------------------
   Examples
   -----------------------------------------------------------------------------------------------------
   -- Group default for the COMMON tab
   EXEC dbo.usp_SaveCorporateRights @GroupId = 'GRP001', @ProductId = 'COMMON', @User = 'admin',
        @RightsJson = N'[{"moduleId":"BYPASS_APPROVAL_WINDOW","value":{"hours":12}}]';

   -- Corporate, AIR tab
   EXEC dbo.usp_SaveCorporateRights @GroupId = 'GRP001', @BranchId = 'BNH001', @ClientId = 'RCMAA1100049',
        @ProductId = 'AIR', @User = 'admin',
        @RightsJson = N'[{"moduleId":"AIR_SEARCH","value":{"domMulticity":true}},
                         {"moduleId":"AIR_ALLOW_REBOOK","value":"N"}]';

   -- Hierarchy: Bangalore, all departments...
   EXEC dbo.usp_SaveCorporateRights @GroupId = 'GRP001', @BranchId = 'BNH001', @ClientId = 'RCMAA1100049',
        @Levels = '30564,0,0,0', @LevelText = N'Location|Bangalore,Department|All,Job band|All,Cost center|All,',
        @ProductId = 'COMMON', @User = 'admin',
        @RightsJson = N'[{"moduleId":"AIR_ALLOW_CANCELLATION","value":"N"}]';

   -- A specific employee
   EXEC dbo.usp_SaveCorporateRights @GroupId = 'GRP001', @BranchId = 'BNH001', @ClientId = 'RCMAA1100049',
        @EmpId = 'U001923', @EmpMailId = N'employee@example.com', @ProductId = 'COMMON', @User = 'admin',
        @RightsJson = N'[{"moduleId":"AIR_ALLOW_CANCELLATION","value":"Y"}]';

   -- Load the corporate's AIR tab
   EXEC dbo.usp_GetCorporateRights @GroupId = 'GRP001', @ClientId = 'RCMAA1100049', @ProductId = 'AIR';

   -- Everything that applies to an employee who is in Bangalore (30564), HR (12), band E4 (40), CC 7
   EXEC dbo.usp_GetCorporateRights @GroupId = 'GRP001', @ClientId = 'RCMAA1100049',
        @EmpId = 'U001923', @EmpLevels = '30564,12,40,7';
   ----------------------------------------------------------------------------------------------------- */
