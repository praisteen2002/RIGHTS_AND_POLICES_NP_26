/* =====================================================================================================
   Rights & Policies - SAMPLE DATA for rp.RightValue
   -----------------------------------------------------------------------------------------------------
   Run on a database that has at least 01 ... 03 installed (04 ... 06 are optional), for testing only.
   It creates a small made-up organisation, then saves rights for it two ways:

     A. a plain INSERT ... SELECT (one statement for all rows), and
     B. the way the application saves: rp.usp_SaveRights with a table-valued parameter.

   Ids are looked up by code, so it works whatever identity values the tables are at.
   Safe to run again: step 0 first removes the sample organisation from an earlier run (only what belongs
   to group code SMPLGRP; nothing else is touched). Everything runs in one transaction.
   ===================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;

/* ---------- Check the scripts this sample needs are installed ---------- */
IF OBJECT_ID(N'rp.RightValue', N'U') IS NULL
    THROW 50900, 'Run 01_Schema.sql first: the rp tables are missing.', 1;
IF OBJECT_ID(N'rp.usp_SaveRights', N'P') IS NULL OR OBJECT_ID(N'rp.usp_GetRights', N'P') IS NULL
    THROW 50901, 'Run 02_Procedures.sql first: rp.usp_SaveRights / rp.usp_GetRights are missing.', 1;
IF NOT EXISTS (SELECT 1 FROM rp.[Right])
    THROW 50902, 'Run 03_SeedCatalog.sql first: the rights catalogue (rp.Right) is empty.', 1;

BEGIN TRAN;

/* ---------- 0. Remove the sample data of an earlier run (group SMPLGRP and everything under it) ---------- */
DECLARE @OldCorps TABLE (CorporateId INT PRIMARY KEY);
INSERT @OldCorps SELECT c.CorporateId FROM rp.Corporate c JOIN rp.[Group] g ON g.GroupId = c.GroupId WHERE g.GroupCode = 'SMPLGRP';

DECLARE @OldScopes TABLE (ScopeId INT PRIMARY KEY);
INSERT @OldScopes
SELECT s.ScopeId FROM rp.ConfigScope s
WHERE s.GroupId IN (SELECT GroupId FROM rp.[Group] WHERE GroupCode = 'SMPLGRP')
   OR s.CorporateId IN (SELECT CorporateId FROM @OldCorps)
   OR s.ComboId IN (SELECT ComboId FROM rp.HierarchyCombo WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps))
   OR s.EmployeeId IN (SELECT EmployeeId FROM rp.Employee WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps));

DELETE rp.RightValueLog    WHERE ScopeId IN (SELECT ScopeId FROM @OldScopes);
DELETE rp.RightValue       WHERE ScopeId IN (SELECT ScopeId FROM @OldScopes);
-- Policy and approver tables exist only when 04_Policies.sql / 05_Approvers.sql are installed.
IF OBJECT_ID(N'rp.PolicyAssignment', N'U') IS NOT NULL
    EXEC (N'DELETE rp.PolicyAssignment WHERE ScopeId IN (SELECT s.ScopeId FROM rp.ConfigScope s
            JOIN rp.[Group] g ON g.GroupId = s.GroupId WHERE g.GroupCode = ''SMPLGRP'')
          OR ScopeId IN (SELECT s.ScopeId FROM rp.ConfigScope s
            LEFT JOIN rp.Corporate c ON c.CorporateId = s.CorporateId
            LEFT JOIN rp.HierarchyCombo x ON x.ComboId = s.ComboId
            LEFT JOIN rp.Employee e ON e.EmployeeId = s.EmployeeId
            JOIN rp.Corporate cc ON cc.CorporateId = COALESCE(c.CorporateId, x.CorporateId, e.CorporateId)
            JOIN rp.[Group] g ON g.GroupId = cc.GroupId WHERE g.GroupCode = ''SMPLGRP'');');
IF OBJECT_ID(N'rp.ApproverSetup', N'U') IS NOT NULL   -- its groups, lines and products go with it
    EXEC (N'DELETE rp.ApproverSetup WHERE ScopeId IN (SELECT s.ScopeId FROM rp.ConfigScope s
            LEFT JOIN rp.HierarchyCombo x ON x.ComboId = s.ComboId
            LEFT JOIN rp.Employee e ON e.EmployeeId = s.EmployeeId
            JOIN rp.Corporate cc ON cc.CorporateId = COALESCE(x.CorporateId, e.CorporateId)
            JOIN rp.[Group] g ON g.GroupId = cc.GroupId WHERE g.GroupCode = ''SMPLGRP'');');
DELETE rp.ConfigScope      WHERE ScopeId IN (SELECT ScopeId FROM @OldScopes);
DELETE rp.HierarchyCombo   WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps);   -- combo values go with it
DELETE rp.EmployeeHierarchyValue WHERE EmployeeId IN (SELECT EmployeeId FROM rp.Employee WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps));
DELETE rp.Employee         WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps);
DELETE rp.HierarchyValue   WHERE HierarchyId IN (SELECT HierarchyId FROM rp.Hierarchy WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps));
DELETE rp.Hierarchy        WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps);
DELETE rp.Corporate        WHERE CorporateId IN (SELECT CorporateId FROM @OldCorps);
DELETE rp.[Group]          WHERE GroupCode = 'SMPLGRP';

/* ---------- 1. A sample organisation ---------- */
INSERT rp.[Group] (GroupCode, GroupName, Region) VALUES ('SMPLGRP', N'Sample Group', N'India');
DECLARE @GroupId INT = SCOPE_IDENTITY();

INSERT rp.Corporate (GroupId, CorporateCode, CorporateName, City) VALUES (@GroupId, 'SMPLCORP', N'Sample Corporate', N'Chennai');
DECLARE @CorpId INT = SCOPE_IDENTITY();

INSERT rp.Hierarchy (CorporateId, HierarchyCode, HierarchyName, SortOrder) VALUES
    (@CorpId, 'LOC', N'Location', 1),
    (@CorpId, 'DEP', N'Department', 2);
DECLARE @Loc INT = (SELECT HierarchyId FROM rp.Hierarchy WHERE CorporateId = @CorpId AND HierarchyCode = 'LOC');
DECLARE @Dep INT = (SELECT HierarchyId FROM rp.Hierarchy WHERE CorporateId = @CorpId AND HierarchyCode = 'DEP');

INSERT rp.HierarchyValue (HierarchyId, ValueName, SortOrder) VALUES
    (@Loc, N'Bangalore', 1), (@Loc, N'Chennai', 2),
    (@Dep, N'HR', 1),        (@Dep, N'Sales', 2);
DECLARE @Bangalore INT = (SELECT ValueId FROM rp.HierarchyValue WHERE HierarchyId = @Loc AND ValueName = N'Bangalore');
DECLARE @HR        INT = (SELECT ValueId FROM rp.HierarchyValue WHERE HierarchyId = @Dep AND ValueName = N'HR');

INSERT rp.Employee (CorporateId, EmployeeCode, EmployeeName, Email, Designation) VALUES
    (@CorpId, 'S001', N'Sample Employee One', N'employee.one@example.com', N'Manager'),
    (@CorpId, 'S002', N'Sample Employee Two', N'employee.two@example.com', N'Executive');
DECLARE @Emp1 INT = (SELECT EmployeeId FROM rp.Employee WHERE CorporateId = @CorpId AND EmployeeCode = 'S001');

INSERT rp.EmployeeHierarchyValue (EmployeeId, HierarchyId, ValueId)
SELECT e.EmployeeId, v.HierarchyId, v.ValueId
FROM rp.Employee e
CROSS JOIN rp.HierarchyValue v
WHERE e.CorporateId = @CorpId
  AND v.ValueId IN (@Bangalore, @HR);            -- both employees: Bangalore + HR

-- The hierarchy choice "Location = Bangalore, Department = HR"
INSERT rp.HierarchyCombo (CorporateId, ValueKey, ValueCount)
VALUES (@CorpId, CAST(IIF(@Bangalore < @HR, @Bangalore, @HR) AS VARCHAR(12)) + ',' + CAST(IIF(@Bangalore < @HR, @HR, @Bangalore) AS VARCHAR(12)), 2);
DECLARE @ComboId INT = SCOPE_IDENTITY();
INSERT rp.HierarchyComboValue (ComboId, HierarchyId, ValueId) VALUES (@ComboId, @Loc, @Bangalore), (@ComboId, @Dep, @HR);

/* ---------- 2. Who the rights are for (one scope row each) ---------- */
INSERT rp.ConfigScope (ScopeTypeId, GroupId, CorporateId, ComboId, EmployeeId) VALUES
    (1, @GroupId, NULL,    NULL,     NULL),    -- Group
    (2, NULL,     @CorpId, NULL,     NULL),    -- Corporate
    (3, NULL,     NULL,    @ComboId, NULL),    -- Hierarchy: Bangalore + HR
    (4, NULL,     NULL,    NULL,     @Emp1);   -- Employee

/* ---------- 3A. Rights values: ONE INSERT for all rows ----------
   Each row: who (scope type + target), which right (code), ON/OFF, settings as JSON.
   RightId and ModuleId are looked up from the right's code.                                          */
INSERT rp.RightValue (ScopeId, RightId, ModuleId, IsEnabled, SettingsJson, UpdatedBy)
SELECT s.ScopeId, r.RightId, r.ModuleId, x.IsEnabled, x.SettingsJson, 1
FROM (VALUES
    -- ScopeTypeId, TargetId, RightCode,              IsEnabled, SettingsJson
    (1, @GroupId, 'allowFeedback',          1, NULL),                                                -- Common
    (1, @GroupId, 'airAllowCancellation',   1, NULL),                                                -- Common
    (1, @GroupId, 'airSearch',              1, N'{"domAirlineFilter":true,"domMulticity":true,"domAllAirlines":false,"domAirlineMode":"Include","domAirlines":["6E","AI","UK"],"intlAirlineFilter":true,"intlMulticity":false,"intlAllAirlines":true,"intlAirlineMode":"Include","intlAirlines":[]}'),
    (1, @GroupId, 'bypassApprovalWindow',   1, N'{"hours":12}'),                                     -- Common > Approver Option
    (2, @CorpId,  'airLayover',             1, N'{"domHours":"03","domMinutes":"00","intlHours":"08","intlMinutes":"30"}'),
    (2, @CorpId,  'hotelRadiusSearch',      1, N'{"domDistance":5,"domUnit":"Kms","intlDistance":10,"intlUnit":"Kms","allowDisplay":true}'),
    (2, @CorpId,  'allowFeedback',          0, NULL),                                                -- corporate overrides the group
    (3, @ComboId, 'trfAir',                 1, N'{"domestic":true,"international":false,"domApproval":"With approver","intlApproval":"Without approver","domCabin":["Economy"],"intlCabin":["Economy"]}'),
    (3, @ComboId, 'airAllowCancellation',   0, NULL),                                                -- Bangalore + HR can't cancel
    (4, @Emp1,    'airAllowCancellation',   1, NULL)                                                 -- ...except this employee
) AS x (ScopeTypeId, TargetId, RightCode, IsEnabled, SettingsJson)
JOIN rp.[Right]      r ON r.RightCode = x.RightCode
JOIN rp.ConfigScope  s ON s.ScopeTypeId = x.ScopeTypeId AND s.TargetId = x.TargetId;

/* ---------- 3B. The same kind of save, the way the application does it ----------
   rp.usp_SaveRights checks every row, replaces earlier values of these rights (keeping history in
   rp.RightValueLog) and writes them with one INSERT.                                                */
DECLARE @Rights rp.RightValueList;
INSERT @Rights (RightCode, IsEnabled, SettingsJson) VALUES
    ('airStopOver',          1,    N'{"domAllowed":"1","domDisplay":["Non Stop","1"],"intlAllowed":"2+","intlDisplay":["Non Stop","1","2"]}'),
    ('airAllowRebook',       0,    NULL),
    ('bypassApprovalWindow', 1,    N'{"hours":6}'),        -- the corporate gets 6 hours instead of the group's 12
    ('hotelRadiusSearch',    NULL, NULL);                 -- NULL = reset: remove the corporate value, inherit again
EXEC rp.usp_SaveRights @ScopeCode = 'Corporate', @TargetId = @CorpId, @ModuleId = NULL, @Rights = @Rights, @UserId = 1;

COMMIT;

/* ---------- 4. Look at the result ---------- */
SELECT st.ScopeName AS SetFor, m.ModuleCode AS Module, r.RightCode, r.RightName,
       CASE v.IsEnabled WHEN 1 THEN 'ON' ELSE 'OFF' END AS Value, v.SettingsJson
FROM rp.RightValue v
JOIN rp.[Right] r     ON r.RightId = v.RightId
JOIN rp.Module m      ON m.ModuleId = v.ModuleId
JOIN rp.ConfigScope s ON s.ScopeId = v.ScopeId
JOIN rp.ScopeType st  ON st.ScopeTypeId = s.ScopeTypeId
WHERE (s.ScopeTypeId = 1 AND s.TargetId = @GroupId) OR (s.ScopeTypeId = 2 AND s.TargetId = @CorpId)
   OR (s.ScopeTypeId = 3 AND s.TargetId = @ComboId) OR (s.ScopeTypeId = 4 AND s.TargetId = @Emp1)
ORDER BY st.Precedence, m.SortOrder, r.SortOrder;

-- The employee's effective Common rights (own > Bangalore + HR > corporate > group > default):
EXEC rp.usp_GetRights @ScopeCode = 'Employee', @TargetId = @Emp1, @ModuleId = 1;
