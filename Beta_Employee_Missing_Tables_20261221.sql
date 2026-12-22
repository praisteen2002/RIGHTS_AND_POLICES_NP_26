/* =====================================================================================================================
   Beta: tables the latest employee procedures need, copied from TENANT_APP_DEV (2026-12-21).
     T_M_EMP_ASSIGNED_CORPORATE  read by P_EMP_V1_GET / P_EMP_V1_SAVE  (no script created it before: Edit fails without it)
     T_M_EMP_ROLE                ERO_ID is a computed column (tenant + 'ER' + 6-digit number), as on DEV
     T_M_EMP_ROLE_SCREEN         the screens of a role
   Run this, then Beta_Employee_Procedures_Latest_20261221.sql again. Safe to run again: each step checks first.
   Foreign keys are added one by one; if Beta's keys differ, a warning is printed and the rest still runs.
   ===================================================================================================================== */
SET NOCOUNT ON;
GO

/* ---------------------------------------------------------------- 1. T_M_EMP_ASSIGNED_CORPORATE */
IF OBJECT_ID(N'dbo.T_M_EMP_ASSIGNED_CORPORATE', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_EMP_ASSIGNED_CORPORATE
    (
        EAC_RCODE        BIGINT IDENTITY(1,1) NOT NULL,
        EAC_TENANT_ID    CHAR(4)       NOT NULL,
        EAC_EMP_ID       VARCHAR(50)   NOT NULL,
        EAC_TYPE         VARCHAR(3)    NOT NULL CONSTRAINT DF_EAC_TYPE DEFAULT ('TC'),
        EAC_GROUP_ID     VARCHAR(15)   NULL,
        EAC_CLIENT_ID    VARCHAR(15)   NOT NULL,
        EAC_CREATED_BY   VARCHAR(100)  NULL,
        EAC_CREATED_DATE DATETIME2(7)  NOT NULL CONSTRAINT DF_EAC_CREATED DEFAULT (CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time')),
        EAC_UPDATED_BY   VARCHAR(100)  NULL,
        EAC_UPDATED_DATE DATETIME2(7)  NULL,
        EAC_IS_DELETED   BIT           NOT NULL CONSTRAINT DF_EAC_DELETED DEFAULT (0),
        CONSTRAINT PK_T_M_EMP_ASSIGNED_CORPORATE PRIMARY KEY CLUSTERED (EAC_RCODE)
    );
    PRINT '1. T_M_EMP_ASSIGNED_CORPORATE created';
END
ELSE PRINT '1. T_M_EMP_ASSIGNED_CORPORATE already exists';
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_EMP_ASSIGNED_CORPORATE') AND name = N'UX_EAC_EMP_CLIENT')
    CREATE UNIQUE NONCLUSTERED INDEX UX_EAC_EMP_CLIENT ON dbo.T_M_EMP_ASSIGNED_CORPORATE (EAC_TENANT_ID, EAC_EMP_ID, EAC_TYPE, EAC_CLIENT_ID)
        INCLUDE (EAC_GROUP_ID) WHERE EAC_IS_DELETED = 0;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_EMP_ASSIGNED_CORPORATE') AND name = N'IX_EAC_CLIENT')
    CREATE NONCLUSTERED INDEX IX_EAC_CLIENT ON dbo.T_M_EMP_ASSIGNED_CORPORATE (EAC_TENANT_ID, EAC_CLIENT_ID)
        INCLUDE (EAC_EMP_ID, EAC_TYPE) WHERE EAC_IS_DELETED = 0;
GO
/* foreign keys as on DEV (optional: the procedures work without them) */
IF OBJECT_ID(N'dbo.FK_EAC_GROUP', N'F') IS NULL
    BEGIN TRY ALTER TABLE dbo.T_M_EMP_ASSIGNED_CORPORATE ADD CONSTRAINT FK_EAC_GROUP FOREIGN KEY (EAC_GROUP_ID) REFERENCES dbo.T_M_CLIENT_GROUP (CGR_ID); END TRY
    BEGIN CATCH PRINT 'WARNING: FK_EAC_GROUP not added: ' + ERROR_MESSAGE(); END CATCH;
IF OBJECT_ID(N'dbo.FK_EAC_CLIENT', N'F') IS NULL
    BEGIN TRY ALTER TABLE dbo.T_M_EMP_ASSIGNED_CORPORATE ADD CONSTRAINT FK_EAC_CLIENT FOREIGN KEY (EAC_CLIENT_ID) REFERENCES dbo.T_M_CLIENT (CLI_ID); END TRY
    BEGIN CATCH PRINT 'WARNING: FK_EAC_CLIENT not added: ' + ERROR_MESSAGE(); END CATCH;
IF OBJECT_ID(N'dbo.FK_EAC_EMPLOYEE', N'F') IS NULL
    BEGIN TRY ALTER TABLE dbo.T_M_EMP_ASSIGNED_CORPORATE ADD CONSTRAINT FK_EAC_EMPLOYEE FOREIGN KEY (EAC_TENANT_ID, EAC_EMP_ID) REFERENCES dbo.T_M_EMPLOYEE_DETAILS_V1 (EMP_TENANT_ID, EMP_ID); END TRY
    BEGIN CATCH PRINT 'WARNING: FK_EAC_EMPLOYEE not added: ' + ERROR_MESSAGE(); END CATCH;
GO

/* ---------------------------------------------------------------- 2. T_M_EMP_ROLE / T_M_EMP_ROLE_SCREEN
   An earlier Beta script made ERO_ID a plain column, which P_EMP_ROLE_SAVE never fills. If both tables are still empty,
   they are rebuilt as on DEV; if they hold rows, nothing is dropped and a warning is printed. */
IF OBJECT_ID(N'dbo.T_M_EMP_ROLE', N'U') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_EMP_ROLE') AND name = N'ERO_ID' AND is_computed = 1)
BEGIN
    DECLARE @rows BIGINT = (SELECT COUNT_BIG(*) FROM dbo.T_M_EMP_ROLE);
    IF OBJECT_ID(N'dbo.T_M_EMP_ROLE_SCREEN', N'U') IS NOT NULL
        EXEC sys.sp_executesql N'SELECT @n = @n + COUNT_BIG(*) FROM dbo.T_M_EMP_ROLE_SCREEN;', N'@n BIGINT OUTPUT', @n = @rows OUTPUT;
    IF @rows = 0
    BEGIN
        IF OBJECT_ID(N'dbo.T_M_EMP_ROLE_SCREEN', N'U') IS NOT NULL DROP TABLE dbo.T_M_EMP_ROLE_SCREEN;
        DECLARE @fk NVARCHAR(MAX) = N'';
        SELECT @fk += N'ALTER TABLE ' + QUOTENAME(OBJECT_SCHEMA_NAME(parent_object_id)) + N'.' + QUOTENAME(OBJECT_NAME(parent_object_id)) + N' DROP CONSTRAINT ' + QUOTENAME(name) + N';'
        FROM sys.foreign_keys WHERE referenced_object_id = OBJECT_ID(N'dbo.T_M_EMP_ROLE');
        EXEC sys.sp_executesql @fk;
        DROP TABLE dbo.T_M_EMP_ROLE;
        PRINT '2. empty T_M_EMP_ROLE with a plain ERO_ID dropped, recreated below';
    END
    ELSE PRINT 'WARNING: T_M_EMP_ROLE has a plain ERO_ID column and holds rows: left as is. Creating roles will fail until ERO_ID is filled.';
END
GO
IF OBJECT_ID(N'dbo.T_M_EMP_ROLE', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_EMP_ROLE
    (
        ERO_RCODE        INT IDENTITY(1,1) NOT NULL,
        ERO_TENANT_ID    CHAR(4)        NOT NULL,
        ERO_ID           AS (ISNULL(CONVERT(VARCHAR(15), (ERO_TENANT_ID + 'ER') + RIGHT('000000' + CONVERT(VARCHAR(10), ERO_RCODE), 6)), '')) PERSISTED,
        ERO_NAME         NVARCHAR(100)  NOT NULL,
        ERO_IS_ACTIVE    CHAR(1)        NOT NULL CONSTRAINT DF_ERO_ACTIVE DEFAULT ('Y'),
        ERO_REMARKS      NVARCHAR(500)  NULL,
        ERO_CREATED_BY   VARCHAR(100)   NULL,
        ERO_CREATED_DATE DATETIME2(7)   NOT NULL CONSTRAINT DF_ERO_CREATED DEFAULT (CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time')),
        ERO_UPDATED_BY   VARCHAR(100)   NULL,
        ERO_UPDATED_DATE DATETIME2(7)   NULL,
        ERO_IS_DELETED   BIT            NOT NULL CONSTRAINT DF_ERO_DELETED DEFAULT (0),
        ERO_DELETED_BY   VARCHAR(100)   NULL,
        ERO_DELETED_DATE DATETIME2(7)   NULL,
        ERO_VERSION      ROWVERSION     NOT NULL,
        CONSTRAINT PK_T_M_EMP_ROLE PRIMARY KEY CLUSTERED (ERO_RCODE)
    );
    CREATE UNIQUE NONCLUSTERED INDEX UX_T_M_EMP_ROLE_Id ON dbo.T_M_EMP_ROLE (ERO_ID);
    CREATE UNIQUE NONCLUSTERED INDEX UX_T_M_EMP_ROLE_Name ON dbo.T_M_EMP_ROLE (ERO_TENANT_ID, ERO_NAME) WHERE ERO_IS_DELETED = 0;
    PRINT '2. T_M_EMP_ROLE created';
END
ELSE PRINT '2. T_M_EMP_ROLE already exists';
GO
IF OBJECT_ID(N'dbo.T_M_EMP_ROLE_SCREEN', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_EMP_ROLE_SCREEN
    (
        ERS_RCODE        INT IDENTITY(1,1) NOT NULL,
        ERS_ROLE_ID      VARCHAR(15)   NOT NULL,
        ERS_SCREEN_ID    VARCHAR(30)   NOT NULL,
        ERS_ACCESS       CHAR(1)       NOT NULL CONSTRAINT DF_ERS_ACCESS DEFAULT ('F'),
        ERS_CREATED_BY   VARCHAR(100)  NULL,
        ERS_CREATED_DATE DATETIME2(7)  NOT NULL CONSTRAINT DF_ERS_CREATED DEFAULT (CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time')),
        ERS_UPDATED_BY   VARCHAR(100)  NULL,
        ERS_UPDATED_DATE DATETIME2(7)  NULL,
        ERS_IS_DELETED   BIT           NOT NULL CONSTRAINT DF_ERS_DELETED DEFAULT (0),
        CONSTRAINT PK_T_M_EMP_ROLE_SCREEN PRIMARY KEY CLUSTERED (ERS_RCODE)
    );
    CREATE UNIQUE NONCLUSTERED INDEX UX_ERS_ROLE_SCREEN ON dbo.T_M_EMP_ROLE_SCREEN (ERS_ROLE_ID, ERS_SCREEN_ID) INCLUDE (ERS_ACCESS) WHERE ERS_IS_DELETED = 0;
    PRINT '2b. T_M_EMP_ROLE_SCREEN created';
END
ELSE PRINT '2b. T_M_EMP_ROLE_SCREEN already exists';
GO
IF OBJECT_ID(N'dbo.FK_ERS_ROLE', N'F') IS NULL
    BEGIN TRY ALTER TABLE dbo.T_M_EMP_ROLE_SCREEN ADD CONSTRAINT FK_ERS_ROLE FOREIGN KEY (ERS_ROLE_ID) REFERENCES dbo.T_M_EMP_ROLE (ERO_ID); END TRY
    BEGIN CATCH PRINT 'WARNING: FK_ERS_ROLE not added: ' + ERROR_MESSAGE(); END CATCH;
GO

/* ---------------------------------------------------------------- 3. the coordinator's role column on the employee */
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'EMP_SCREEN_ROLE_ID') IS NULL
BEGIN
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_SCREEN_ROLE_ID VARCHAR(15) NULL;
    PRINT '3. EMP_SCREEN_ROLE_ID added';
END
ELSE PRINT '3. EMP_SCREEN_ROLE_ID already present';
GO

/* ---------------------------------------------------------------- check: expect 3 tables, ERO_ID computed = 1 */
SELECT t.name AS table_name, (SELECT COUNT(*) FROM sys.columns c WHERE c.object_id = t.object_id) AS columns,
       (SELECT c.is_computed FROM sys.columns c WHERE c.object_id = t.object_id AND c.name = N'ERO_ID') AS ero_id_computed
FROM sys.tables t WHERE t.name IN (N'T_M_EMP_ASSIGNED_CORPORATE', N'T_M_EMP_ROLE', N'T_M_EMP_ROLE_SCREEN') ORDER BY t.name;
GO
