/* =====================================================================================================
   Rights & Policies - APPROVERS (run after 04_Policies.sql)

   Catalogue   rp.ApprovalFlow, rp.ApproverProductSection, rp.ApproverProduct, rp.ApproverPolicyCode, rp.BookType
   Set-ups     rp.ApproverSetup         one per hierarchy combination or employee
               rp.ApprovalGroup         one group (not product-wise) or several product groups
               rp.ApprovalGroupProduct  the products of each group; a product can be in one group only
               rp.ApproverLine          first, second... approver of a group (at most 6)
               rp.ApproverLinePolicy    the policy codes (OP, WP, CF, NC, EA, CS) an approver handles

   Procedures  rp.usp_SaveApproverSetup    whole set-up from one JSON document (or remove it)
               rp.usp_GetApproverSetup     a set-up as JSON, shaped like the Approvers screen's data
               rp.usp_GetEmployeeApprovers the set-up that applies to an employee, and where it comes from
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* -----------------------------------------------------------------------------------------------------
   CATALOGUE (seeded by 06_SeedPoliciesApprovers.sql)
   ----------------------------------------------------------------------------------------------------- */

-- "Normal approver", "Serial approval", and the older flows still found in old set-ups
-- ("Reporting hierarchy", "Project manager"...), which name no approvers.
CREATE TABLE rp.ApprovalFlow
(
    FlowId          TINYINT       NOT NULL CONSTRAINT PK_ApprovalFlow PRIMARY KEY,
    FlowName        NVARCHAR(50)  NOT NULL CONSTRAINT UQ_ApprovalFlow_Name UNIQUE,
    Description     NVARCHAR(200) NULL,
    NamedApprovers  BIT           NOT NULL,   -- 1 = approvers are listed in rp.ApproverLine
    IsLegacy        BIT           NOT NULL    -- 1 = kept for old set-ups, not offered on the screen
);
GO

CREATE TABLE rp.ApproverProductSection
(
    SectionId    TINYINT       NOT NULL CONSTRAINT PK_ApproverProductSection PRIMARY KEY,
    SectionCode  VARCHAR(20)   NOT NULL CONSTRAINT UQ_ApproverProductSection_Code UNIQUE,
    SectionName  NVARCHAR(100) NOT NULL,
    SortOrder    TINYINT       NOT NULL
);
GO

-- The products of a product group (AIRD = Airline Domestic, GCRD = Corporate contracted GDS Domestic...).
CREATE TABLE rp.ApproverProduct
(
    ProductCode  VARCHAR(10)   NOT NULL CONSTRAINT PK_ApproverProduct PRIMARY KEY,
    SectionId    TINYINT       NOT NULL CONSTRAINT FK_ApproverProduct_Section REFERENCES rp.ApproverProductSection (SectionId),
    RowLabel     NVARCHAR(30)  NULL,      -- "Domestic" / "International"
    ProductName  NVARCHAR(50)  NOT NULL,
    ModuleId     TINYINT       NULL CONSTRAINT FK_ApproverProduct_Module REFERENCES rp.Module (ModuleId),
    SortOrder    SMALLINT      NOT NULL
);
GO

CREATE TABLE rp.ApproverPolicyCode
(
    PolicyCode  CHAR(2)      NOT NULL CONSTRAINT PK_ApproverPolicyCode PRIMARY KEY,
    CodeName    NVARCHAR(50) NOT NULL,
    SortOrder   TINYINT      NOT NULL
);
GO

CREATE TABLE rp.BookType
(
    BookTypeCode  CHAR(1)      NOT NULL CONSTRAINT PK_BookType PRIMARY KEY,
    BookTypeName  NVARCHAR(50) NOT NULL,
    SortOrder     TINYINT      NOT NULL
);
GO

/* -----------------------------------------------------------------------------------------------------
   SET-UPS
   ----------------------------------------------------------------------------------------------------- */

-- Who approves for a hierarchy combination (All employees) or one employee (Specific employee).
CREATE TABLE rp.ApproverSetup
(
    SetupId      INT            NOT NULL IDENTITY(1, 1) CONSTRAINT PK_ApproverSetup PRIMARY KEY,
    ScopeId      INT            NOT NULL CONSTRAINT UQ_ApproverSetup_Scope UNIQUE
                                CONSTRAINT FK_ApproverSetup_Scope REFERENCES rp.ConfigScope (ScopeId),
    FlowId       TINYINT        NOT NULL CONSTRAINT FK_ApproverSetup_Flow REFERENCES rp.ApprovalFlow (FlowId),
    ProductWise  BIT            NOT NULL CONSTRAINT DF_ApproverSetup_ProductWise DEFAULT (0),
    -- Only for set-ups carried over from the old screens (escalation hours etc.); NULL for new ones.
    LegacyJson   NVARCHAR(MAX)  NULL CONSTRAINT CK_ApproverSetup_Legacy CHECK (LegacyJson IS NULL OR ISJSON(LegacyJson) = 1),
    UpdatedBy    INT            NULL,
    UpdatedOn    DATETIME2(0)   NOT NULL CONSTRAINT DF_ApproverSetup_UpdatedOn DEFAULT (SYSUTCDATETIME())
);
GO

CREATE TABLE rp.ApprovalGroup
(
    ApprovalGroupId  INT     NOT NULL IDENTITY(1, 1) CONSTRAINT PK_ApprovalGroup PRIMARY KEY,
    SetupId          INT     NOT NULL CONSTRAINT FK_ApprovalGroup_Setup REFERENCES rp.ApproverSetup (SetupId) ON DELETE CASCADE,
    GroupNo          TINYINT NOT NULL,     -- 1, 2, 3... as shown on the screen
    BookTypeCode     CHAR(1) NULL CONSTRAINT FK_ApprovalGroup_BookType REFERENCES rp.BookType (BookTypeCode),
    CONSTRAINT UQ_ApprovalGroup_No UNIQUE (SetupId, GroupNo),
    CONSTRAINT UQ_ApprovalGroup_Id_Setup UNIQUE (ApprovalGroupId, SetupId)
);
GO

-- SetupId is repeated here so the primary key can say: a product is in one group of a set-up only.
CREATE TABLE rp.ApprovalGroupProduct
(
    SetupId          INT         NOT NULL,
    ProductCode      VARCHAR(10) NOT NULL CONSTRAINT FK_ApprovalGroupProduct_Product REFERENCES rp.ApproverProduct (ProductCode),
    ApprovalGroupId  INT         NOT NULL,
    CONSTRAINT PK_ApprovalGroupProduct PRIMARY KEY (SetupId, ProductCode),
    CONSTRAINT FK_ApprovalGroupProduct_Group FOREIGN KEY (ApprovalGroupId, SetupId)
        REFERENCES rp.ApprovalGroup (ApprovalGroupId, SetupId) ON DELETE CASCADE
);
GO

CREATE TABLE rp.ApproverLine
(
    ApprovalGroupId     INT          NOT NULL CONSTRAINT FK_ApproverLine_Group REFERENCES rp.ApprovalGroup (ApprovalGroupId) ON DELETE CASCADE,
    ApproverNo              TINYINT      NOT NULL CONSTRAINT CK_ApproverLine_No CHECK (ApproverNo BETWEEN 1 AND 6),
    EmployeeId          INT          NOT NULL CONSTRAINT FK_ApproverLine_Employee REFERENCES rp.Employee (EmployeeId),
    IsSerial            BIT          NOT NULL CONSTRAINT DF_ApproverLine_IsSerial DEFAULT (0),
    BehalfOfEmployeeId  INT          NULL     CONSTRAINT FK_ApproverLine_BehalfOf REFERENCES rp.Employee (EmployeeId),
    LineType            VARCHAR(10)  NOT NULL CONSTRAINT CK_ApproverLine_Type CHECK (LineType IN ('Approval', 'Intimation')),
    CONSTRAINT PK_ApproverLine PRIMARY KEY (ApprovalGroupId, ApproverNo),
    CONSTRAINT UQ_ApproverLine_Employee UNIQUE (ApprovalGroupId, EmployeeId),
    CONSTRAINT CK_ApproverLine_Behalf CHECK (BehalfOfEmployeeId IS NULL OR BehalfOfEmployeeId <> EmployeeId),
    CONSTRAINT CK_ApproverLine_Intimation CHECK (NOT (LineType = 'Intimation' AND IsSerial = 1))
);
GO
-- "Where is this person an approver?" (before deactivating an employee, reports).
CREATE INDEX IX_ApproverLine_Employee ON rp.ApproverLine (EmployeeId);
GO

CREATE TABLE rp.ApproverLinePolicy
(
    ApprovalGroupId  INT     NOT NULL,
    ApproverNo           TINYINT NOT NULL,
    PolicyCode       CHAR(2) NOT NULL CONSTRAINT FK_ApproverLinePolicy_Code REFERENCES rp.ApproverPolicyCode (PolicyCode),
    CONSTRAINT PK_ApproverLinePolicy PRIMARY KEY (ApprovalGroupId, ApproverNo, PolicyCode),
    CONSTRAINT FK_ApproverLinePolicy_Line FOREIGN KEY (ApprovalGroupId, ApproverNo)
        REFERENCES rp.ApproverLine (ApprovalGroupId, ApproverNo) ON DELETE CASCADE
);
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_SaveApproverSetup - saves the approver details of a hierarchy combination or employee:

   {
     "productWise": true,
     "groups": [
       { "products": ["AIRD", "AIRI"], "bookType": "T",
         "approvers": [ { "employeeId": 11249, "serial": false, "behalfOf": null, "type": "Approval",
                          "policies": ["OP", "WP"] } ] }
     ]
   }

   @SetupJson NULL removes the set-up (the target inherits again). When not product-wise only the first group
   is kept, without products or book type. The flow is worked out: any serial approver = Serial approval.
   Every table is written with ONE INSERT.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_SaveApproverSetup
    @ScopeCode  VARCHAR(20),
    @TargetId   INT,
    @SetupJson  NVARCHAR(MAX),
    @UserId     INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @ScopeTypeId TINYINT = (SELECT ScopeTypeId FROM rp.ScopeType WHERE ScopeCode = @ScopeCode);
    IF @ScopeTypeId NOT IN (3, 4) OR @ScopeTypeId IS NULL
        THROW 50201, 'Approvers are set for a hierarchy (Combo) or an employee.', 1;
    IF NOT ((@ScopeTypeId = 3 AND EXISTS (SELECT 1 FROM rp.HierarchyCombo WHERE ComboId = @TargetId))
         OR (@ScopeTypeId = 4 AND EXISTS (SELECT 1 FROM rp.Employee WHERE EmployeeId = @TargetId)))
        THROW 50202, 'The hierarchy or employee was not found.', 1;

    /* ---- Remove ---- */
    IF @SetupJson IS NULL
    BEGIN
        DELETE a FROM rp.ApproverSetup a JOIN rp.ConfigScope s ON s.ScopeId = a.ScopeId
        WHERE s.ScopeTypeId = @ScopeTypeId AND s.TargetId = @TargetId;
        RETURN;
    END
    IF ISJSON(@SetupJson) = 0 THROW 50203, 'The approver details are not valid JSON.', 1;

    DECLARE @ProductWise BIT = ISNULL(TRY_CAST(JSON_VALUE(@SetupJson, '$.productWise') AS BIT), 0);

    /* ---- Read the document into tables ---- */
    DECLARE @G TABLE (GroupNo TINYINT PRIMARY KEY, BookTypeCode VARCHAR(5), ProductsJson NVARCHAR(MAX), ApproversJson NVARCHAR(MAX));
    INSERT @G (GroupNo, BookTypeCode, ProductsJson, ApproversJson)
    SELECT CAST(g.[key] AS INT) + 1, JSON_VALUE(g.[value], '$.bookType'),
           JSON_QUERY(g.[value], '$.products'), JSON_QUERY(g.[value], '$.approvers')
    FROM OPENJSON(@SetupJson, '$.groups') g;

    IF @ProductWise = 0
    BEGIN
        DELETE @G WHERE GroupNo > 1;
        UPDATE @G SET BookTypeCode = NULL, ProductsJson = NULL;
    END

    DECLARE @P TABLE (GroupNo TINYINT, ProductCode VARCHAR(10));
    INSERT @P SELECT g.GroupNo, p.[value] FROM @G g CROSS APPLY OPENJSON(g.ProductsJson) p;

    DECLARE @L TABLE (GroupNo TINYINT, ApproverNo TINYINT, EmployeeId INT, IsSerial BIT, BehalfOf INT, LineType VARCHAR(20), PoliciesJson NVARCHAR(MAX));
    INSERT @L
    SELECT g.GroupNo, CAST(a.[key] AS INT) + 1,
           TRY_CAST(JSON_VALUE(a.[value], '$.employeeId') AS INT),
           ISNULL(TRY_CAST(JSON_VALUE(a.[value], '$.serial') AS BIT), 0),
           NULLIF(TRY_CAST(JSON_VALUE(a.[value], '$.behalfOf') AS INT), 0),
           JSON_VALUE(a.[value], '$.type'),
           JSON_QUERY(a.[value], '$.policies')
    FROM @G g CROSS APPLY OPENJSON(g.ApproversJson) a;
    UPDATE @L SET IsSerial = 0 WHERE LineType = 'Intimation';

    DECLARE @LP TABLE (GroupNo TINYINT, ApproverNo TINYINT, PolicyCode VARCHAR(5));
    INSERT @LP SELECT DISTINCT l.GroupNo, l.ApproverNo, p.[value] FROM @L l CROSS APPLY OPENJSON(l.PoliciesJson) p;

    /* ---- Check (same messages as the screen) ---- */
    DECLARE @Error NVARCHAR(400);
    DECLARE @Ord TABLE (n TINYINT PRIMARY KEY, w NVARCHAR(10));
    INSERT @Ord VALUES (1, N'First'), (2, N'Second'), (3, N'Third'), (4, N'Fourth'), (5, N'Fifth'), (6, N'Sixth');

    IF NOT EXISTS (SELECT 1 FROM @G) SET @Error = N'Add at least one approver.';

    IF @Error IS NULL AND @ProductWise = 1
    BEGIN
        SELECT TOP (1) @Error = N'Product group ' + CAST(g.GroupNo AS NVARCHAR(3)) + N': choose at least one product.'
        FROM @G g WHERE NOT EXISTS (SELECT 1 FROM @P p WHERE p.GroupNo = g.GroupNo) ORDER BY g.GroupNo;
        IF @Error IS NULL
            SELECT TOP (1) @Error = N'Unknown product: ' + p.ProductCode + N'.'
            FROM @P p WHERE NOT EXISTS (SELECT 1 FROM rp.ApproverProduct ap WHERE ap.ProductCode = p.ProductCode);
        IF @Error IS NULL
            SELECT TOP (1) @Error = N'Product group ' + CAST(MAX(p.GroupNo) AS NVARCHAR(3)) + N': '
                                  + CASE sec.SectionCode WHEN 'air' THEN N'Airline ' WHEN 'ccr' THEN N'Corporate contracted '
                                                         WHEN 'rcr' THEN N'Riya contracted ' ELSE N'' END
                                  + ISNULL(ap.RowLabel + N' ', N'') + ap.ProductName
                                  + N' is already in product group ' + CAST(MIN(p.GroupNo) AS NVARCHAR(3)) + N'. A product can be in one group only.'
            FROM @P p
            JOIN rp.ApproverProduct ap         ON ap.ProductCode = p.ProductCode
            JOIN rp.ApproverProductSection sec ON sec.SectionId = ap.SectionId
            GROUP BY p.ProductCode, ap.ProductName, ap.RowLabel, sec.SectionCode HAVING COUNT(DISTINCT p.GroupNo) > 1;
        IF @Error IS NULL
            SELECT TOP (1) @Error = N'Product group ' + CAST(g.GroupNo AS NVARCHAR(3)) + N': choose the book type.'
            FROM @G g WHERE NOT EXISTS (SELECT 1 FROM rp.BookType b WHERE b.BookTypeCode = g.BookTypeCode) ORDER BY g.GroupNo;
    END

    IF @Error IS NULL
        SELECT TOP (1) @Error = CASE WHEN @ProductWise = 1 THEN N'Product group ' + CAST(g.GroupNo AS NVARCHAR(3)) + N': add the first approver.'
                                     ELSE N'Add the first approver.' END
        FROM @G g WHERE NOT EXISTS (SELECT 1 FROM @L l WHERE l.GroupNo = g.GroupNo) ORDER BY g.GroupNo;
    IF @Error IS NULL
        SELECT TOP (1) @Error = N'At most 6 approvers.' FROM @L GROUP BY GroupNo HAVING COUNT(*) > 6;

    IF @Error IS NULL
        SELECT TOP (1) @Error =
            CASE WHEN @ProductWise = 1 THEN N'Product group ' + CAST(l.GroupNo AS NVARCHAR(3)) + N': ' ELSE N'' END
            + o.w + N' approver: ' +
            CASE WHEN l.EmployeeId IS NULL OR e.EmployeeId IS NULL THEN N'choose the approver.'
                 WHEN EXISTS (SELECT 1 FROM @L d WHERE d.GroupNo = l.GroupNo AND d.EmployeeId = l.EmployeeId AND d.ApproverNo < l.ApproverNo)
                      THEN N'the same person is listed twice.'
                 WHEN ISNULL(l.LineType, '') NOT IN ('Approval', 'Intimation') THEN N'choose the type (Approval or Intimation).'
                 WHEN NOT EXISTS (SELECT 1 FROM @LP p WHERE p.GroupNo = l.GroupNo AND p.ApproverNo = l.ApproverNo)
                      THEN N'choose at least one policy.'
                 WHEN EXISTS (SELECT 1 FROM @LP p WHERE p.GroupNo = l.GroupNo AND p.ApproverNo = l.ApproverNo
                              AND NOT EXISTS (SELECT 1 FROM rp.ApproverPolicyCode c WHERE c.PolicyCode = p.PolicyCode))
                      THEN N'unknown policy code.'
                 WHEN l.BehalfOf = l.EmployeeId THEN N'can''t approve on behalf of themselves.'
                 ELSE N'the behalf-of person was not found.' END
        FROM @L l
        JOIN @Ord o ON o.n = l.ApproverNo
        LEFT JOIN rp.Employee e ON e.EmployeeId = l.EmployeeId
        WHERE l.EmployeeId IS NULL OR e.EmployeeId IS NULL
           OR EXISTS (SELECT 1 FROM @L d WHERE d.GroupNo = l.GroupNo AND d.EmployeeId = l.EmployeeId AND d.ApproverNo < l.ApproverNo)
           OR ISNULL(l.LineType, '') NOT IN ('Approval', 'Intimation')
           OR NOT EXISTS (SELECT 1 FROM @LP p WHERE p.GroupNo = l.GroupNo AND p.ApproverNo = l.ApproverNo)
           OR EXISTS (SELECT 1 FROM @LP p WHERE p.GroupNo = l.GroupNo AND p.ApproverNo = l.ApproverNo
                      AND NOT EXISTS (SELECT 1 FROM rp.ApproverPolicyCode c WHERE c.PolicyCode = p.PolicyCode))
           OR l.BehalfOf = l.EmployeeId
           OR (l.BehalfOf IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rp.Employee b WHERE b.EmployeeId = l.BehalfOf))
        ORDER BY l.GroupNo, l.ApproverNo;

    IF @Error IS NOT NULL THROW 50204, @Error, 1;

    DECLARE @FlowId TINYINT = (SELECT FlowId FROM rp.ApprovalFlow
                               WHERE FlowName = CASE WHEN EXISTS (SELECT 1 FROM @L WHERE IsSerial = 1)
                                                     THEN N'Serial approval' ELSE N'Normal approver' END);

    /* ---- Write ---- */
    BEGIN TRAN;
        DECLARE @ScopeId INT, @SetupId INT;
        EXEC rp.usp_EnsureScope @ScopeTypeId, @TargetId, @ScopeId OUTPUT;

        SELECT @SetupId = SetupId FROM rp.ApproverSetup WITH (UPDLOCK, HOLDLOCK) WHERE ScopeId = @ScopeId;
        IF @SetupId IS NULL
        BEGIN
            INSERT rp.ApproverSetup (ScopeId, FlowId, ProductWise, UpdatedBy) VALUES (@ScopeId, @FlowId, @ProductWise, @UserId);
            SET @SetupId = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            UPDATE rp.ApproverSetup
            SET FlowId = @FlowId, ProductWise = @ProductWise, LegacyJson = NULL, UpdatedBy = @UserId, UpdatedOn = SYSUTCDATETIME()
            WHERE SetupId = @SetupId;
            DELETE rp.ApprovalGroup WHERE SetupId = @SetupId;      -- cascades to products, lines, line policies
        END

        DECLARE @Map TABLE (GroupNo TINYINT PRIMARY KEY, ApprovalGroupId INT);
        INSERT rp.ApprovalGroup (SetupId, GroupNo, BookTypeCode)
        OUTPUT inserted.GroupNo, inserted.ApprovalGroupId INTO @Map (GroupNo, ApprovalGroupId)
        SELECT @SetupId, GroupNo, BookTypeCode FROM @G;

        INSERT rp.ApprovalGroupProduct (SetupId, ProductCode, ApprovalGroupId)
        SELECT DISTINCT @SetupId, p.ProductCode, m.ApprovalGroupId FROM @P p JOIN @Map m ON m.GroupNo = p.GroupNo;

        INSERT rp.ApproverLine (ApprovalGroupId, ApproverNo, EmployeeId, IsSerial, BehalfOfEmployeeId, LineType)
        SELECT m.ApprovalGroupId, l.ApproverNo, l.EmployeeId, l.IsSerial, l.BehalfOf, l.LineType
        FROM @L l JOIN @Map m ON m.GroupNo = l.GroupNo;

        INSERT rp.ApproverLinePolicy (ApprovalGroupId, ApproverNo, PolicyCode)
        SELECT m.ApprovalGroupId, p.ApproverNo, p.PolicyCode FROM @LP p JOIN @Map m ON m.GroupNo = p.GroupNo;
    COMMIT;

    SELECT @SetupId AS SetupId;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_GetApproverSetup - a set-up as JSON (the shape rp.usp_SaveApproverSetup takes, plus the flow).
   Returns no row when the target has no set-up of its own.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_GetApproverSetup
    @ScopeCode VARCHAR(20),
    @TargetId  INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        a.SetupId AS setupId, st.ScopeCode AS scope, s.TargetId AS targetId, f.FlowName AS flow,
        a.ProductWise AS productWise, a.UpdatedOn AS updatedOn, JSON_QUERY(a.LegacyJson) AS legacy,
        JSON_QUERY(ISNULL((
            SELECT g.BookTypeCode AS bookType,
                   JSON_QUERY('[' + ISNULL(STUFF((SELECT ',"' + gp.ProductCode + '"'
                                                  FROM rp.ApprovalGroupProduct gp JOIN rp.ApproverProduct ap ON ap.ProductCode = gp.ProductCode
                                                  WHERE gp.ApprovalGroupId = g.ApprovalGroupId ORDER BY ap.SortOrder
                                                  FOR XML PATH('')), 1, 1, ''), '') + ']') AS products,
                   JSON_QUERY(ISNULL((
                       SELECT l.EmployeeId AS employeeId, e.EmployeeName AS employeeName, l.IsSerial AS serial,
                              l.BehalfOfEmployeeId AS behalfOf, l.LineType AS [type],
                              JSON_QUERY('[' + ISNULL(STUFF((SELECT ',"' + lp.PolicyCode + '"'
                                                             FROM rp.ApproverLinePolicy lp JOIN rp.ApproverPolicyCode c ON c.PolicyCode = lp.PolicyCode
                                                             WHERE lp.ApprovalGroupId = l.ApprovalGroupId AND lp.ApproverNo = l.ApproverNo ORDER BY c.SortOrder
                                                             FOR XML PATH('')), 1, 1, ''), '') + ']') AS policies
                       FROM rp.ApproverLine l JOIN rp.Employee e ON e.EmployeeId = l.EmployeeId
                       WHERE l.ApprovalGroupId = g.ApprovalGroupId
                       ORDER BY l.ApproverNo
                       FOR JSON PATH, INCLUDE_NULL_VALUES), '[]')) AS approvers
            FROM rp.ApprovalGroup g
            WHERE g.SetupId = a.SetupId
            ORDER BY g.GroupNo
            FOR JSON PATH, INCLUDE_NULL_VALUES), '[]')) AS groups
    FROM rp.ApproverSetup a
    JOIN rp.ConfigScope s  ON s.ScopeId = a.ScopeId
    JOIN rp.ScopeType st   ON st.ScopeTypeId = s.ScopeTypeId
    JOIN rp.ApprovalFlow f ON f.FlowId = a.FlowId
    WHERE st.ScopeCode = @ScopeCode AND s.TargetId = @TargetId
    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
END
GO

/* -----------------------------------------------------------------------------------------------------
   rp.usp_GetEmployeeApprovers - the set-up that applies to an employee:
   their own (Specific employee) > matching hierarchy combinations, most specific first.
   One row per approver line, with the group's products; no rows when nothing is set.
   ----------------------------------------------------------------------------------------------------- */
CREATE PROCEDURE rp.usp_GetEmployeeApprovers
    @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @CorporateId INT = (SELECT CorporateId FROM rp.Employee WHERE EmployeeId = @EmployeeId);
    IF @CorporateId IS NULL THROW 50211, 'Employee not found.', 1;

    DECLARE @SetupId INT, @From NVARCHAR(50), @FromId INT;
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
    )
    SELECT TOP (1) @SetupId = a.SetupId, @From = st.ScopeName, @FromId = c.TargetId
    FROM Chain c
    JOIN rp.ConfigScope s    ON s.ScopeTypeId = c.ScopeTypeId AND s.TargetId = c.TargetId
    JOIN rp.ApproverSetup a  ON a.ScopeId = s.ScopeId
    JOIN rp.ScopeType st     ON st.ScopeTypeId = c.ScopeTypeId
    ORDER BY c.Depth;

    SELECT @SetupId AS SetupId, @From AS AppliedFrom, @FromId AS AppliedFromId, f.FlowName, a.ProductWise,
           g.GroupNo, g.BookTypeCode,
           STUFF((SELECT ',' + gp.ProductCode FROM rp.ApprovalGroupProduct gp
                  JOIN rp.ApproverProduct ap ON ap.ProductCode = gp.ProductCode
                  WHERE gp.ApprovalGroupId = g.ApprovalGroupId ORDER BY ap.SortOrder FOR XML PATH('')), 1, 1, '') AS Products,
           l.ApproverNo, l.EmployeeId AS ApproverId, e.EmployeeName AS ApproverName, l.IsSerial, l.LineType,
           l.BehalfOfEmployeeId,
           STUFF((SELECT ',' + lp.PolicyCode FROM rp.ApproverLinePolicy lp
                  JOIN rp.ApproverPolicyCode pc ON pc.PolicyCode = lp.PolicyCode
                  WHERE lp.ApprovalGroupId = l.ApprovalGroupId AND lp.ApproverNo = l.ApproverNo
                  ORDER BY pc.SortOrder FOR XML PATH('')), 1, 1, '') AS PolicyCodes
    FROM rp.ApproverSetup a
    JOIN rp.ApprovalFlow f       ON f.FlowId = a.FlowId
    LEFT JOIN rp.ApprovalGroup g ON g.SetupId = a.SetupId
    LEFT JOIN rp.ApproverLine l  ON l.ApprovalGroupId = g.ApprovalGroupId
    LEFT JOIN rp.Employee e      ON e.EmployeeId = l.EmployeeId
    WHERE a.SetupId = @SetupId
    ORDER BY g.GroupNo, l.ApproverNo;
END
GO
