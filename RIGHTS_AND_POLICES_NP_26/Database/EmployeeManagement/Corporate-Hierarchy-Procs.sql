/* =====================================================================================
   Employee screen: corporate dropdown + corporate-based hierarchy (level) dropdowns
   Database: TENANT_APP_DEV (SQL Server 2022). NOT deployed: review, then run this file.

   Join path (taken from the live schema and the existing dbo.usp_RP_DirHierarchy):
     T_M_CLIENT.CLI_ID            = T_M_LEVEL_MAPPING.LVP_CLIENT_ID        (+ CLI_TENANT_ID = LVP_TENANT_ID)
     T_M_LEVEL_MAPPING.LVP_LEVEL_ID        = T_M_LEVEL.LVL_ID              (+ tenant)
     T_M_LEVEL_MAPPING.LVP_LEVEL_MASTER_ID = T_M_HIERARCHY_MASTER.HIR_ID       (+ tenant)
   One mapping row maps ONE level value to ONE client (unique: tenant, client, level).
   A client's hierarchies = the distinct masters of its mapped values.

   Not available in the schema (marked TODO, not invented):
     - level display order  -> derived like usp_RP_DirHierarchy: MIN(LVL_LEVEL_NO), else the order first mapped
     - level "is mandatory" -> no column
     - parent value id      -> no column, so values cannot cascade (P_FETCH_EMP_LEVEL_VALUES rejects @ParentId)
   ===================================================================================== */
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------- QUERY 1: corporate list
   Active, non-deleted clients of the tenant that @UserId may see (dbo.F_USER_VISIBLE_CLIENTS),
   searchable by name (contains) or code (starts with). Wildcards in @Q are escaped. */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_CORPORATES
    @TenantId   CHAR(4),
    @UserId     VARCHAR(15),                 -- required: the list is always user-scoped
    @Q          NVARCHAR(100) = NULL,
    @ClientType CHAR(1)       = NULL,        -- TODO confirm: is CLI_CLIENT_TYPE 'C' = corporate? (A, P and C exist)
    @Top        INT           = 50
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @Q = NULLIF(LTRIM(RTRIM(@Q)), N''), @Top = CASE WHEN @Top BETWEEN 1 AND 500 THEN @Top ELSE 50 END;
    DECLARE @p NVARCHAR(400) = REPLACE(REPLACE(REPLACE(@Q, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]');

    SELECT TOP (@Top)
           c.CLI_RCODE      AS CorporateRcode,
           c.CLI_ID         AS CorporateId,       -- the key everything else uses (LVP_CLIENT_ID, EMP_CLIENT_ID)
           c.CLI_LEGAL_NAME AS CorporateName
    FROM dbo.T_M_CLIENT c WITH (NOLOCK)
    WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
      AND (@ClientType IS NULL OR c.CLI_CLIENT_TYPE = @ClientType)
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID)
      AND (@p IS NULL OR c.CLI_LEGAL_NAME LIKE N'%' + @p + N'%' OR c.CLI_ID LIKE @p + N'%')
    ORDER BY c.CLI_LEGAL_NAME, c.CLI_RCODE
    OPTION (RECOMPILE);
END
GO

/* ---------------------------------------------------------------- QUERY 2: a corporate's hierarchies and their values
   @AsJson = 0: flat rows, one per value (ordered by level, then value).
   @AsJson = 1: one row, one column "Json":
     { "corporateId": "AA04C00002",
       "levels": [ { "levelMasterId": "AA04000003", "levelName": "...", "displayOrder": 1, "isCostCenter": false,
                     "values": [ { "id": "AA04000001", "code": "LV1", "name": "001" } ] } ] }
   A corporate the user may not see, or that is not live in the tenant, returns no levels. */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_CORPORATE_LEVELS
    @TenantId    CHAR(4),
    @UserId      VARCHAR(15),
    @ClientId    VARCHAR(15) = NULL,         -- CLI_ID, or
    @CorporateId INT         = NULL,         -- CLI_RCODE (same convention as usp_RP_DirHierarchy)
    @AsJson      BIT         = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@ClientId, '') = ''
        SELECT @ClientId = CLI_ID FROM dbo.T_M_CLIENT WITH (NOLOCK) WHERE CLI_RCODE = @CorporateId AND CLI_TENANT_ID = @TenantId;

    -- live client of this tenant, visible to this user; otherwise behave as "nothing mapped"
    IF NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT c WITH (NOLOCK)
                   WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = @ClientId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
                     AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
        SET @ClientId = '?';

    DECLARE @v TABLE (MapId INT NOT NULL, MasterId VARCHAR(10) NOT NULL, LevelId VARCHAR(10) NOT NULL, LevelRcode INT NOT NULL,
                      Code VARCHAR(15) NOT NULL, Name NVARCHAR(200) NOT NULL, LevelNo INT NULL, IsCostCenter BIT NOT NULL);
    INSERT INTO @v
    SELECT p.LVP_RCODE, p.LVP_LEVEL_MASTER_ID, l.LVL_ID, l.LVL_RCODE, l.LVL_CODE,
           l.LVL_NAME, l.LVL_LEVEL_NO,                       -- value text = LVL_NAME, value code = LVL_CODE
           CASE p.LVP_IS_COST_CENTER WHEN 'Y' THEN 1 ELSE 0 END
    FROM dbo.T_M_LEVEL_MAPPING p WITH (NOLOCK)
    JOIN dbo.T_M_LEVEL l WITH (NOLOCK)        ON l.LVL_TENANT_ID = p.LVP_TENANT_ID AND l.LVL_ID = p.LVP_LEVEL_ID
                                             AND l.LVL_IS_ACTIVE = 'Y' AND l.LVL_IS_DELETED = 0
    JOIN dbo.T_M_HIERARCHY_MASTER m WITH (NOLOCK) ON m.HIR_TENANT_ID = p.LVP_TENANT_ID AND m.HIR_ID = p.LVP_LEVEL_MASTER_ID
                                             AND m.HIR_IS_ACTIVE = 'Y' AND m.HIR_IS_DELETED = 0
    WHERE p.LVP_TENANT_ID = @TenantId AND p.LVP_CLIENT_ID = @ClientId AND p.LVP_IS_ACTIVE = 'Y' AND p.LVP_IS_DELETED = 0;

    -- each hierarchy once; order = its values' LVL_LEVEL_NO when set, else the order it was first mapped (as usp_RP_DirHierarchy)
    DECLARE @m TABLE (MasterId VARCHAR(10) PRIMARY KEY, Name NVARCHAR(75) NOT NULL, DisplayOrder INT NOT NULL, IsCostCenter BIT NOT NULL);
    INSERT INTO @m
    SELECT x.MasterId, m.HIR_NAME, ISNULL(x.SetNo, ROW_NUMBER() OVER (ORDER BY x.FirstMap)), x.IsCostCenter
    FROM (SELECT MasterId, MIN(LevelNo) AS SetNo, MIN(MapId) AS FirstMap, CAST(MAX(CAST(IsCostCenter AS INT)) AS BIT) AS IsCostCenter
          FROM @v GROUP BY MasterId) x
    JOIN dbo.T_M_HIERARCHY_MASTER m WITH (NOLOCK) ON m.HIR_TENANT_ID = @TenantId AND m.HIR_ID = x.MasterId;

    IF @AsJson = 0
        SELECT @ClientId AS CorporateId, m.MasterId AS LevelMasterId, m.Name AS LevelName, m.DisplayOrder, m.IsCostCenter,
               v.LevelId AS ValueId, v.LevelRcode AS ValueRcode, v.Code AS ValueCode, v.Name AS ValueName
               -- TODO IsMandatory, ParentValueId: no such columns in T_M_LEVEL_MAPPING / T_M_LEVEL
        FROM @m m JOIN @v v ON v.MasterId = m.MasterId
        ORDER BY m.DisplayOrder, m.MasterId, v.Name, v.LevelId;
    ELSE
    BEGIN
        DECLARE @json NVARCHAR(MAX) = (
            SELECT CASE WHEN @ClientId = '?' THEN NULL ELSE @ClientId END AS corporateId,
                   JSON_QUERY(ISNULL((
                       SELECT m.MasterId AS levelMasterId, m.Name AS levelName, m.DisplayOrder AS displayOrder, m.IsCostCenter AS isCostCenter,
                              JSON_QUERY(ISNULL((SELECT v.LevelId AS id, v.Code AS code, v.Name AS name
                                                 FROM @v v WHERE v.MasterId = m.MasterId
                                                 ORDER BY v.Name, v.LevelId FOR JSON PATH), N'[]')) AS [values]
                       FROM @m m ORDER BY m.DisplayOrder, m.MasterId FOR JSON PATH), N'[]')) AS levels
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES);
        SELECT @json AS Json;   -- one value: no 2,033-character row splitting for the client to stitch together
    END
END
GO

/* ---------------------------------------------------------------- QUERY 3: one hierarchy's values (next dropdown)
   Values of @LevelMasterId mapped to the corporate, optionally filtered by @Q.
   TODO cascading: T_M_LEVEL has no parent column, so @ParentId cannot be honoured and is rejected
   instead of silently ignored. Once a parent column is confirmed (e.g. LVL_PARENT_ID), add:
       AND (@ParentId IS NULL OR l.<parent column> = @ParentId)                                    */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_LEVEL_VALUES
    @TenantId      CHAR(4),
    @UserId        VARCHAR(15),
    @ClientId      VARCHAR(15),
    @LevelMasterId VARCHAR(10),
    @ParentId      VARCHAR(10)   = NULL,
    @Q             NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @ParentId IS NOT NULL
        THROW 50010, 'Cascading level values are not supported: T_M_LEVEL has no parent column.', 1;
    SET @Q = NULLIF(LTRIM(RTRIM(@Q)), N'');
    DECLARE @p NVARCHAR(400) = REPLACE(REPLACE(REPLACE(@Q, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]');

    SELECT l.LVL_ID AS ValueId, l.LVL_RCODE AS ValueRcode, l.LVL_CODE AS ValueCode,
           l.LVL_NAME AS ValueName
    FROM dbo.T_M_LEVEL_MAPPING p WITH (NOLOCK)
    JOIN dbo.T_M_LEVEL l WITH (NOLOCK) ON l.LVL_TENANT_ID = p.LVP_TENANT_ID AND l.LVL_ID = p.LVP_LEVEL_ID
                                      AND l.LVL_IS_ACTIVE = 'Y' AND l.LVL_IS_DELETED = 0
    JOIN dbo.T_M_HIERARCHY_MASTER m WITH (NOLOCK) ON m.HIR_TENANT_ID = p.LVP_TENANT_ID AND m.HIR_ID = p.LVP_LEVEL_MASTER_ID
                                             AND m.HIR_IS_ACTIVE = 'Y' AND m.HIR_IS_DELETED = 0
    JOIN dbo.T_M_CLIENT c WITH (NOLOCK)       ON c.CLI_TENANT_ID = p.LVP_TENANT_ID AND c.CLI_ID = p.LVP_CLIENT_ID
                                             AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
    WHERE p.LVP_TENANT_ID = @TenantId AND p.LVP_CLIENT_ID = @ClientId AND p.LVP_LEVEL_MASTER_ID = @LevelMasterId
      AND p.LVP_IS_ACTIVE = 'Y' AND p.LVP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID)
      AND (@p IS NULL OR l.LVL_NAME LIKE N'%' + @p + N'%' OR l.LVL_CODE LIKE @p + N'%')
    ORDER BY ValueName, l.LVL_ID;
END
GO
