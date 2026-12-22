/* =====================================================================================================
   Rights & Policies - POLICIES (run after 03_SeedCatalog.sql)

   Catalogue   rp.PolicyAction, rp.PolicyStage, rp.PolicyRuleCategory, rp.PolicyRuleDef,
               rp.PolicyRuleDefModule, rp.PolicyRuleDefStage, rp.PolicyRuleField
   Policies    rp.Policy, rp.PolicyModule (products), rp.PolicyRule (enabled rules + their values)
   Assignment  rp.PolicyAssignment: one policy per scope (group / corporate / hierarchy / employee)

   Procedures  rp.usp_SavePolicy        whole policy (details, products, rules) from one JSON document
               rp.usp_AssignPolicy      one policy to many targets in ONE INSERT (or remove it)
               rp.usp_GetPolicy         a policy as JSON, shaped like the editor's data
               rp.usp_GetEmployeePolicy the policy that applies to an employee, and where it comes from
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* -----------------------------------------------------------------------------------------------------
   CATALOGUE - the rules a policy can switch on (Models/Catalog.cs > Rules). Seeded by 06_SeedPoliciesApprovers.sql.
   ----------------------------------------------------------------------------------------------------- */

-- What happens when a rule is breached: Exceptional Approval, Outside Policy, Display Restriction...
CREATE TABLE rp.PolicyAction
(
    ActionId    TINYINT       NOT NULL CONSTRAINT PK_PolicyAction PRIMARY KEY,
    ActionName  NVARCHAR(50)  NOT NULL CONSTRAINT UQ_PolicyAction_Name UNIQUE,
    SortOrder   TINYINT       NOT NULL
);
GO

-- Booking stages a rule acts at: Search, Availability, Approval, Booking.
CREATE TABLE rp.PolicyStage
(
    StageId    TINYINT      NOT NULL CONSTRAINT PK_PolicyStage PRIMARY KEY,
    StageName  NVARCHAR(30) NOT NULL CONSTRAINT UQ_PolicyStage_Name UNIQUE,
    SortOrder  TINYINT      NOT NULL
);
GO

CREATE TABLE rp.PolicyRuleCategory
(
    CategoryId    SMALLINT      NOT NULL CONSTRAINT PK_PolicyRuleCategory PRIMARY KEY,
    CategoryName  NVARCHAR(100) NOT NULL CONSTRAINT UQ_PolicyRuleCategory_Name UNIQUE,
    SortOrder     SMALLINT      NOT NULL
);
GO

CREATE TABLE rp.PolicyRuleDef
(
    RuleId       INT            NOT NULL CONSTRAINT PK_PolicyRuleDef PRIMARY KEY,
    RuleCode     VARCHAR(100)   NOT NULL CONSTRAINT UQ_PolicyRuleDef_Code UNIQUE,   -- "basedOnAmount"
    CategoryId   SMALLINT       NOT NULL CONSTRAINT FK_PolicyRuleDef_Category REFERENCES rp.PolicyRuleCategory (CategoryId),
    RuleName     NVARCHAR(150)  NOT NULL,
    Description  NVARCHAR(500)  NULL,
    HasAction    BIT            NOT NULL,   -- 1 = an action (Exceptional Approval...) must be chosen
    AllModules   BIT            NOT NULL,   -- 1 = works for every product; 0 = only those in rp.PolicyRuleDefModule
    SortOrder    SMALLINT       NOT NULL,
    IsActive     BIT            NOT NULL CONSTRAINT DF_PolicyRuleDef_IsActive DEFAULT (1)
);
GO

-- Products (modules) a rule supports, when it does not support all of them.
CREATE TABLE rp.PolicyRuleDefModule
(
    RuleId    INT     NOT NULL CONSTRAINT FK_PolicyRuleDefModule_Rule REFERENCES rp.PolicyRuleDef (RuleId),
    ModuleId  TINYINT NOT NULL CONSTRAINT FK_PolicyRuleDefModule_Module REFERENCES rp.Module (ModuleId),
    CONSTRAINT PK_PolicyRuleDefModule PRIMARY KEY (RuleId, ModuleId)
);
GO

CREATE TABLE rp.PolicyRuleDefStage
(
    RuleId   INT     NOT NULL CONSTRAINT FK_PolicyRuleDefStage_Rule REFERENCES rp.PolicyRuleDef (RuleId),
    StageId  TINYINT NOT NULL CONSTRAINT FK_PolicyRuleDefStage_Stage REFERENCES rp.PolicyStage (StageId),
    CONSTRAINT PK_PolicyRuleDefStage PRIMARY KEY (RuleId, StageId)
);
GO

-- The inputs of a rule (amount, operator, fare types...). Same layout as rp.RightField.
CREATE TABLE rp.PolicyRuleField
(
    FieldId      INT            NOT NULL IDENTITY(1, 1) CONSTRAINT PK_PolicyRuleField PRIMARY KEY,
    RuleId       INT            NOT NULL CONSTRAINT FK_PolicyRuleField_Rule REFERENCES rp.PolicyRuleDef (RuleId),
    FieldKey     VARCHAR(50)    NOT NULL,
    Label        NVARCHAR(150)  NOT NULL,
    FieldType    VARCHAR(20)    NOT NULL,
    OptionsJson  NVARCHAR(MAX)  NULL,
    DefaultJson  NVARCHAR(MAX)  NULL,
    Placeholder  NVARCHAR(150)  NULL,
    Suffix       NVARCHAR(30)   NULL,
    ShowIf       VARCHAR(100)   NULL,
    SortOrder    SMALLINT       NOT NULL,
    CONSTRAINT UQ_PolicyRuleField UNIQUE (RuleId, FieldKey),
    CONSTRAINT CK_PolicyRuleField_Options CHECK (OptionsJson IS NULL OR ISJSON(OptionsJson) = 1),
    CONSTRAINT CK_PolicyRuleField_Default CHECK (DefaultJson IS NULL OR ISJSON(N'[' + DefaultJson + N']') = 1)
);
GO

/* -----------------------------------------------------------------------------------------------------
   POLICIES
   ----------------------------------------------------------------------------------------------------- */

CREATE TABLE rp.Policy
(
    PolicyId     INT            NOT NULL IDENTITY(1, 1) CONSTRAINT PK_Policy PRIMARY KEY,
    PolicyName   NVARCHAR(150)  NOT NULL CONSTRAINT UQ_Policy_Name UNIQUE,
    Description  NVARCHAR(500)  NULL,
    Color        VARCHAR(7)     NULL,      -- "#4F46E5"
    Status       VARCHAR(10)    NOT NULL CONSTRAINT DF_Policy_Status DEFAULT ('Draft')
                                CONSTRAINT CK_Policy_Status CHECK (Status IN ('Active', 'Draft')),
    CreatedBy    INT            NULL,
    CreatedOn    DATETIME2(0)   NOT NULL CONSTRAINT DF_Policy_CreatedOn DEFAULT (SYSUTCDATETIME()),
    UpdatedBy    INT            NULL,
    UpdatedOn    DATETIME2(0)   NOT NULL CONSTRAINT DF_Policy_UpdatedOn DEFAULT (SYSUTCDATETIME())
);
GO

-- The products a policy covers (Air, Hotel, Bus, Car), as modules.
CREATE TABLE rp.PolicyModule
(
    PolicyId  INT     NOT NULL CONSTRAINT FK_PolicyModule_Policy REFERENCES rp.Policy (PolicyId) ON DELETE CASCADE,
    ModuleId  TINYINT NOT NULL CONSTRAINT FK_PolicyModule_Module REFERENCES rp.Module (ModuleId),
    CONSTRAINT PK_PolicyModule PRIMARY KEY (PolicyId, ModuleId)
);
GO

-- A rule switched on in a policy. ModuleId NULL = "All products"; a row for one product overrides the
-- "All products" row of the same rule for that product.
CREATE TABLE rp.PolicyRule
(
    PolicyRuleId  INT            NOT NULL IDENTITY(1, 1) CONSTRAINT PK_PolicyRule PRIMARY KEY,
    PolicyId      INT            NOT NULL CONSTRAINT FK_PolicyRule_Policy REFERENCES rp.Policy (PolicyId) ON DELETE CASCADE,
    RuleId        INT            NOT NULL CONSTRAINT FK_PolicyRule_Rule REFERENCES rp.PolicyRuleDef (RuleId),
    ModuleId      TINYINT        NULL     CONSTRAINT FK_PolicyRule_Module REFERENCES rp.Module (ModuleId),
    ActionId      TINYINT        NULL     CONSTRAINT FK_PolicyRule_Action REFERENCES rp.PolicyAction (ActionId),
    ParamsJson    NVARCHAR(MAX)  NULL,    -- {"operator":"Greater than","amount":15000}
    ModuleKey     AS (ISNULL(ModuleId, 0)) PERSISTED,
    CONSTRAINT UQ_PolicyRule UNIQUE (PolicyId, RuleId, ModuleKey),
    CONSTRAINT CK_PolicyRule_Params CHECK (ParamsJson IS NULL OR ISJSON(ParamsJson) = 1)
);
GO

-- Which policy applies to a group / corporate / hierarchy combination / employee. One per scope.
-- Most specific wins: Employee > hierarchy combination > Corporate > Group.
CREATE TABLE rp.PolicyAssignment
(
    ScopeId     INT           NOT NULL CONSTRAINT PK_PolicyAssignment PRIMARY KEY
                              CONSTRAINT FK_PolicyAssignment_Scope REFERENCES rp.ConfigScope (ScopeId),
    PolicyId    INT           NOT NULL CONSTRAINT FK_PolicyAssignment_Policy REFERENCES rp.Policy (PolicyId),
    AssignedBy  INT           NULL,
    AssignedOn  DATETIME2(0)  NOT NULL CONSTRAINT DF_PolicyAssignment_On DEFAULT (SYSUTCDATETIME())
);
GO
CREATE INDEX IX_PolicyAssignment_Policy ON rp.PolicyAssignment (PolicyId);
GO

/* -----------------------------------------------------------------------------------------------------
   Shared helper: the ScopeId of a target, created when missing.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_EnsureScope
    @ScopeTypeId TINYINT,
    @TargetId    INT,
    @ScopeId     INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @ScopeId = ScopeId FROM rp.ConfigScope WITH (UPDLOCK, HOLDLOCK)
    WHERE ScopeTypeId = @ScopeTypeId AND TargetId = @TargetId;
    IF @ScopeId IS NULL
    BEGIN
        INSERT rp.ConfigScope (ScopeTypeId, GroupId, CorporateId, ComboId, EmployeeId)
        VALUES (@ScopeTypeId,
                CASE WHEN @ScopeTypeId = 1 THEN @TargetId END, CASE WHEN @ScopeTypeId = 2 THEN @TargetId END,
                CASE WHEN @ScopeTypeId = 3 THEN @TargetId END, CASE WHEN @ScopeTypeId = 4 THEN @TargetId END);
        SET @ScopeId = SCOPE_IDENTITY();
    END
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_SavePolicy - create (@PolicyId NULL) or update a policy from the editor's JSON:

   {
     "name": "Standard Travel Policy", "description": "...", "color": "#4F46E5", "status": "Active",
     "products": ["Air", "Hotel", "Bus"],
     "rules": [ { "key": "basedOnAmount", "product": "All", "action": "Exceptional Approval",
                  "params": { "operator": "Greater than", "amount": 15000 } } ]
   }

   Rules and products are replaced: one DELETE and ONE INSERT each. Field values inside "params" are checked
   by the application (Models/RuleValidator.cs) before it calls this procedure.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_SavePolicy
    @PolicyId    INT = NULL OUTPUT,
    @PolicyJson  NVARCHAR(MAX),
    @UserId      INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF ISJSON(@PolicyJson) = 0 THROW 50101, 'The policy is not valid JSON.', 1;

    DECLARE @Name NVARCHAR(150) = LTRIM(RTRIM(JSON_VALUE(@PolicyJson, '$.name'))),
            @Description NVARCHAR(500) = JSON_VALUE(@PolicyJson, '$.description'),
            @Color VARCHAR(7) = JSON_VALUE(@PolicyJson, '$.color'),
            @Status VARCHAR(10) = ISNULL(JSON_VALUE(@PolicyJson, '$.status'), 'Draft');

    IF ISNULL(@Name, N'') = N'' THROW 50102, 'Give the policy a name.', 1;
    IF @Status NOT IN ('Active', 'Draft') THROW 50103, 'Status must be Active or Draft.', 1;
    IF EXISTS (SELECT 1 FROM rp.Policy WHERE PolicyName = @Name AND PolicyId <> ISNULL(@PolicyId, 0))
        THROW 50104, 'Another policy already has this name.', 1;
    IF @PolicyId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rp.Policy WHERE PolicyId = @PolicyId)
        THROW 50105, 'Policy not found.', 1;

    -- Products
    DECLARE @Products TABLE (ModuleCode VARCHAR(20) PRIMARY KEY, ModuleId TINYINT NULL);
    INSERT @Products (ModuleCode, ModuleId)
    SELECT DISTINCT p.[value], m.ModuleId
    FROM OPENJSON(@PolicyJson, '$.products') p LEFT JOIN rp.Module m ON m.ModuleCode = p.[value];

    -- Rules
    DECLARE @Rules TABLE (RuleCode VARCHAR(100), Product VARCHAR(20), ActionName NVARCHAR(50), ParamsJson NVARCHAR(MAX),
                          RuleId INT NULL, ModuleId TINYINT NULL, ActionId TINYINT NULL, HasAction BIT NULL, AllModules BIT NULL);
    INSERT @Rules (RuleCode, Product, ActionName, ParamsJson)
    SELECT r.[key], ISNULL(NULLIF(r.product, ''), 'All'), NULLIF(r.[action], N''), r.params
    FROM OPENJSON(@PolicyJson, '$.rules')
         WITH ([key] VARCHAR(100), product VARCHAR(20), [action] NVARCHAR(50), params NVARCHAR(MAX) AS JSON) r;

    UPDATE x SET RuleId = d.RuleId, HasAction = d.HasAction, AllModules = d.AllModules,
                 ModuleId = m.ModuleId, ActionId = a.ActionId
    FROM @Rules x
    LEFT JOIN rp.PolicyRuleDef d ON d.RuleCode = x.RuleCode AND d.IsActive = 1
    LEFT JOIN rp.Module m        ON m.ModuleCode = x.Product
    LEFT JOIN rp.PolicyAction a  ON a.ActionName = x.ActionName;

    DECLARE @Error NVARCHAR(400);
    SELECT TOP (1) @Error = N'Unknown product: ' + ModuleCode + N'.' FROM @Products WHERE ModuleId IS NULL;
    IF @Error IS NULL SELECT TOP (1) @Error = N'Unknown rule: ' + RuleCode + N'.' FROM @Rules WHERE RuleId IS NULL;
    IF @Error IS NULL SELECT TOP (1) @Error = N'Unknown product on rule ' + RuleCode + N'.' FROM @Rules WHERE Product <> 'All' AND ModuleId IS NULL;
    IF @Error IS NULL
        SELECT TOP (1) @Error = N'Choose what happens when "' + d.RuleName + N'" is breached.'
        FROM @Rules x JOIN rp.PolicyRuleDef d ON d.RuleId = x.RuleId WHERE x.HasAction = 1 AND x.ActionId IS NULL;
    IF @Error IS NULL
        SELECT TOP (1) @Error = N'Unknown action: ' + ActionName + N'.' FROM @Rules WHERE ActionName IS NOT NULL AND ActionId IS NULL;
    IF @Error IS NULL
        SELECT TOP (1) @Error = N'"' + d.RuleName + N'" does not apply to ' + x.Product + N'.'
        FROM @Rules x JOIN rp.PolicyRuleDef d ON d.RuleId = x.RuleId
        WHERE x.ModuleId IS NOT NULL AND x.AllModules = 0
          AND NOT EXISTS (SELECT 1 FROM rp.PolicyRuleDefModule dm WHERE dm.RuleId = x.RuleId AND dm.ModuleId = x.ModuleId);
    IF @Error IS NULL
        SELECT TOP (1) @Error = N'"' + d.RuleName + N'" is listed twice for the same product.'
        FROM @Rules x JOIN rp.PolicyRuleDef d ON d.RuleId = x.RuleId
        GROUP BY d.RuleName, x.RuleId, ISNULL(x.ModuleId, 0) HAVING COUNT(*) > 1;
    IF @Error IS NOT NULL THROW 50106, @Error, 1;

    BEGIN TRAN;
        IF @PolicyId IS NULL
        BEGIN
            INSERT rp.Policy (PolicyName, Description, Color, Status, CreatedBy, UpdatedBy)
            VALUES (@Name, @Description, @Color, @Status, @UserId, @UserId);
            SET @PolicyId = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            UPDATE rp.Policy
            SET PolicyName = @Name, Description = @Description, Color = @Color, Status = @Status,
                UpdatedBy = @UserId, UpdatedOn = SYSUTCDATETIME()
            WHERE PolicyId = @PolicyId;
            DELETE rp.PolicyModule WHERE PolicyId = @PolicyId;
            DELETE rp.PolicyRule   WHERE PolicyId = @PolicyId;
        END

        INSERT rp.PolicyModule (PolicyId, ModuleId)
        SELECT @PolicyId, ModuleId FROM @Products;

        INSERT rp.PolicyRule (PolicyId, RuleId, ModuleId, ActionId, ParamsJson)
        SELECT @PolicyId, RuleId, ModuleId, ActionId, ParamsJson FROM @Rules;
    COMMIT;

    SELECT @PolicyId AS PolicyId;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_AssignPolicy - gives one policy to many targets of one kind in ONE INSERT (the editor's
   Assign step, the Assignments page). @PolicyId NULL removes the policy from those targets, so they
   inherit again. A target that already had another policy gets this one instead.

   A policy may apply to one group only: assigning it to a second group is refused.
   (Policies that were on several groups before this rule are left as they are.)
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_AssignPolicy
    @PolicyId   INT = NULL,
    @ScopeCode  VARCHAR(20),
    @TargetIds  rp.IdList READONLY,
    @UserId     INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @ScopeTypeId TINYINT = (SELECT ScopeTypeId FROM rp.ScopeType WHERE ScopeCode = @ScopeCode);
    IF @ScopeTypeId IS NULL THROW 50111, 'Scope must be Group, Corporate, Combo or Employee.', 1;
    IF @PolicyId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rp.Policy WHERE PolicyId = @PolicyId)
        THROW 50112, 'Policy not found.', 1;

    DECLARE @Missing INT = (
        SELECT COUNT(*) FROM @TargetIds t
        WHERE NOT ((@ScopeTypeId = 1 AND EXISTS (SELECT 1 FROM rp.[Group]        WHERE GroupId     = t.Id))
                OR (@ScopeTypeId = 2 AND EXISTS (SELECT 1 FROM rp.Corporate      WHERE CorporateId = t.Id))
                OR (@ScopeTypeId = 3 AND EXISTS (SELECT 1 FROM rp.HierarchyCombo WHERE ComboId     = t.Id))
                OR (@ScopeTypeId = 4 AND EXISTS (SELECT 1 FROM rp.Employee       WHERE EmployeeId  = t.Id))));
    IF @Missing > 0 THROW 50113, 'A target was not found.', 1;

    IF @PolicyId IS NOT NULL AND @ScopeTypeId = 1
    BEGIN
        IF (SELECT COUNT(*) FROM @TargetIds) > 1
            THROW 50114, 'A policy can apply to one group only. Choose a single group.', 1;
        DECLARE @OtherGroup NVARCHAR(150) = (
            SELECT TOP (1) g.GroupName
            FROM rp.PolicyAssignment a
            JOIN rp.ConfigScope s ON s.ScopeId = a.ScopeId AND s.ScopeTypeId = 1
            JOIN rp.[Group] g     ON g.GroupId = s.GroupId
            WHERE a.PolicyId = @PolicyId AND s.GroupId NOT IN (SELECT Id FROM @TargetIds));
        IF @OtherGroup IS NOT NULL
        BEGIN
            DECLARE @Msg NVARCHAR(400) = N'This policy already applies to ' + @OtherGroup
                + N'. A policy can apply to one group only ' + NCHAR(8212) + N' remove it there first, or choose another policy.';
            THROW 50115, @Msg, 1;
        END
    END

    BEGIN TRAN;
        -- Scope rows for targets that have none yet (one INSERT).
        IF @PolicyId IS NOT NULL
            INSERT rp.ConfigScope (ScopeTypeId, GroupId, CorporateId, ComboId, EmployeeId)
            SELECT @ScopeTypeId,
                   CASE WHEN @ScopeTypeId = 1 THEN t.Id END, CASE WHEN @ScopeTypeId = 2 THEN t.Id END,
                   CASE WHEN @ScopeTypeId = 3 THEN t.Id END, CASE WHEN @ScopeTypeId = 4 THEN t.Id END
            FROM @TargetIds t
            WHERE NOT EXISTS (SELECT 1 FROM rp.ConfigScope s WITH (UPDLOCK, HOLDLOCK)
                              WHERE s.ScopeTypeId = @ScopeTypeId AND s.TargetId = t.Id);

        DELETE a
        FROM rp.PolicyAssignment a
        JOIN rp.ConfigScope s ON s.ScopeId = a.ScopeId
        WHERE s.ScopeTypeId = @ScopeTypeId AND s.TargetId IN (SELECT Id FROM @TargetIds);

        IF @PolicyId IS NOT NULL
            INSERT rp.PolicyAssignment (ScopeId, PolicyId, AssignedBy)
            SELECT s.ScopeId, @PolicyId, @UserId
            FROM rp.ConfigScope s
            WHERE s.ScopeTypeId = @ScopeTypeId AND s.TargetId IN (SELECT Id FROM @TargetIds);
    COMMIT;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_GetPolicy - one policy as JSON, in the shape rp.usp_SavePolicy takes, plus where it is assigned.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_GetPolicy
    @PolicyId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        p.PolicyId AS id, p.PolicyName AS name, p.Description AS [description], p.Color AS color, p.Status AS [status],
        p.CreatedOn AS createdOn, p.UpdatedOn AS updatedOn,
        JSON_QUERY('[' + ISNULL(STUFF((SELECT ',"' + m.ModuleCode + '"'
                                       FROM rp.PolicyModule pm JOIN rp.Module m ON m.ModuleId = pm.ModuleId
                                       WHERE pm.PolicyId = p.PolicyId ORDER BY m.SortOrder
                                       FOR XML PATH('')), 1, 1, ''), '') + ']') AS products,
        JSON_QUERY(ISNULL((SELECT d.RuleCode AS [key], ISNULL(m.ModuleCode, 'All') AS product, a.ActionName AS [action],
                                  JSON_QUERY(r.ParamsJson) AS params
                           FROM rp.PolicyRule r
                           JOIN rp.PolicyRuleDef d  ON d.RuleId = r.RuleId
                           LEFT JOIN rp.Module m    ON m.ModuleId = r.ModuleId
                           LEFT JOIN rp.PolicyAction a ON a.ActionId = r.ActionId
                           WHERE r.PolicyId = p.PolicyId
                           ORDER BY d.SortOrder, r.ModuleKey
                           FOR JSON PATH, INCLUDE_NULL_VALUES), '[]')) AS rules,
        JSON_QUERY(ISNULL((SELECT st.ScopeCode AS scope, s.TargetId AS targetId
                           FROM rp.PolicyAssignment pa
                           JOIN rp.ConfigScope s ON s.ScopeId = pa.ScopeId
                           JOIN rp.ScopeType st  ON st.ScopeTypeId = s.ScopeTypeId
                           WHERE pa.PolicyId = p.PolicyId
                           ORDER BY s.ScopeTypeId, s.TargetId
                           FOR JSON PATH), '[]')) AS assignedTo
    FROM rp.Policy p
    WHERE p.PolicyId = @PolicyId
    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_GetEmployeePolicy - the policy that applies to an employee:
   Employee > matching hierarchy combinations (most specific first) > Corporate > Group.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_GetEmployeePolicy
    @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CorporateId INT, @GroupId INT;
    SELECT @CorporateId = e.CorporateId, @GroupId = c.GroupId
    FROM rp.Employee e JOIN rp.Corporate c ON c.CorporateId = e.CorporateId
    WHERE e.EmployeeId = @EmployeeId;
    IF @CorporateId IS NULL THROW 50121, 'Employee not found.', 1;

    WITH Chain AS
    (
        SELECT 0 AS Depth, 4 AS ScopeTypeId, @EmployeeId AS TargetId
        UNION ALL
        SELECT 100 + ROW_NUMBER() OVER (ORDER BY x.ValueCount DESC, MAX(h.SortOrder) DESC, x.ComboId DESC), 3, x.ComboId
        FROM rp.HierarchyCombo x
        JOIN rp.HierarchyComboValue cv ON cv.ComboId = x.ComboId
        JOIN rp.Hierarchy h            ON h.HierarchyId = cv.HierarchyId
        LEFT JOIN rp.EmployeeHierarchyValue ev ON ev.EmployeeId = @EmployeeId AND ev.ValueId = cv.ValueId
        WHERE x.CorporateId = @CorporateId
        GROUP BY x.ComboId, x.ValueCount
        HAVING SUM(CASE WHEN ev.ValueId IS NULL THEN 0 ELSE 1 END) = COUNT(*)
        UNION ALL SELECT 900, 2, @CorporateId
        UNION ALL SELECT 950, 1, @GroupId
    )
    SELECT TOP (1) p.PolicyId, p.PolicyName, p.Status, st.ScopeName AS AppliedFrom, c.TargetId AS AppliedFromId
    FROM Chain c
    JOIN rp.ConfigScope s       ON s.ScopeTypeId = c.ScopeTypeId AND s.TargetId = c.TargetId
    JOIN rp.PolicyAssignment pa ON pa.ScopeId = s.ScopeId
    JOIN rp.Policy p            ON p.PolicyId = pa.PolicyId
    JOIN rp.ScopeType st        ON st.ScopeTypeId = c.ScopeTypeId
    ORDER BY c.Depth;
END
GO
