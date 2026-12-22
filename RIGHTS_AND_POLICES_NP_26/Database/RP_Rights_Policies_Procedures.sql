/* =====================================================================================================
   Rights & Policies: the procedures that FETCH, INSERT, UPDATE and DELETE General Rights and Policies.
   Exported 2026-12-18 12:50 from the live definitions on TENANT_APP_DEV (CBT Local).
   Source of record: C:\Users\STS\source\repos\CBT\database\dev\Rights_Policies_Procedures.sql

   General Rights (table dbo.T_M_CORPORATE_RIGHTS)
     FETCH   dbo.usp_RP_GetRights      every live row of the tenant (optionally of some products)
     FETCH   dbo.usp_RP_GetRightsFor   the rows of one group, or of one corporate
     SAVE    dbo.usp_RP_SaveRightsBulk INSERT new rows, UPDATE changed rows, DELETE (soft) rows sent without a value
   Policies (table dbo.T_M_RP_POLICY; a policy's assignment is saved as rights rows of product POLICY)
     FETCH   dbo.usp_RP_GetPolicies
     SAVE    dbo.usp_RP_SavePolicy     INSERT (new @Id) / UPDATE (existing @Id) / DELETE (@Delete = 1)
   Menu of the rights screen
     FETCH   dbo.usp_RP_GetMasterMenu
   Shared: dbo.F_RP_PRODUCT_MAP() (app product name <-> 3-letter code), type dbo.RP_RIGHTS_ROW_V2 (rows of a save)
   ===================================================================================================== */
/* ---------- Table type: the rows of one rights save */
IF TYPE_ID(N'dbo.RP_RIGHTS_ROW_V2') IS NULL
CREATE TYPE dbo.RP_RIGHTS_ROW_V2 AS TABLE
(
    GROUP_ID VARCHAR(15) NOT NULL,
    BRANCH_ID VARCHAR(15) NULL,
    CLIENT_ID VARCHAR(15) NOT NULL,
    LEVELS VARCHAR(400) NOT NULL,
    LEVEL_TEXT NVARCHAR(1000) NULL,
    EMP_ID VARCHAR(15) NOT NULL,
    EMP_MAILID NVARCHAR(256) NULL,
    PRODUCT_ID VARCHAR(30) NOT NULL,
    MODULE_ID VARCHAR(100) NOT NULL,
    VALUE NVARCHAR(MAX) NULL
);
GO

/* ---------- Shared: app product name <-> 3-letter product code */
/* ----------------------------------------------------------------------------------------------------- 1. Product names */
CREATE OR ALTER FUNCTION dbo.F_RP_PRODUCT_MAP()
RETURNS TABLE
AS
RETURN
(
    SELECT APP_PRODUCT, PRODUCT_ID
    FROM (VALUES ('COMMON', 'COM'), ('AIR', 'AIR'), ('HOTEL', 'HTL'), ('CAR', 'CAR'), ('BUS', 'BUS'), ('TRAIN', 'TRN'),
                 ('INSURANCE', 'INS'), ('VISA', 'VIS'), ('POLICY', 'POL'), ('APPROVER', 'APR')) m (APP_PRODUCT, PRODUCT_ID)
);
GO

/* ---------- GENERAL RIGHTS - FETCH (all rows of the tenant) */
/* Every live rights row of the tenant (and of the given products, app names: 'COMMON,AIR'; NULL = all). */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetRights
    @Products VARCHAR(400) = NULL,
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.CPR_CLIENT_GROUP_ID AS CPR_GROUP_ID, ISNULL(r.CPR_CLIENT_ID, '') AS CPR_CLIENT_ID, ISNULL(r.CPR_LEVELS, '') AS CPR_LEVELS,
           ISNULL(r.CPR_EMPLOYEE_ID, '') AS CPR_EMP_ID, ISNULL(m.APP_PRODUCT, r.CPR_PRODUCT_ID) AS CPR_PRODUCT_ID,
           r.CPR_MODULE_CODE AS CPR_MODULE_ID, r.CPR_RIGHTS_VALUE
    FROM dbo.T_M_CORPORATE_RIGHTS r WITH (NOLOCK)
    LEFT JOIN dbo.F_RP_PRODUCT_MAP() m ON m.PRODUCT_ID = r.CPR_PRODUCT_ID
    WHERE r.CPR_TENANT_ID = @TenantId AND r.CPR_IS_DELETED = 0
      AND (@Products IS NULL OR ISNULL(m.APP_PRODUCT, r.CPR_PRODUCT_ID) IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Products, ',')));
END
GO

/* ---------- GENERAL RIGHTS - FETCH (one group / one corporate) */
/* The live rights rows of one group (@ClientId NULL / '') or of one client of it. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetRightsFor
    @GroupId  VARCHAR(15),
    @ClientId VARCHAR(15)  = NULL,
    @Products VARCHAR(400) = NULL,
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SET @ClientId = NULLIF(@ClientId, '');
    SELECT r.CPR_CLIENT_GROUP_ID AS CPR_GROUP_ID, ISNULL(r.CPR_CLIENT_ID, '') AS CPR_CLIENT_ID, ISNULL(r.CPR_LEVELS, '') AS CPR_LEVELS,
           ISNULL(r.CPR_EMPLOYEE_ID, '') AS CPR_EMP_ID, ISNULL(m.APP_PRODUCT, r.CPR_PRODUCT_ID) AS CPR_PRODUCT_ID,
           r.CPR_MODULE_CODE AS CPR_MODULE_ID, r.CPR_RIGHTS_VALUE
    FROM dbo.T_M_CORPORATE_RIGHTS r WITH (NOLOCK)
    LEFT JOIN dbo.F_RP_PRODUCT_MAP() m ON m.PRODUCT_ID = r.CPR_PRODUCT_ID
    WHERE r.CPR_TENANT_ID = @TenantId AND r.CPR_IS_DELETED = 0 AND r.CPR_CLIENT_GROUP_ID = @GroupId
      AND ((@ClientId IS NULL AND r.CPR_CLIENT_ID IS NULL) OR r.CPR_CLIENT_ID = @ClientId)
      AND (@Products IS NULL OR ISNULL(m.APP_PRODUCT, r.CPR_PRODUCT_ID) IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Products, ',')))
    OPTION (RECOMPILE);
END
GO

/* ---------- GENERAL RIGHTS - INSERT / UPDATE / DELETE (one call) */
/* Any number of rows in one call: VALUE NULL soft-deletes the row, else it is updated (or brought back), or inserted. Returns Inserted, Updated, Deleted. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_SaveRightsBulk
    @Rows     dbo.RP_RIGHTS_ROW_V2 READONLY,
    @User     VARCHAR(50),
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF ISNULL(@TenantId, '') = '' THROW 50004, 'usp_RP_SaveRightsBulk: @TenantId is required.', 1;
    DECLARE @By VARCHAR(15) = LEFT(@User, 15), @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time');

    DECLARE @R TABLE
    (
        GRP VARCHAR(15) NOT NULL, BRN VARCHAR(15) NULL, CLI VARCHAR(15) NULL, LVL VARCHAR(400) NULL, LTX NVARCHAR(1000) NULL,
        EMP VARCHAR(15) NULL, EML NVARCHAR(256) NULL, PRD VARCHAR(30) NOT NULL, MDL VARCHAR(100) NOT NULL, VAL NVARCHAR(MAX) NULL
    );
    INSERT @R (GRP, BRN, CLI, LVL, LTX, EMP, EML, PRD, MDL, VAL)
    SELECT r.GROUP_ID, NULLIF(r.BRANCH_ID, ''), NULLIF(r.CLIENT_ID, ''), NULLIF(r.LEVELS, ''), NULLIF(r.LEVEL_TEXT, N''),
           NULLIF(r.EMP_ID, ''), NULLIF(r.EMP_MAILID, N''), ISNULL(m.PRODUCT_ID, r.PRODUCT_ID), r.MODULE_ID, r.VALUE
    FROM @Rows r
    LEFT JOIN dbo.F_RP_PRODUCT_MAP() m ON m.APP_PRODUCT = r.PRODUCT_ID;

    IF EXISTS (SELECT 1 FROM @R WHERE GRP = '' OR MDL = '')
        THROW 50001, 'usp_RP_SaveRightsBulk: GROUP_ID and MODULE_ID are required on every row.', 1;
    IF EXISTS (SELECT 1 FROM @R WHERE PRD NOT LIKE '[A-Z][A-Z][A-Z]' COLLATE Latin1_General_BIN OR LEN(PRD) <> 3)
        THROW 50003, 'usp_RP_SaveRightsBulk: PRODUCT_ID must be a known product name or a 3-letter code.', 1;
    IF EXISTS (SELECT 1 FROM @R WHERE VAL IS NOT NULL AND VAL NOT IN (N'Y', N'N') AND (ISJSON(VAL) = 0 OR LEFT(LTRIM(VAL), 1) NOT IN (N'{', N'[')))
        THROW 50002, 'usp_RP_SaveRightsBulk: VALUE must be JSON (or Y / N).', 1;

    DECLARE @Deleted INT, @Updated INT, @Inserted INT;
    BEGIN TRANSACTION;

    UPDATE t SET CPR_IS_DELETED = 1, CPR_UPDATED_BY = @By, CPR_UPDATED_DATE = @Now
    FROM dbo.T_M_CORPORATE_RIGHTS t
    JOIN @R r ON r.GRP = t.CPR_CLIENT_GROUP_ID AND ISNULL(r.CLI, '') = ISNULL(t.CPR_CLIENT_ID, '') AND r.PRD = t.CPR_PRODUCT_ID
             AND ISNULL(r.LVL, '') = ISNULL(t.CPR_LEVELS, '') AND ISNULL(r.EMP, '') = ISNULL(t.CPR_EMPLOYEE_ID, '') AND r.MDL = t.CPR_MODULE_CODE
    WHERE t.CPR_TENANT_ID = @TenantId AND r.VAL IS NULL AND t.CPR_IS_DELETED = 0;
    SET @Deleted = @@ROWCOUNT;

    UPDATE t SET CPR_RIGHTS_VALUE = r.VAL, CPR_BRANCH_ID = r.BRN, CPR_LEVEL_TEXT = r.LTX, CPR_EMPLOYEE_EMAIL = r.EML,
                 CPR_IS_ACTIVE = 'Y', CPR_IS_DELETED = 0, CPR_UPDATED_BY = @By, CPR_UPDATED_DATE = @Now
    FROM dbo.T_M_CORPORATE_RIGHTS t WITH (UPDLOCK, SERIALIZABLE)
    JOIN @R r ON r.GRP = t.CPR_CLIENT_GROUP_ID AND ISNULL(r.CLI, '') = ISNULL(t.CPR_CLIENT_ID, '') AND r.PRD = t.CPR_PRODUCT_ID
             AND ISNULL(r.LVL, '') = ISNULL(t.CPR_LEVELS, '') AND ISNULL(r.EMP, '') = ISNULL(t.CPR_EMPLOYEE_ID, '') AND r.MDL = t.CPR_MODULE_CODE
    WHERE t.CPR_TENANT_ID = @TenantId AND r.VAL IS NOT NULL
      AND (t.CPR_IS_DELETED = 1 OR t.CPR_RIGHTS_VALUE <> r.VAL COLLATE Latin1_General_BIN2);
    SET @Updated = @@ROWCOUNT;

    INSERT dbo.T_M_CORPORATE_RIGHTS
        (CPR_TENANT_ID, CPR_CLIENT_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMPLOYEE_ID, CPR_EMPLOYEE_EMAIL,
         CPR_PRODUCT_ID, CPR_MODULE_CODE, CPR_RIGHTS_VALUE, CPR_IS_ACTIVE, CPR_CREATED_BY, CPR_CREATED_DATE, CPR_IS_DELETED)
    SELECT @TenantId, r.GRP, r.BRN, r.CLI, r.LVL, r.LTX, r.EMP, r.EML, r.PRD, r.MDL, r.VAL, 'Y', @By, @Now, 0
    FROM @R r
    WHERE r.VAL IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS t WITH (UPDLOCK, SERIALIZABLE)
                      WHERE t.CPR_TENANT_ID = @TenantId AND t.CPR_CLIENT_GROUP_ID = r.GRP AND ISNULL(t.CPR_CLIENT_ID, '') = ISNULL(r.CLI, '')
                        AND t.CPR_PRODUCT_ID = r.PRD AND ISNULL(t.CPR_LEVELS, '') = ISNULL(r.LVL, '') AND ISNULL(t.CPR_EMPLOYEE_ID, '') = ISNULL(r.EMP, '')
                        AND t.CPR_MODULE_CODE = r.MDL);
    SET @Inserted = @@ROWCOUNT;

    COMMIT TRANSACTION;
    SELECT Inserted = @Inserted, Updated = @Updated, Deleted = @Deleted;
END
GO

/* ---------- POLICIES - FETCH */
/* ----------------------------------------------------------------------------------------------------- 4. Policies */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetPolicies
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT RPP_POLICY_NO AS POL_ID, RPP_NAME AS POL_NAME, RPP_DESCRIPTION AS POL_DESCRIPTION, RPP_COLOR AS POL_COLOR, RPP_STATUS AS POL_STATUS,
           RPP_PRODUCTS AS POL_PRODUCTS, RPP_RULES AS POL_RULES, RPP_CREATED_ON AS POL_CREATED_ON, RPP_UPDATED_ON AS POL_UPDATED_ON
    FROM dbo.T_M_RP_POLICY WITH (NOLOCK)
    WHERE RPP_TENANT_ID = @TenantId AND RPP_IS_DELETED = 0
    ORDER BY RPP_POLICY_NO;
END
GO

/* ---------- POLICIES - INSERT / UPDATE / DELETE */
/* Saves one policy (@Id = the policy number); @Delete = 1 soft-deletes it. Returns Action = INSERT | UPDATE | DELETE | NONE. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_SavePolicy
    @Id          INT,
    @Name        NVARCHAR(200)  = NULL,
    @Description NVARCHAR(1000) = NULL,
    @Color       VARCHAR(20)    = NULL,
    @Status      VARCHAR(10)    = 'Active',
    @Products    NVARCHAR(400)  = N'[]',
    @Rules       NVARCHAR(MAX)  = N'[]',
    @CreatedOn   VARCHAR(40)    = NULL,
    @UpdatedOn   VARCHAR(40)    = NULL,
    @User        VARCHAR(50),
    @Delete      BIT            = 0,
    @TenantId    CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF ISNULL(@TenantId, '') = '' THROW 50014, 'usp_RP_SavePolicy: @TenantId is required.', 1;
    DECLARE @Action VARCHAR(10) = 'NONE', @By VARCHAR(15) = LEFT(@User, 15),
            @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time');

    BEGIN TRANSACTION;
    IF @Delete = 1
    BEGIN
        UPDATE dbo.T_M_RP_POLICY SET RPP_IS_DELETED = 1, RPP_UPDATED_BY = @By, RPP_UPDATED_DATE = @Now
        WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id AND RPP_IS_DELETED = 0;
        IF @@ROWCOUNT > 0 SET @Action = 'DELETE';
    END
    ELSE
    BEGIN
        IF ISNULL(@Name, N'') = N'' THROW 50011, 'usp_RP_SavePolicy: @Name is required.', 1;
        DECLARE @WasDeleted BIT;
        SELECT @WasDeleted = RPP_IS_DELETED FROM dbo.T_M_RP_POLICY WITH (UPDLOCK, SERIALIZABLE) WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id;
        IF @WasDeleted IS NOT NULL
        BEGIN
            UPDATE dbo.T_M_RP_POLICY
            SET RPP_NAME = @Name, RPP_DESCRIPTION = @Description, RPP_COLOR = @Color, RPP_STATUS = @Status,
                RPP_PRODUCTS = ISNULL(@Products, N'[]'), RPP_RULES = ISNULL(@Rules, N'[]'), RPP_CREATED_ON = @CreatedOn, RPP_UPDATED_ON = @UpdatedOn,
                RPP_IS_DELETED = 0, RPP_UPDATED_BY = @By, RPP_UPDATED_DATE = @Now
            WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id;
            SET @Action = CASE WHEN @WasDeleted = 1 THEN 'INSERT' ELSE 'UPDATE' END;
        END
        ELSE
        BEGIN
            INSERT dbo.T_M_RP_POLICY (RPP_TENANT_ID, RPP_ID, RPP_POLICY_NO, RPP_NAME, RPP_DESCRIPTION, RPP_COLOR, RPP_STATUS, RPP_PRODUCTS, RPP_RULES,
                                      RPP_CREATED_ON, RPP_UPDATED_ON, RPP_CREATED_BY, RPP_CREATED_DATE)
            VALUES (@TenantId, dbo.F_ROW_ID(@TenantId, NEXT VALUE FOR dbo.SEQ_RPP), @Id, @Name, @Description, @Color, @Status,
                    ISNULL(@Products, N'[]'), ISNULL(@Rules, N'[]'), @CreatedOn, @UpdatedOn, @By, @Now);
            SET @Action = 'INSERT';
        END
    END
    COMMIT TRANSACTION;
    SELECT Action = @Action;
END
GO

/* ---------- MENU - FETCH (modules, tabs, submenus and their rights) */
/* ----------------------------------------------------------------------------------------------------- 7. Master menu */
/* Result 1: every live menu row (by level, then RPM_RCODE) with its rights. Result 2: the submenu rights one row each. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetMasterMenu
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.RPM_TENANT_ID AS MM_TENANT_ID, m.RPM_RCODE AS MM_ID, m.RPM_CODE AS MM_CODE, p.RPM_CODE AS MM_PARENT_CODE, m.RPM_LEVEL AS MM_LEVEL,
           m.RPM_NAME AS MM_NAME, m.RPM_SCREEN AS MM_SCREEN, ISNULL(pm.APP_PRODUCT, m.RPM_PRODUCT_ID) AS MM_PRODUCT, m.RPM_TRIP_TYPE AS MM_TRIP,
           m.RPM_SHOW_IN_NAV AS MM_SHOW_IN_NAV, m.RPM_IS_ACTIVE AS MM_ACTIVE,
           CONVERT(VARCHAR(19), ISNULL(m.RPM_UPDATED_DATE, m.RPM_CREATED_DATE), 126) AS MM_CHANGED_ON,
           ISNULL(m.RPM_UPDATED_BY, m.RPM_CREATED_BY) AS MM_CHANGED_BY, m.RPM_RIGHTS AS MM_RIGHTS
    FROM dbo.T_M_RP_MASTER_MENU m WITH (NOLOCK)
    LEFT JOIN dbo.T_M_RP_MASTER_MENU p WITH (NOLOCK) ON p.RPM_ID = m.RPM_PARENT_ID
    LEFT JOIN dbo.F_RP_PRODUCT_MAP() pm ON pm.PRODUCT_ID = m.RPM_PRODUCT_ID
    WHERE m.RPM_TENANT_ID = @TenantId AND m.RPM_IS_DELETED = 0
    ORDER BY m.RPM_LEVEL, m.RPM_RCODE;

    SELECT m.RPM_CODE AS MM_CODE, j.[key] AS MMR_RIGHT_KEY, ROW_NUMBER() OVER (PARTITION BY m.RPM_RCODE ORDER BY (SELECT NULL)) AS MMR_SORT
    FROM dbo.T_M_RP_MASTER_MENU m WITH (NOLOCK)
    CROSS APPLY OPENJSON(m.RPM_RIGHTS) j
    WHERE m.RPM_TENANT_ID = @TenantId AND m.RPM_IS_DELETED = 0 AND m.RPM_LEVEL = 3 AND m.RPM_RIGHTS IS NOT NULL AND NOT (j.[type] = 1 AND j.[value] = 'N')
    ORDER BY m.RPM_CODE, MMR_SORT;
END
GO

