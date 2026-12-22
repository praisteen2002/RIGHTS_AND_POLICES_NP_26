/* =====================================================================================================
   Rights & Policies - indexes and procedures for lakhs of groups / corporates / employees
   (SQL Server 2016 SP1+; run after T_M_CORPORATE_RIGHTS_V2.sql and T_M_CORPORATE_RIGHTS_V2_AppProcedures.sql)
   -----------------------------------------------------------------------------------------------------
   The app no longer reads whole tables. Everything it shows is a small, index-backed page:

     dbo.usp_RP_DirGroups        groups, by name (search, keyset paging)
     dbo.usp_RP_DirCorporates    corporates of a group (or all), by name (search, keyset paging)
     dbo.usp_RP_DirHierarchy     the hierarchies (T_M_Level_Mapping) and values (T_M_LEVEL) of one corporate,
                                 with how many employees hold each value under the values already chosen
     dbo.usp_RP_DirEmployees     employees of a corporate (narrowed by hierarchy values), of a group, or of
                                 everyone (search, keyset paging)
     dbo.usp_RP_GetRightsFor     the T_M_CORPORATE_RIGHTS_V2 rows of a group, or of one corporate
     dbo.usp_RP_SaveRightsBulk   writes any number of rows in one call (table-valued parameter, set-based)

   Paging is "keyset" (WHERE name > @AfterName ...), never OFFSET: page 5,000 costs the same as page 1.

   Indexes on the shared master tables
     * Plain (not filtered) indexes. A filtered index makes INSERT / UPDATE on the table fail for any
       session running with QUOTED_IDENTIFIER, ANSI_NULLS or ARITHABORT OFF, which older applications
       sharing these tables may do.
     * Narrow keys plus INCLUDE columns, so every query above is a seek with no lookups into the heap.
     * Standard Edition builds them offline: on tables with crores of rows, create them out of hours.
   Safe to run again: indexes are created only when missing; the procedures use CREATE OR ALTER.
   ===================================================================================================== */
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================================================
   1. Indexes on the master tables
   ===================================================================================================== */
-- Groups: active groups by name; a group by its code.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_GROUP') AND name = N'IX_RP_GROUP_NAME')
    CREATE NONCLUSTERED INDEX IX_RP_GROUP_NAME ON dbo.T_M_GROUP (GRP_STATUS, GRP_GROUP_NAME, GRP_RCODE)
        INCLUDE (GRP_GROUP_ID, GRP_BRANCH_ID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_GROUP') AND name = N'IX_RP_GROUP_CODE')
    CREATE NONCLUSTERED INDEX IX_RP_GROUP_CODE ON dbo.T_M_GROUP (GRP_GROUP_ID)
        INCLUDE (GRP_RCODE, GRP_GROUP_NAME, GRP_BRANCH_ID, GRP_STATUS);

-- Corporates: a group's corporates by name; all corporates by name; a corporate by its code.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_CLIENT') AND name = N'IX_RP_CLIENT_GROUP')
    CREATE NONCLUSTERED INDEX IX_RP_CLIENT_GROUP ON dbo.T_M_CLIENT (CLT_GROUP_ID, CLT_ACTIVE_STATUS, CLT_CLIENT_NAME, CLT_RCODE)
        INCLUDE (CLT_CLIENT_ID, CLT_CITY_ID, CLT_BRANCH_ID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_CLIENT') AND name = N'IX_RP_CLIENT_NAME')
    CREATE NONCLUSTERED INDEX IX_RP_CLIENT_NAME ON dbo.T_M_CLIENT (CLT_ACTIVE_STATUS, CLT_CLIENT_NAME, CLT_RCODE)
        INCLUDE (CLT_CLIENT_ID, CLT_GROUP_ID, CLT_CITY_ID, CLT_BRANCH_ID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_CLIENT') AND name = N'IX_RP_CLIENT_CODE')
    CREATE NONCLUSTERED INDEX IX_RP_CLIENT_CODE ON dbo.T_M_CLIENT (CLT_CLIENT_ID)
        INCLUDE (CLT_RCODE, CLT_CLIENT_NAME, CLT_GROUP_ID, CLT_CITY_ID, CLT_BRANCH_ID, CLT_ACTIVE_STATUS);

-- Employees: a corporate's employees by name (also counts per corporate); by id; by name / code prefix.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS') AND name = N'IX_RP_EMP_CORP')
    CREATE NONCLUSTERED INDEX IX_RP_EMP_CORP ON dbo.T_M_EMPLOYEE_DETAILS (USD_COMPANY_CODE, USD_ACTIVE_STATUS, USD_NAME, USD_AUTO_ID)
        INCLUDE (USD_CODE, USD_LAST_NAME, USD_MAILID, USD_DESIGNATION, USD_COST_CENTER, USD_USERNAME);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS') AND name = N'IX_RP_EMP_ID')
    CREATE NONCLUSTERED INDEX IX_RP_EMP_ID ON dbo.T_M_EMPLOYEE_DETAILS (USD_AUTO_ID)
        INCLUDE (USD_COMPANY_CODE, USD_ACTIVE_STATUS, USD_CODE, USD_NAME, USD_LAST_NAME, USD_MAILID, USD_DESIGNATION, USD_COST_CENTER, USD_USERNAME);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS') AND name = N'IX_RP_EMP_NAME')
    CREATE NONCLUSTERED INDEX IX_RP_EMP_NAME ON dbo.T_M_EMPLOYEE_DETAILS (USD_NAME, USD_AUTO_ID)
        INCLUDE (USD_COMPANY_CODE, USD_ACTIVE_STATUS, USD_CODE, USD_LAST_NAME, USD_MAILID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS') AND name = N'IX_RP_EMP_CODE')
    CREATE NONCLUSTERED INDEX IX_RP_EMP_CODE ON dbo.T_M_EMPLOYEE_DETAILS (USD_CODE)
        INCLUDE (USD_AUTO_ID, USD_COMPANY_CODE, USD_ACTIVE_STATUS, USD_NAME, USD_LAST_NAME, USD_MAILID);

-- Hierarchy values of a corporate; a value by its id.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_LEVEL') AND name = N'IX_RP_LEVEL_CORP')
    CREATE NONCLUSTERED INDEX IX_RP_LEVEL_CORP ON dbo.T_M_LEVEL (L_CORPORATE_CODE, L_STATUS, L_LEVEL_NO)
        INCLUDE (L_REF_NO, L_TEXT, L_DISPLAY_NAME);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_LEVEL') AND name = N'IX_RP_LEVEL_REF')
    CREATE NONCLUSTERED INDEX IX_RP_LEVEL_REF ON dbo.T_M_LEVEL (L_REF_NO)
        INCLUDE (L_CORPORATE_CODE, L_LEVEL_NO, L_TEXT, L_STATUS);

-- Hierarchy names of a corporate.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_Level_Mapping') AND name = N'IX_RP_LVM_CORP')
    CREATE NONCLUSTERED INDEX IX_RP_LVM_CORP ON dbo.T_M_Level_Mapping (LVM_LEVEL_COR_CODE, LVM_STATUS)
        INCLUDE (LVM_VALUES, LVM_LEVEL_NAME);
GO

/* =====================================================================================================
   2. Directory: groups, corporates, hierarchies, employees (one page at a time)
   ===================================================================================================== */

/* Active groups by name. Next page: pass the last row's name and id as @AfterName / @AfterId. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_DirGroups
    @Q         VARCHAR(100) = NULL,     -- part of the name, or the start of the code
    @AfterName VARCHAR(100) = NULL,
    @AfterId   INT          = NULL,
    @Top       INT          = 100
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @Q = NULLIF(LTRIM(RTRIM(@Q)), ''), @Top = CASE WHEN @Top BETWEEN 1 AND 1000 THEN @Top ELSE 100 END;
    SELECT TOP (@Top)
        g.GRP_RCODE AS Id, g.GRP_GROUP_ID AS Code, ISNULL(g.GRP_GROUP_NAME, g.GRP_GROUP_ID) AS Name, g.GRP_BRANCH_ID AS Region,
        Corporates = (SELECT COUNT(*) FROM dbo.T_M_CLIENT c WITH (NOLOCK)
                      WHERE c.CLT_GROUP_ID = g.GRP_GROUP_ID AND c.CLT_ACTIVE_STATUS = 1)
    FROM dbo.T_M_GROUP g WITH (NOLOCK)
    WHERE g.GRP_STATUS = '1' AND ISNULL(g.GRP_GROUP_ID, '') <> ''
      AND (@Q IS NULL OR g.GRP_GROUP_NAME LIKE '%' + @Q + '%' OR g.GRP_GROUP_ID LIKE @Q + '%')
      AND (@AfterName IS NULL OR g.GRP_GROUP_NAME > @AfterName OR (g.GRP_GROUP_NAME = @AfterName AND g.GRP_RCODE > @AfterId))
    ORDER BY g.GRP_GROUP_NAME, g.GRP_RCODE
    OPTION (RECOMPILE);
END
GO

/* Active corporates of a group (or of all groups) by name, with their employee count. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_DirCorporates
    @GroupCode VARCHAR(50)  = NULL,     -- T_M_GROUP.GRP_GROUP_ID; NULL = every group
    @GroupId   INT          = NULL,     -- or T_M_GROUP.GRP_RCODE
    @Q         VARCHAR(100) = NULL,     -- part of the name, or the start of the code
    @AfterName VARCHAR(100) = NULL,
    @AfterId   INT          = NULL,
    @Top       INT          = 100
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @Q = NULLIF(LTRIM(RTRIM(@Q)), ''), @GroupCode = NULLIF(@GroupCode, ''),
           @Top = CASE WHEN @Top BETWEEN 1 AND 1000 THEN @Top ELSE 100 END;
    IF @GroupCode IS NULL AND @GroupId IS NOT NULL
    BEGIN
        SELECT TOP (1) @GroupCode = GRP_GROUP_ID FROM dbo.T_M_GROUP WITH (NOLOCK) WHERE GRP_RCODE = @GroupId;
        IF @GroupCode IS NULL SET @GroupCode = '?';   -- unknown group: no rows
    END
    SELECT TOP (@Top)
        c.CLT_RCODE AS Id, c.CLT_CLIENT_ID AS Code, ISNULL(c.CLT_CLIENT_NAME, c.CLT_CLIENT_ID) AS Name,
        c.CLT_GROUP_ID AS GroupCode, g.GRP_RCODE AS GroupId, c.CLT_CITY_ID AS City, c.CLT_BRANCH_ID AS BranchId,
        Employees = (SELECT COUNT(*) FROM dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK)
                     WHERE e.USD_COMPANY_CODE = c.CLT_CLIENT_ID AND e.USD_ACTIVE_STATUS = 1)
    FROM dbo.T_M_CLIENT c WITH (NOLOCK)
    CROSS APPLY (SELECT TOP (1) gg.GRP_RCODE FROM dbo.T_M_GROUP gg WITH (NOLOCK)
                 WHERE gg.GRP_GROUP_ID = c.CLT_GROUP_ID AND gg.GRP_STATUS = '1' ORDER BY gg.GRP_RCODE) g
    WHERE c.CLT_ACTIVE_STATUS = 1
      AND (@GroupCode IS NULL OR c.CLT_GROUP_ID = @GroupCode)
      AND (@Q IS NULL OR c.CLT_CLIENT_NAME LIKE '%' + @Q + '%' OR c.CLT_CLIENT_ID LIKE @Q + '%')
      AND (@AfterName IS NULL OR c.CLT_CLIENT_NAME > @AfterName OR (c.CLT_CLIENT_NAME = @AfterName AND c.CLT_RCODE > @AfterId))
    ORDER BY c.CLT_CLIENT_NAME, c.CLT_RCODE
    OPTION (RECOMPILE);
END
GO

/* One corporate's hierarchies and values.
   Result 1: hierarchies (position, name).  Result 2: values, with how many employees hold each one among the
   employees that hold every value in @Values (the choices made in the dropdowns before). */
CREATE OR ALTER PROCEDURE dbo.usp_RP_DirHierarchy
    @ClientId    VARCHAR(15)  = NULL,
    @CorporateId INT          = NULL,   -- or T_M_CLIENT.CLT_RCODE
    @Values      VARCHAR(400) = NULL,   -- '30564,12': values already chosen (L_REF_NO)
    @Counts      BIT          = 1       -- 0 = values only (faster for very large corporates)
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@ClientId, '') = '' SELECT @ClientId = CLT_CLIENT_ID FROM dbo.T_M_CLIENT WITH (NOLOCK) WHERE CLT_RCODE = @CorporateId;
    SET @ClientId = ISNULL(@ClientId, '?');
    SELECT LVM_VALUES AS LevelNo, LVM_LEVEL_NAME AS Name
    FROM dbo.T_M_Level_Mapping WITH (NOLOCK)
    WHERE LVM_LEVEL_COR_CODE = @ClientId AND LVM_STATUS = 1 AND LVM_VALUES IS NOT NULL
    ORDER BY LVM_VALUES;

    DECLARE @Chosen TABLE (V INT PRIMARY KEY);
    INSERT @Chosen SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(value)) AS INT) FROM STRING_SPLIT(ISNULL(@Values, ''), ',')
    WHERE TRY_CAST(LTRIM(RTRIM(value)) AS INT) > 0;
    DECLARE @NChosen INT = (SELECT COUNT(*) FROM @Chosen);

    DECLARE @Cnt TABLE (V INT PRIMARY KEY, N INT NOT NULL);
    IF @Counts = 1
        INSERT @Cnt (V, N)
        SELECT v.V, COUNT(*)
        FROM dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK)
        CROSS APPLY (SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(s.value)) AS INT) AS V FROM STRING_SPLIT(ISNULL(e.USD_COST_CENTER, ''), ',') s) v
        WHERE e.USD_COMPANY_CODE = @ClientId AND e.USD_ACTIVE_STATUS = 1 AND v.V > 0
          AND (@NChosen = 0 OR @NChosen = (SELECT COUNT(*) FROM @Chosen ch
                                          WHERE CHARINDEX(',' + CAST(ch.V AS VARCHAR(12)) + ',', ',' + REPLACE(ISNULL(e.USD_COST_CENTER, ''), ' ', '') + ',') > 0))
        GROUP BY v.V;

    SELECT TRY_CAST(l.L_LEVEL_NO AS INT) AS LevelNo, l.L_REF_NO AS Id, l.L_TEXT AS Name, l.L_DISPLAY_NAME AS DisplayName,
           Employees = CASE WHEN @Counts = 1 THEN ISNULL(c.N, 0) END
    FROM dbo.T_M_LEVEL l WITH (NOLOCK)
    LEFT JOIN @Cnt c ON c.V = l.L_REF_NO
    WHERE l.L_CORPORATE_CODE = @ClientId AND l.L_STATUS = '1'
    ORDER BY TRY_CAST(l.L_LEVEL_NO AS INT), l.L_TEXT;
END
GO

/* Employees, one page at a time, by name.
     @ClientId  a corporate's employees (any part of name / code / email matches @Q), narrowed by @Values
     @GroupCode a group's employees      (@Q: start of the name or code; at least 2 characters)
     neither    everyone                 (@Q: start of the name or code; at least 2 characters)
   Name / code prefixes are index seeks (IX_RP_EMP_NAME, IX_RP_EMP_CODE); "contains" is used only inside one
   corporate, where it reads that corporate's rows only (IX_RP_EMP_CORP). */
CREATE OR ALTER PROCEDURE dbo.usp_RP_DirEmployees
    @ClientId    VARCHAR(15)  = NULL,
    @CorporateId INT          = NULL,   -- or T_M_CLIENT.CLT_RCODE
    @GroupCode   VARCHAR(50)  = NULL,
    @GroupId     INT          = NULL,   -- or T_M_GROUP.GRP_RCODE
    @Values      VARCHAR(400) = NULL,   -- hierarchy values (L_REF_NO) the employee must hold, e.g. '30564,12'
    @Q           VARCHAR(100) = NULL,
    @AfterName   VARCHAR(250) = NULL,
    @AfterId     INT          = NULL,
    @Top         INT          = 50,
    @WithTotal   BIT          = 0,      -- also return how many employees match (corporate only; result 2)
    @Ids         VARCHAR(4000) = NULL   -- or: just these employees (USD_AUTO_ID list, e.g. '9001,9002'), any corporate
AS
BEGIN
    SET NOCOUNT ON;
    IF NULLIF(@Ids, '') IS NOT NULL
    BEGIN
        -- Look-up by id (IX_RP_EMP_ID), e.g. a person chosen earlier whose details a screen needs again.
        SELECT e.USD_AUTO_ID AS Id, e.USD_CODE AS Code, e.USD_COMPANY_CODE AS ClientId,
               e.USD_NAME AS FirstName, e.USD_LAST_NAME AS LastName, e.USD_USERNAME AS UserName, e.USD_MAILID AS Email,
               e.USD_DESIGNATION AS Designation, e.USD_COST_CENTER AS LevelValues,
               c.CLT_RCODE AS CorporateId, c.CLT_CLIENT_NAME AS CorporateName
        FROM (SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(value)) AS INT) AS Id FROM STRING_SPLIT(@Ids, ',')) x
        JOIN dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK) ON e.USD_AUTO_ID = x.Id
        OUTER APPLY (SELECT TOP (1) CLT_RCODE, CLT_CLIENT_NAME FROM dbo.T_M_CLIENT WITH (NOLOCK, INDEX (IX_RP_CLIENT_CODE))
                     WHERE CLT_CLIENT_ID = e.USD_COMPANY_CODE) c
        ORDER BY e.USD_NAME, e.USD_AUTO_ID;
        RETURN;
    END
    SELECT @Q = NULLIF(LTRIM(RTRIM(@Q)), ''), @ClientId = NULLIF(@ClientId, ''), @GroupCode = NULLIF(@GroupCode, ''),
           @Top = CASE WHEN @Top BETWEEN 1 AND 500 THEN @Top ELSE 50 END;
    DECLARE @CorpName VARCHAR(100);
    IF @ClientId IS NULL AND @CorporateId IS NOT NULL
        SELECT @ClientId = CLT_CLIENT_ID, @CorpName = CLT_CLIENT_NAME FROM dbo.T_M_CLIENT WITH (NOLOCK) WHERE CLT_RCODE = @CorporateId;
    ELSE IF @ClientId IS NOT NULL
        SELECT TOP (1) @CorporateId = CLT_RCODE, @CorpName = CLT_CLIENT_NAME FROM dbo.T_M_CLIENT WITH (NOLOCK, INDEX (IX_RP_CLIENT_CODE)) WHERE CLT_CLIENT_ID = @ClientId;
    IF @CorporateId IS NOT NULL AND @ClientId IS NULL SET @ClientId = '?';   -- unknown corporate: no rows
    IF @GroupCode IS NULL AND @GroupId IS NOT NULL
        SELECT TOP (1) @GroupCode = ISNULL(GRP_GROUP_ID, '?') FROM dbo.T_M_GROUP WITH (NOLOCK) WHERE GRP_RCODE = @GroupId;

    DECLARE @Chosen TABLE (V VARCHAR(12) PRIMARY KEY);
    INSERT @Chosen SELECT DISTINCT LTRIM(RTRIM(value)) FROM STRING_SPLIT(ISNULL(@Values, ''), ',')
    WHERE TRY_CAST(LTRIM(RTRIM(value)) AS INT) > 0;
    DECLARE @NChosen INT = (SELECT COUNT(*) FROM @Chosen);

    IF @ClientId IS NOT NULL
    BEGIN
        SELECT TOP (@Top) e.USD_AUTO_ID AS Id, e.USD_CODE AS Code, e.USD_COMPANY_CODE AS ClientId,
               e.USD_NAME AS FirstName, e.USD_LAST_NAME AS LastName, e.USD_USERNAME AS UserName, e.USD_MAILID AS Email,
               e.USD_DESIGNATION AS Designation, e.USD_COST_CENTER AS LevelValues,
               @CorporateId AS CorporateId, @CorpName AS CorporateName
        FROM dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK)
        WHERE e.USD_COMPANY_CODE = @ClientId AND e.USD_ACTIVE_STATUS = 1 AND ISNULL(e.USD_CODE, '') <> ''
          AND (@Q IS NULL OR e.USD_NAME LIKE '%' + @Q + '%' OR e.USD_LAST_NAME LIKE '%' + @Q + '%'
               OR e.USD_CODE LIKE '%' + @Q + '%' OR e.USD_MAILID LIKE '%' + @Q + '%')
          AND (@NChosen = 0 OR @NChosen = (SELECT COUNT(*) FROM @Chosen ch
                                          WHERE CHARINDEX(',' + ch.V + ',', ',' + REPLACE(ISNULL(e.USD_COST_CENTER, ''), ' ', '') + ',') > 0))
          AND (@AfterName IS NULL OR e.USD_NAME > @AfterName OR (e.USD_NAME = @AfterName AND e.USD_AUTO_ID > @AfterId))
        ORDER BY e.USD_NAME, e.USD_AUTO_ID
        OPTION (RECOMPILE);

        IF @WithTotal = 1
            SELECT Total = COUNT(*)
            FROM dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK)
            WHERE e.USD_COMPANY_CODE = @ClientId AND e.USD_ACTIVE_STATUS = 1 AND ISNULL(e.USD_CODE, '') <> ''
              AND (@Q IS NULL OR e.USD_NAME LIKE '%' + @Q + '%' OR e.USD_LAST_NAME LIKE '%' + @Q + '%'
                   OR e.USD_CODE LIKE '%' + @Q + '%' OR e.USD_MAILID LIKE '%' + @Q + '%')
              AND (@NChosen = 0 OR @NChosen = (SELECT COUNT(*) FROM @Chosen ch
                                              WHERE CHARINDEX(',' + ch.V + ',', ',' + REPLACE(ISNULL(e.USD_COST_CENTER, ''), ' ', '') + ',') > 0))
            OPTION (RECOMPILE);
        RETURN;
    END

    IF @Q IS NULL OR LEN(@Q) < 2
    BEGIN
        -- Without a corporate, a search term is needed: return the empty shape.
        SELECT TOP (0) USD_AUTO_ID AS Id, USD_CODE AS Code, USD_COMPANY_CODE AS ClientId, USD_NAME AS FirstName,
               USD_LAST_NAME AS LastName, USD_USERNAME AS UserName, USD_MAILID AS Email, USD_DESIGNATION AS Designation,
               USD_COST_CENTER AS LevelValues, CAST(NULL AS INT) AS CorporateId, CAST(NULL AS VARCHAR(100)) AS CorporateName
        FROM dbo.T_M_EMPLOYEE_DETAILS;
        RETURN;
    END

    IF @GroupCode IS NOT NULL
    BEGIN
        -- Inside a group: the group's corporates (IX_RP_CLIENT_GROUP), then each one's employees whose name or
        -- code starts with @Q (IX_RP_EMP_CORP).
        SELECT TOP (@Top) e.USD_AUTO_ID AS Id, e.USD_CODE AS Code, e.USD_COMPANY_CODE AS ClientId,
               e.USD_NAME AS FirstName, e.USD_LAST_NAME AS LastName, e.USD_USERNAME AS UserName, e.USD_MAILID AS Email,
               e.USD_DESIGNATION AS Designation, e.USD_COST_CENTER AS LevelValues,
               c.CLT_RCODE AS CorporateId, c.CLT_CLIENT_NAME AS CorporateName
        FROM dbo.T_M_CLIENT c WITH (NOLOCK, INDEX (IX_RP_CLIENT_GROUP))
        JOIN dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK, INDEX (IX_RP_EMP_CORP)) ON e.USD_COMPANY_CODE = c.CLT_CLIENT_ID AND e.USD_ACTIVE_STATUS = 1
        WHERE c.CLT_GROUP_ID = @GroupCode AND c.CLT_ACTIVE_STATUS = 1 AND ISNULL(e.USD_CODE, '') <> ''
          AND (e.USD_NAME LIKE @Q + '%' OR e.USD_CODE LIKE @Q + '%' OR e.USD_MAILID LIKE @Q + '%')
          AND (@AfterName IS NULL OR e.USD_NAME > @AfterName OR (e.USD_NAME = @AfterName AND e.USD_AUTO_ID > @AfterId))
        ORDER BY e.USD_NAME, e.USD_AUTO_ID
        OPTION (RECOMPILE);
        RETURN;
    END

    -- Everyone: name prefix or code prefix (two seeks), then the page.
    SELECT TOP (@Top) e.USD_AUTO_ID AS Id, e.USD_CODE AS Code, e.USD_COMPANY_CODE AS ClientId,
           e.USD_NAME AS FirstName, e.USD_LAST_NAME AS LastName, e.USD_USERNAME AS UserName, e.USD_MAILID AS Email,
           e.USD_DESIGNATION AS Designation, e.USD_COST_CENTER AS LevelValues,
           c.CLT_RCODE AS CorporateId, c.CLT_CLIENT_NAME AS CorporateName
    FROM (
        SELECT USD_AUTO_ID FROM dbo.T_M_EMPLOYEE_DETAILS WITH (NOLOCK) WHERE USD_NAME LIKE @Q + '%'
        UNION
        SELECT USD_AUTO_ID FROM dbo.T_M_EMPLOYEE_DETAILS WITH (NOLOCK) WHERE USD_CODE LIKE @Q + '%'
    ) hit
    JOIN dbo.T_M_EMPLOYEE_DETAILS e WITH (NOLOCK, INDEX (IX_RP_EMP_ID)) ON e.USD_AUTO_ID = hit.USD_AUTO_ID
    JOIN dbo.T_M_CLIENT c WITH (NOLOCK, INDEX (IX_RP_CLIENT_CODE)) ON c.CLT_CLIENT_ID = e.USD_COMPANY_CODE AND c.CLT_ACTIVE_STATUS = 1
    WHERE e.USD_ACTIVE_STATUS = 1 AND ISNULL(e.USD_CODE, '') <> ''
      AND (@AfterName IS NULL OR e.USD_NAME > @AfterName OR (e.USD_NAME = @AfterName AND e.USD_AUTO_ID > @AfterId))
    ORDER BY e.USD_NAME, e.USD_AUTO_ID
    OPTION (RECOMPILE);
END
GO

/* =====================================================================================================
   3. Rights rows of one group or one corporate (clustered primary key seek)
   ===================================================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetRightsFor
    @GroupId  VARCHAR(20),
    @ClientId VARCHAR(20)  = NULL,      -- NULL = the group's own rows; else that corporate's rows
    @Products VARCHAR(400) = NULL,      -- 'COMMON,AIR,POLICY'; NULL = every product
    @TenantId VARCHAR(20)  = 'RBT'      -- CPR_TENANT_ID: RBT, Riya...
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CPR_GROUP_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_EMP_ID, CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE
    FROM dbo.T_M_CORPORATE_RIGHTS_V2 WITH (NOLOCK)
    WHERE CPR_TENANT_ID = @TenantId AND CPR_GROUP_ID = @GroupId AND CPR_CLIENT_ID = ISNULL(@ClientId, '')
      AND (@Products IS NULL OR CPR_PRODUCT_ID IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Products, ',')))
    OPTION (RECOMPILE);
END
GO

/* =====================================================================================================
   4. Bulk save: any number of rows in one call
   -----------------------------------------------------------------------------------------------------
   From C#: a DataTable with these columns passed as SqlDbType.Structured, TypeName = 'dbo.RP_RIGHTS_ROW_V2'.
   VALUE NULL deletes the row; otherwise the row is updated, or inserted when it does not exist.
   Every row is of the tenant @TenantId (CPR_TENANT_ID: RBT, Riya...; default RBT).
   Three set-based statements in one transaction (no MERGE): 10,000 rows take well under a second.
   ===================================================================================================== */
IF TYPE_ID(N'dbo.RP_RIGHTS_ROW_V2') IS NULL
    CREATE TYPE dbo.RP_RIGHTS_ROW_V2 AS TABLE
    (
        GROUP_ID    VARCHAR(20)    NOT NULL,
        BRANCH_ID   VARCHAR(20)    NULL,
        CLIENT_ID   VARCHAR(20)    NOT NULL,
        LEVELS      VARCHAR(400)   NOT NULL,
        LEVEL_TEXT  NVARCHAR(1000) NULL,
        EMP_ID      VARCHAR(20)    NOT NULL,
        EMP_MAILID  NVARCHAR(256)  NULL,
        PRODUCT_ID  VARCHAR(30)    NOT NULL,
        MODULE_ID   VARCHAR(100)   NOT NULL,
        VALUE       NVARCHAR(MAX)  NULL,
        PRIMARY KEY (GROUP_ID, CLIENT_ID, PRODUCT_ID, LEVELS, EMP_ID, MODULE_ID)
    );
GO

CREATE OR ALTER PROCEDURE dbo.usp_RP_SaveRightsBulk
    @Rows dbo.RP_RIGHTS_ROW_V2 READONLY,
    @User VARCHAR(50),
    @TenantId VARCHAR(20) = 'RBT'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @TenantId = ISNULL(NULLIF(@TenantId, ''), 'RBT');
    IF EXISTS (SELECT 1 FROM @Rows WHERE GROUP_ID = '' OR PRODUCT_ID = '' OR MODULE_ID = '')
        THROW 50001, 'usp_RP_SaveRightsBulk: GROUP_ID, PRODUCT_ID and MODULE_ID are required on every row.', 1;
    IF EXISTS (SELECT 1 FROM @Rows WHERE VALUE IS NOT NULL AND ISJSON(VALUE) = 0 AND VALUE NOT IN (N'Y', N'N'))
        THROW 50002, 'usp_RP_SaveRightsBulk: VALUE must be a JSON object (or Y / N).', 1;

    DECLARE @Deleted INT, @Updated INT, @Inserted INT;
    BEGIN TRANSACTION;

    DELETE t
    FROM dbo.T_M_CORPORATE_RIGHTS_V2 t
    JOIN @Rows r ON r.GROUP_ID = t.CPR_GROUP_ID AND r.CLIENT_ID = t.CPR_CLIENT_ID AND r.PRODUCT_ID = t.CPR_PRODUCT_ID
                AND r.LEVELS = t.CPR_LEVELS AND r.EMP_ID = t.CPR_EMP_ID AND r.MODULE_ID = t.CPR_MODULE_ID
    WHERE t.CPR_TENANT_ID = @TenantId AND r.VALUE IS NULL;
    SET @Deleted = @@ROWCOUNT;

    UPDATE t
    SET CPR_RIGHTS_VALUE = r.VALUE, CPR_BRANCH_ID = r.BRANCH_ID, CPR_LEVEL_TEXT = r.LEVEL_TEXT, CPR_EMP_MAILID = r.EMP_MAILID,
        CPR_UPDATED_BY = @User, CPR_UPDATED_DATE = GETDATE()
    FROM dbo.T_M_CORPORATE_RIGHTS_V2 t WITH (UPDLOCK, SERIALIZABLE)
    JOIN @Rows r ON r.GROUP_ID = t.CPR_GROUP_ID AND r.CLIENT_ID = t.CPR_CLIENT_ID AND r.PRODUCT_ID = t.CPR_PRODUCT_ID
                AND r.LEVELS = t.CPR_LEVELS AND r.EMP_ID = t.CPR_EMP_ID AND r.MODULE_ID = t.CPR_MODULE_ID
    WHERE t.CPR_TENANT_ID = @TenantId AND r.VALUE IS NOT NULL AND t.CPR_RIGHTS_VALUE <> r.VALUE COLLATE Latin1_General_BIN2;
    SET @Updated = @@ROWCOUNT;

    INSERT dbo.T_M_CORPORATE_RIGHTS_V2
        (CPR_TENANT_ID, CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
         CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
    SELECT @TenantId, r.GROUP_ID, r.BRANCH_ID, r.CLIENT_ID, r.LEVELS, r.LEVEL_TEXT, r.EMP_ID, r.EMP_MAILID,
           r.PRODUCT_ID, r.MODULE_ID, r.VALUE, @User
    FROM @Rows r
    WHERE r.VALUE IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 t WITH (UPDLOCK, SERIALIZABLE)
                      WHERE t.CPR_TENANT_ID = @TenantId AND t.CPR_GROUP_ID = r.GROUP_ID AND t.CPR_CLIENT_ID = r.CLIENT_ID AND t.CPR_PRODUCT_ID = r.PRODUCT_ID
                        AND t.CPR_LEVELS = r.LEVELS AND t.CPR_EMP_ID = r.EMP_ID AND t.CPR_MODULE_ID = r.MODULE_ID);
    SET @Inserted = @@ROWCOUNT;

    COMMIT TRANSACTION;
    SELECT Inserted = @Inserted, Updated = @Updated, Deleted = @Deleted;
END
GO
