/* ==========================================================================================================
   BETA DEPLOY, 2026-12-18: everything the Employee Creation screen and the Rights & Policies Approver Details
   mapping need, in ONE file. Open in SSMS, choose the Beta database, press F5 once.

   PART 0  T_M_FFN created when missing.
   PART R  T_M_APPROVER_DETAILS in the new layout: APD_RCODE (was APD_AUTO_ID), APD_TENANT_ID, APD_GROUP_ID (new,
           the client's group), APD_CLIENT_ID (was APD_COMPANY_ID), APD_LEVELS, APD_EMP_CODE, ... Created when missing;
           otherwise rebuilt with every row kept, the old table kept as T_M_APPROVER_DETAILS_BAK_20261218, and every
           procedure that used the old names rewritten. Trigger TR_APD_GROUP_ID fills APD_GROUP_ID for new rows.
   PART T  Tables created when missing (structure only, no rows): T_M_HIERARCHY_MASTER, T_M_LEVEL, T_M_LEVEL_MAPPING,
           T_M_EMPLOYEE_DETAILS_V1.
   PART 1  Employee Creation: T_M_EMPLOYEE_DETAILS_V1 new columns (+ backup copy), procedures P_FETCH_EMP_CORPORATES,
           P_FETCH_EMP_CORPORATE_LEVELS, P_EMP_V1_* (7), P_EBU_EMPLOYEE_BULKUPLOAD/UPDATE_PROCESS.
   PART E  Employee: EMP_IS_API_USER right after EMP_IS_TRAVEL_APPROVER (table rebuilt, old kept as
           T_M_EMPLOYEE_DETAILS_V1_BAK_API_20261218); book type codes T/D/C -> EB/TD/TC in the lookup, the data,
           T_M_EMPLOYEE (varchar(2)) and the procedures that name them (incl. booking: PNR, ticket copy, traveller options).
   PART S  Employee ids: a T_M_REFERENCE_SEQUENCE row (entity E) for every tenant that has none.
   PART 2  Approver mapping: procedure usp_RP_ManageApprovers; P_EMP_V1_SAVE / P_EMP_V1_GET keep to Employee Creation's products.
   PART 3  One-time: every approver row created before 2026-12-18 15:16:57 is set inactive (nothing deleted).

   Nothing is dropped. Safe to run again. If a step finds something missing it says so and NOTHING after it runs.
   After this, deploy the CBT AppService build (approver endpoint, Employee Creation fields, API user, EB/TD/TC).
   ========================================================================================================== */
SET NOEXEC OFF;
GO
-- ##########################################################################################################
-- ## Create_Approver_FFN_Tables.sql
-- ##########################################################################################################
/* ==========================================================================================================
   Creates dbo.T_M_FFN when it does not exist (T_M_APPROVER_DETAILS: Approver_Details_Restructure_20261218.sql) (as on TENANT_APP_DEV, 2026-12-18).
   An existing table is left as it is. Safe to run again.
   ========================================================================================================== */
SET NOCOUNT ON;
GO
-- T_M_APPROVER_DETAILS: created (new column order) by Approver_Details_Restructure_20261218.sql when it is missing.
PRINT '0. T_M_APPROVER_DETAILS: see Approver_Details_Restructure_20261218.sql';
GO
IF OBJECT_ID('dbo.T_M_FFN', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_FFN
    (
        FFN_TENANT_ID     CHAR(4)      NOT NULL,
        FFN_COMPANY_CODE  VARCHAR(50)  NOT NULL,
        FFN_USD_CODE      VARCHAR(50)  NOT NULL,
        FFN_AIRLINE_ID    VARCHAR(10)  NOT NULL,
        FFN_CODE          VARCHAR(50)  NOT NULL,
        FFN_CREATED_DATE  DATETIME     NULL CONSTRAINT DF_FFN_CREATED_DATE DEFAULT (GETDATE()),
        FFN_UPDATED_DATE  DATETIME     NULL,
        FFN_REFERENCENO   VARCHAR(50)  NULL,
        FFN_ACTIVE_STATUS BIT          NOT NULL CONSTRAINT DF_FFN_ACTIVE_STATUS DEFAULT (1),
        FFN_CREATED_BY    VARCHAR(100) NULL,
        FFN_UPDATED_BY    VARCHAR(100) NULL,
        CONSTRAINT PK_T_M_FFN PRIMARY KEY CLUSTERED (FFN_TENANT_ID, FFN_COMPANY_CODE, FFN_USD_CODE, FFN_AIRLINE_ID, FFN_CODE)
    );
    CREATE NONCLUSTERED INDEX IX_FFN_EMPLOYEE ON dbo.T_M_FFN (FFN_TENANT_ID, FFN_USD_CODE) INCLUDE (FFN_ACTIVE_STATUS);
    PRINT '0. T_M_FFN created';
END
ELSE PRINT '0. T_M_FFN already exists';
GO
GO

-- ##########################################################################################################
-- ## Approver_Details_Restructure_20261218.sql
-- ##########################################################################################################
/* ==========================================================================================================
   T_M_APPROVER_DETAILS: new column order and names (2026-12-18).

     APD_AUTO_ID     -> APD_RCODE
     APD_COMPANY_ID  -> APD_CLIENT_ID
     APD_GROUP_ID    new: the client's group (T_M_CLIENT.CLI_CLIENT_GROUP_ID), filled for every row,
                     and for new rows by trigger TR_APD_GROUP_ID whichever procedure inserts them

   Column order: APD_RCODE, APD_TENANT_ID, APD_GROUP_ID, APD_CLIENT_ID, APD_LEVELS, APD_EMP_CODE, then
   APD_PRODUCT, APD_BOOKING_TYPE, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS,
   APD_CREATED_BY, APD_CREATED_DATE, APD_UPDATED_BY, APD_UPDATED_DATE.

   How: one transaction. The table is built again in the new order and every row copied with its own id
   (APD_RCODE = the old APD_AUTO_ID). The old table is KEPT as T_M_APPROVER_DETAILS_BAK_20261218 (nothing is
   deleted). Every procedure, function, view or trigger that still names APD_AUTO_ID or APD_COMPANY_ID is
   rewritten to the new names (CREATE OR ALTER, so its permissions stay). Any error: everything is rolled back.

   Safe to run again: when the table already has the new layout only the procedure check and the trigger run.
   Works when the table is missing (creates it) or lacks newer columns (APD_LEVELS, APD_TYPE, ... come out NULL).
   ========================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO
BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @tbl SYSNAME = N'dbo.T_M_APPROVER_DETAILS', @bak SYSNAME = N'T_M_APPROVER_DETAILS_BAK_20261218';
    DECLARE @exists BIT = IIF(OBJECT_ID(@tbl, 'U') IS NULL, 0, 1);
    DECLARE @done BIT = IIF(@exists = 1
                            AND COL_LENGTH(@tbl, 'APD_RCODE') IS NOT NULL
                            AND COL_LENGTH(@tbl, 'APD_GROUP_ID') IS NOT NULL
                            AND COL_LENGTH(@tbl, 'APD_CLIENT_ID') IS NOT NULL
                            AND COL_LENGTH(@tbl, 'APD_COMPANY_ID') IS NULL
                            AND (SELECT name FROM sys.columns WHERE object_id = OBJECT_ID(@tbl) AND column_id = 2) = 'APD_TENANT_ID', 1, 0);

    IF @done = 1
        PRINT 'R1. T_M_APPROVER_DETAILS already has the new layout';
    ELSE
    BEGIN
        IF @exists = 1 AND OBJECT_ID(N'dbo.' + @bak, 'U') IS NOT NULL
            THROW 50110, 'Stopped, nothing changed: dbo.T_M_APPROVER_DETAILS_BAK_20261218 already exists. Rename or drop it first.', 1;

        CREATE TABLE dbo.T_M_APPROVER_DETAILS_NEW
        (
            APD_RCODE        BIGINT IDENTITY(1, 1) NOT NULL,
            APD_TENANT_ID    CHAR(4)      NOT NULL,
            APD_GROUP_ID     VARCHAR(15)  NULL,
            APD_CLIENT_ID    VARCHAR(50)  NULL,
            APD_LEVELS       VARCHAR(500) NULL,
            APD_EMP_CODE     VARCHAR(50)  NOT NULL,
            APD_PRODUCT      VARCHAR(20)  NULL,
            APD_BOOKING_TYPE VARCHAR(50)  NULL,
            APD_APPROVER     VARCHAR(50)  NULL,
            APD_BEHALF_OF    VARCHAR(50)  NULL,
            APD_TYPE         VARCHAR(20)  NULL,
            APD_SERIAL       INT          NULL,
            APD_POLICIES     VARCHAR(500) NULL,
            APD_STATUS       VARCHAR(20)  NULL,
            APD_CREATED_BY   VARCHAR(100) NULL,
            APD_CREATED_DATE DATETIME     NULL,
            APD_UPDATED_BY   VARCHAR(100) NULL,
            APD_UPDATED_DATE DATETIME     NULL
        );

        IF @exists = 1
        BEGIN
            -- source expression per new column: the column itself, its old name, or NULL when the old table lacks it
            DECLARE @cols NVARCHAR(MAX) = N'', @src NVARCHAR(MAX) = N'';
            SELECT @cols += N', ' + QUOTENAME(n.name),
                   @src  += N', ' + CASE
                        WHEN COL_LENGTH(@tbl, n.name) IS NOT NULL THEN N'o.' + QUOTENAME(n.name)
                        WHEN n.name = 'APD_RCODE'     THEN N'o.APD_AUTO_ID'
                        WHEN n.name = 'APD_CLIENT_ID' THEN N'o.APD_COMPANY_ID'
                        WHEN n.name = 'APD_GROUP_ID'  THEN N'(SELECT TOP (1) c.CLI_CLIENT_GROUP_ID FROM dbo.T_M_CLIENT c WHERE c.CLI_TENANT_ID = o.APD_TENANT_ID AND c.CLI_ID = o.APD_COMPANY_ID)'
                        ELSE N'NULL' END
            FROM sys.columns n
            WHERE n.object_id = OBJECT_ID(N'dbo.T_M_APPROVER_DETAILS_NEW')
            ORDER BY n.column_id;

            DECLARE @copy NVARCHAR(MAX) = N'SET IDENTITY_INSERT dbo.T_M_APPROVER_DETAILS_NEW ON; '
                + N'INSERT INTO dbo.T_M_APPROVER_DETAILS_NEW (' + STUFF(@cols, 1, 2, N'') + N') '
                + N'SELECT ' + STUFF(@src, 1, 2, N'') + N' FROM dbo.T_M_APPROVER_DETAILS o; '
                + N'SET IDENTITY_INSERT dbo.T_M_APPROVER_DETAILS_NEW OFF;';
            EXEC sys.sp_executesql @copy;

            DECLARE @oldRows BIGINT, @newRows BIGINT;
            SELECT @oldRows = COUNT_BIG(*) FROM dbo.T_M_APPROVER_DETAILS;
            SELECT @newRows = COUNT_BIG(*) FROM dbo.T_M_APPROVER_DETAILS_NEW;
            IF @oldRows <> @newRows THROW 50111, 'Row count differs after the copy: rolled back.', 1;
            PRINT CONCAT('R1. rows copied: ', @newRows);

            -- keep the old table: give its constraints other names first (names are unique per schema)
            DECLARE @cn SYSNAME, @sql NVARCHAR(400);
            DECLARE k CURSOR LOCAL FAST_FORWARD FOR
                SELECT name FROM sys.objects WHERE parent_object_id = OBJECT_ID(@tbl) AND type IN ('PK', 'UQ', 'C', 'D', 'F');
            OPEN k; FETCH NEXT FROM k INTO @cn;
            WHILE @@FETCH_STATUS = 0
            BEGIN
                SET @sql = N'dbo.' + QUOTENAME(@cn);
                DECLARE @to SYSNAME = LEFT(@cn, 110) + N'_BAK20261218';
                EXEC sys.sp_rename @sql, @to, N'OBJECT';
                FETCH NEXT FROM k INTO @cn;
            END
            CLOSE k; DEALLOCATE k;
            EXEC sys.sp_rename N'dbo.T_M_APPROVER_DETAILS', @bak, N'OBJECT';
            PRINT 'R1. old table kept as dbo.T_M_APPROVER_DETAILS_BAK_20261218';
        END

        EXEC sys.sp_rename N'dbo.T_M_APPROVER_DETAILS_NEW', N'T_M_APPROVER_DETAILS', N'OBJECT';
        -- the next APD_RCODE continues from the old table's counter, never reusing a number
        IF @exists = 1
        BEGIN
            DECLARE @oldIdent NUMERIC(38, 0) = IDENT_CURRENT(N'dbo.T_M_APPROVER_DETAILS_BAK_20261218');
            IF @oldIdent > ISNULL(IDENT_CURRENT(N'dbo.T_M_APPROVER_DETAILS'), 0)
            BEGIN
                DECLARE @reseed NVARCHAR(300) = N'DBCC CHECKIDENT (''dbo.T_M_APPROVER_DETAILS'', RESEED, ' + CAST(@oldIdent AS NVARCHAR(40)) + N') WITH NO_INFOMSGS;';
                EXEC sys.sp_executesql @reseed;
            END
        END

        EXEC (N'        ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD
            CONSTRAINT PK_T_M_APPROVER_DETAILS PRIMARY KEY CLUSTERED (APD_RCODE),
            CONSTRAINT DF_APD_CREATED_DATE DEFAULT (GETDATE()) FOR APD_CREATED_DATE,
            CONSTRAINT CK_APD_TYPE   CHECK (APD_TYPE IS NULL OR APD_TYPE IN (''INTIMATION'', ''APPROVAL'')),
            CONSTRAINT CK_APD_STATUS CHECK (APD_STATUS IN (''I'', ''A'')),
            CONSTRAINT CK_APD_SERIAL CHECK (APD_SERIAL IS NULL OR (APD_SERIAL >= 1 AND APD_SERIAL <= 9));
        CREATE NONCLUSTERED INDEX IX_APD_EMPLOYEE ON dbo.T_M_APPROVER_DETAILS (APD_TENANT_ID, APD_CLIENT_ID, APD_EMP_CODE, APD_STATUS)
            INCLUDE (APD_PRODUCT, APD_SERIAL, APD_APPROVER, APD_TYPE);
        CREATE NONCLUSTERED INDEX IX_APD_RP_TARGET ON dbo.T_M_APPROVER_DETAILS (APD_TENANT_ID, APD_STATUS, APD_CLIENT_ID, APD_EMP_CODE)
            INCLUDE (APD_LEVELS, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_BOOKING_TYPE);');
        PRINT 'R1. T_M_APPROVER_DETAILS built in the new order';
    END

    -- R2. procedures (and views, functions, triggers) that still use the old names
    DECLARE @name NVARCHAR(300), @def NVARCHAR(MAX), @fixed INT = 0;
    DECLARE m CURSOR LOCAL STATIC FOR
        SELECT QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name), sm.definition
        FROM sys.sql_modules sm JOIN sys.objects o ON o.object_id = sm.object_id
        WHERE (sm.definition LIKE N'%APD[_]AUTO[_]ID%' OR sm.definition LIKE N'%APD[_]COMPANY[_]ID%')
          AND o.name NOT LIKE N'%[_]BAK%';
    OPEN m; FETCH NEXT FROM m INTO @name, @def;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @def = REPLACE(REPLACE(@def, N'APD_AUTO_ID', N'APD_RCODE'), N'APD_COMPANY_ID', N'APD_CLIENT_ID');
        -- the first CREATE that starts the object becomes CREATE OR ALTER (keeps its permissions)
        DECLARE @p INT = CHARINDEX(N'CREATE', @def), @rest NVARCHAR(40), @ok BIT = 0;
        WHILE @p > 0 AND @ok = 0
        BEGIN
            SET @rest = UPPER(LTRIM(REPLACE(REPLACE(REPLACE(SUBSTRING(@def, @p + 6, 40), CHAR(9), N' '), CHAR(13), N' '), CHAR(10), N' ')));
            IF SUBSTRING(@def, @p + 6, 1) IN (N' ', CHAR(9), CHAR(13), CHAR(10))
               AND (@rest LIKE N'PROC%' OR @rest LIKE N'FUNCTION%' OR @rest LIKE N'VIEW%' OR @rest LIKE N'TRIGGER%' OR @rest LIKE N'OR ALTER%')
                SET @ok = 1;
            ELSE SET @p = CHARINDEX(N'CREATE', @def, @p + 6);
        END
        IF @ok = 0 THROW 50112, 'A procedure using the old names could not be rewritten: rolled back.', 1;
        IF @rest NOT LIKE N'OR ALTER%' SET @def = STUFF(@def, @p, 6, N'CREATE OR ALTER');
        EXEC sys.sp_executesql @def;
        PRINT CONCAT('R2. rewritten to the new names: ', @name);
        SET @fixed += 1;
        FETCH NEXT FROM m INTO @name, @def;
    END
    CLOSE m; DEALLOCATE m;
    PRINT CONCAT('R2. objects rewritten: ', @fixed);

    -- R3. APD_GROUP_ID for new rows, whichever procedure inserts them
    EXEC (N'CREATE OR ALTER TRIGGER dbo.TR_APD_GROUP_ID ON dbo.T_M_APPROVER_DETAILS AFTER INSERT AS
BEGIN
    SET NOCOUNT ON;
    UPDATE a SET a.APD_GROUP_ID = c.CLI_CLIENT_GROUP_ID
    FROM dbo.T_M_APPROVER_DETAILS a
    JOIN inserted i ON i.APD_RCODE = a.APD_RCODE
    JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = a.APD_TENANT_ID AND c.CLI_ID = a.APD_CLIENT_ID
    WHERE a.APD_GROUP_ID IS NULL;
END');
    EXEC (N'    UPDATE a SET a.APD_GROUP_ID = c.CLI_CLIENT_GROUP_ID
    FROM dbo.T_M_APPROVER_DETAILS a
    JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = a.APD_TENANT_ID AND c.CLI_ID = a.APD_CLIENT_ID
    WHERE a.APD_GROUP_ID IS NULL;');
    PRINT 'R3. APD_GROUP_ID filled; trigger TR_APD_GROUP_ID fills it for new rows';

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH
GO
GO

-- ## check: approver table converted
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_RCODE') IS NULL OR COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_CLIENT_ID') IS NULL
BEGIN
    RAISERROR('Stopped: T_M_APPROVER_DETAILS was not converted to the new layout (see the error above). Nothing after this runs.', 16, 1);
    SET NOEXEC ON;
END
GO
-- ##########################################################################################################
-- ## Beta_Create_Hierarchy_Employee_Tables_20261218.sql
-- ##########################################################################################################
/* ==========================================================================================================
   BETA, 2026-12-18: creates the tables that the Hierarchy & Attribute Config screens and Employee Creation need
   and that this database does not have:
       T_M_HIERARCHY_MASTER, T_M_LEVEL, T_M_LEVEL_MAPPING, T_M_EMPLOYEE_DETAILS_V1
   Structure only (columns in the same order as the development database, defaults, keys, indexes, checks);
   no rows are copied. A table that already exists is left alone. Safe to run again.
   Run this BEFORE 2_Beta_Deploy_20261218.sql.
   Generated from TENANT_APP_DEV (development) on 2026-12-18 19:33.
   ========================================================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON; SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_PADDING ON;
GO
PRINT CONCAT('Database: ', DB_NAME());
GO
-- ##### T_M_HIERARCHY_MASTER (13 columns)
IF OBJECT_ID(N'dbo.T_M_HIERARCHY_MASTER', N'U') IS NOT NULL
    PRINT 'dbo.T_M_HIERARCHY_MASTER already exists: left as it is';
ELSE
 BEGIN
    EXEC (N'CREATE TABLE dbo.[T_M_HIERARCHY_MASTER] (
    [HIR_RCODE] int IDENTITY(1, 1) NOT NULL,
    [HIR_TENANT_ID] char(4) NOT NULL,
    [HIR_ID] varchar(10) NOT NULL,
    [HIR_NAME] nvarchar(75) NOT NULL,
    [HIR_GROUP_NAME] nvarchar(50) NULL,
    [HIR_IS_ACTIVE] char(1) NOT NULL CONSTRAINT [DF_HIR_IS_ACTIVE] DEFAULT (''Y''),
    [HIR_REMARKS] varchar(500) NULL,
    [HIR_CREATED_BY] varchar(15) NULL,
    [HIR_CREATED_DATE] datetime2(7) NOT NULL CONSTRAINT [DF_HIR_CREATED_DATE] DEFAULT (CONVERT([datetime2](7),(sysdatetimeoffset() AT TIME ZONE ''India Standard Time''))),
    [HIR_UPDATED_BY] varchar(15) NULL,
    [HIR_UPDATED_DATE] datetime2(7) NULL,
    [HIR_IS_DELETED] bit NOT NULL CONSTRAINT [DF_HIR_IS_DELETED] DEFAULT ((0)),
    [HIR_VERSION] timestamp NOT NULL,
    CONSTRAINT [CIX_T_M_HIERARCHY_MASTER] PRIMARY KEY CLUSTERED ([HIR_RCODE] ASC),
    CONSTRAINT [CK_HIR_IS_ACTIVE] CHECK ([HIR_IS_ACTIVE]=''N'' OR [HIR_IS_ACTIVE]=''Y'')
);');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_T_M_HIERARCHY_MASTER_Id] ON dbo.[T_M_HIERARCHY_MASTER] ([HIR_ID] ASC);');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_T_M_HIERARCHY_MASTER_Tenant_Name] ON dbo.[T_M_HIERARCHY_MASTER] ([HIR_TENANT_ID] ASC, [HIR_NAME] ASC);');
    PRINT 'dbo.T_M_HIERARCHY_MASTER created (13 columns, 1 keys, 2 indexes, 1 checks)';
 END
GO

-- ##### T_M_LEVEL (20 columns)
IF OBJECT_ID(N'dbo.T_M_LEVEL', N'U') IS NOT NULL
    PRINT 'dbo.T_M_LEVEL already exists: left as it is';
ELSE
 BEGIN
    EXEC (N'CREATE TABLE dbo.[T_M_LEVEL] (
    [LVL_RCODE] int IDENTITY(1, 1) NOT NULL,
    [LVL_TENANT_ID] char(4) NOT NULL,
    [LVL_GROUP_ID] varchar(50) NULL,
    [LVL_CLIENT_ID] varchar(15) NOT NULL,
    [LVL_ID] varchar(10) NOT NULL,
    [LVL_LEVEL_MASTER_ID] varchar(10) NOT NULL,
    [LVL_CODE] varchar(15) NOT NULL,
    [LVL_NAME] nvarchar(100) NOT NULL,
    [LVL_DISPLAY_NAME] nvarchar(100) NULL,
    [LVL_LEVEL_NO] tinyint NULL,
    [LVL_GROUPING_NAME] nvarchar(100) NULL,
    [LVL_COST_CENTER_HEAD_EMAIL] varchar(1000) NULL,
    [LVL_IS_ACTIVE] char(1) NOT NULL CONSTRAINT [DF_LVL_IS_ACTIVE] DEFAULT (''Y''),
    [LVL_REMARKS] varchar(500) NULL,
    [LVL_CREATED_BY] varchar(15) NULL,
    [LVL_CREATED_DATE] datetime2(7) NOT NULL CONSTRAINT [DF_LVL_CREATED_DATE] DEFAULT (CONVERT([datetime2](7),(sysdatetimeoffset() AT TIME ZONE ''India Standard Time''))),
    [LVL_UPDATED_BY] varchar(15) NULL,
    [LVL_UPDATED_DATE] datetime2(7) NULL,
    [LVL_IS_DELETED] bit NOT NULL CONSTRAINT [DF_LVL_IS_DELETED] DEFAULT ((0)),
    [LVL_VERSION] timestamp NOT NULL,
    CONSTRAINT [CIX_T_M_LEVEL] PRIMARY KEY CLUSTERED ([LVL_RCODE] ASC),
    CONSTRAINT [CK_LVL_IS_ACTIVE] CHECK ([LVL_IS_ACTIVE]=''N'' OR [LVL_IS_ACTIVE]=''Y'')
);');
    EXEC (N'CREATE NONCLUSTERED INDEX [IX_T_M_LEVEL_LevelMaster] ON dbo.[T_M_LEVEL] ([LVL_LEVEL_MASTER_ID] ASC) WHERE ([LVL_IS_DELETED]=(0));');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_T_M_LEVEL_Id] ON dbo.[T_M_LEVEL] ([LVL_ID] ASC);');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_T_M_LEVEL_Tenant_Client_Code] ON dbo.[T_M_LEVEL] ([LVL_TENANT_ID] ASC, [LVL_CLIENT_ID] ASC, [LVL_CODE] ASC) WHERE ([LVL_IS_DELETED]=(0));');
    PRINT 'dbo.T_M_LEVEL created (20 columns, 1 keys, 3 indexes, 1 checks)';
 END
GO

-- ##### T_M_LEVEL_MAPPING (17 columns)
IF OBJECT_ID(N'dbo.T_M_LEVEL_MAPPING', N'U') IS NOT NULL
    PRINT 'dbo.T_M_LEVEL_MAPPING already exists: left as it is';
ELSE
 BEGIN
    EXEC (N'CREATE TABLE dbo.[T_M_LEVEL_MAPPING] (
    [LVP_RCODE] int IDENTITY(1, 1) NOT NULL,
    [LVP_TENANT_ID] char(4) NOT NULL,
    [LVP_GROUP_CODE] varchar(50) NULL,
    [LVP_CLIENT_ID] varchar(15) NOT NULL,
    [LVP_LEVEL_MASTER_ID] varchar(10) NOT NULL,
    [LVP_LEVEL_ID] varchar(10) NOT NULL,
    [LVP_VALUE] int NULL,
    [LVP_IS_COST_CENTER] char(1) NOT NULL CONSTRAINT [DF_LVP_IS_COST_CENTER] DEFAULT (''N''),
    [LVP_IS_REPORT_FILTER] char(1) NOT NULL CONSTRAINT [DF_LVP_IS_REPORT_FILTER] DEFAULT (''N''),
    [LVP_IS_ACTIVE] char(1) NOT NULL CONSTRAINT [DF_LVP_IS_ACTIVE] DEFAULT (''Y''),
    [LVP_REMARKS] varchar(500) NULL,
    [LVP_CREATED_BY] varchar(15) NULL,
    [LVP_CREATED_DATE] datetime2(7) NOT NULL CONSTRAINT [DF_LVP_CREATED_DATE] DEFAULT (CONVERT([datetime2](7),(sysdatetimeoffset() AT TIME ZONE ''India Standard Time''))),
    [LVP_UPDATED_BY] varchar(15) NULL,
    [LVP_UPDATED_DATE] datetime2(7) NULL,
    [LVP_IS_DELETED] bit NOT NULL CONSTRAINT [DF_LVP_IS_DELETED] DEFAULT ((0)),
    [LVP_VERSION] timestamp NOT NULL,
    CONSTRAINT [CIX_T_M_LEVEL_MAPPING] PRIMARY KEY CLUSTERED ([LVP_RCODE] ASC),
    CONSTRAINT [CK_LVP_IS_ACTIVE] CHECK ([LVP_IS_ACTIVE]=''N'' OR [LVP_IS_ACTIVE]=''Y''),
    CONSTRAINT [CK_LVP_IS_COST_CENTER] CHECK ([LVP_IS_COST_CENTER]=''N'' OR [LVP_IS_COST_CENTER]=''Y''),
    CONSTRAINT [CK_LVP_IS_REPORT_FILTER] CHECK ([LVP_IS_REPORT_FILTER]=''N'' OR [LVP_IS_REPORT_FILTER]=''Y'')
);');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_T_M_LEVEL_MAPPING_Tenant_Client_Level] ON dbo.[T_M_LEVEL_MAPPING] ([LVP_TENANT_ID] ASC, [LVP_CLIENT_ID] ASC, [LVP_LEVEL_ID] ASC) WHERE ([LVP_IS_DELETED]=(0));');
    PRINT 'dbo.T_M_LEVEL_MAPPING created (17 columns, 1 keys, 1 indexes, 3 checks)';
 END
GO

-- ##### T_M_EMPLOYEE_DETAILS_V1 (66 columns)
IF OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'U') IS NOT NULL
    PRINT 'dbo.T_M_EMPLOYEE_DETAILS_V1 already exists: left as it is';
ELSE
 BEGIN
    EXEC (N'CREATE TABLE dbo.[T_M_EMPLOYEE_DETAILS_V1] (
    [EMP_RCODE] bigint IDENTITY(1, 1) NOT NULL,
    [EMP_TENANT_ID] char(4) NOT NULL,
    [EMP_CLIENT_ID] varchar(50) NULL,
    [EMP_ID] varchar(50) NOT NULL,
    [EMP_USERNAME] varchar(100) NULL,
    [EMP_LOGIN_STATUS] varchar(20) NULL,
    [EMP_MFA_OVERRIDE] bit NULL CONSTRAINT [DF_EMP_V1_MFA_OVERRIDE] DEFAULT ((0)),
    [EMP_SECURITY_STAMP] varchar(100) NULL,
    [EMP_MUST_CHANGE_PASSWORD] bit NULL CONSTRAINT [DF_EMP_V1_MUST_CHANGE_PASSWORD] DEFAULT ((0)),
    [EMP_LAST_LOGIN_DATE] datetime NULL,
    [EMP_EMPLOYEE_CODE] varchar(50) NULL,
    [EMP_EMAIL] varchar(150) NULL,
    [EMP_TITLE] varchar(10) NULL,
    [EMP_FIRST_NAME] varchar(100) NULL,
    [EMP_LAST_NAME] varchar(100) NULL,
    [EMP_PHONE_NO] varchar(20) NULL,
    [EMP_ORG_UNIT_ID] varchar(50) NULL,
    [EMP_GRADE_ID] varchar(50) NULL,
    [EMP_MANAGER_EMPLOYEE_ID] varchar(50) NULL,
    [EMP_DEFAULT_COST_CENTER_ID] varchar(50) NULL,
    [EMP_IS_TRAVEL_ARRANGER] bit NULL CONSTRAINT [DF_EMP_V1_IS_TRAVEL_ARRANGER] DEFAULT ((0)),
    [EMP_LANGUAGE_ID] varchar(10) NULL,
    [EMP_BOOK_TYPE] varchar(50) NULL,
    [EMP_GENDER] varchar(10) NULL,
    [EMP_DATE_OF_BIRTH] date NULL,
    [EMP_NATIONALITY] varchar(100) NULL,
    [EMP_ALT_EMAIL] varchar(150) NULL,
    [EMP_OFFICE_PHONE_NO] varchar(20) NULL,
    [EMP_EMERGENCY_NAME] varchar(100) NULL,
    [EMP_EMERGENCY_RELATION] varchar(50) NULL,
    [EMP_EMERGENCY_PHONE_NO] varchar(20) NULL,
    [EMP_ADDRESS_LINE] varchar(250) NULL,
    [EMP_ADDRESS_LANDMARK] varchar(150) NULL,
    [EMP_ADDRESS_CITY] varchar(100) NULL,
    [EMP_ADDRESS_STATE] varchar(100) NULL,
    [EMP_ADDRESS_PIN] varchar(20) NULL,
    [EMP_ADDRESS_COUNTRY] varchar(100) NULL,
    [EMP_ADDRESS_TYPE] varchar(20) NULL,
    [EMP_DATE_OF_JOINING] date NULL,
    [EMP_PAR] varchar(50) NULL,
    [EMP_DOM_TITLE] varchar(10) NULL,
    [EMP_DOM_FIRST_NAME] varchar(100) NULL,
    [EMP_DOM_LAST_NAME] varchar(100) NULL,
    [EMP_INTL_TITLE] varchar(10) NULL,
    [EMP_INTL_FIRST_NAME] varchar(100) NULL,
    [EMP_INTL_LAST_NAME] varchar(100) NULL,
    [EMP_PASSENGER_TYPE] varchar(20) NULL,
    [EMP_IS_TRAVEL_APPROVER] bit NULL CONSTRAINT [DF_EMP_V1_IS_TRAVEL_APPROVER] DEFAULT ((0)),
    [EMP_IS_API_USER] bit NOT NULL CONSTRAINT [DF_EMP_V1_IS_API_USER] DEFAULT ((0)),
    [EMP_ON_BEHALF_EMAIL] varchar(150) NULL,
    [EMP_MEAL_PREFERENCE] varchar(50) NULL,
    [EMP_WHEELCHAIR] varchar(20) NULL,
    [EMP_SEAT_WINDOW_PRIORITY] int NULL,
    [EMP_SEAT_MIDDLE_PRIORITY] int NULL,
    [EMP_SEAT_AISLE_PRIORITY] int NULL,
    [EMP_STATUS] varchar(20) NULL,
    [EMP_CREATED_BY] varchar(100) NULL,
    [EMP_CREATED_DATE] datetime NULL CONSTRAINT [DF_EMP_V1_CREATED_DATE] DEFAULT (getdate()),
    [EMP_UPDATED_BY] varchar(100) NULL,
    [EMP_UPDATED_DATE] datetime NULL,
    [EMP_REMARKS] varchar(500) NULL,
    [EMP_IS_DELETED] bit NOT NULL CONSTRAINT [DF_EMP_V1_IS_DELETED] DEFAULT ((0)),
    [EMP_VERSION] int NULL CONSTRAINT [DF_EMP_V1_VERSION] DEFAULT ((1)),
    [EMP_DELETED_BY] varchar(100) NULL,
    [EMP_DELETED_DATE] datetime NULL,
    [EMP_LEVEL_DETAILS] nvarchar(4000) NULL,
    CONSTRAINT [PK_T_M_EMPLOYEE_DETAILS_V1] PRIMARY KEY CLUSTERED ([EMP_RCODE] ASC),
    CONSTRAINT [CK_EMP_V1_BOOK_TYPE] CHECK ([EMP_BOOK_TYPE] IS NULL OR ([EMP_BOOK_TYPE]=''TC'' OR [EMP_BOOK_TYPE]=''TD'' OR [EMP_BOOK_TYPE]=''EB'' OR [EMP_BOOK_TYPE]='''')),
    CONSTRAINT [CK_EMP_V1_KEYS] CHECK ([EMP_IS_DELETED]=(1) OR [EMP_CLIENT_ID] IS NOT NULL AND [EMP_EMPLOYEE_CODE] IS NOT NULL AND [EMP_EMAIL] IS NOT NULL),
    CONSTRAINT [CK_EMP_V1_LEVEL_DETAILS_JSON] CHECK ([EMP_LEVEL_DETAILS] IS NULL OR isjson([EMP_LEVEL_DETAILS])=(1))
);');
    EXEC (N'CREATE NONCLUSTERED INDEX [IX_EMP_V1_LIST] ON dbo.[T_M_EMPLOYEE_DETAILS_V1] ([EMP_TENANT_ID] ASC, [EMP_CLIENT_ID] ASC, [EMP_CREATED_DATE] DESC) INCLUDE ([EMP_TITLE], [EMP_FIRST_NAME], [EMP_LAST_NAME], [EMP_EMAIL], [EMP_EMPLOYEE_CODE], [EMP_BOOK_TYPE]) WHERE ([EMP_IS_DELETED]=(0));');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_EMP_V1_CODE] ON dbo.[T_M_EMPLOYEE_DETAILS_V1] ([EMP_TENANT_ID] ASC, [EMP_CLIENT_ID] ASC, [EMP_EMPLOYEE_CODE] ASC) WHERE ([EMP_IS_DELETED]=(0) AND [EMP_EMPLOYEE_CODE] IS NOT NULL);');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_EMP_V1_EMAIL] ON dbo.[T_M_EMPLOYEE_DETAILS_V1] ([EMP_TENANT_ID] ASC, [EMP_EMAIL] ASC) WHERE ([EMP_IS_DELETED]=(0) AND [EMP_EMAIL] IS NOT NULL);');
    EXEC (N'CREATE UNIQUE NONCLUSTERED INDEX [UX_EMP_V1_ID] ON dbo.[T_M_EMPLOYEE_DETAILS_V1] ([EMP_TENANT_ID] ASC, [EMP_ID] ASC);');
    PRINT 'dbo.T_M_EMPLOYEE_DETAILS_V1 created (66 columns, 1 keys, 4 indexes, 3 checks)';
 END
GO

SELECT n.name AS table_name, IIF(OBJECT_ID(N'dbo.' + n.name, N'U') IS NULL, 'MISSING', 'ok') AS state
FROM (VALUES ('T_M_HIERARCHY_MASTER'), ('T_M_LEVEL'), ('T_M_LEVEL_MAPPING'), ('T_M_EMPLOYEE_DETAILS_V1')) n(name);
GO

-- ##########################################################################################################
-- ## Beta_Upgrade_Employee_Create.sql
-- ##########################################################################################################
/* ==========================================================================================================
   BETA DATABASE: bring the Employee Creation screen up to the TENANT_APP_DEV version of 2026-12-18.
   Run the WHOLE file once on the CBT Beta database (SSMS: open, choose the Beta database, F5).
   Safe to run again: every step checks first. NOTHING IS DROPPED: old columns (EMP_NC_*, EMP_TRAIN_*, EMP_IS_VIP)
   stay in place, unused; a full copy of the table is kept first.

   1. Checks the prerequisites this script does not create; stops BEFORE changing anything if one is missing.
   2. Copies T_M_EMPLOYEE_DETAILS_V1 to T_M_EMPLOYEE_DETAILS_V1_BAK_20261218 (only the first time).
   3. Adds the new columns: EMP_DOM_* and EMP_INTL_* (two travel names), EMP_ON_BEHALF_EMAIL, EMP_LEVEL_DETAILS (+ JSON check);
      T_M_APPROVER_DETAILS: APD_TYPE, APD_BEHALF_OF, APD_POLICIES, APD_BOOKING_TYPE.
   4. Copies the travel names already stored in the old columns into the new ones (only where the new ones are empty).
   5. Installs the procedures exactly as on TENANT_APP_DEV: P_FETCH_EMP_CORPORATES, P_FETCH_EMP_CORPORATE_LEVELS,
      P_EMP_V1_* (7), P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS, P_EBU_EMPLOYEE_UPDATE_PROCESS.
   6. Lists anything still missing (no rows = done) and the procedure dates.

   ALSO NEEDED ON BETA (not database): the CBT service build with the new Employee Creation save fields
   (OTA.AppService Services/HomeEmployeeProfileScreen.cs, 2026-12-18). Until that is deployed, saves are refused.
   THEN RUN, in this order: Approver_Mapping_Procedures.sql (APD_LEVELS, usp_RP_ManageApprovers) and, once only,
   Approver_Details_Reset_20261218.sql (sets every existing approver row inactive).
   NOT FIXED HERE: usp_RP_InviteRegister (invite registration) still calls P_EMP_V1_SAVE with the old parameters.
   ========================================================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON;
PRINT 'Database: ' + DB_NAME();
GO
-- ---------------------------------------------------------------- 1. prerequisites
DECLARE @miss TABLE (Name VARCHAR(200));
INSERT @miss SELECT n FROM (VALUES ('dbo.T_M_EMPLOYEE_DETAILS_V1'),('dbo.T_M_APPROVER_DETAILS'),('dbo.T_M_TRAVELLER_DOCUMENT'),('dbo.T_M_FFN'),('dbo.T_M_CLIENT'),
    ('dbo.T_M_LEVEL'),('dbo.T_M_LEVEL_MAPPING'),('dbo.T_M_HIERARCHY_MASTER'),('dbo.T_M_USER_ROLE'),('dbo.T_M_REFERENCE_SEQUENCE'),('dbo.T_M_TENANT_MARKET'),
    ('dbo.T_M_TIME_ZONE_MASTER'),('dbo.F_USER_VISIBLE_CLIENTS'),('dbo.F_GETMARKETDATE'),('dbo.P_UPDATE_NEXT_REFERENCE_CODE')) v(n) WHERE OBJECT_ID(n) IS NULL;
INSERT @miss SELECT t + '.' + c FROM (VALUES
('T_M_APPROVER_DETAILS','APD_APPROVER'),
('T_M_APPROVER_DETAILS','APD_RCODE'),
('T_M_APPROVER_DETAILS','APD_CLIENT_ID'),
('T_M_APPROVER_DETAILS','APD_CREATED_BY'),
('T_M_APPROVER_DETAILS','APD_CREATED_DATE'),
('T_M_APPROVER_DETAILS','APD_EMP_CODE'),
('T_M_APPROVER_DETAILS','APD_PRODUCT'),
('T_M_APPROVER_DETAILS','APD_SERIAL'),
('T_M_APPROVER_DETAILS','APD_STATUS'),
('T_M_APPROVER_DETAILS','APD_TENANT_ID'),
('T_M_APPROVER_DETAILS','APD_UPDATED_BY'),
('T_M_APPROVER_DETAILS','APD_UPDATED_DATE'),
('T_M_CLIENT','CLI_CLIENT_TYPE'),
('T_M_CLIENT','CLI_ID'),
('T_M_CLIENT','CLI_IS_DELETED'),
('T_M_CLIENT','CLI_LEGAL_NAME'),
('T_M_CLIENT','CLI_RCODE'),
('T_M_CLIENT','CLI_STATUS'),
('T_M_CLIENT','CLI_TENANT_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_CITY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_COUNTRY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_LANDMARK'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_LINE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_PIN'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_STATE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ADDRESS_TYPE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ALT_EMAIL'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_BOOK_TYPE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_CLIENT_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_CREATED_BY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_CREATED_DATE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_DATE_OF_BIRTH'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_DATE_OF_JOINING'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_DEFAULT_COST_CENTER_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_DELETED_BY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_DELETED_DATE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_EMAIL'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_EMERGENCY_NAME'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_EMERGENCY_PHONE_NO'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_EMERGENCY_RELATION'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_EMPLOYEE_CODE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_FIRST_NAME'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_GENDER'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_GRADE_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_IS_DELETED'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_IS_TRAVEL_APPROVER'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_IS_TRAVEL_ARRANGER'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_LANGUAGE_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_LAST_LOGIN_DATE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_LAST_NAME'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_LOGIN_STATUS'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_MANAGER_EMPLOYEE_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_MEAL_PREFERENCE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_MFA_OVERRIDE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_MUST_CHANGE_PASSWORD'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_NATIONALITY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_OFFICE_PHONE_NO'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_ORG_UNIT_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_PAR'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_PASSENGER_TYPE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_PHONE_NO'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_RCODE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_REMARKS'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_SEAT_AISLE_PRIORITY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_SEAT_MIDDLE_PRIORITY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_SEAT_WINDOW_PRIORITY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_SECURITY_STAMP'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_STATUS'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_TENANT_ID'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_TITLE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_UPDATED_BY'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_UPDATED_DATE'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_USERNAME'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_VERSION'),
('T_M_EMPLOYEE_DETAILS_V1','EMP_WHEELCHAIR'),
('T_M_FFN','FFN_ACTIVE_STATUS'),
('T_M_FFN','FFN_AIRLINE_ID'),
('T_M_FFN','FFN_CODE'),
('T_M_FFN','FFN_COMPANY_CODE'),
('T_M_FFN','FFN_CREATED_BY'),
('T_M_FFN','FFN_CREATED_DATE'),
('T_M_FFN','FFN_TENANT_ID'),
('T_M_FFN','FFN_UPDATED_BY'),
('T_M_FFN','FFN_UPDATED_DATE'),
('T_M_FFN','FFN_USD_CODE'),
('T_M_HIERARCHY_MASTER','HIR_ID'),
('T_M_HIERARCHY_MASTER','HIR_IS_ACTIVE'),
('T_M_HIERARCHY_MASTER','HIR_IS_DELETED'),
('T_M_HIERARCHY_MASTER','HIR_NAME'),
('T_M_HIERARCHY_MASTER','HIR_TENANT_ID'),
('T_M_LEVEL','LVL_CLIENT_ID'),
('T_M_LEVEL','LVL_CODE'),
('T_M_LEVEL','LVL_ID'),
('T_M_LEVEL','LVL_IS_ACTIVE'),
('T_M_LEVEL','LVL_IS_DELETED'),
('T_M_LEVEL','LVL_LEVEL_MASTER_ID'),
('T_M_LEVEL','LVL_LEVEL_NO'),
('T_M_LEVEL','LVL_NAME'),
('T_M_LEVEL','LVL_RCODE'),
('T_M_LEVEL','LVL_TENANT_ID'),
('T_M_LEVEL_MAPPING','LVP_CLIENT_ID'),
('T_M_LEVEL_MAPPING','LVP_IS_ACTIVE'),
('T_M_LEVEL_MAPPING','LVP_IS_COST_CENTER'),
('T_M_LEVEL_MAPPING','LVP_IS_DELETED'),
('T_M_LEVEL_MAPPING','LVP_LEVEL_ID'),
('T_M_LEVEL_MAPPING','LVP_LEVEL_MASTER_ID'),
('T_M_LEVEL_MAPPING','LVP_RCODE'),
('T_M_LEVEL_MAPPING','LVP_TENANT_ID'),
('T_M_TRAVELLER_DOCUMENT','PDO_CREATED_BY'),
('T_M_TRAVELLER_DOCUMENT','PDO_DOCUMENT_NUMBER'),
('T_M_TRAVELLER_DOCUMENT','PDO_DOCUMENT_TYPE'),
('T_M_TRAVELLER_DOCUMENT','PDO_EXPIRY_DATE'),
('T_M_TRAVELLER_DOCUMENT','PDO_IS_DELETED'),
('T_M_TRAVELLER_DOCUMENT','PDO_IS_PRIMARY'),
('T_M_TRAVELLER_DOCUMENT','PDO_ISSUING_COUNTRY_ID'),
('T_M_TRAVELLER_DOCUMENT','PDO_RCODE'),
('T_M_TRAVELLER_DOCUMENT','PDO_TENANT_ID'),
('T_M_TRAVELLER_DOCUMENT','PDO_TRAVELLER_ID'),
('T_M_TRAVELLER_DOCUMENT','PDO_UPDATED_BY'),
('T_M_TRAVELLER_DOCUMENT','PDO_UPDATED_DATE')) v(t, c)
WHERE OBJECT_ID('dbo.' + t) IS NOT NULL AND COL_LENGTH('dbo.' + t, c) IS NULL;
IF EXISTS (SELECT 1 FROM @miss)
BEGIN
    SELECT Name AS [Missing prerequisite] FROM @miss ORDER BY Name;
    DECLARE @m NVARCHAR(2000) = (SELECT STRING_AGG(Name, ', ') FROM @miss);
    SET @m = LEFT(N'Stopped, nothing changed. Missing on this database: ' + @m
        + N'. (T_M_HIERARCHY_MASTER / HIR_*: run CBT database/dev/Hierarchy_Master_Rename.sql first.)', 2000);
    RAISERROR('%s', 16, 1, @m);
    SET NOEXEC ON;   -- nothing after this runs (in SSMS), until SET NOEXEC OFF at the end of the file
END
PRINT '1. prerequisites present';
GO
-- ---------------------------------------------------------------- 2. backup copy (first run only)
IF OBJECT_ID('dbo.T_M_EMPLOYEE_DETAILS_V1_BAK_20261218') IS NULL
BEGIN
    SELECT * INTO dbo.T_M_EMPLOYEE_DETAILS_V1_BAK_20261218 FROM dbo.T_M_EMPLOYEE_DETAILS_V1;
    PRINT CONCAT('2. backup made: T_M_EMPLOYEE_DETAILS_V1_BAK_20261218, rows ', @@ROWCOUNT);
END
ELSE PRINT '2. backup already exists';
GO
-- ---------------------------------------------------------------- 3. new columns
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_TITLE') IS NULL       ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_TITLE VARCHAR(10) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_FIRST_NAME') IS NULL  ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_FIRST_NAME VARCHAR(100) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_LAST_NAME') IS NULL   ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_LAST_NAME VARCHAR(100) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_TITLE') IS NULL      ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_TITLE VARCHAR(10) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_FIRST_NAME') IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_FIRST_NAME VARCHAR(100) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_LAST_NAME') IS NULL  ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_LAST_NAME VARCHAR(100) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_ON_BEHALF_EMAIL') IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_ON_BEHALF_EMAIL VARCHAR(150) NULL;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_LEVEL_DETAILS') IS NULL   ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_LEVEL_DETAILS NVARCHAR(4000) NULL;
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_TYPE') IS NULL         ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD APD_TYPE VARCHAR(20) NULL;
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_BEHALF_OF') IS NULL    ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD APD_BEHALF_OF VARCHAR(50) NULL;
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_POLICIES') IS NULL     ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD APD_POLICIES VARCHAR(500) NULL;
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_BOOKING_TYPE') IS NULL ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD APD_BOOKING_TYPE VARCHAR(50) NULL;
PRINT '3. columns present';
GO
IF OBJECT_ID('dbo.CK_EMP_V1_LEVEL_DETAILS_JSON', 'C') IS NULL
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK
        ADD CONSTRAINT CK_EMP_V1_LEVEL_DETAILS_JSON CHECK (EMP_LEVEL_DETAILS IS NULL OR ISJSON(EMP_LEVEL_DETAILS) = 1);
GO
-- ---------------------------------------------------------------- 4. travel names from the old columns (dynamic: they may not exist)
DECLARE @n INT = 0, @r INT;
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_NC_DOM_FIRST_NAME') IS NOT NULL      -- intermediate layout: EMP_NC_DOM_* / EMP_NC_INTL_*
BEGIN
    EXEC sp_executesql N'UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1 SET EMP_DOM_TITLE = EMP_NC_DOM_TITLE, EMP_DOM_FIRST_NAME = EMP_NC_DOM_FIRST_NAME, EMP_DOM_LAST_NAME = EMP_NC_DOM_LAST_NAME
        WHERE COALESCE(EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME) IS NULL AND COALESCE(EMP_NC_DOM_TITLE, EMP_NC_DOM_FIRST_NAME, EMP_NC_DOM_LAST_NAME) IS NOT NULL; SET @r = @@ROWCOUNT;', N'@r INT OUTPUT', @r OUTPUT;
    SET @n += @r;
END
ELSE IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_NC_FIRST_NAME') IS NOT NULL    -- original layout: one name in EMP_NC_*, EMP_NC_TYPE says which
BEGIN
    DECLARE @intl NVARCHAR(200) = CASE WHEN COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_NC_TYPE') IS NOT NULL THEN N'ISNULL(EMP_NC_TYPE, '''') = ''International''' ELSE N'1 = 0' END;
    DECLARE @q NVARCHAR(MAX) = N'
        UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1 SET EMP_INTL_TITLE = EMP_NC_TITLE, EMP_INTL_FIRST_NAME = EMP_NC_FIRST_NAME, EMP_INTL_LAST_NAME = EMP_NC_LAST_NAME
        WHERE ' + @intl + N' AND COALESCE(EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME) IS NULL AND COALESCE(EMP_NC_TITLE, EMP_NC_FIRST_NAME, EMP_NC_LAST_NAME) IS NOT NULL;
        SET @r = @@ROWCOUNT;
        UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1 SET EMP_DOM_TITLE = EMP_NC_TITLE, EMP_DOM_FIRST_NAME = EMP_NC_FIRST_NAME, EMP_DOM_LAST_NAME = EMP_NC_LAST_NAME
        WHERE NOT (' + @intl + N') AND COALESCE(EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME) IS NULL AND COALESCE(EMP_NC_TITLE, EMP_NC_FIRST_NAME, EMP_NC_LAST_NAME) IS NOT NULL;
        SET @r += @@ROWCOUNT;';
    EXEC sp_executesql @q, N'@r INT OUTPUT', @r OUTPUT;
    SET @n += @r;
END
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_NC_INTL_FIRST_NAME') IS NOT NULL
BEGIN
    EXEC sp_executesql N'UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1 SET EMP_INTL_TITLE = EMP_NC_INTL_TITLE, EMP_INTL_FIRST_NAME = EMP_NC_INTL_FIRST_NAME, EMP_INTL_LAST_NAME = EMP_NC_INTL_LAST_NAME
        WHERE COALESCE(EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME) IS NULL AND COALESCE(EMP_NC_INTL_TITLE, EMP_NC_INTL_FIRST_NAME, EMP_NC_INTL_LAST_NAME) IS NOT NULL; SET @r = @@ROWCOUNT;', N'@r INT OUTPUT', @r OUTPUT;
    SET @n += @r;
END
PRINT CONCAT('4. travel names copied: ', @n, ' row update(s)');
GO
-- ---------------------------------------------------------------- 5. procedures (as on TENANT_APP_DEV, 2026-12-18)
-- ---------------------------------------------------------------- dbo.P_FETCH_EMP_CORPORATES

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

-- ---------------------------------------------------------------- dbo.P_FETCH_EMP_CORPORATE_LEVELS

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

-- ---------------------------------------------------------------- dbo.P_EMP_V1_CODE_EXISTS

-- 1 when the employee code is already used in the corporate (active rows), else 0.
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_CODE_EXISTS
    @TenantId     CHAR(4),
    @ClientId     VARCHAR(15),
    @EmployeeCode VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1
                             WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_CLIENT_ID = @ClientId AND EMP_EMPLOYEE_CODE = @EmployeeCode)
                THEN 1 ELSE 0 END;
END
GO

-- ---------------------------------------------------------------- dbo.P_EMP_V1_FIND_BY_EMAIL

/* ----------------------------------------------------------------------------------------------------- DUPLICATE CHECKS */
-- Employee with this email (active rows). Details only when @UserId may see its corporate.
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_FIND_BY_EMAIL
    @TenantId     CHAR(4),
    @UserId       VARCHAR(15),
    @Email        VARCHAR(150),
    @ExcludeRcode BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;

    SELECT TOP (1) x.EMP_RCODE, x.EMP_CLIENT_ID, x.CanManage,
           CASE WHEN x.CanManage = 1 THEN c.CLI_LEGAL_NAME END AS CorporateName,
           CASE WHEN x.CanManage = 1 THEN x.EMP_TITLE END, CASE WHEN x.CanManage = 1 THEN x.EMP_FIRST_NAME END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_LAST_NAME END, CASE WHEN x.CanManage = 1 THEN x.EMP_DATE_OF_BIRTH END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_PASSENGER_TYPE END, CASE WHEN x.CanManage = 1 THEN x.EMP_LANGUAGE_ID END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_PHONE_NO END, CASE WHEN x.CanManage = 1 THEN x.EMP_ADDRESS_LINE END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_EMPLOYEE_CODE END
    FROM (SELECT e.*, CAST(CASE WHEN EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID) THEN 1 ELSE 0 END AS BIT) AS CanManage
          FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
          WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0 AND e.EMP_EMAIL = @Email
            AND (@ExcludeRcode IS NULL OR e.EMP_RCODE <> @ExcludeRcode)) x
    LEFT JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = x.EMP_CLIENT_ID
    ORDER BY x.EMP_RCODE;
END
GO

-- ---------------------------------------------------------------- dbo.P_EMP_V1_FIND_SIMILAR

-- Possible duplicates in a corporate: same last name and (same first name, or same date of birth and first initial).
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_FIND_SIMILAR
    @TenantId    CHAR(4),
    @UserId      VARCHAR(15),
    @ClientId    VARCHAR(15),
    @FirstName   VARCHAR(100),
    @LastName    VARCHAR(100),
    @DateOfBirth DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = @ClientId) RETURN;

    SELECT TOP (5) e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMPLOYEE_CODE, e.EMP_EMAIL, e.EMP_DATE_OF_BIRTH, e.EMP_CREATED_DATE
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0 AND e.EMP_CLIENT_ID = @ClientId AND e.EMP_LAST_NAME = @LastName
      AND (e.EMP_FIRST_NAME = @FirstName OR (@DateOfBirth IS NOT NULL AND e.EMP_DATE_OF_BIRTH = @DateOfBirth AND LEFT(e.EMP_FIRST_NAME, 1) = LEFT(@FirstName, 1)))
    ORDER BY CASE WHEN e.EMP_DATE_OF_BIRTH = @DateOfBirth THEN 0 ELSE 1 END, e.EMP_CREATED_DATE DESC;
END
GO

-- ---------------------------------------------------------------- dbo.P_EMP_V1_SEARCH

/* ----------------------------------------------------------------------------------------------------- SEARCH (employee list) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_SEARCH
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @Term     VARCHAR(100) = NULL,     -- starts-with on email, code, first or last name, or "first last"
    @ClientId VARCHAR(15)  = NULL,
    @Offset   INT          = 0,
    @PageSize INT          = 20
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SET @Offset = CASE WHEN @Offset < 0 THEN 0 ELSE ISNULL(@Offset, 0) END;
    SET @PageSize = CASE WHEN @PageSize BETWEEN 1 AND 100 THEN @PageSize ELSE 20 END;

    DECLARE @t VARCHAR(120) = NULLIF(LTRIM(RTRIM(@Term)), '');
    DECLARE @sp INT = CHARINDEX(' ', ISNULL(@t, ''));
    DECLARE @p1 VARCHAR(120), @p2 VARCHAR(120);
    IF @sp > 0 SELECT @p1 = LEFT(@t, @sp - 1), @p2 = LTRIM(SUBSTRING(@t, @sp + 1, 120));
    -- escape LIKE wildcards so a term is always matched literally
    SET @t  = REPLACE(REPLACE(REPLACE(@t,  '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p1 = REPLACE(REPLACE(REPLACE(@p1, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p2 = REPLACE(REPLACE(REPLACE(@p2, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';

    SELECT e.EMP_RCODE, e.EMP_CLIENT_ID, c.CLI_LEGAL_NAME, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_EMPLOYEE_CODE, e.EMP_BOOK_TYPE, DATEADD(MINUTE, -330, e.EMP_CREATED_DATE) AS CreatedUtc,
           COUNT(*) OVER () AS Total
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = e.EMP_CLIENT_ID
    WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID)
      AND (@ClientId IS NULL OR e.EMP_CLIENT_ID = @ClientId)
      AND (@t IS NULL OR e.EMP_EMAIL LIKE @t OR e.EMP_EMPLOYEE_CODE LIKE @t OR e.EMP_FIRST_NAME LIKE @t OR e.EMP_LAST_NAME LIKE @t
           OR (@p1 IS NOT NULL AND e.EMP_FIRST_NAME LIKE @p1 AND e.EMP_LAST_NAME LIKE @p2))
    ORDER BY e.EMP_CREATED_DATE DESC, e.EMP_RCODE DESC
    OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY
    OPTION (RECOMPILE);
END
GO

-- ---------------------------------------------------------------- dbo.P_EMP_V1_GET

/* ----------------------------------------------------------------------------------------------------- FETCH ONE (edit screen) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_GET
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @EmpRcode BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;

    DECLARE @ClientId VARCHAR(50), @Code VARCHAR(50), @Org VARCHAR(50), @Grade VARCHAR(50), @Cc VARCHAR(50), @Levels NVARCHAR(4000);
    SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_EMPLOYEE_CODE, @Org = e.EMP_ORG_UNIT_ID, @Grade = e.EMP_GRADE_ID, @Cc = e.EMP_DEFAULT_COST_CENTER_ID,
           @Levels = e.EMP_LEVEL_DETAILS
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
    IF @ClientId IS NULL SET @EmpRcode = -1;              -- not found or out of scope: every result set comes back empty

    DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10));

    -- 1. employee
    SELECT e.EMP_RCODE, e.EMP_ID, e.EMP_CLIENT_ID, e.EMP_EMPLOYEE_CODE, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_PHONE_NO, e.EMP_ALT_EMAIL, e.EMP_OFFICE_PHONE_NO, e.EMP_ADDRESS_LINE, e.EMP_DATE_OF_BIRTH, e.EMP_NATIONALITY,
           e.EMP_LANGUAGE_ID, e.EMP_PASSENGER_TYPE, e.EMP_DATE_OF_JOINING, e.EMP_PAR,
           e.EMP_DOM_TITLE, e.EMP_DOM_FIRST_NAME, e.EMP_DOM_LAST_NAME, e.EMP_INTL_TITLE, e.EMP_INTL_FIRST_NAME, e.EMP_INTL_LAST_NAME,
           e.EMP_BOOK_TYPE, e.EMP_IS_TRAVEL_ARRANGER, e.EMP_IS_TRAVEL_APPROVER, e.EMP_LOGIN_STATUS,
           e.EMP_MEAL_PREFERENCE, e.EMP_WHEELCHAIR, e.EMP_SEAT_WINDOW_PRIORITY, e.EMP_SEAT_MIDDLE_PRIORITY, e.EMP_SEAT_AISLE_PRIORITY,
           e.EMP_ON_BEHALF_EMAIL, ISNULL(e.EMP_VERSION, 1) AS EMP_VERSION,
           e.EMP_ADDRESS_LANDMARK, e.EMP_ADDRESS_CITY, e.EMP_ADDRESS_STATE, e.EMP_ADDRESS_PIN, e.EMP_ADDRESS_COUNTRY, e.EMP_ADDRESS_TYPE,
           e.EMP_GENDER, e.EMP_EMERGENCY_NAME, e.EMP_EMERGENCY_RELATION, e.EMP_EMERGENCY_PHONE_NO
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode;

    -- 2. hierarchy (level master, LVL_CODE): every level from EMP_LEVEL_DETAILS; rows saved before that column
    --    existed fall back to matching the three fixed columns
    SELECT j.k, j.v
    FROM OPENJSON(CASE WHEN @ClientId IS NOT NULL THEN @Levels END)
         WITH (k VARCHAR(20) '$.levelMasterId', v VARCHAR(20) '$.levelCode') j
    WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL
    UNION ALL
    SELECT DISTINCT l.LVL_LEVEL_MASTER_ID, l.LVL_CODE
    FROM dbo.T_M_LEVEL l
    WHERE @Levels IS NULL AND @ClientId IS NOT NULL AND l.LVL_TENANT_ID = @TenantId AND l.LVL_CLIENT_ID = @ClientId AND l.LVL_IS_DELETED = 0
      AND l.LVL_CODE IN (@Org, @Grade, @Cc);

    -- 3. travel documents (the primary one of a type first, else the newest)
    SELECT d.PDO_DOCUMENT_TYPE, CAST(d.PDO_DOCUMENT_NUMBER AS VARCHAR(512)) AS Number, d.PDO_ISSUING_COUNTRY_ID,
           CAST(NULLIF(d.PDO_EXPIRY_DATE, '99991231') AS DATE) AS ExpiryDate
    FROM dbo.T_M_TRAVELLER_DOCUMENT d
    WHERE d.PDO_TENANT_ID = @TenantId AND d.PDO_TRAVELLER_ID = @Owner AND d.PDO_IS_DELETED = 0
      AND d.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
    ORDER BY d.PDO_IS_PRIMARY DESC, d.PDO_RCODE DESC;

    -- 4. frequent flyer numbers
    SELECT f.FFN_AIRLINE_ID, f.FFN_CODE
    FROM dbo.T_M_FFN f
    WHERE f.FFN_TENANT_ID = @TenantId AND f.FFN_COMPANY_CODE = @ClientId AND f.FFN_USD_CODE = @Owner AND f.FFN_ACTIVE_STATUS = 1
    ORDER BY f.FFN_CREATED_DATE, f.FFN_AIRLINE_ID;

    -- 5. approvers
    SELECT a.APD_PRODUCT, ISNULL(a.APD_SERIAL, 1) AS APD_SERIAL, a.APD_APPROVER, ISNULL(a.APD_TYPE, 'APPROVAL') AS APD_TYPE,
           CASE WHEN a.APD_BEHALF_OF LIKE '%@%' THEN a.APD_BEHALF_OF END AS APD_BEHALF_OF, ISNULL(a.APD_POLICIES, 'ALL') AS APD_POLICIES, a.APD_BOOKING_TYPE
    FROM dbo.T_M_APPROVER_DETAILS a
    WHERE a.APD_TENANT_ID = @TenantId AND a.APD_CLIENT_ID = @ClientId AND a.APD_EMP_CODE = @Code AND a.APD_STATUS = 'A'
      AND a.APD_PRODUCT IN (SELECT tp.TPD_PRODUCT_ID FROM dbo.T_M_TENANT_PRODUCT tp WHERE tp.TPD_TENANT_ID = @TenantId)   -- Employee Creation's products only
    ORDER BY a.APD_PRODUCT, a.APD_SERIAL, a.APD_RCODE;
END
GO

-- ---------------------------------------------------------------- dbo.P_EMP_V1_SAVE

/* ---------------------------------------------------------------------------------------------------------
   Employee Creation keeps to its own products (the tenant's, T_M_TENANT_PRODUCT): P_EMP_V1_SAVE no longer sets the
   Rights & Policies mapping rows of the employee inactive, P_EMP_V1_GET no longer returns them.
   Live TENANT_APP_DEV definitions of 2026-12-18 with only those lines added.
   --------------------------------------------------------------------------------------------------------- */

/* ----------------------------------------------------------------------------------------------------- SAVE (insert / update) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_SAVE
    @TenantId         CHAR(4),
    @UserId           VARCHAR(15),            -- OTA user (scope)
    @ByName           VARCHAR(100),           -- app user written to *_CREATED_BY / *_UPDATED_BY
    @EmpRcode         BIGINT       = NULL,    -- NULL = insert, else the employee to update
    @Version          INT          = NULL,    -- update: EMP_VERSION the form was loaded with (NULL = no check)
    @ClientId         VARCHAR(15)  = NULL,    -- insert only: corporate (read-only afterwards)
    @EmployeeCode     VARCHAR(50)  = NULL,    -- insert only: employee code (read-only afterwards)
    @Title            VARCHAR(10)  = NULL,
    @FirstName        VARCHAR(100) = NULL,
    @LastName         VARCHAR(100) = NULL,
    @Email            VARCHAR(150) = NULL,
    @Phone            VARCHAR(20)  = NULL,    -- "+91 9876543210"
    @AltEmail         VARCHAR(150) = NULL,
    @OfficePhone      VARCHAR(20)  = NULL,
    @Address          VARCHAR(250) = NULL,    -- address line 1 + CHAR(10) + line 2
    @AddressLandmark  VARCHAR(150) = NULL,
    @AddressCity      VARCHAR(100) = NULL,
    @AddressState     VARCHAR(100) = NULL,
    @AddressPin       VARCHAR(20)  = NULL,
    @AddressCountry   VARCHAR(100) = NULL,    -- ISO-2
    @AddressType      VARCHAR(20)  = NULL,    -- HOME | BUSINESS
    @Gender           VARCHAR(10)  = NULL,
    @EmergencyName    VARCHAR(100) = NULL,
    @EmergencyRelation VARCHAR(50) = NULL,
    @EmergencyPhone   VARCHAR(20)  = NULL,    -- "+91 9876543210"
    @DateOfBirth      DATE         = NULL,
    @Nationality      VARCHAR(100) = NULL,
    @Language         VARCHAR(10)  = NULL,
    @PassengerType    VARCHAR(20)  = NULL,
    @DateOfJoining    DATE         = NULL,
    @Par              VARCHAR(50)  = NULL,
    @NcDomTitle       VARCHAR(10)  = NULL,
    @NcDomFirstName   VARCHAR(100) = NULL,
    @NcDomLastName    VARCHAR(100) = NULL,    -- @NcDom* = domestic name
    @NcIntlTitle      VARCHAR(10)  = NULL,    -- international name
    @NcIntlFirstName  VARCHAR(100) = NULL,
    @NcIntlLastName   VARCHAR(100) = NULL,
    @BookType         VARCHAR(50)  = NULL,
    @IsTravelArranger BIT          = 0,
    @IsTravelApprover BIT          = 0,
    @AllowLogin       BIT          = 0,
    @Meal             VARCHAR(50)  = NULL,
    @Wheelchair       BIT          = 0,
    @SeatWindow       INT          = NULL,    -- NULL not chosen, 0 chosen without priority, 1..3 priority
    @SeatMiddle       INT          = NULL,
    @SeatAisle        INT          = NULL,
    @OnBehalfEmail    VARCHAR(150) = NULL,    -- also gets the employee's confirmations and notifications
    @Hierarchy        NVARCHAR(MAX) = NULL,   -- [{"k":"<LVM_ID>","v":"<LVL_CODE>"}]
    @Documents        NVARCHAR(MAX) = NULL,   -- [{"t":"P","n":"<number>","c":"IN","e":"2031-01-31"}]: all documents; stored ones not listed are soft-deleted
    @Ffn              NVARCHAR(MAX) = NULL,   -- [{"a":"<airline>","n":"<number>"}]
    @Approvals        NVARCHAR(MAX) = NULL,   -- all approvers, one entry each, in order (i):
                                              -- [{"i":0,"p":"AIR","ap":"<email>","t":"APPROVAL","s":1,"b":"<behalf of email>","o":"OP,NC","bt":"T,D"}]
    @Result           INT          OUTPUT,    -- 0 ok, 1 not found / no access, 2 changed by someone else, 3 email taken, 4 code taken, 5 invalid hierarchy value
    @NewRcode         BIGINT       OUTPUT,
    @NewEmpId         VARCHAR(50)  OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @Result = NULL, @NewRcode = NULL, @NewEmpId = NULL;

    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NULLIF(@Email, '') IS NULL OR NULLIF(@FirstName, '') IS NULL OR NULLIF(@LastName, '') IS NULL
        THROW 50202, 'First name, last name and email are required.', 1;

    -- travel documents
    DECLARE @NoExpiry DATE = CASE WHEN COLUMNPROPERTY(OBJECT_ID('dbo.T_M_TRAVELLER_DOCUMENT'), 'PDO_EXPIRY_DATE', 'AllowsNull') = 1 THEN NULL ELSE '99991231' END;
    DECLARE @dj TABLE (t VARCHAR(10), n VARCHAR(50), c CHAR(2), e DATE);
    INSERT INTO @dj (t, n, c, e)
    SELECT NULLIF(j.t, ''), NULLIF(j.n, ''), NULLIF(j.c, ''), j.e
    FROM OPENJSON(ISNULL(@Documents, N'[]')) WITH (t VARCHAR(10) '$.t', n VARCHAR(50) '$.n', c CHAR(2) '$.c', e DATE '$.e') j;
    IF EXISTS (SELECT 1 FROM @dj WHERE t IS NULL OR t NOT IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T') OR n IS NULL OR c IS NULL OR (t IN ('P', 'V') AND e IS NULL))
        THROW 50203, 'A travel document needs a known type, its number and issuing country; a passport or visa also needs its expiry date.', 1;
    DECLARE @d TABLE (t VARCHAR(10) NOT NULL, n VARBINARY(512) NOT NULL, c CHAR(2) NOT NULL, e DATE NULL);
    INSERT INTO @d (t, n, c, e) SELECT t, CAST(n AS VARBINARY(512)), c, ISNULL(MAX(e), @NoExpiry) FROM @dj GROUP BY t, CAST(n AS VARBINARY(512)), c;

    DECLARE @Now  DATETIME     = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME);
    DECLARE @Now2 DATETIME2(7) = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME2(7));
    DECLARE @By15 VARCHAR(15)  = LEFT(@ByName, 15);

    -- an update keeps the stored corporate and code, whatever was passed
    IF @EmpRcode IS NOT NULL
    BEGIN
        SELECT @ClientId = NULL, @EmployeeCode = NULL;
        SELECT @ClientId = EMP_CLIENT_ID, @EmployeeCode = EMP_EMPLOYEE_CODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1
        WHERE EMP_RCODE = @EmpRcode AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
    END
    ELSE IF NULLIF(@EmployeeCode, '') IS NULL
        THROW 50204, 'Employee code is required.', 1;

    IF @ClientId IS NULL OR NOT EXISTS (
        SELECT 1 FROM dbo.T_M_CLIENT c
        WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = @ClientId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
    BEGIN
        SET @Result = 1; RETURN;
    END

    -- hierarchy: every chosen value must be one of the corporate's mapped values (same list the screen shows)
    CREATE TABLE #lv (CorporateId VARCHAR(15), LevelMasterId VARCHAR(20), LevelName NVARCHAR(400), DisplayOrder BIGINT, IsCostCenter BIT,
                      ValueId VARCHAR(20), ValueRcode BIGINT, ValueCode NVARCHAR(100), ValueName NVARCHAR(400));
    INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TenantId, @UserId = @UserId, @ClientId = @ClientId;

    DECLARE @h TABLE (k VARCHAR(20) NOT NULL, v VARCHAR(20) NOT NULL);
    INSERT INTO @h (k, v)
    SELECT DISTINCT j.k, j.v FROM OPENJSON(ISNULL(@Hierarchy, N'[]')) WITH (k VARCHAR(20) '$.k', v VARCHAR(20) '$.v') j
    WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL;

    IF EXISTS (SELECT 1 FROM @h h WHERE NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = h.k AND l.ValueCode = h.v))
       OR EXISTS (SELECT 1 FROM @h GROUP BY k HAVING COUNT(*) > 1)          -- one value per level heading
    BEGIN
        SET @Result = 5; RETURN;
    END

    -- every chosen level, however many the corporate has, in the corporate's display order:
    -- [{"levelMasterId":"<LVM_ID>","levelCode":"<LVL_CODE>"}, ...]; NULL when none was chosen
    DECLARE @LevelDetails NVARCHAR(4000) = (
        SELECT h.k AS levelMasterId, h.v AS levelCode
        FROM @h h JOIN (SELECT LevelMasterId, MIN(DisplayOrder) AS d FROM #lv GROUP BY LevelMasterId) m ON m.LevelMasterId = h.k
        ORDER BY m.d, h.k
        FOR JSON PATH);

    DECLARE @CostCenter VARCHAR(50), @OrgUnit VARCHAR(50), @Grade VARCHAR(50);
    WITH m AS (SELECT LevelMasterId, MIN(DisplayOrder) AS d, MAX(CAST(IsCostCenter AS INT)) AS cc FROM #lv GROUP BY LevelMasterId),
         r AS (SELECT LevelMasterId, cc, ROW_NUMBER() OVER (PARTITION BY cc ORDER BY d, LevelMasterId) AS rn FROM m)
    SELECT @CostCenter = MAX(CASE WHEN r.cc = 1 AND r.rn = 1 THEN h.v END),
           @OrgUnit    = MAX(CASE WHEN r.cc = 0 AND r.rn = 1 THEN h.v END),
           @Grade      = MAX(CASE WHEN r.cc = 0 AND r.rn = 2 THEN h.v END)
    FROM @h h JOIN r ON r.LevelMasterId = h.k;

    DECLARE @f TABLE (a VARCHAR(10) NOT NULL, n VARCHAR(50) NOT NULL);
    INSERT INTO @f (a, n)
    SELECT DISTINCT j.a, j.n FROM OPENJSON(ISNULL(@Ffn, N'[]')) WITH (a VARCHAR(10) '$.a', n VARCHAR(50) '$.n') j
    WHERE NULLIF(j.a, '') IS NOT NULL AND NULLIF(j.n, '') IS NOT NULL;

    -- approvers, in the format the Rights & Policies console and the bulk upload use: product AIR / HTL, type APPROVAL / INTIMATION,
    -- serial = level (same level = in parallel), policies ALL or codes, book types as codes
    DECLARE @a TABLE (i INT NOT NULL, p VARCHAR(20) NOT NULL, ap VARCHAR(50) NOT NULL, t VARCHAR(20) NOT NULL, s INT NOT NULL, b VARCHAR(50) NOT NULL, o VARCHAR(500) NOT NULL, bt VARCHAR(50) NOT NULL);
    INSERT INTO @a (i, p, ap, t, s, b, o, bt)
    SELECT MIN(ISNULL(j.i, 0)), j.p, j.ap, ISNULL(NULLIF(j.t, ''), 'APPROVAL'), ISNULL(j.s, 1), ISNULL(j.b, ''), ISNULL(NULLIF(j.o, ''), 'ALL'), ISNULL(j.bt, '')
    FROM OPENJSON(ISNULL(@Approvals, N'[]'))
         WITH (i INT '$.i', p VARCHAR(20) '$.p', ap VARCHAR(50) '$.ap', t VARCHAR(20) '$.t', s INT '$.s', b VARCHAR(50) '$.b', o VARCHAR(500) '$.o', bt VARCHAR(50) '$.bt') j
    WHERE NULLIF(j.p, '') IS NOT NULL AND NULLIF(j.ap, '') IS NOT NULL
    GROUP BY j.p, j.ap, ISNULL(NULLIF(j.t, ''), 'APPROVAL'), ISNULL(j.s, 1), ISNULL(j.b, ''), ISNULL(NULLIF(j.o, ''), 'ALL'), ISNULL(j.bt, '');
    IF EXISTS (SELECT 1 FROM @a WHERE t NOT IN ('APPROVAL', 'INTIMATION'))
        THROW 50205, 'Approver type must be APPROVAL or INTIMATION.', 1;

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpV1;

        -- uniqueness (no unique index exists on these columns, so it is checked here under a range lock)
        IF EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
                   WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_EMAIL = @Email
                     AND (@EmpRcode IS NULL OR EMP_RCODE <> @EmpRcode))
        BEGIN
            SET @Result = 3; GOTO Undo;
        END
        IF @EmpRcode IS NULL AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
                   WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_CLIENT_ID = @ClientId AND EMP_EMPLOYEE_CODE = @EmployeeCode)
        BEGIN
            SET @Result = 4; GOTO Undo;
        END

        IF @EmpRcode IS NOT NULL
        BEGIN
            DECLARE @Current INT;
            SELECT @Current = ISNULL(EMP_VERSION, 1) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
            WHERE EMP_RCODE = @EmpRcode AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
            IF @Current IS NULL BEGIN SET @Result = 1; GOTO Undo; END
            IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END

            UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1
            SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END,
                EMP_TITLE = @Title, EMP_FIRST_NAME = @FirstName, EMP_LAST_NAME = @LastName, EMP_EMAIL = @Email, EMP_PHONE_NO = @Phone,
                EMP_ORG_UNIT_ID = @OrgUnit, EMP_GRADE_ID = @Grade, EMP_DEFAULT_COST_CENTER_ID = @CostCenter,
                EMP_LEVEL_DETAILS = @LevelDetails,
                EMP_IS_TRAVEL_ARRANGER = @IsTravelArranger,
                EMP_LANGUAGE_ID = @Language, EMP_BOOK_TYPE = @BookType, EMP_DATE_OF_BIRTH = @DateOfBirth, EMP_NATIONALITY = @Nationality,
                EMP_ALT_EMAIL = @AltEmail, EMP_OFFICE_PHONE_NO = @OfficePhone, EMP_ADDRESS_LINE = @Address,
                EMP_ADDRESS_LANDMARK = @AddressLandmark, EMP_ADDRESS_CITY = @AddressCity, EMP_ADDRESS_STATE = @AddressState,
                EMP_ADDRESS_PIN = @AddressPin, EMP_ADDRESS_COUNTRY = @AddressCountry, EMP_ADDRESS_TYPE = @AddressType,
                EMP_GENDER = @Gender, EMP_EMERGENCY_NAME = @EmergencyName, EMP_EMERGENCY_RELATION = @EmergencyRelation, EMP_EMERGENCY_PHONE_NO = @EmergencyPhone,
                EMP_DATE_OF_JOINING = @DateOfJoining, EMP_PAR = @Par,
                EMP_DOM_TITLE = @NcDomTitle, EMP_DOM_FIRST_NAME = @NcDomFirstName, EMP_DOM_LAST_NAME = @NcDomLastName,
                EMP_INTL_TITLE = @NcIntlTitle, EMP_INTL_FIRST_NAME = @NcIntlFirstName, EMP_INTL_LAST_NAME = @NcIntlLastName,
                EMP_PASSENGER_TYPE = @PassengerType, EMP_IS_TRAVEL_APPROVER = @IsTravelApprover,
                EMP_MEAL_PREFERENCE = @Meal, EMP_WHEELCHAIR = CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                EMP_SEAT_WINDOW_PRIORITY = @SeatWindow, EMP_SEAT_MIDDLE_PRIORITY = @SeatMiddle, EMP_SEAT_AISLE_PRIORITY = @SeatAisle,
                EMP_ON_BEHALF_EMAIL = @OnBehalfEmail,
                EMP_UPDATED_BY = @ByName, EMP_UPDATED_DATE = @Now, EMP_VERSION = @Current + 1
            WHERE EMP_RCODE = @EmpRcode;
        END
        ELSE
        BEGIN
            DECLARE @EmpId VARCHAR(15);
            EXEC dbo.P_UPDATE_NEXT_REFERENCE_CODE @TenantCode = @TenantId, @EntityType = 'E', @Code = @EmpId OUTPUT;

            INSERT INTO dbo.T_M_EMPLOYEE_DETAILS_V1
                (EMP_TENANT_ID, EMP_ID, EMP_CLIENT_ID, EMP_USERNAME, EMP_LOGIN_STATUS, EMP_SECURITY_STAMP,
                 EMP_TITLE, EMP_FIRST_NAME, EMP_LAST_NAME, EMP_EMAIL, EMP_PHONE_NO, EMP_EMPLOYEE_CODE,
                 EMP_ORG_UNIT_ID, EMP_GRADE_ID, EMP_DEFAULT_COST_CENTER_ID, EMP_IS_TRAVEL_ARRANGER, EMP_STATUS,
                 EMP_CREATED_BY, EMP_CREATED_DATE, EMP_IS_DELETED, EMP_VERSION, EMP_LANGUAGE_ID, EMP_BOOK_TYPE,
                 EMP_DATE_OF_BIRTH, EMP_NATIONALITY, EMP_ALT_EMAIL, EMP_OFFICE_PHONE_NO, EMP_ADDRESS_LINE,
                 EMP_DATE_OF_JOINING, EMP_PAR, EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME,
                 EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER, EMP_MEAL_PREFERENCE, EMP_WHEELCHAIR,
                 EMP_SEAT_WINDOW_PRIORITY, EMP_SEAT_MIDDLE_PRIORITY, EMP_SEAT_AISLE_PRIORITY,
                 EMP_ADDRESS_LANDMARK, EMP_ADDRESS_CITY, EMP_ADDRESS_STATE, EMP_ADDRESS_PIN, EMP_ADDRESS_COUNTRY, EMP_ADDRESS_TYPE,
                 EMP_GENDER, EMP_EMERGENCY_NAME, EMP_EMERGENCY_RELATION, EMP_EMERGENCY_PHONE_NO, EMP_LEVEL_DETAILS,
                 EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME, EMP_ON_BEHALF_EMAIL)
            VALUES
                (@TenantId, @EmpId, @ClientId, @Email, CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END, CONVERT(VARCHAR(36), NEWID()),
                 @Title, @FirstName, @LastName, @Email, @Phone, @EmployeeCode,
                 @OrgUnit, @Grade, @CostCenter, @IsTravelArranger, 'A',
                 @ByName, @Now, 0, 1, @Language, @BookType,
                 @DateOfBirth, @Nationality, @AltEmail, @OfficePhone, @Address,
                 @DateOfJoining, @Par, @NcDomTitle, @NcDomFirstName, @NcDomLastName,
                 @PassengerType, @IsTravelApprover, @Meal, CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                 @SeatWindow, @SeatMiddle, @SeatAisle,
                 @AddressLandmark, @AddressCity, @AddressState, @AddressPin, @AddressCountry, @AddressType,
                 @Gender, @EmergencyName, @EmergencyRelation, @EmergencyPhone, @LevelDetails,
                 @NcIntlTitle, @NcIntlFirstName, @NcIntlLastName, @OnBehalfEmail);

            SET @EmpRcode = CAST(SCOPE_IDENTITY() AS BIGINT);
            SET @NewEmpId = @EmpId;
        END

        DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10));    -- PDO_TRAVELLER_ID / FFN_USD_CODE

        -- travel documents, matched on type + number + country: removed (or renumbered) ones are soft-deleted,
        -- a changed expiry date is updated, new ones are inserted; unchanged rows are not touched
        UPDATE x SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND x.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
          AND NOT EXISTS (SELECT 1 FROM @d d WHERE d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID);
        UPDATE x SET PDO_EXPIRY_DATE = d.e, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x JOIN @d d ON d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND ISNULL(x.PDO_EXPIRY_DATE, '99991231') <> ISNULL(d.e, '99991231');
        INSERT INTO dbo.T_M_TRAVELLER_DOCUMENT
            (PDO_TENANT_ID, PDO_TRAVELLER_ID, PDO_DOCUMENT_TYPE, PDO_DOCUMENT_NUMBER, PDO_ISSUING_COUNTRY_ID, PDO_EXPIRY_DATE, PDO_IS_PRIMARY, PDO_CREATED_BY)
        SELECT @TenantId, @Owner, d.t, d.n, d.c, d.e, CASE WHEN d.t = 'P' THEN 1 ELSE 0 END, @By15
        FROM @d d
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_TRAVELLER_DOCUMENT x
                          WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
                            AND x.PDO_DOCUMENT_TYPE = d.t AND x.PDO_DOCUMENT_NUMBER = d.n AND x.PDO_ISSUING_COUNTRY_ID = d.c);

        -- frequent flyer numbers: removed ones are deactivated, returning ones reactivated, new ones inserted
        UPDATE x SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_USD_CODE = @Owner AND x.FFN_ACTIVE_STATUS = 1
          AND NOT EXISTS (SELECT 1 FROM @f f WHERE f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE AND x.FFN_COMPANY_CODE = @ClientId);
        UPDATE x SET FFN_ACTIVE_STATUS = 1, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x JOIN @f f ON f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_COMPANY_CODE = @ClientId AND x.FFN_USD_CODE = @Owner AND x.FFN_ACTIVE_STATUS = 0;
        INSERT INTO dbo.T_M_FFN (FFN_TENANT_ID, FFN_COMPANY_CODE, FFN_USD_CODE, FFN_AIRLINE_ID, FFN_CODE, FFN_CREATED_DATE, FFN_ACTIVE_STATUS, FFN_CREATED_BY)
        SELECT @TenantId, @ClientId, @Owner, f.a, f.n, @Now, 1, @ByName
        FROM @f f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_FFN x WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_COMPANY_CODE = @ClientId
                            AND x.FFN_USD_CODE = @Owner AND x.FFN_AIRLINE_ID = f.a AND x.FFN_CODE = f.n);

        -- approvers: unchanged rows are not touched, changed or removed ones are set inactive, new ones are inserted
        -- (APD_BEHALF_OF of some uploaded rows holds 'N' for "nobody": anything that is not an email counts as empty)
        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        FROM dbo.T_M_APPROVER_DETAILS x
        WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @EmployeeCode AND x.APD_STATUS = 'A'
          -- only Employee Creation's products (the tenant's): Rights & Policies mapping rows of this employee are left alone
          AND (x.APD_PRODUCT IN (SELECT tp.TPD_PRODUCT_ID FROM dbo.T_M_TENANT_PRODUCT tp WHERE tp.TPD_TENANT_ID = @TenantId) OR x.APD_PRODUCT IN (SELECT a2.p FROM @a a2))
          AND NOT EXISTS (SELECT 1 FROM @a a WHERE a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''));
        INSERT INTO dbo.T_M_APPROVER_DETAILS
            (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
        SELECT @EmployeeCode, @ClientId, a.p, a.ap, NULLIF(a.b, ''), a.t, a.s, a.o, 'A', @ByName, @Now, NULLIF(a.bt, ''), @TenantId
        FROM @a a
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                          WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @EmployeeCode AND x.APD_STATUS = 'A'
                            AND a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''))
        ORDER BY a.i;

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SELECT @Result = 0, @NewRcode = @EmpRcode;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
        THROW;
    END CATCH

Undo:   -- an expected outcome (duplicate, conflict, not found): undo only this procedure's own work
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
END
GO

-- ---------------------------------------------------------------- dbo.P_EMP_V1_DELETE

/* ----------------------------------------------------------------------------------------------------- DELETE (soft) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_DELETE
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @ByName   VARCHAR(100),
    @EmpRcode BIGINT,
    @Result   INT OUTPUT                 -- 0 deleted, 1 not found / no access
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    DECLARE @Now  DATETIME     = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME);
    DECLARE @Now2 DATETIME2(7) = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME2(7));
    DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10)), @ClientId VARCHAR(50), @Code VARCHAR(50);
    SET @Result = 1;

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpV1;
        SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_EMPLOYEE_CODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e WITH (UPDLOCK, HOLDLOCK)
        WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
        IF @ClientId IS NULL GOTO Undo;

        UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1
        SET EMP_IS_DELETED = 1, EMP_STATUS = 'D', EMP_LOGIN_STATUS = 'I', EMP_DELETED_BY = @ByName, EMP_DELETED_DATE = @Now,
            EMP_UPDATED_BY = @ByName, EMP_UPDATED_DATE = @Now, EMP_VERSION = ISNULL(EMP_VERSION, 1) + 1
        WHERE EMP_RCODE = @EmpRcode;

        UPDATE dbo.T_M_TRAVELLER_DOCUMENT SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = LEFT(@ByName, 15), PDO_UPDATED_DATE = @Now2
        WHERE PDO_TENANT_ID = @TenantId AND PDO_TRAVELLER_ID = @Owner AND PDO_IS_DELETED = 0;
        UPDATE dbo.T_M_FFN SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_BY = @ByName, FFN_UPDATED_DATE = @Now
        WHERE FFN_TENANT_ID = @TenantId AND FFN_COMPANY_CODE = @ClientId AND FFN_USD_CODE = @Owner AND FFN_ACTIVE_STATUS = 1;
        UPDATE dbo.T_M_APPROVER_DETAILS SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        WHERE APD_TENANT_ID = @TenantId AND APD_CLIENT_ID = @ClientId AND APD_EMP_CODE = @Code AND APD_STATUS = 'A';

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SET @Result = 0;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
        THROW;
    END CATCH

Undo:   -- an expected outcome (duplicate, conflict, not found): undo only this procedure's own work
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
END
GO

-- ---------------------------------------------------------------- dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS
CREATE OR ALTER PROCEDURE dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS
    @BATCH_ID  varchar(80),
    @TENANT_ID char(4),        -- tenant code (AA04); the employee tables hold the same code (Tenant-Id-To-Code.sql, 2026-12-14)
    @CLIENT_ID varchar(15),
    @ACTION_BY varchar(100),   -- app user written to *_CREATED_BY / *_UPDATED_BY
    @USER_ID   varchar(15) = NULL   -- T_M_USERS id for P_FETCH_EMP_CORPORATE_LEVELS (EH, H)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TYPE varchar(5), @UPLOAD_ID uniqueidentifier, @STATUS varchar(12);
    SELECT @TYPE = UPLOAD_TYPE, @UPLOAD_ID = UPLOAD_ID, @STATUS = STATUS FROM dbo.T_EBU_BATCH WHERE BATCH_ID = @BATCH_ID;
    IF @TYPE IS NULL THROW 50001, 'Unknown batch.', 1;
    IF @TYPE NOT IN ('E', 'EH', 'H', 'PW', 'HWA') THROW 50003, 'Unknown upload type.', 1;

    IF @STATUS = 'STAGED'
    BEGIN
        BEGIN TRY
            BEGIN TRAN;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'PROCESSING' WHERE BATCH_ID = @BATCH_ID AND STATUS = 'STAGED';
            IF @@ROWCOUNT = 1
            BEGIN
                SET @TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));
                SET @CLIENT_ID = NULLIF(LTRIM(RTRIM(@CLIENT_ID)), '');
                SET @ACTION_BY = NULLIF(LTRIM(RTRIM(@ACTION_BY)), '');
                SET @USER_ID   = NULLIF(LTRIM(RTRIM(@USER_ID)), '');
                DECLARE @NOW datetime = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS datetime);
                DECLARE @IS_EMP bit = IIF(@TYPE IN ('E', 'EH'), 1, 0),
                        @HAS_LEVELS bit = IIF(@TYPE IN ('EH', 'H'), 1, 0),
                        @HAS_APPROVERS bit = IIF(@TYPE IN ('E', 'EH', 'PW', 'HWA'), 1, 0);
                DECLARE @BATCH_ERROR nvarchar(400) =
                    CASE WHEN @TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WHERE TNT_ID = @TENANT_ID AND TNT_IS_DELETED = 0)
                              THEN N'Please choose a valid tenant.'
                         WHEN @CLIENT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @CLIENT_ID
                              AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'Please choose an active corporate of this tenant.'
                         WHEN @ACTION_BY IS NULL THEN N'The uploading user is not configured.'
                         WHEN @HAS_LEVELS = 1 AND @USER_ID IS NULL THEN N'The hierarchy user is not configured.' END;

                IF @BATCH_ERROR IS NOT NULL
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @BATCH_ERROR WHERE BATCH_ID = @BATCH_ID;
                ELSE
                BEGIN
                    /* 1. Normalise (trim; blank = NULL; email without spaces; product codes upper) */
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET
                        EMP_TITLE = NULLIF(LTRIM(RTRIM(EMP_TITLE)), N''), EMP_FIRST_NAME = NULLIF(LTRIM(RTRIM(EMP_FIRST_NAME)), N''),
                        EMP_LAST_NAME = NULLIF(LTRIM(RTRIM(EMP_LAST_NAME)), N''), EMP_EMAIL = NULLIF(REPLACE(EMP_EMAIL, N' ', N''), N''),
                        EMP_PHONE_NO = NULLIF(LTRIM(RTRIM(EMP_PHONE_NO)), N''), EMP_EMPLOYEE_CODE = NULLIF(LTRIM(RTRIM(EMP_EMPLOYEE_CODE)), N''),
                        EMP_BOOK_TYPE = NULLIF(LTRIM(RTRIM(EMP_BOOK_TYPE)), N''), EMP_GENDER = NULLIF(LTRIM(RTRIM(EMP_GENDER)), N''),
                        EMP_DATE_OF_BIRTH = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_BIRTH)), N''), EMP_DATE_OF_JOINING = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_JOINING)), N''),
                        EMP_ADDRESS_LINE = NULLIF(LTRIM(RTRIM(EMP_ADDRESS_LINE)), N''), EMP_PASSENGER_TYPE = NULLIF(LTRIM(RTRIM(EMP_PASSENGER_TYPE)), N''),
                        ORG_UNIT_CODE = NULLIF(LTRIM(RTRIM(ORG_UNIT_CODE)), N''), GRADE_CODE = NULLIF(LTRIM(RTRIM(GRADE_CODE)), N''),
                        PRODUCT_IDS = UPPER(NULLIF(REPLACE(PRODUCT_IDS, N' ', N''), N'')),
                        ROW_KEY = NULLIF(LTRIM(RTRIM(ROW_KEY)), N''),
                        LEVEL_DETAILS = NULLIF(LTRIM(RTRIM(LEVEL_DETAILS)), N''), APPROVERS = NULLIF(LTRIM(RTRIM(APPROVERS)), N''),
                        USER_TYPE = UPPER(NULLIF(REPLACE(USER_TYPE, N' ', N''), N''))
                    WHERE BATCH_ID = @BATCH_ID;

                    IF @IS_EMP = 1
                    BEGIN
                        /* 2. Field checks (V1 column sizes; dates dd/MM/yyyy) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN s.EMP_FIRST_NAME IS NULL OR s.EMP_LAST_NAME IS NULL OR s.EMP_EMAIL IS NULL THEN N'First name, last name and email are required.'
                            WHEN s.EMP_EMPLOYEE_CODE IS NULL THEN N'Employee code is required.'
                            WHEN LEN(s.EMP_EMAIL) > 150 OR s.EMP_EMAIL NOT LIKE N'%_@_%._%' THEN N'Invalid Request: Email ID'
                            WHEN LEN(s.EMP_TITLE) > 10 OR LEN(s.EMP_FIRST_NAME) > 100 OR LEN(s.EMP_LAST_NAME) > 100 OR LEN(s.EMP_PHONE_NO) > 20
                                 OR LEN(s.EMP_EMPLOYEE_CODE) > 50 OR LEN(s.EMP_BOOK_TYPE) > 50 OR LEN(s.EMP_GENDER) > 10 OR LEN(s.EMP_ADDRESS_LINE) > 250
                                 OR LEN(s.EMP_PASSENGER_TYPE) > 20 THEN N'Invalid Request: a value exceeds the allowed length'
                            WHEN s.EMP_DATE_OF_BIRTH IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103) IS NULL THEN N'Invalid Request: DOB'
                            WHEN s.EMP_DATE_OF_JOINING IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103) IS NULL THEN N'Invalid Request: DOJ'
                            WHEN EXISTS (SELECT 1 FROM STRING_SPLIT(s.USER_TYPE, N',') u WHERE u.value NOT IN (N'C', N'A', N'F', N'S'))
                                 THEN N'User Type must be C, A, F or S (comma-separated).'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                        /* 3. Duplicate email in this batch: the first occurrence wins */
                        ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMAIL ORDER BY ROW_SEQ) AS RN
                                    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                        UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);

                        /* 4. Email already in the tenant: same corporate → update that employee; another corporate → rejected */
                        UPDATE s SET IS_UPDATE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 1, 0),
                                     EMP_RCODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_RCODE, NULL),
                                     EMP_ID = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_ID, NULL),
                                     PROCESS_STATUS = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 0, 2),
                                     PROCESS_MESSAGE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, NULL, N'Already Email-ID Exists')
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_CLIENT_ID
                                     FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                     WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                     ORDER BY IIF(x.EMP_CLIENT_ID = @CLIENT_ID, 0, 1), x.EMP_RCODE) e
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                        -- Already saved by an earlier batch of this upload.
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                          AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING p JOIN dbo.T_EBU_BATCH b ON b.BATCH_ID = p.BATCH_ID
                                      WHERE p.EMP_RCODE = s.EMP_RCODE AND p.PROCESS_STATUS = 1 AND p.BATCH_ID <> @BATCH_ID AND b.UPLOAD_ID = @UPLOAD_ID) OPTION (RECOMPILE);

                        /* 5. Org unit and grade: active codes of the corporate (or the employee's current code) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        LEFT JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                        CROSS APPLY (SELECT CASE
                            WHEN s.ORG_UNIT_CODE IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT u WHERE u.OUN_TENANT_ID = @TENANT_ID AND u.OUN_CLIENT_ID = @CLIENT_ID
                                 AND u.OUN_CODE = CAST(s.ORG_UNIT_CODE AS varchar(50)) AND u.OUN_IS_DELETED = 0 AND (u.OUN_IS_ACTIVE = 'Y' OR u.OUN_CODE = cur.EMP_ORG_UNIT_ID))
                                 THEN N'Please choose an active org unit of the employee''s client.'
                            WHEN s.GRADE_CODE IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE g WHERE g.EGR_TENANT_ID = @TENANT_ID AND g.EGR_CLIENT_ID = @CLIENT_ID
                                 AND g.EGR_CODE = CAST(s.GRADE_CODE AS varchar(50)) AND g.EGR_IS_DELETED = 0 AND (g.EGR_IS_ACTIVE = 'Y' OR g.EGR_CODE = cur.EMP_GRADE_ID))
                                 THEN N'Please choose an active grade of the employee''s client.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                        /* 6. Employee code unique in the corporate (new employees; an update keeps the stored code, as P_EMP_V1_SAVE) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'This employee code is already used in this client.'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 0
                          AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                      WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_CLIENT_ID = @CLIENT_ID
                                        AND x.EMP_EMPLOYEE_CODE = CAST(s.EMP_EMPLOYEE_CODE AS varchar(50))) OPTION (RECOMPILE);
                        ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMPLOYEE_CODE ORDER BY ROW_SEQ) AS RN
                                    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0)
                        UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'This employee code is already used in this client.' WHERE RN > 1 OPTION (RECOMPILE);

                        /* 7. Products: 3-letter codes active for the tenant (saved to T_M_USER_PRODUCT after the employee rows, v5) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'A chosen product is not active for this tenant.'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL
                          AND EXISTS (SELECT 1 FROM STRING_SPLIT(s.PRODUCT_IDS, N',') x
                                      WHERE x.value <> N'' AND (LEN(x.value) <> 3 OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT_PRODUCT t
                                            WHERE t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_PRODUCT_ID = x.value AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0))) OPTION (RECOMPILE);
                    END
                    ELSE
                    BEGIN
                        /* 2b. H / PW: the employee of the selected corporate, by email. HWA: the corporate's Level Code. */
                        IF @TYPE IN ('H', 'PW')
                        BEGIN
                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: Email ID'
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND (EMP_EMAIL IS NULL OR LEN(EMP_EMAIL) > 150 OR EMP_EMAIL NOT LIKE N'%_@_%._%');

                            UPDATE s SET IS_UPDATE = 1, EMP_RCODE = e.EMP_RCODE, EMP_ID = e.EMP_ID, EMP_EMPLOYEE_CODE = e.EMP_EMPLOYEE_CODE
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            CROSS APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_EMPLOYEE_CODE
                                         FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                         WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_CLIENT_ID = @CLIENT_ID AND x.EMP_IS_DELETED = 0
                                           AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                         ORDER BY x.EMP_RCODE) e
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING
                            SET PROCESS_STATUS = 2, PROCESS_MESSAGE = IIF(EMP_RCODE IS NULL, N'This email is not an employee of the selected corporate.',
                                                                         N'The employee has no employee code.')
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND (EMP_RCODE IS NULL OR (@TYPE = 'PW' AND EMP_EMPLOYEE_CODE IS NULL));
                        END
                        ELSE
                        BEGIN
                            -- v4: exactly one active mapped level must match (no TOP (1)); more than one fails the row as ambiguous.
                            -- v6: the approver key is the level's code (legacy HWA: APD_EMP_CODE = APD_COST_CENTER = Level Code), not LVL_ID.
                            UPDATE s SET IS_UPDATE = IIF(l.N = 1, 1, 0), EMP_ID = IIF(l.N = 1, l.LVL_CODE, NULL),
                                         PROCESS_STATUS = IIF(l.N > 1, 2, s.PROCESS_STATUS),
                                         PROCESS_MESSAGE = IIF(l.N > 1, N'Level Code matches more than one hierarchy of the selected corporate.', s.PROCESS_MESSAGE)
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            CROSS APPLY (SELECT MIN(x.LVL_CODE) AS LVL_CODE, COUNT(DISTINCT x.LVL_ID) AS N FROM dbo.T_M_LEVEL x
                                         WHERE x.LVL_TENANT_ID = @TENANT_ID AND x.LVL_CLIENT_ID = @CLIENT_ID AND x.LVL_CODE = CAST(s.ROW_KEY AS varchar(15))
                                           AND x.LVL_IS_ACTIVE = 'Y' AND x.LVL_IS_DELETED = 0
                                           AND EXISTS (SELECT 1 FROM dbo.T_M_LEVEL_MAPPING p WHERE p.LVP_TENANT_ID = x.LVL_TENANT_ID AND p.LVP_CLIENT_ID = x.LVL_CLIENT_ID
                                                       AND p.LVP_LEVEL_ID = x.LVL_ID AND p.LVP_IS_ACTIVE = 'Y' AND p.LVP_IS_DELETED = 0)
                                           AND EXISTS (SELECT 1 FROM dbo.T_M_HIERARCHY_MASTER m WHERE m.HIR_TENANT_ID = x.LVL_TENANT_ID AND m.HIR_ID = x.LVL_LEVEL_MASTER_ID
                                                       AND m.HIR_IS_ACTIVE = 'Y' AND m.HIR_IS_DELETED = 0)) l
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(s.ROW_KEY) <= 15 OPTION (RECOMPILE);

                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Level Code is not an active hierarchy value of the selected corporate.'
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND EMP_ID IS NULL;

                            -- P_EMP_V1_GET / SAVE / DELETE read approvers by employee code: a level code that is also an employee code of this
                            -- corporate would mix the two, so that level is refused.
                            UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'This Level Code is also an employee code of the corporate; its approvers cannot be kept apart.'
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                              AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_CLIENT_ID = @CLIENT_ID
                                          AND x.EMP_IS_DELETED = 0 AND x.EMP_EMPLOYEE_CODE = s.EMP_ID);
                        END

                        -- Same employee / level twice: the first row wins, in this batch and across the batches of this upload.
                        ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_ID ORDER BY ROW_SEQ) AS RN
                                    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                        UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                          AND EXISTS (SELECT 1 FROM dbo.T_EBU_BATCH b JOIN dbo.T_EBU_EMPLOYEE_STAGING p ON p.BATCH_ID = b.BATCH_ID
                                      WHERE b.UPLOAD_ID = @UPLOAD_ID AND b.BATCH_ID <> @BATCH_ID AND p.EMP_ID = s.EMP_ID AND p.PROCESS_STATUS = 1) OPTION (RECOMPILE);
                    END

                    /* H. Hierarchy values (EH, H): the corporate's active mapped values (P_FETCH_EMP_CORPORATE_LEVELS), one per hierarchy */
                    CREATE TABLE #lv (CorporateId varchar(15), LevelMasterId varchar(20), LevelName nvarchar(400), DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20), ValueRcode bigint, ValueCode nvarchar(100), ValueName nvarchar(400));
                    CREATE TABLE #ord (K varchar(20) NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) NOT NULL, V varchar(20) NOT NULL, IS_NEW bit NOT NULL DEFAULT 0);
                    IF @HAS_LEVELS = 1
                    BEGIN
                        INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TENANT_ID, @UserId = @USER_ID, @ClientId = @CLIENT_ID;
                        INSERT INTO #ord (K, D, CC)
                        SELECT LevelMasterId, MIN(DisplayOrder), CAST(MAX(CAST(IsCostCenter AS int)) AS bit) FROM #lv GROUP BY LevelMasterId;

                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: hierarchy values'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND LEVEL_DETAILS IS NOT NULL AND ISJSON(LEVEL_DETAILS) = 0;

                        INSERT INTO #up (ROW_SEQ, K, V)
                        SELECT s.ROW_SEQ, LTRIM(RTRIM(j.k)), LTRIM(RTRIM(j.v))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') j
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.LEVEL_DETAILS IS NOT NULL
                          AND NULLIF(LTRIM(RTRIM(j.k)), '') IS NOT NULL AND NULLIF(LTRIM(RTRIM(j.v)), '') IS NOT NULL;

                        -- v7: a code that is not yet an active value of one of THIS corporate's hierarchies is a candidate to be created.
                        UPDATE u SET IS_NEW = 1 FROM #up u
                        WHERE EXISTS (SELECT 1 FROM #ord o WHERE o.K = u.K)
                          AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V);

                        CREATE TABLE #nv (K varchar(20) NOT NULL, V varchar(20) NOT NULL, MSG nvarchar(400) NULL, PRIMARY KEY (K, V));
                        INSERT INTO #nv (K, V, MSG)
                        SELECT x.K, x.V, CASE
                            WHEN LEN(x.V) > 15 OR x.V LIKE N'%[^A-Za-z0-9._-]%'
                                 THEN N'Hierarchy code ''' + x.V + N''' cannot be created: use up to 15 letters, digits, ''.'', ''_'' or ''-''.'
                            WHEN EXISTS (SELECT 1 FROM dbo.T_M_LEVEL e WHERE e.LVL_TENANT_ID = @TENANT_ID AND e.LVL_CLIENT_ID = @CLIENT_ID
                                         AND e.LVL_CODE = x.V AND e.LVL_IS_DELETED = 0)
                                 THEN N'Hierarchy code ''' + x.V + N''' already exists in this corporate, but not as an active value of that hierarchy.'
                            WHEN EXISTS (SELECT 1 FROM #up y WHERE y.IS_NEW = 1 AND y.V = x.V AND y.K <> x.K)
                                 THEN N'Hierarchy code ''' + x.V + N''' is used for more than one hierarchy in this upload.'
                            WHEN EXISTS (SELECT 1 FROM dbo.T_M_LEVEL e WHERE e.LVL_TENANT_ID = @TENANT_ID AND e.LVL_CLIENT_ID = @CLIENT_ID
                                         AND e.LVL_LEVEL_MASTER_ID = x.K AND e.LVL_NAME = x.V AND e.LVL_IS_DELETED = 0)
                                 THEN N'''' + x.V + N''' is the name of an existing value of that hierarchy: enter its code, not its name.'
                            END
                        FROM (SELECT DISTINCT K, V FROM #up WHERE IS_NEW = 1) x;

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ GROUP BY u.K HAVING COUNT(DISTINCT u.V) > 1)
                                 THEN N'Only one value per hierarchy is allowed.'
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 0
                                         AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V))
                                 THEN N'Hierarchy code ''' + (SELECT TOP (1) u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 0
                                                                AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V) ORDER BY u.K)
                                      + N''' belongs to a hierarchy that is not an active hierarchy of the selected corporate.'
                            WHEN EXISTS (SELECT 1 FROM #up u JOIN #nv n ON n.K = u.K AND n.V = u.V WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 1 AND n.MSG IS NOT NULL)
                                 THEN (SELECT TOP (1) n.MSG FROM #up u JOIN #nv n ON n.K = u.K AND n.V = u.V
                                       WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 1 AND n.MSG IS NOT NULL ORDER BY u.K)
                            WHEN @TYPE = 'H' AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ)
                                 THEN N'No hierarchy values to update.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* A. Approvers (E, EH, PW, HWA): one row per product and level; product from the approver block (PW, HWA) or the
                          employee's Products (E, EH). */
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) NULL,
                                      BEHALF_OF nvarchar(200) NULL, APD_TYPE nvarchar(50) NULL, POLICIES nvarchar(1000) NULL, BOOKING_TYPE nvarchar(100) NULL,
                                      PRODUCT_OK bit NOT NULL DEFAULT 0, APPROVER_OK bit NOT NULL DEFAULT 0, IN_BATCH bit NOT NULL DEFAULT 0);
                    IF @HAS_APPROVERS = 1
                    BEGIN
                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: approver details'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND APPROVERS IS NOT NULL AND ISJSON(APPROVERS) = 0;

                        INSERT INTO #ap (ROW_SEQ, PRODUCT, SERIAL, APPROVER, BEHALF_OF, APD_TYPE, POLICIES, BOOKING_TYPE)
                        SELECT DISTINCT s.ROW_SEQ, UPPER(LTRIM(RTRIM(p.value))), a.LVL, NULLIF(REPLACE(a.APPROVER, N' ', N''), N''),
                               NULLIF(LTRIM(RTRIM(a.BEHALF_OF)), N''),
                               CASE UPPER(LTRIM(RTRIM(ISNULL(a.APD_TYPE, N'')))) WHEN N'' THEN N'APPROVAL' WHEN N'A' THEN N'APPROVAL'
                                    WHEN N'I' THEN N'INTIMATION' ELSE UPPER(LTRIM(RTRIM(a.APD_TYPE))) END,
                               NULLIF(LTRIM(RTRIM(a.POLICIES)), N''),
                               IIF(@IS_EMP = 1, s.EMP_BOOK_TYPE, NULLIF(LTRIM(RTRIM(a.BOOKING_TYPE)), N''))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.APPROVERS) WITH (PRODUCT nvarchar(200) '$.APD_PRODUCT', APPROVER nvarchar(200) '$.APD_APPROVER',
                                    LVL int '$.APD_LEVEL', BEHALF_OF nvarchar(200) '$.APD_BEHALF_OF', APD_TYPE nvarchar(50) '$.APD_TYPE',
                                    POLICIES nvarchar(1000) '$.APD_POLICIES', BOOKING_TYPE nvarchar(100) '$.APD_BOOKING_TYPE') a
                        CROSS APPLY STRING_SPLIT(REPLACE(IIF(@IS_EMP = 1, s.PRODUCT_IDS, a.PRODUCT), N' ', N''), N',') p
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.APPROVERS IS NOT NULL AND ISJSON(s.APPROVERS) = 1
                          AND p.value <> N'' AND NULLIF(LTRIM(RTRIM(a.APPROVER)), N'') IS NOT NULL;

                        -- Set-based lookups (one join each, not one per row): active product of the tenant; active employee of the tenant
                        -- (or, for E / EH, a valid new employee of this batch).
                        UPDATE a SET PRODUCT_OK = 1 FROM #ap a
                        WHERE LEN(a.PRODUCT) <= 20 AND EXISTS (SELECT 1 FROM dbo.T_M_PRODUCT pr JOIN dbo.T_M_TENANT_PRODUCT t ON t.TPD_PRODUCT_ID = pr.PRD_ID
                                     WHERE pr.PRD_ID = CAST(a.PRODUCT AS varchar(20)) AND pr.PRD_IS_ACTIVE = 'Y' AND pr.PRD_IS_DELETED = 0
                                       AND t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0);
                        UPDATE a SET APPROVER_OK = 1 FROM #ap a
                        WHERE LEN(a.APPROVER) <= 50
                          AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0
                                      AND x.EMP_STATUS = 'A' AND x.EMP_EMAIL = CAST(a.APPROVER AS varchar(150))) OPTION (RECOMPILE);
                        -- v3: an approver that is only a new employee of this batch is marked, and re-checked before the writes.
                        IF @IS_EMP = 1
                            UPDATE a SET APPROVER_OK = 1, IN_BATCH = 1 FROM #ap a
                            WHERE a.APPROVER_OK = 0 AND LEN(a.APPROVER) <= 50
                              AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING n WHERE n.BATCH_ID = @BATCH_ID
                                          AND n.PROCESS_STATUS = 0 AND n.EMP_EMAIL = a.APPROVER) OPTION (RECOMPILE);

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN @IS_EMP = 1 AND s.PRODUCT_IDS IS NULL AND EXISTS (SELECT 1 FROM OPENJSON(s.APPROVERS) WITH (a nvarchar(200) '$.APD_APPROVER') j
                                                                                    WHERE NULLIF(LTRIM(RTRIM(j.a)), N'') IS NOT NULL)
                                 THEN N'Products are required to save the approvers.'
                            WHEN @TYPE IN ('PW', 'HWA') AND NOT EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ)
                                 THEN N'No product approvers to save.'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (a.SERIAL IS NULL OR a.SERIAL NOT BETWEEN 1 AND 3))
                                 THEN N'Invalid Request: approver level'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%'))
                                 THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ
                                                          AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%')) + N''' is not a valid email (max 50 characters).'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                 THEN N'Product ''' + (SELECT TOP (1) a.PRODUCT FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                      + N''' is not an active product of this tenant.'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.BEHALF_OF) > 50 OR LEN(a.APD_TYPE) > 20
                                         OR LEN(a.POLICIES) > 500 OR LEN(a.BOOKING_TYPE) > 50))
                                 THEN N'Invalid Request: an approver value exceeds the allowed length'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APD_TYPE NOT IN (N'APPROVAL', N'INTIMATION'))
                                 THEN N'Approval Type must be A or I.'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                 THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                      + N''' is not an active employee of this tenant.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* 8. EMP_ID for new employees (E, EH): one atomic UPDATE reserves the range (P_UPDATE_NEXT_REFERENCE_CODE format) */
                    DECLARE @N int = (SELECT COUNT(*) FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0 AND @IS_EMP = 1);
                    IF @N > 0
                    BEGIN
                        DECLARE @NEXT int, @PREFIX varchar(10), @WIDTH tinyint, @SEQ_NOW datetime2(7) = dbo.F_GETMARKETDATE(@TENANT_ID, NULL);
                        UPDATE dbo.T_M_REFERENCE_SEQUENCE
                           SET @NEXT = RSQ_CURRENT_VALUE = RSQ_CURRENT_VALUE + @N, @PREFIX = RSQ_PREFIX, @WIDTH = RSQ_WIDTH, RSQ_UPDATED_DATE = @SEQ_NOW
                         WHERE RSQ_TENANT_ID = @TENANT_ID AND RSQ_ENTITY_TYPE = 'E';
                        IF @NEXT IS NULL OR @NEXT >= POWER(10, @WIDTH)
                        BEGIN
                            IF @NEXT IS NOT NULL UPDATE dbo.T_M_REFERENCE_SEQUENCE SET RSQ_CURRENT_VALUE = RSQ_CURRENT_VALUE - @N
                                                 WHERE RSQ_TENANT_ID = @TENANT_ID AND RSQ_ENTITY_TYPE = 'E';
                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2,
                                PROCESS_MESSAGE = IIF(@NEXT IS NULL, N'Employee codes are not set up for this tenant yet (T_M_REFERENCE_SEQUENCE, entity E).',
                                                                     N'Reference sequence exhausted.')
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0;
                        END
                        ELSE
                        BEGIN
                            WITH n AS (SELECT EMP_ID, ROW_NUMBER() OVER (ORDER BY ROW_SEQ) AS RN
                                       FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0)
                            UPDATE n SET EMP_ID = @PREFIX + RIGHT(REPLICATE('0', @WIDTH) + CAST(@NEXT - @N + RN AS varchar(10)), @WIDTH) OPTION (RECOMPILE);
                        END
                    END

                    /* 9. Writes. The hierarchy JSON of a row = the stored values merged with the uploaded ones, in the corporate's order;
                          the cost center = the uploaded value of the first cost-center hierarchy, else unchanged. */
                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) NULL, COST_CENTER varchar(50) NULL);
                    IF @HAS_LEVELS = 1
                        INSERT INTO #lvl (ROW_SEQ, LEVELS, COST_CENTER)
                        SELECT s.ROW_SEQ,
                               (SELECT m.K AS levelMasterId, m.V AS levelCode
                                FROM (SELECT u.K, u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                      UNION ALL
                                      SELECT x.k, x.v FROM OPENJSON(cur.EMP_LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') x
                                      WHERE x.k IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.K = x.k)) m
                                LEFT JOIN #ord o ON o.K = m.K
                                ORDER BY ISNULL(o.D, 2147483647), m.K FOR JSON PATH),
                               (SELECT TOP (1) u.V FROM #up u JOIN #ord o ON o.K = u.K AND o.CC = 1 WHERE u.ROW_SEQ = s.ROW_SEQ ORDER BY o.D, u.K)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        LEFT JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE AND s.IS_UPDATE = 1
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ);

                    -- EMP_LEVEL_DETAILS is nvarchar(4000): a longer merged list fails its row instead of the whole batch.
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Too many hierarchy values for one employee (EMP_LEVEL_DETAILS holds 4000 characters).'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(l.LEVELS) > 4000;

                    -- v3: every row check is done now. A row whose approver is a new employee of this batch that failed afterwards (an
                    -- approver check above, employee codes, hierarchy length) fails too; repeated until no more rows fail (chains).
                    IF @IS_EMP = 1 AND EXISTS (SELECT 1 FROM #ap WHERE IN_BATCH = 1)
                        WHILE 1 = 1
                        BEGIN
                            UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Approver ''' + f.APPROVER + N''' is a new employee of this upload that was not saved.'
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            CROSS APPLY (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.IN_BATCH = 1
                                           AND NOT EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING n WHERE n.BATCH_ID = @BATCH_ID
                                                           AND n.PROCESS_STATUS = 0 AND n.EMP_EMAIL = a.APPROVER)) f
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;
                            IF @@ROWCOUNT = 0 BREAK;
                        END

                    /* v7. New hierarchy values (EH, H), in this transaction, for the rows that are still valid. */
                    CREATE TABLE #cand (K varchar(20) NOT NULL, V varchar(20) NOT NULL, PRIMARY KEY (K, V));
                    CREATE TABLE #made (K varchar(20) NOT NULL, V varchar(20) NOT NULL, LVL_ID varchar(10) NOT NULL, PRIMARY KEY (K, V));
                    CREATE TABLE #hchg (EMP_RCODE bigint NOT NULL PRIMARY KEY);
                    CREATE TABLE #apchg (EMP_CODE varchar(50) NOT NULL);
                    IF @HAS_LEVELS = 1
                    BEGIN
                        INSERT INTO #cand (K, V)
                        SELECT DISTINCT u.K, u.V FROM #up u
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.BATCH_ID = @BATCH_ID AND s.ROW_SEQ = u.ROW_SEQ AND s.PROCESS_STATUS = 0
                        WHERE u.IS_NEW = 1;
                        IF EXISTS (SELECT 1 FROM #cand)
                        BEGIN
                            -- Concurrent uploads of one corporate take turns here (released at COMMIT / ROLLBACK).
                            DECLARE @LVLOCK nvarchar(255) = N'EBU_LEVELS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LVLOCKED int;
                            EXEC @LVLOCKED = sys.sp_getapplock @Resource = @LVLOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                            IF @LVLOCKED < 0 THROW 50005, 'Another upload is creating hierarchy values for this corporate. Resend the same batch.', 1;
                            -- Re-checked under the lock: a code taken by another upload since the row checks fails the batch, never a duplicate.
                            IF EXISTS (SELECT 1 FROM #cand c JOIN dbo.T_M_LEVEL e ON e.LVL_TENANT_ID = @TENANT_ID AND e.LVL_CLIENT_ID = @CLIENT_ID
                                                                              AND e.LVL_CODE = c.V AND e.LVL_IS_DELETED = 0)
                                THROW 50005, 'A hierarchy code of this upload was created by another upload meanwhile. Resend the same batch.', 1;

                            INSERT INTO dbo.T_M_LEVEL (LVL_TENANT_ID, LVL_ID, LVL_CLIENT_ID, LVL_LEVEL_MASTER_ID, LVL_CODE, LVL_NAME, LVL_DISPLAY_NAME, LVL_LEVEL_NO,
                                                       LVL_GROUP_ID, LVL_GROUPING_NAME, LVL_CREATED_BY)
                            OUTPUT inserted.LVL_LEVEL_MASTER_ID, inserted.LVL_CODE, inserted.LVL_ID INTO #made (K, V, LVL_ID)
                            SELECT @TENANT_ID, dbo.F_ROW_ID(@TENANT_ID, NEXT VALUE FOR dbo.SEQ_LVL OVER (ORDER BY c.K, c.V)), @CLIENT_ID, c.K, c.V, c.V,
                                   m.HIR_NAME, pos.LEVEL_NO, cl.CLI_CLIENT_GROUP_ID, m.HIR_GROUP_NAME, LEFT(@ACTION_BY, 15)
                            FROM #cand c
                            JOIN dbo.T_M_HIERARCHY_MASTER m ON m.HIR_TENANT_ID = @TENANT_ID AND m.HIR_ID = c.K
                            JOIN dbo.T_M_CLIENT cl ON cl.CLI_TENANT_ID = @TENANT_ID AND cl.CLI_ID = @CLIENT_ID
                            OUTER APPLY (SELECT MIN(e.LVL_LEVEL_NO) AS LEVEL_NO FROM dbo.T_M_LEVEL e WHERE e.LVL_TENANT_ID = @TENANT_ID
                                         AND e.LVL_CLIENT_ID = @CLIENT_ID AND e.LVL_LEVEL_MASTER_ID = c.K AND e.LVL_IS_DELETED = 0) pos;

                            -- LVP_VALUE = the new level's LVL_LEVEL_NO (the hierarchy's order number): the two are always the same
                            INSERT INTO dbo.T_M_LEVEL_MAPPING (LVP_TENANT_ID, LVP_CLIENT_ID, LVP_LEVEL_ID, LVP_LEVEL_MASTER_ID, LVP_GROUP_CODE, LVP_VALUE, LVP_IS_COST_CENTER,
                                                               LVP_IS_REPORT_FILTER, LVP_IS_ACTIVE, LVP_CREATED_BY)
                            SELECT @TENANT_ID, @CLIENT_ID, d.LVL_ID, d.K, cl.CLI_CLIENT_GROUP_ID, lv.LVL_LEVEL_NO, ISNULL(f.CC, 'N'), ISNULL(f.RF, 'N'), ISNULL(f.ACT, 'Y'), LEFT(@ACTION_BY, 15)
                            FROM #made d
                            JOIN dbo.T_M_LEVEL lv ON lv.LVL_TENANT_ID = @TENANT_ID AND lv.LVL_ID = d.LVL_ID
                            JOIN dbo.T_M_CLIENT cl ON cl.CLI_TENANT_ID = @TENANT_ID AND cl.CLI_ID = @CLIENT_ID
                            OUTER APPLY (SELECT MAX(p.LVP_IS_COST_CENTER) AS CC, MAX(p.LVP_IS_REPORT_FILTER) AS RF, MAX(p.LVP_IS_ACTIVE) AS ACT
                                         FROM dbo.T_M_LEVEL_MAPPING p WHERE p.LVP_TENANT_ID = @TENANT_ID AND p.LVP_CLIENT_ID = @CLIENT_ID
                                           AND p.LVP_LEVEL_MASTER_ID = d.K AND p.LVP_IS_DELETED = 0) f;

                            IF (SELECT COUNT(*) FROM #made) <> (SELECT COUNT(*) FROM #cand)
                               OR (SELECT COUNT(*) FROM dbo.T_M_LEVEL_MAPPING p JOIN #made d ON d.LVL_ID = p.LVP_LEVEL_ID
                                   WHERE p.LVP_TENANT_ID = @TENANT_ID AND p.LVP_CLIENT_ID = @CLIENT_ID AND p.LVP_IS_DELETED = 0) <> (SELECT COUNT(*) FROM #cand)
                                THROW 50006, 'The hierarchy values and their mapping rows could not all be created.', 1;
                        END
                    END

                    IF @IS_EMP = 1
                    BEGIN
                        CREATE TABLE #NEW (EMP_ID varchar(50) NOT NULL PRIMARY KEY, EMP_RCODE bigint NOT NULL);
                        INSERT dbo.T_M_EMPLOYEE_DETAILS_V1 (EMP_TENANT_ID, EMP_ID, EMP_CLIENT_ID, EMP_USERNAME, EMP_LOGIN_STATUS, EMP_SECURITY_STAMP,
                            EMP_TITLE, EMP_FIRST_NAME, EMP_LAST_NAME, EMP_EMAIL, EMP_PHONE_NO, EMP_EMPLOYEE_CODE, EMP_ORG_UNIT_ID, EMP_GRADE_ID,
                            EMP_IS_TRAVEL_ARRANGER, EMP_STATUS, EMP_CREATED_BY, EMP_CREATED_DATE, EMP_IS_DELETED, EMP_VERSION, EMP_BOOK_TYPE,
                            EMP_GENDER, EMP_DATE_OF_BIRTH, EMP_DATE_OF_JOINING, EMP_ADDRESS_LINE, EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER,
                            EMP_WHEELCHAIR, EMP_LEVEL_DETAILS, EMP_DEFAULT_COST_CENTER_ID)
                        OUTPUT inserted.EMP_ID, inserted.EMP_RCODE INTO #NEW (EMP_ID, EMP_RCODE)
                        SELECT @TENANT_ID, s.EMP_ID, @CLIENT_ID, s.EMP_EMAIL, 'I', CONVERT(varchar(36), NEWID()),
                            s.EMP_TITLE, s.EMP_FIRST_NAME, s.EMP_LAST_NAME, s.EMP_EMAIL, s.EMP_PHONE_NO, s.EMP_EMPLOYEE_CODE, s.ORG_UNIT_CODE, s.GRADE_CODE,
                            IIF(N',' + s.USER_TYPE + N',' LIKE N'%,C,%', 1, 0), 'A', @ACTION_BY, @NOW, 0, 1, s.EMP_BOOK_TYPE,
                            s.EMP_GENDER, TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103), TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103), s.EMP_ADDRESS_LINE,
                            s.EMP_PASSENGER_TYPE, IIF(N',' + s.USER_TYPE + N',' LIKE N'%,A,%', 1, 0), 'N', l.LEVELS, l.COST_CENTER
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        LEFT JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 0
                        ORDER BY s.ROW_SEQ OPTION (RECOMPILE);

                        UPDATE s SET EMP_RCODE = n.EMP_RCODE
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #NEW n ON n.EMP_ID = s.EMP_ID
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 0;

                        -- Same-corporate update: uploaded fields only; a blank optional cell keeps the stored value. Client, code and username never change.
                        UPDATE e SET EMP_TITLE = ISNULL(s.EMP_TITLE, e.EMP_TITLE), EMP_FIRST_NAME = s.EMP_FIRST_NAME, EMP_LAST_NAME = s.EMP_LAST_NAME,
                            EMP_PHONE_NO = ISNULL(s.EMP_PHONE_NO, e.EMP_PHONE_NO), EMP_ORG_UNIT_ID = s.ORG_UNIT_CODE, EMP_GRADE_ID = s.GRADE_CODE,
                            EMP_BOOK_TYPE = ISNULL(s.EMP_BOOK_TYPE, e.EMP_BOOK_TYPE), EMP_GENDER = ISNULL(s.EMP_GENDER, e.EMP_GENDER),
                            EMP_DATE_OF_BIRTH = ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103), e.EMP_DATE_OF_BIRTH),
                            EMP_DATE_OF_JOINING = ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103), e.EMP_DATE_OF_JOINING),
                            EMP_ADDRESS_LINE = ISNULL(s.EMP_ADDRESS_LINE, e.EMP_ADDRESS_LINE),
                            EMP_PASSENGER_TYPE = ISNULL(s.EMP_PASSENGER_TYPE, e.EMP_PASSENGER_TYPE),
                            -- User Type with C or A: both flags set exactly as uploaded. Blank, or only F / S (not saved): the stored flags are kept (v3).
                            EMP_IS_TRAVEL_ARRANGER = IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,C,%', 1, 0), e.EMP_IS_TRAVEL_ARRANGER),
                            EMP_IS_TRAVEL_APPROVER = IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,A,%', 1, 0), e.EMP_IS_TRAVEL_APPROVER),
                            EMP_LEVEL_DETAILS = IIF(l.ROW_SEQ IS NULL, e.EMP_LEVEL_DETAILS, l.LEVELS),
                            EMP_DEFAULT_COST_CENTER_ID = ISNULL(l.COST_CENTER, e.EMP_DEFAULT_COST_CENTER_ID),
                            EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                        LEFT JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                          AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_IS_DELETED = 0 OPTION (RECOMPILE);

                        -- Approver key of an updated employee = the stored code (an update never changes it, as P_EMP_V1_SAVE).
                        -- v5: a different uploaded code is reported on the saved row instead of being dropped silently.
                        UPDATE s SET PROCESS_MESSAGE = IIF(ISNULL(s.EMP_EMPLOYEE_CODE, N'') <> ISNULL(e.EMP_EMPLOYEE_CODE, ''),
                                         N'Saved. The employee code stays ''' + ISNULL(e.EMP_EMPLOYEE_CODE, '') + N''' (an existing employee''s code cannot be changed by upload).',
                                         s.PROCESS_MESSAGE),
                                     EMP_EMPLOYEE_CODE = e.EMP_EMPLOYEE_CODE
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = s.EMP_RCODE
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1;

                        -- v5: Products → T_M_USER_PRODUCT (owner type 'E', owner = EMP_ID), the employee product list that
                        -- P_M_FETCH_USER_FOR_LOGIN / P_FETCH_UPDATE_EMPLOYEES read. As P_FETCH_UPDATE_EMPLOYEES: an uploaded list replaces
                        -- the saved list as a whole (only when it differs); a blank Products cell keeps it. Unique key (filtered, live rows):
                        -- UX_T_M_USER_PRODUCT_Owner_Product, so live rows are soft-deleted before the new list is inserted.
                        CREATE TABLE #upr (EMP_ID varchar(15) NOT NULL, PRD char(3) NOT NULL, PRIMARY KEY (EMP_ID, PRD));
                        INSERT INTO #upr (EMP_ID, PRD)
                        SELECT DISTINCT CAST(s.EMP_ID AS varchar(15)), CAST(p.value AS char(3))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s CROSS APPLY STRING_SPLIT(s.PRODUCT_IDS, N',') p
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL AND s.EMP_ID IS NOT NULL AND p.value <> N'';

                        CREATE TABLE #uprChanged (EMP_ID varchar(15) NOT NULL PRIMARY KEY);
                        INSERT INTO #uprChanged (EMP_ID)
                        SELECT k.EMP_ID FROM (SELECT DISTINCT EMP_ID FROM #upr) k
                        WHERE EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID
                                        AND NOT EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                                        AND x.UPR_OWNER_ID = u.EMP_ID AND x.UPR_PRODUCT_ID = u.PRD AND x.UPR_IS_DELETED = 0))
                           OR EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                        AND x.UPR_OWNER_ID = k.EMP_ID AND x.UPR_IS_DELETED = 0
                                        AND NOT EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID AND u.PRD = x.UPR_PRODUCT_ID));

                        UPDATE x SET UPR_IS_DELETED = 1, UPR_UPDATED_BY = LEFT(@ACTION_BY, 15), UPR_UPDATED_DATE = @NOW
                        FROM dbo.T_M_USER_PRODUCT x JOIN #uprChanged c ON c.EMP_ID = x.UPR_OWNER_ID
                        WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E' AND x.UPR_IS_DELETED = 0;
                        INSERT INTO dbo.T_M_USER_PRODUCT (UPR_TENANT_ID, UPR_OWNER_TYPE, UPR_OWNER_ID, UPR_PRODUCT_ID, UPR_CREATED_BY, UPR_CREATED_DATE)
                        SELECT @TENANT_ID, 'E', u.EMP_ID, u.PRD, LEFT(@ACTION_BY, 15), @NOW
                        FROM #upr u JOIN #uprChanged c ON c.EMP_ID = u.EMP_ID;
                    END
                    ELSE IF @TYPE = 'H'
                        -- Hierarchy only: the hierarchy JSON and (when a cost-center value was uploaded) the cost center; nothing else.
                        UPDATE e SET EMP_LEVEL_DETAILS = l.LEVELS, EMP_DEFAULT_COST_CENTER_ID = ISNULL(l.COST_CENTER, e.EMP_DEFAULT_COST_CENTER_ID),
                            EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                        OUTPUT inserted.EMP_RCODE INTO #hchg (EMP_RCODE)
                        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                        JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                          AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_IS_DELETED = 0
                          -- v7: only when a stored value differs (identical = no changes)
                          AND (ISNULL(e.EMP_LEVEL_DETAILS, N'') <> ISNULL(l.LEVELS, N'')
                               OR ISNULL(e.EMP_DEFAULT_COST_CENTER_ID, '') <> ISNULL(l.COST_CENTER, ISNULL(e.EMP_DEFAULT_COST_CENTER_ID, ''))) OPTION (RECOMPILE);

                    IF EXISTS (SELECT 1 FROM #ap)
                    BEGIN
                        -- T_M_APPROVER_DETAILS has no unique key: concurrent uploads of one corporate take turns here (released at COMMIT /
                        -- ROLLBACK), so two batches can never both insert the same approver row.
                        DECLARE @LOCK nvarchar(255) = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LOCKED int;
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for this corporate. Resend the same batch.', 1;

                        -- Approver key: employee code (E, EH, PW) or level code (HWA), of the rows that are saved.
                        CREATE TABLE #k (ROW_SEQ int NOT NULL PRIMARY KEY, EMP_CODE varchar(50) NOT NULL);
                        INSERT INTO #k (ROW_SEQ, EMP_CODE)
                        SELECT s.ROW_SEQ, IIF(@TYPE = 'HWA', s.EMP_ID, s.EMP_EMPLOYEE_CODE)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND IIF(@TYPE = 'HWA', s.EMP_ID, s.EMP_EMPLOYEE_CODE) IS NOT NULL
                          AND EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ);

                        -- Replaced: active rows of an uploaded key and product that the upload no longer lists.
                        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #apchg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN (SELECT DISTINCT k.EMP_CODE, a.PRODUCT FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ) u
                          ON x.APD_EMP_CODE = u.EMP_CODE AND x.APD_PRODUCT = CAST(u.PRODUCT AS varchar(20))
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND NOT EXISTS (SELECT 1 FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                                          WHERE k.EMP_CODE = x.APD_EMP_CODE AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER);

                        -- Kept: the uploaded details of rows that are already active.
                        UPDATE x SET APD_BEHALF_OF = a.BEHALF_OF, APD_TYPE = a.APD_TYPE, APD_POLICIES = a.POLICIES, APD_BOOKING_TYPE = a.BOOKING_TYPE,
                            APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #apchg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN #k k ON k.EMP_CODE = x.APD_EMP_CODE
                        JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND (ISNULL(x.APD_BEHALF_OF, '') <> ISNULL(a.BEHALF_OF, N'') OR ISNULL(x.APD_TYPE, '') <> ISNULL(a.APD_TYPE, N'')
                               OR ISNULL(x.APD_POLICIES, '') <> ISNULL(a.POLICIES, N'') OR ISNULL(x.APD_BOOKING_TYPE, '') <> ISNULL(a.BOOKING_TYPE, N''));

                        -- New: rows not active yet (one per key, product, level and approver).
                        INSERT INTO dbo.T_M_APPROVER_DETAILS (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL,
                            APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
                        OUTPUT inserted.APD_EMP_CODE INTO #apchg (EMP_CODE)
                        SELECT k.EMP_CODE, @CLIENT_ID, a.PRODUCT, a.APPROVER, MAX(a.BEHALF_OF), MAX(a.APD_TYPE), a.SERIAL,
                            MAX(a.POLICIES), 'A', @ACTION_BY, @NOW, MAX(a.BOOKING_TYPE), @TENANT_ID
                        FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                                          WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_EMP_CODE = k.EMP_CODE
                                            AND x.APD_STATUS = 'A' AND x.APD_PRODUCT = a.PRODUCT AND x.APD_SERIAL = a.SERIAL AND x.APD_APPROVER = a.APPROVER)
                        GROUP BY k.EMP_CODE, a.PRODUCT, a.SERIAL, a.APPROVER;

                        -- v7: PW / HWA rows whose approvers are already exactly as uploaded wrote nothing.
                        IF @TYPE IN ('PW', 'HWA')
                            UPDATE s SET PROCESS_MESSAGE = N'No changes: the approvers are already up to date.'
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #k k ON k.ROW_SEQ = s.ROW_SEQ
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND NOT EXISTS (SELECT 1 FROM #apchg c WHERE c.EMP_CODE = k.EMP_CODE);
                    END

                    -- v7: H rows whose hierarchy values were already stored wrote nothing; rows that created hierarchy values say so.
                    IF @TYPE = 'H'
                        UPDATE s SET PROCESS_MESSAGE = N'No changes: the hierarchy values are already assigned.'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                          AND NOT EXISTS (SELECT 1 FROM #hchg h WHERE h.EMP_RCODE = s.EMP_RCODE);
                    IF EXISTS (SELECT 1 FROM #made)
                        UPDATE s SET PROCESS_MESSAGE = LEFT(CONCAT(ISNULL(NULLIF(s.PROCESS_MESSAGE, N'') + N' ', N''), N'New hierarchy value created: ', n.T), 1000)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT STRING_AGG(CONCAT(mm.HIR_NAME, N' ''', d.V, N''''), N', ') AS T
                                     FROM #up u JOIN #made d ON d.K = u.K AND d.V = u.V
                                     JOIN dbo.T_M_HIERARCHY_MASTER mm ON mm.HIR_TENANT_ID = @TENANT_ID AND mm.HIR_ID = d.K
                                     WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 1) n
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND n.T IS NOT NULL;
                END

                UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 1 WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0;
                UPDATE b SET STATUS = 'DONE', COMPLETED_AT = SYSUTCDATETIME(),
                    SUCCESS_COUNT = c.OK, FAILED_COUNT = c.KO, INSERTED_COUNT = c.INS, UPDATED_COUNT = c.UPD
                FROM dbo.T_EBU_BATCH b
                CROSS APPLY (SELECT SUM(IIF(PROCESS_STATUS = 1, 1, 0)) AS OK, SUM(IIF(PROCESS_STATUS = 2, 1, 0)) AS KO,
                                    SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 0, 1, 0)) AS INS, SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 1, 1, 0)) AS UPD
                             FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID) c
                WHERE b.BATCH_ID = @BATCH_ID;
            END
            COMMIT;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;
            DECLARE @ERR nvarchar(400) = LEFT(N'Batch rolled back, nothing was saved: ' + ERROR_MESSAGE(), 400);
            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @ERR, EMP_ID = NULL, EMP_RCODE = NULL, IS_UPDATE = 0 WHERE BATCH_ID = @BATCH_ID;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'FAILED', COMPLETED_AT = SYSUTCDATETIME(), SUCCESS_COUNT = 0, FAILED_COUNT = ROW_COUNT,
                INSERTED_COUNT = 0, UPDATED_COUNT = 0 WHERE BATCH_ID = @BATCH_ID;
        END CATCH
    END
    ELSE IF @STATUS = 'PROCESSING'
        THROW 50002, 'This batch is already being processed.', 1;

    SELECT ROW_SEQ, PROCESS_STATUS, PROCESS_MESSAGE, EMP_ID, IS_UPDATE
    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID ORDER BY ROW_SEQ;
END
GO

-- ---------------------------------------------------------------- dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS
/* Live definition from TENANT_APP_DEV, changed 2026-12-14 for Tenant-Id-To-Code.sql: the employee tables' tenant columns
   are now CHAR(4) holding the code (AA04), so the numeric @TENANT_INT is gone. Original: _backup-before-tenant-code\P_EBU_EMPLOYEE_UPDATE_PROCESS.sql */
/* ===================================================================================================== EMPLOYEE UPDATE */
CREATE OR ALTER PROCEDURE dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS
    @BATCH_ID  varchar(80),
    @TENANT_ID char(4),        -- tenant code (AA04); the employee tables hold the same code (Tenant-Id-To-Code.sql, 2026-12-14)
    @CLIENT_ID varchar(15),
    @ACTION_BY varchar(100),   -- app user written to *_UPDATED_BY
    @USER_ID   varchar(15)     -- T_M_USERS id: corporate visibility and P_FETCH_EMP_CORPORATE_LEVELS
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TYPE varchar(5), @UPLOAD_ID uniqueidentifier, @STATUS varchar(12);
    SELECT @TYPE = UPLOAD_TYPE, @UPLOAD_ID = UPLOAD_ID, @STATUS = STATUS FROM dbo.T_EBU_BATCH WHERE BATCH_ID = @BATCH_ID;
    IF @TYPE IS NULL THROW 50001, 'Unknown batch.', 1;
    IF @TYPE NOT IN ('UE', 'UEH') THROW 50003, 'Unknown upload type for Employee Update.', 1;

    IF @STATUS = 'STAGED'
    BEGIN
        BEGIN TRY
            BEGIN TRAN;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'PROCESSING' WHERE BATCH_ID = @BATCH_ID AND STATUS = 'STAGED';
            IF @@ROWCOUNT = 1
            BEGIN
                SET @TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));
                SET @CLIENT_ID = NULLIF(LTRIM(RTRIM(@CLIENT_ID)), '');
                SET @ACTION_BY = NULLIF(LTRIM(RTRIM(@ACTION_BY)), '');
                SET @USER_ID   = NULLIF(LTRIM(RTRIM(@USER_ID)), '');
                DECLARE @NOW datetime = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS datetime);
                DECLARE @HAS_LEVELS bit = IIF(@TYPE = 'UEH', 1, 0);
                DECLARE @BATCH_ERROR nvarchar(400) =
                    CASE WHEN @TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WHERE TNT_ID = @TENANT_ID AND TNT_IS_DELETED = 0)
                              THEN N'Please choose a valid tenant.'
                         WHEN @CLIENT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @CLIENT_ID
                              AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'Please choose an active corporate of this tenant.'
                         WHEN @ACTION_BY IS NULL OR @USER_ID IS NULL THEN N'The uploading user is not configured.'
                         WHEN NOT EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@USER_ID, NULL) v WHERE v.CLI_ID = @CLIENT_ID)
                              THEN N'The upload user has no access to the selected corporate.' END;

                IF @BATCH_ERROR IS NOT NULL
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @BATCH_ERROR WHERE BATCH_ID = @BATCH_ID;
                ELSE
                BEGIN
                    /* 1. Normalise (trim; blank = NULL = keep the stored value) */
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET
                        EMP_TITLE = NULLIF(LTRIM(RTRIM(EMP_TITLE)), N''), EMP_FIRST_NAME = NULLIF(LTRIM(RTRIM(EMP_FIRST_NAME)), N''),
                        EMP_LAST_NAME = NULLIF(LTRIM(RTRIM(EMP_LAST_NAME)), N''), EMP_EMAIL = NULLIF(REPLACE(EMP_EMAIL, N' ', N''), N''),
                        EMP_PHONE_NO = NULLIF(LTRIM(RTRIM(EMP_PHONE_NO)), N''), EMP_EMPLOYEE_CODE = NULLIF(LTRIM(RTRIM(EMP_EMPLOYEE_CODE)), N''),
                        EMP_BOOK_TYPE = NULLIF(LTRIM(RTRIM(EMP_BOOK_TYPE)), N''), EMP_GENDER = NULLIF(LTRIM(RTRIM(EMP_GENDER)), N''),
                        EMP_DATE_OF_BIRTH = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_BIRTH)), N''), EMP_DATE_OF_JOINING = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_JOINING)), N''),
                        EMP_ADDRESS_LINE = NULLIF(LTRIM(RTRIM(EMP_ADDRESS_LINE)), N''), EMP_PASSENGER_TYPE = NULLIF(LTRIM(RTRIM(EMP_PASSENGER_TYPE)), N''),
                        ORG_UNIT_CODE = NULLIF(LTRIM(RTRIM(ORG_UNIT_CODE)), N''), GRADE_CODE = NULLIF(LTRIM(RTRIM(GRADE_CODE)), N''),
                        PRODUCT_IDS = UPPER(NULLIF(REPLACE(PRODUCT_IDS, N' ', N''), N'')),
                        ROW_KEY = NULLIF(LTRIM(RTRIM(ROW_KEY)), N''),
                        LEVEL_DETAILS = NULLIF(LTRIM(RTRIM(LEVEL_DETAILS)), N''), APPROVERS = NULLIF(LTRIM(RTRIM(APPROVERS)), N''),
                        USER_TYPE = UPPER(NULLIF(REPLACE(USER_TYPE, N' ', N''), N'')),
                        IS_UPDATE = 0, EMP_RCODE = NULL, EMP_ID = NULL
                    WHERE BATCH_ID = @BATCH_ID;

                    /* 2. Field checks of the filled cells (V1 column sizes; dates dd/MM/yyyy) */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT CASE
                        WHEN s.EMP_EMAIL IS NULL THEN N'Email ID is required to find the employee.'
                        WHEN LEN(s.EMP_EMAIL) > 150 OR s.EMP_EMAIL NOT LIKE N'%_@_%._%' THEN N'Invalid Request: Email ID'
                        WHEN LEN(s.EMP_TITLE) > 10 OR LEN(s.EMP_FIRST_NAME) > 100 OR LEN(s.EMP_LAST_NAME) > 100 OR LEN(s.EMP_PHONE_NO) > 20
                             OR LEN(s.EMP_EMPLOYEE_CODE) > 50 OR LEN(s.EMP_BOOK_TYPE) > 50 OR LEN(s.EMP_GENDER) > 10 OR LEN(s.EMP_ADDRESS_LINE) > 250
                             OR LEN(s.EMP_PASSENGER_TYPE) > 20 OR LEN(s.ORG_UNIT_CODE) > 50 OR LEN(s.GRADE_CODE) > 50
                             THEN N'Invalid Request: a value exceeds the allowed length'
                        WHEN s.EMP_DATE_OF_BIRTH IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103) IS NULL THEN N'Invalid Request: DOB'
                        WHEN s.EMP_DATE_OF_JOINING IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103) IS NULL THEN N'Invalid Request: DOJ'
                        WHEN EXISTS (SELECT 1 FROM STRING_SPLIT(s.USER_TYPE, N',') u WHERE u.value NOT IN (N'C', N'A', N'F', N'S'))
                             THEN N'User Type must be C, A, F or S (comma-separated).'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 3. Same email twice in this batch: the first row wins */
                    ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMAIL ORDER BY ROW_SEQ) AS RN
                                FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                    UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);

                    /* 4. The existing employee (tenant, not deleted). Never inserted: unknown â†’ failed; another corporate â†’ failed. */
                    UPDATE s SET IS_UPDATE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 1, 0),
                                 EMP_RCODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_RCODE, NULL),
                                 EMP_ID = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_ID, NULL),
                                 PROCESS_STATUS = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 0, 2),
                                 PROCESS_MESSAGE = CASE WHEN e.EMP_RCODE IS NULL THEN N'No employee with this Email ID exists. Employee Update never creates employees.'
                                                        WHEN e.EMP_CLIENT_ID <> @CLIENT_ID THEN N'This employee belongs to another corporate.' END
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    OUTER APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_CLIENT_ID
                                 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                 WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                 ORDER BY IIF(x.EMP_CLIENT_ID = @CLIENT_ID, 0, 1), x.EMP_RCODE) e
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                    -- Already updated by an earlier batch of this upload.
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                      AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING p JOIN dbo.T_EBU_BATCH b ON b.BATCH_ID = p.BATCH_ID
                                  WHERE p.EMP_RCODE = s.EMP_RCODE AND p.PROCESS_STATUS = 1 AND p.BATCH_ID <> @BATCH_ID AND b.UPLOAD_ID = @UPLOAD_ID) OPTION (RECOMPILE);

                    /* 5. Employee code: identifies, never changes (P_EMP_V1_SAVE). The stored code becomes the approver key. */
                    UPDATE s SET PROCESS_STATUS = 2,
                        PROCESS_MESSAGE = N'Employee Code ''' + s.EMP_EMPLOYEE_CODE + N''' does not match this employee''s code '''
                                          + ISNULL(e.EMP_EMPLOYEE_CODE, '') + N'''. An employee code cannot be changed by upload.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = s.EMP_RCODE
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                      AND CAST(s.EMP_EMPLOYEE_CODE AS varchar(50)) <> ISNULL(e.EMP_EMPLOYEE_CODE, '');
                    UPDATE s SET EMP_EMPLOYEE_CODE = e.EMP_EMPLOYEE_CODE
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = s.EMP_RCODE
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;

                    /* 6. Filled org unit / grade: active code of the corporate, or the employee's current code */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY (SELECT CASE
                        WHEN s.ORG_UNIT_CODE IS NOT NULL AND CAST(s.ORG_UNIT_CODE AS varchar(50)) <> ISNULL(cur.EMP_ORG_UNIT_ID, '')
                             AND NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT u WHERE u.OUN_TENANT_ID = @TENANT_ID AND u.OUN_CLIENT_ID = @CLIENT_ID
                                             AND u.OUN_CODE = CAST(s.ORG_UNIT_CODE AS varchar(50)) AND u.OUN_IS_DELETED = 0 AND u.OUN_IS_ACTIVE = 'Y')
                             THEN N'Org unit ''' + s.ORG_UNIT_CODE + N''' is not an active org unit of the selected corporate.'
                        WHEN s.GRADE_CODE IS NOT NULL AND CAST(s.GRADE_CODE AS varchar(50)) <> ISNULL(cur.EMP_GRADE_ID, '')
                             AND NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE g WHERE g.EGR_TENANT_ID = @TENANT_ID AND g.EGR_CLIENT_ID = @CLIENT_ID
                                             AND g.EGR_CODE = CAST(s.GRADE_CODE AS varchar(50)) AND g.EGR_IS_DELETED = 0 AND g.EGR_IS_ACTIVE = 'Y')
                             THEN N'Grade ''' + s.GRADE_CODE + N''' is not an active grade of the selected corporate.'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 7. Filled products: 3-letter codes active for the tenant */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'A chosen product is not active for this tenant.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL
                      AND EXISTS (SELECT 1 FROM STRING_SPLIT(s.PRODUCT_IDS, N',') x
                                  WHERE x.value <> N'' AND (LEN(x.value) <> 3 OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT_PRODUCT t
                                        WHERE t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_PRODUCT_ID = x.value AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0))) OPTION (RECOMPILE);

                    /* H. Hierarchy values (UEH): the corporate's active mapped values, one per hierarchy (v6 rule) */
                    CREATE TABLE #lv (CorporateId varchar(15), LevelMasterId varchar(20), LevelName nvarchar(400), DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20), ValueRcode bigint, ValueCode nvarchar(100), ValueName nvarchar(400));
                    CREATE TABLE #ord (K varchar(20) NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) NOT NULL, V varchar(20) NOT NULL);
                    IF @HAS_LEVELS = 1
                    BEGIN
                        INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TENANT_ID, @UserId = @USER_ID, @ClientId = @CLIENT_ID;
                        INSERT INTO #ord (K, D, CC)
                        SELECT LevelMasterId, MIN(DisplayOrder), CAST(MAX(CAST(IsCostCenter AS int)) AS bit) FROM #lv GROUP BY LevelMasterId;

                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: hierarchy values'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND LEVEL_DETAILS IS NOT NULL AND ISJSON(LEVEL_DETAILS) = 0;

                        INSERT INTO #up (ROW_SEQ, K, V)
                        SELECT s.ROW_SEQ, LTRIM(RTRIM(j.k)), LTRIM(RTRIM(j.v))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') j
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.LEVEL_DETAILS IS NOT NULL
                          AND NULLIF(LTRIM(RTRIM(j.k)), '') IS NOT NULL AND NULLIF(LTRIM(RTRIM(j.v)), '') IS NOT NULL;

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ GROUP BY u.K HAVING COUNT(DISTINCT u.V) > 1)
                                 THEN N'Only one value per hierarchy is allowed.'
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V))
                                 THEN N'Hierarchy code ''' + (SELECT TOP (1) u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                                            AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V) ORDER BY u.K)
                                      + N''' is not an active value of that hierarchy for the selected corporate.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* A. Approvers, only when filled. Products: the uploaded list, else the employee's saved products (T_M_USER_PRODUCT). */
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) NULL,
                                      BEHALF_OF nvarchar(200) NULL, APD_TYPE nvarchar(50) NULL, POLICIES nvarchar(1000) NULL, BOOKING_TYPE nvarchar(100) NULL,
                                      PRODUCT_OK bit NOT NULL DEFAULT 0, APPROVER_OK bit NOT NULL DEFAULT 0);
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: approver details'
                    WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND APPROVERS IS NOT NULL AND ISJSON(APPROVERS) = 0;

                    INSERT INTO #ap (ROW_SEQ, PRODUCT, SERIAL, APPROVER, BEHALF_OF, APD_TYPE, POLICIES, BOOKING_TYPE)
                    SELECT DISTINCT s.ROW_SEQ, UPPER(LTRIM(RTRIM(p.value))), a.LVL, NULLIF(REPLACE(a.APPROVER, N' ', N''), N''),
                           NULLIF(LTRIM(RTRIM(a.BEHALF_OF)), N''),
                           CASE UPPER(LTRIM(RTRIM(ISNULL(a.APD_TYPE, N'')))) WHEN N'' THEN N'APPROVAL' WHEN N'A' THEN N'APPROVAL'
                                WHEN N'I' THEN N'INTIMATION' ELSE UPPER(LTRIM(RTRIM(a.APD_TYPE))) END,
                           NULLIF(LTRIM(RTRIM(a.POLICIES)), N''),
                           ISNULL(s.EMP_BOOK_TYPE, cur.EMP_BOOK_TYPE)
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY OPENJSON(s.APPROVERS) WITH (APPROVER nvarchar(200) '$.APD_APPROVER', LVL int '$.APD_LEVEL',
                                BEHALF_OF nvarchar(200) '$.APD_BEHALF_OF', APD_TYPE nvarchar(50) '$.APD_TYPE', POLICIES nvarchar(1000) '$.APD_POLICIES') a
                    CROSS APPLY (SELECT x.value FROM STRING_SPLIT(s.PRODUCT_IDS, N',') x WHERE s.PRODUCT_IDS IS NOT NULL
                                 UNION ALL
                                 SELECT CAST(u.UPR_PRODUCT_ID AS nvarchar(20)) FROM dbo.T_M_USER_PRODUCT u
                                 WHERE s.PRODUCT_IDS IS NULL AND u.UPR_TENANT_ID = @TENANT_ID AND u.UPR_OWNER_TYPE = 'E'
                                   AND u.UPR_OWNER_ID = cur.EMP_ID AND u.UPR_IS_DELETED = 0) p
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.APPROVERS IS NOT NULL AND ISJSON(s.APPROVERS) = 1
                      AND p.value <> N'' AND NULLIF(LTRIM(RTRIM(a.APPROVER)), N'') IS NOT NULL;

                    UPDATE a SET PRODUCT_OK = 1 FROM #ap a
                    WHERE LEN(a.PRODUCT) <= 20 AND EXISTS (SELECT 1 FROM dbo.T_M_PRODUCT pr JOIN dbo.T_M_TENANT_PRODUCT t ON t.TPD_PRODUCT_ID = pr.PRD_ID
                                 WHERE pr.PRD_ID = CAST(a.PRODUCT AS varchar(20)) AND pr.PRD_IS_ACTIVE = 'Y' AND pr.PRD_IS_DELETED = 0
                                   AND t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0);
                    UPDATE a SET APPROVER_OK = 1 FROM #ap a
                    WHERE LEN(a.APPROVER) <= 50
                      AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0
                                  AND x.EMP_STATUS = 'A' AND x.EMP_EMAIL = CAST(a.APPROVER AS varchar(150))) OPTION (RECOMPILE);

                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT CASE
                        WHEN NOT EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ)
                             AND EXISTS (SELECT 1 FROM OPENJSON(IIF(ISJSON(s.APPROVERS) = 1, s.APPROVERS, NULL)) WITH (a nvarchar(200) '$.APD_APPROVER') j
                                         WHERE NULLIF(LTRIM(RTRIM(j.a)), N'') IS NOT NULL)
                             THEN N'Products are required to save the approvers: fill Products, or save products for the employee first.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (a.SERIAL IS NULL OR a.SERIAL NOT BETWEEN 1 AND 3))
                             THEN N'Invalid Request: approver level'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%'))
                             THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ
                                                      AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%')) + N''' is not a valid email (max 50 characters).'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                             THEN N'Product ''' + (SELECT TOP (1) a.PRODUCT FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                  + N''' is not an active product of this tenant.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.BEHALF_OF) > 50 OR LEN(a.APD_TYPE) > 20
                                     OR LEN(a.POLICIES) > 500 OR LEN(a.BOOKING_TYPE) > 50))
                             THEN N'Invalid Request: an approver value exceeds the allowed length'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APD_TYPE NOT IN (N'APPROVAL', N'INTIMATION'))
                             THEN N'Approval Type must be A or I.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                             THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                  + N''' is not an active employee of this tenant.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ) AND s.EMP_EMPLOYEE_CODE IS NULL
                             THEN N'The employee has no employee code, so approvers cannot be saved.'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 8. Hierarchy JSON: stored values merged with the uploaded ones, in the corporate's order (v6) */
                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) NULL, COST_CENTER varchar(50) NULL);
                    IF @HAS_LEVELS = 1
                        INSERT INTO #lvl (ROW_SEQ, LEVELS, COST_CENTER)
                        SELECT s.ROW_SEQ,
                               (SELECT m.K AS levelMasterId, m.V AS levelCode
                                FROM (SELECT u.K, u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                      UNION ALL
                                      SELECT x.k, x.v FROM OPENJSON(IIF(ISJSON(cur.EMP_LEVEL_DETAILS) = 1, cur.EMP_LEVEL_DETAILS, NULL))
                                                         WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') x
                                      WHERE x.k IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.K = x.k)) m
                                LEFT JOIN #ord o ON o.K = m.K
                                ORDER BY ISNULL(o.D, 2147483647), m.K FOR JSON PATH),
                               (SELECT TOP (1) u.V FROM #up u JOIN #ord o ON o.K = u.K AND o.CC = 1 WHERE u.ROW_SEQ = s.ROW_SEQ ORDER BY o.D, u.K)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ);

                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Too many hierarchy values for one employee (EMP_LEVEL_DETAILS holds 4000 characters).'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(l.LEVELS) > 4000;

                    /* 9. Writes */
                    CREATE TABLE #chg (EMP_RCODE bigint NOT NULL PRIMARY KEY);
                    -- Filled cells only; a row is written only when a value really changes (no version bump for unchanged rows).
                    UPDATE e SET EMP_TITLE = n.TITLE, EMP_FIRST_NAME = n.FIRST_NAME, EMP_LAST_NAME = n.LAST_NAME, EMP_PHONE_NO = n.PHONE,
                        EMP_ORG_UNIT_ID = n.ORG_UNIT, EMP_GRADE_ID = n.GRADE, EMP_BOOK_TYPE = n.BOOK_TYPE, EMP_GENDER = n.GENDER,
                        EMP_DATE_OF_BIRTH = n.DOB, EMP_DATE_OF_JOINING = n.DOJ, EMP_ADDRESS_LINE = n.ADDRESS, EMP_PASSENGER_TYPE = n.PAX,
                        EMP_IS_TRAVEL_ARRANGER = n.ARRANGER, EMP_IS_TRAVEL_APPROVER = n.APPROVER,
                        EMP_LEVEL_DETAILS = n.LEVELS, EMP_DEFAULT_COST_CENTER_ID = n.COST_CENTER,
                        EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                    OUTPUT inserted.EMP_RCODE INTO #chg (EMP_RCODE)
                    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                    JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                    LEFT JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    CROSS APPLY (SELECT
                        CAST(ISNULL(s.EMP_TITLE, e.EMP_TITLE) AS varchar(10)) AS TITLE,
                        CAST(ISNULL(s.EMP_FIRST_NAME, e.EMP_FIRST_NAME) AS varchar(100)) AS FIRST_NAME,
                        CAST(ISNULL(s.EMP_LAST_NAME, e.EMP_LAST_NAME) AS varchar(100)) AS LAST_NAME,
                        CAST(ISNULL(s.EMP_PHONE_NO, e.EMP_PHONE_NO) AS varchar(20)) AS PHONE,
                        CAST(ISNULL(s.ORG_UNIT_CODE, e.EMP_ORG_UNIT_ID) AS varchar(50)) AS ORG_UNIT,
                        CAST(ISNULL(s.GRADE_CODE, e.EMP_GRADE_ID) AS varchar(50)) AS GRADE,
                        CAST(ISNULL(s.EMP_BOOK_TYPE, e.EMP_BOOK_TYPE) AS varchar(50)) AS BOOK_TYPE,
                        CAST(ISNULL(s.EMP_GENDER, e.EMP_GENDER) AS varchar(10)) AS GENDER,
                        ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103), e.EMP_DATE_OF_BIRTH) AS DOB,
                        ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103), e.EMP_DATE_OF_JOINING) AS DOJ,
                        CAST(ISNULL(s.EMP_ADDRESS_LINE, e.EMP_ADDRESS_LINE) AS varchar(250)) AS ADDRESS,
                        CAST(ISNULL(s.EMP_PASSENGER_TYPE, e.EMP_PASSENGER_TYPE) AS varchar(20)) AS PAX,
                        -- User Type with C or A: both flags as uploaded; blank or only F / S: the stored flags (v3).
                        CAST(IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,C,%', 1, 0), e.EMP_IS_TRAVEL_ARRANGER) AS bit) AS ARRANGER,
                        CAST(IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,A,%', 1, 0), e.EMP_IS_TRAVEL_APPROVER) AS bit) AS APPROVER,
                        CAST(IIF(l.ROW_SEQ IS NULL, e.EMP_LEVEL_DETAILS, l.LEVELS) AS nvarchar(4000)) AS LEVELS,
                        CAST(ISNULL(l.COST_CENTER, e.EMP_DEFAULT_COST_CENTER_ID) AS varchar(50)) AS COST_CENTER) n
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                      AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_IS_DELETED = 0
                      AND EXISTS (SELECT n.TITLE, n.FIRST_NAME, n.LAST_NAME, n.PHONE, n.ORG_UNIT, n.GRADE, n.BOOK_TYPE, n.GENDER, n.DOB, n.DOJ,
                                         n.ADDRESS, n.PAX, n.ARRANGER, n.APPROVER, n.LEVELS, n.COST_CENTER
                                  EXCEPT
                                  SELECT e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_PHONE_NO, e.EMP_ORG_UNIT_ID, e.EMP_GRADE_ID, e.EMP_BOOK_TYPE,
                                         e.EMP_GENDER, e.EMP_DATE_OF_BIRTH, e.EMP_DATE_OF_JOINING, e.EMP_ADDRESS_LINE, e.EMP_PASSENGER_TYPE,
                                         e.EMP_IS_TRAVEL_ARRANGER, e.EMP_IS_TRAVEL_APPROVER, e.EMP_LEVEL_DETAILS, e.EMP_DEFAULT_COST_CENTER_ID)
                    OPTION (RECOMPILE);

                    -- Products â†’ T_M_USER_PRODUCT (owner 'E', EMP_ID): a filled list replaces the saved list when it differs (v5).
                    CREATE TABLE #upr (EMP_ID varchar(15) NOT NULL, PRD char(3) NOT NULL, PRIMARY KEY (EMP_ID, PRD));
                    INSERT INTO #upr (EMP_ID, PRD)
                    SELECT DISTINCT CAST(s.EMP_ID AS varchar(15)), CAST(p.value AS char(3))
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s CROSS APPLY STRING_SPLIT(s.PRODUCT_IDS, N',') p
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL AND s.EMP_ID IS NOT NULL AND p.value <> N'';

                    CREATE TABLE #uprChanged (EMP_ID varchar(15) NOT NULL PRIMARY KEY);
                    INSERT INTO #uprChanged (EMP_ID)
                    SELECT k.EMP_ID FROM (SELECT DISTINCT EMP_ID FROM #upr) k
                    WHERE EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID
                                    AND NOT EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                                    AND x.UPR_OWNER_ID = u.EMP_ID AND x.UPR_PRODUCT_ID = u.PRD AND x.UPR_IS_DELETED = 0))
                       OR EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                    AND x.UPR_OWNER_ID = k.EMP_ID AND x.UPR_IS_DELETED = 0
                                    AND NOT EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID AND u.PRD = x.UPR_PRODUCT_ID));

                    UPDATE x SET UPR_IS_DELETED = 1, UPR_UPDATED_BY = LEFT(@ACTION_BY, 15), UPR_UPDATED_DATE = @NOW
                    FROM dbo.T_M_USER_PRODUCT x JOIN #uprChanged c ON c.EMP_ID = x.UPR_OWNER_ID
                    WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E' AND x.UPR_IS_DELETED = 0;
                    INSERT INTO dbo.T_M_USER_PRODUCT (UPR_TENANT_ID, UPR_OWNER_TYPE, UPR_OWNER_ID, UPR_PRODUCT_ID, UPR_CREATED_BY, UPR_CREATED_DATE)
                    SELECT @TENANT_ID, 'E', u.EMP_ID, u.PRD, LEFT(@ACTION_BY, 15), @NOW
                    FROM #upr u JOIN #uprChanged c ON c.EMP_ID = u.EMP_ID;

                    -- Approvers (v6 replacement per uploaded key and product; other products untouched).
                    CREATE TABLE #aprChg (EMP_CODE varchar(50) NOT NULL);
                    IF EXISTS (SELECT 1 FROM #ap a JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.ROW_SEQ = a.ROW_SEQ AND s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0)
                    BEGIN
                        DECLARE @LOCK nvarchar(255) = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LOCKED int;
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for this corporate. Resend the same batch.', 1;

                        CREATE TABLE #k (ROW_SEQ int NOT NULL PRIMARY KEY, EMP_CODE varchar(50) NOT NULL);
                        INSERT INTO #k (ROW_SEQ, EMP_CODE)
                        SELECT s.ROW_SEQ, s.EMP_EMPLOYEE_CODE FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                          AND EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ);

                        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #aprChg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN (SELECT DISTINCT k.EMP_CODE, a.PRODUCT FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ) u
                          ON x.APD_EMP_CODE = u.EMP_CODE AND x.APD_PRODUCT = CAST(u.PRODUCT AS varchar(20))
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND NOT EXISTS (SELECT 1 FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                                          WHERE k.EMP_CODE = x.APD_EMP_CODE AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER);

                        UPDATE x SET APD_BEHALF_OF = a.BEHALF_OF, APD_TYPE = a.APD_TYPE, APD_POLICIES = a.POLICIES, APD_BOOKING_TYPE = a.BOOKING_TYPE,
                            APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #aprChg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN #k k ON k.EMP_CODE = x.APD_EMP_CODE
                        JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND (ISNULL(x.APD_BEHALF_OF, '') <> ISNULL(a.BEHALF_OF, N'') OR ISNULL(x.APD_TYPE, '') <> ISNULL(a.APD_TYPE, N'')
                               OR ISNULL(x.APD_POLICIES, '') <> ISNULL(a.POLICIES, N'') OR ISNULL(x.APD_BOOKING_TYPE, '') <> ISNULL(a.BOOKING_TYPE, N''));

                        INSERT INTO dbo.T_M_APPROVER_DETAILS (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL,
                            APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
                        OUTPUT inserted.APD_EMP_CODE INTO #aprChg (EMP_CODE)
                        SELECT k.EMP_CODE, @CLIENT_ID, a.PRODUCT, a.APPROVER, MAX(a.BEHALF_OF), MAX(a.APD_TYPE), a.SERIAL,
                            MAX(a.POLICIES), 'A', @ACTION_BY, @NOW, MAX(a.BOOKING_TYPE), @TENANT_ID
                        FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                                          WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_EMP_CODE = k.EMP_CODE
                                            AND x.APD_STATUS = 'A' AND x.APD_PRODUCT = a.PRODUCT AND x.APD_SERIAL = a.SERIAL AND x.APD_APPROVER = a.APPROVER)
                        GROUP BY k.EMP_CODE, a.PRODUCT, a.SERIAL, a.APPROVER;
                    END

                    -- A saved row with nothing different is reported as such (it still counts as successful).
                    UPDATE s SET PROCESS_MESSAGE = N'No changes: the employee already has these values.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                      AND NOT EXISTS (SELECT 1 FROM #chg c WHERE c.EMP_RCODE = s.EMP_RCODE)
                      AND NOT EXISTS (SELECT 1 FROM #uprChanged c WHERE c.EMP_ID = s.EMP_ID)
                      AND NOT EXISTS (SELECT 1 FROM #aprChg c WHERE c.EMP_CODE = s.EMP_EMPLOYEE_CODE);
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET IS_UPDATE = 0
                    WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND PROCESS_MESSAGE IS NOT NULL;   -- IS_UPDATE = really changed
                END

                UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 1 WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0;
                UPDATE b SET STATUS = 'DONE', COMPLETED_AT = SYSUTCDATETIME(),
                    SUCCESS_COUNT = c.OK, FAILED_COUNT = c.KO, INSERTED_COUNT = 0, UPDATED_COUNT = c.UPD
                FROM dbo.T_EBU_BATCH b
                CROSS APPLY (SELECT SUM(IIF(PROCESS_STATUS = 1, 1, 0)) AS OK, SUM(IIF(PROCESS_STATUS = 2, 1, 0)) AS KO,
                                    SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 1, 1, 0)) AS UPD
                             FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID) c
                WHERE b.BATCH_ID = @BATCH_ID;
            END
            COMMIT;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;
            DECLARE @ERR nvarchar(400) = LEFT(N'Batch rolled back, nothing was saved: ' + ERROR_MESSAGE(), 400);
            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @ERR, EMP_ID = NULL, EMP_RCODE = NULL, IS_UPDATE = 0 WHERE BATCH_ID = @BATCH_ID;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'FAILED', COMPLETED_AT = SYSUTCDATETIME(), SUCCESS_COUNT = 0, FAILED_COUNT = ROW_COUNT,
                INSERTED_COUNT = 0, UPDATED_COUNT = 0 WHERE BATCH_ID = @BATCH_ID;
        END CATCH
    END
    ELSE IF @STATUS = 'PROCESSING'
        THROW 50002, 'This batch is already being processed.', 1;

    SELECT ROW_SEQ, PROCESS_STATUS, PROCESS_MESSAGE, EMP_ID, IS_UPDATE
    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID ORDER BY ROW_SEQ;
END
GO

-- ---------------------------------------------------------------- 6. result: no rows in the first list = done
PRINT '5. procedures installed';
SELECT 'STILL MISSING' AS Problem, c AS Name FROM (VALUES ('EMP_DOM_TITLE'),('EMP_DOM_FIRST_NAME'),('EMP_DOM_LAST_NAME'),('EMP_INTL_TITLE'),('EMP_INTL_FIRST_NAME'),
    ('EMP_INTL_LAST_NAME'),('EMP_ON_BEHALF_EMAIL'),('EMP_LEVEL_DETAILS')) v(c) WHERE COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', c) IS NULL
UNION ALL SELECT 'SAVE HAS NO PARAMETER', p FROM (VALUES ('@NcDomTitle'),('@NcIntlTitle'),('@OnBehalfEmail'),('@Documents')) v(p)
    WHERE NOT EXISTS (SELECT 1 FROM sys.parameters x WHERE x.object_id = OBJECT_ID('dbo.P_EMP_V1_SAVE') AND x.name = v.p);
SELECT name, modify_date FROM sys.objects WHERE name LIKE 'P[_]EMP[_]V1[_]%' OR name LIKE 'P[_]FETCH[_]EMP[_]%' OR name IN ('P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS','P_EBU_EMPLOYEE_UPDATE_PROCESS') ORDER BY name;
GO
GO

-- ##########################################################################################################
-- ## Employee_BookType_ApiUser_20261218.sql
-- ##########################################################################################################
/* ==========================================================================================================
   Employee: new book type codes and the API user flag (2026-12-18).

   PART A  T_M_EMPLOYEE_DETAILS_V1.EMP_IS_API_USER (bit, NOT NULL, default 0), placed right after
           EMP_IS_TRAVEL_APPROVER. SQL Server adds columns only at the end, so the table is built again in the new
           order: every row copied with its own EMP_RCODE, the same defaults, checks, keys, indexes, triggers and
           permissions. The old table is KEPT as T_M_EMPLOYEE_DETAILS_V1_BAK_API_20261218 (nothing deleted).

   PART B  Book type codes (lookup EMPLOYEE_BOOK_TYPE):  T -> EB (self booking), D -> TD (travel desk),
           C -> TC (travel co-ordinator), in:
             T_M_LOOKUP_CODES (EMPLOYEE_BOOK_TYPE)            the codes themselves
             T_M_EMPLOYEE_DETAILS_V1.EMP_BOOK_TYPE           data + check CK_EMP_V1_BOOK_TYPE
             T_M_EMPLOYEE.EMP_BOOK_TYPE                      char(1) -> varchar(2), data, default 'EB' (sign-in reads it)
             T_M_APPROVER_DETAILS.APD_BOOKING_TYPE           data (comma lists such as T,D -> EB,TD)
             T_EBU_INVITATION.INV_BOOKING_TYPE, T_EBU_INVITATION_STAGING.BOOKING_TYPE,
             T_EBU_EMPLOYEE_STAGING.EMP_BOOK_TYPE            data

   PART C  Procedures that name the codes or the new column:
             P_EMP_V1_SAVE   @IsApiUser (INSERT NULL = 0, UPDATE NULL = keep)      P_EMP_V1_GET  returns EMP_IS_API_USER
             usp_RP_ManageApprovers  book type check                               P_FETCH_UPDATE_EMPLOYEES  @EMP_BOOK_TYPE varchar(2), default EB
             P_FETCH_BOOKING_TRAVELLER_OPTIONS  (TC / TD may book for others)
             P_T_FETCH_PNR_DETAILS, P_FETCH_AIR_VIEW_PNR_DETAILS_B2E, P_FETCH_TICKET_COPY_B2E  (booking label)
           Each change is made with CREATE OR ALTER (permissions stay). A procedure already changed is skipped.

   Every part runs in its own transaction: an error rolls that part back. Safe to run again.
   ========================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO
/* ------------------------------------------------------------------ PART A: EMP_IS_API_USER after EMP_IS_TRAVEL_APPROVER */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @tbl NVARCHAR(200) = N'dbo.T_M_EMPLOYEE_DETAILS_V1', @bak SYSNAME = N'T_M_EMPLOYEE_DETAILS_V1_BAK_API_20261218';
    DECLARE @oid INT = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'U');
    IF @oid IS NULL THROW 50120, 'Stopped: dbo.T_M_EMPLOYEE_DETAILS_V1 does not exist.', 1;
    IF COL_LENGTH(@tbl, 'EMP_IS_TRAVEL_APPROVER') IS NULL THROW 50121, 'Stopped: dbo.T_M_EMPLOYEE_DETAILS_V1 has no EMP_IS_TRAVEL_APPROVER column.', 1;

    DECLARE @apr INT = (SELECT column_id FROM sys.columns WHERE object_id = @oid AND name = 'EMP_IS_TRAVEL_APPROVER');
    DECLARE @api INT = (SELECT column_id FROM sys.columns WHERE object_id = @oid AND name = 'EMP_IS_API_USER');
    DECLARE @next SYSNAME = (SELECT TOP (1) name FROM sys.columns WHERE object_id = @oid AND column_id > @apr ORDER BY column_id);

    IF @api IS NOT NULL AND @next = 'EMP_IS_API_USER'
        PRINT 'A. EMP_IS_API_USER already right after EMP_IS_TRAVEL_APPROVER';
    ELSE
    BEGIN
        IF OBJECT_ID(N'dbo.' + @bak, 'U') IS NOT NULL
            THROW 50122, 'Stopped, nothing changed: dbo.T_M_EMPLOYEE_DETAILS_V1_BAK_API_20261218 already exists. Rename or drop it first.', 1;
        IF EXISTS (SELECT 1 FROM sys.foreign_keys WHERE referenced_object_id = @oid)
            THROW 50123, 'Stopped, nothing changed: other tables have foreign keys to T_M_EMPLOYEE_DETAILS_V1.', 1;
        IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = @oid AND type NOT IN (0, 1, 2))
            THROW 50124, 'Stopped, nothing changed: T_M_EMPLOYEE_DETAILS_V1 has an index kind this script does not copy (columnstore, xml, spatial).', 1;

        /* the new column list: every column in its order, EMP_IS_API_USER right after EMP_IS_TRAVEL_APPROVER */
        DECLARE @c TABLE (ord INT IDENTITY(1, 1), name SYSNAME, def NVARCHAR(MAX), src NVARCHAR(MAX) NULL);
        INSERT @c (name, def, src)
        SELECT x.name, x.def, x.src FROM (
            SELECT c.column_id * 10 AS k, c.name,
                   QUOTENAME(c.name) + N' ' +
                   CASE WHEN c.is_computed = 1 THEN N'AS ' + cc.definition + IIF(cc.is_persisted = 1, N' PERSISTED', N'')
                   ELSE
                       CASE WHEN t.name IN ('varchar', 'char', 'varbinary', 'binary') THEN t.name + N'(' + IIF(c.max_length = -1, N'MAX', CAST(c.max_length AS NVARCHAR(10))) + N')'
                            WHEN t.name IN ('nvarchar', 'nchar') THEN t.name + N'(' + IIF(c.max_length = -1, N'MAX', CAST(c.max_length / 2 AS NVARCHAR(10))) + N')'
                            WHEN t.name IN ('decimal', 'numeric') THEN t.name + N'(' + CAST(c.precision AS NVARCHAR(5)) + N',' + CAST(c.scale AS NVARCHAR(5)) + N')'
                            WHEN t.name IN ('datetime2', 'time', 'datetimeoffset') THEN t.name + N'(' + CAST(c.scale AS NVARCHAR(5)) + N')'
                            WHEN t.name = 'float' THEN N'float(' + CAST(c.precision AS NVARCHAR(5)) + N')'
                            WHEN t.is_user_defined = 1 THEN QUOTENAME(SCHEMA_NAME(t.schema_id)) + N'.' + QUOTENAME(t.name)
                            ELSE t.name END
                       + IIF(c.collation_name IS NOT NULL AND t.is_user_defined = 0, N' COLLATE ' + c.collation_name, N'')
                       + IIF(ic.column_id IS NOT NULL, N' IDENTITY(' + CAST(ic.seed_value AS NVARCHAR(30)) + N',' + CAST(ic.increment_value AS NVARCHAR(30)) + N')', N'')
                       + IIF(c.is_nullable = 1, N' NULL', N' NOT NULL')
                   END AS def,
                   CASE WHEN c.is_computed = 1 OR t.name IN ('timestamp', 'rowversion') THEN NULL ELSE QUOTENAME(c.name) END AS src
            FROM sys.columns c
            JOIN sys.types t ON t.user_type_id = c.user_type_id
            LEFT JOIN sys.computed_columns cc ON cc.object_id = c.object_id AND cc.column_id = c.column_id
            LEFT JOIN sys.identity_columns ic ON ic.object_id = c.object_id AND ic.column_id = c.column_id
            WHERE c.object_id = @oid AND c.name <> 'EMP_IS_API_USER'
            UNION ALL
            SELECT @apr * 10 + 5, N'EMP_IS_API_USER', N'[EMP_IS_API_USER] bit NOT NULL',
                   IIF(@api IS NULL, N'CAST(0 AS bit)', N'ISNULL([EMP_IS_API_USER], 0)')
        ) x ORDER BY x.k;

        DECLARE @sql NVARCHAR(MAX) = N'CREATE TABLE dbo.T_M_EMPLOYEE_DETAILS_V1_NEW (' + (SELECT STRING_AGG(CAST(def AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY ord) FROM @c) + N');';
        EXEC sys.sp_executesql @sql;

        DECLARE @hasId BIT = IIF(EXISTS (SELECT 1 FROM sys.identity_columns WHERE object_id = @oid), 1, 0);
        SET @sql = IIF(@hasId = 1, N'SET IDENTITY_INSERT dbo.T_M_EMPLOYEE_DETAILS_V1_NEW ON; ', N'')
                 + N'INSERT INTO dbo.T_M_EMPLOYEE_DETAILS_V1_NEW (' + (SELECT STRING_AGG(CAST(QUOTENAME(name) AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY ord) FROM @c WHERE src IS NOT NULL)
                 + N') SELECT ' + (SELECT STRING_AGG(CAST(src AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY ord) FROM @c WHERE src IS NOT NULL)
                 + N' FROM dbo.T_M_EMPLOYEE_DETAILS_V1; '
                 + IIF(@hasId = 1, N'SET IDENTITY_INSERT dbo.T_M_EMPLOYEE_DETAILS_V1_NEW OFF;', N'');
        EXEC sys.sp_executesql @sql;
        DECLARE @oldIdent NUMERIC(38, 0) = IIF(@hasId = 1, IDENT_CURRENT(N'dbo.T_M_EMPLOYEE_DETAILS_V1'), NULL);
        DECLARE @n1 BIGINT, @n2 BIGINT;
        SELECT @n1 = COUNT_BIG(*) FROM dbo.T_M_EMPLOYEE_DETAILS_V1;
        EXEC sys.sp_executesql N'SELECT @n = COUNT_BIG(*) FROM dbo.T_M_EMPLOYEE_DETAILS_V1_NEW', N'@n BIGINT OUTPUT', @n = @n2 OUTPUT;
        IF @n1 <> @n2 THROW 50125, 'Row count differs after the copy: rolled back.', 1;
        PRINT CONCAT('A. rows copied: ', @n2);

        /* what the old table has, to build on the new one */
        DECLARE @rebuild TABLE (ord INT IDENTITY(1, 1), stmt NVARCHAR(MAX));
        -- defaults
        INSERT @rebuild (stmt)
        SELECT N'ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD CONSTRAINT ' + QUOTENAME(d.name) + N' DEFAULT ' + d.definition + N' FOR ' + QUOTENAME(c.name) + N';'
        FROM sys.default_constraints d JOIN sys.columns c ON c.object_id = d.parent_object_id AND c.column_id = d.parent_column_id
        WHERE d.parent_object_id = @oid AND c.name <> 'EMP_IS_API_USER';
        INSERT @rebuild (stmt) VALUES (N'ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD CONSTRAINT DF_EMP_V1_IS_API_USER DEFAULT ((0)) FOR EMP_IS_API_USER;');
        -- primary key / unique constraints
        INSERT @rebuild (stmt)
        SELECT N'ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD CONSTRAINT ' + QUOTENAME(i.name) + IIF(i.is_primary_key = 1, N' PRIMARY KEY ', N' UNIQUE ')
             + i.type_desc COLLATE DATABASE_DEFAULT + N' (' + k.cols + N');'
        FROM sys.indexes i
        CROSS APPLY (SELECT STRING_AGG(CAST(QUOTENAME(c.name) + IIF(ic.is_descending_key = 1, N' DESC', N' ASC') AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY ic.key_ordinal) AS cols
                     FROM sys.index_columns ic JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                     WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0) k
        WHERE i.object_id = @oid AND (i.is_primary_key = 1 OR i.is_unique_constraint = 1);
        -- other indexes
        INSERT @rebuild (stmt)
        SELECT N'CREATE ' + IIF(i.is_unique = 1, N'UNIQUE ', N'') + i.type_desc COLLATE DATABASE_DEFAULT + N' INDEX ' + QUOTENAME(i.name) + N' ON dbo.T_M_EMPLOYEE_DETAILS_V1 (' + k.cols + N')'
             + ISNULL(N' INCLUDE (' + inc.cols + N')', N'') + ISNULL(N' WHERE ' + i.filter_definition, N'') + N';'
        FROM sys.indexes i
        CROSS APPLY (SELECT STRING_AGG(CAST(QUOTENAME(c.name) + IIF(ic.is_descending_key = 1, N' DESC', N' ASC') AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY ic.key_ordinal) AS cols
                     FROM sys.index_columns ic JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                     WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0) k
        OUTER APPLY (SELECT STRING_AGG(CAST(QUOTENAME(c.name) AS NVARCHAR(MAX)), N', ') AS cols
                     FROM sys.index_columns ic JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                     WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 1) inc
        WHERE i.object_id = @oid AND i.type IN (1, 2) AND i.is_primary_key = 0 AND i.is_unique_constraint = 0;
        -- check constraints
        INSERT @rebuild (stmt)
        SELECT N'ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT ' + QUOTENAME(k.name) + N' CHECK ' + k.definition + N';'
        FROM sys.check_constraints k WHERE k.parent_object_id = @oid;
        -- foreign keys of this table
        INSERT @rebuild (stmt)
        SELECT N'ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT ' + QUOTENAME(f.name) + N' FOREIGN KEY (' + x.pc + N') REFERENCES '
             + QUOTENAME(OBJECT_SCHEMA_NAME(f.referenced_object_id)) + N'.' + QUOTENAME(OBJECT_NAME(f.referenced_object_id)) + N' (' + x.rc + N')'
             + N' ON DELETE ' + REPLACE(f.delete_referential_action_desc, N'_', N' ') + N' ON UPDATE ' + REPLACE(f.update_referential_action_desc, N'_', N' ') + N';'
        FROM sys.foreign_keys f
        CROSS APPLY (SELECT STRING_AGG(CAST(QUOTENAME(pc.name) AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY fc.constraint_column_id) AS pc,
                            STRING_AGG(CAST(QUOTENAME(rc.name) AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY fc.constraint_column_id) AS rc
                     FROM sys.foreign_key_columns fc
                     JOIN sys.columns pc ON pc.object_id = fc.parent_object_id AND pc.column_id = fc.parent_column_id
                     JOIN sys.columns rc ON rc.object_id = fc.referenced_object_id AND rc.column_id = fc.referenced_column_id
                     WHERE fc.constraint_object_id = f.object_id) x
        WHERE f.parent_object_id = @oid;
        -- permissions on the table
        INSERT @rebuild (stmt)
        SELECT IIF(p.state = 'D', N'DENY ', N'GRANT ') + p.permission_name COLLATE DATABASE_DEFAULT + N' ON dbo.T_M_EMPLOYEE_DETAILS_V1 TO ' + QUOTENAME(USER_NAME(p.grantee_principal_id))
             + IIF(p.state = 'W', N' WITH GRANT OPTION', N'') + N';'
        FROM sys.database_permissions p WHERE p.class = 1 AND p.major_id = @oid AND p.minor_id = 0;
        -- triggers: their text is kept, they are dropped from the old table and created on the new one
        DECLARE @trg TABLE (name SYSNAME, def NVARCHAR(MAX));
        INSERT @trg SELECT t.name, m.definition FROM sys.triggers t JOIN sys.sql_modules m ON m.object_id = t.object_id WHERE t.parent_id = @oid;

        /* keep the old table under the backup name; its constraint names are schema-wide, so they get a suffix */
        DECLARE @nm SYSNAME, @from NVARCHAR(400), @to SYSNAME;
        DECLARE t CURSOR LOCAL FAST_FORWARD FOR SELECT name FROM @trg;
        OPEN t; FETCH NEXT FROM t INTO @nm;
        WHILE @@FETCH_STATUS = 0 BEGIN SET @sql = N'DROP TRIGGER dbo.' + QUOTENAME(@nm) + N';'; EXEC sys.sp_executesql @sql; FETCH NEXT FROM t INTO @nm; END
        CLOSE t; DEALLOCATE t;
        DECLARE k CURSOR LOCAL FAST_FORWARD FOR SELECT name FROM sys.objects WHERE parent_object_id = @oid AND type IN ('PK', 'UQ', 'C', 'D', 'F');
        OPEN k; FETCH NEXT FROM k INTO @nm;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @from = N'dbo.' + QUOTENAME(@nm); SET @to = LEFT(@nm, 100) + N'_BAKAPI';
            EXEC sys.sp_rename @from, @to, N'OBJECT';
            FETCH NEXT FROM k INTO @nm;
        END
        CLOSE k; DEALLOCATE k;
        EXEC sys.sp_rename N'dbo.T_M_EMPLOYEE_DETAILS_V1', @bak, N'OBJECT';
        EXEC sys.sp_rename N'dbo.T_M_EMPLOYEE_DETAILS_V1_NEW', N'T_M_EMPLOYEE_DETAILS_V1', N'OBJECT';
        PRINT 'A. old table kept as dbo.T_M_EMPLOYEE_DETAILS_V1_BAK_API_20261218';
        -- the next EMP_RCODE continues from the old table's counter, never reusing a number
        IF @oldIdent IS NOT NULL AND @oldIdent > ISNULL(IDENT_CURRENT(N'dbo.T_M_EMPLOYEE_DETAILS_V1'), 0)
        BEGIN SET @sql = N'DBCC CHECKIDENT (''dbo.T_M_EMPLOYEE_DETAILS_V1'', RESEED, ' + CAST(@oldIdent AS NVARCHAR(40)) + N') WITH NO_INFOMSGS;'; EXEC sys.sp_executesql @sql; END

        DECLARE @i INT = 1, @max INT = (SELECT MAX(ord) FROM @rebuild);
        WHILE @i <= @max BEGIN SELECT @sql = stmt FROM @rebuild WHERE ord = @i; EXEC sys.sp_executesql @sql; SET @i += 1; END
        DECLARE t2 CURSOR LOCAL FAST_FORWARD FOR SELECT def FROM @trg;
        OPEN t2; FETCH NEXT FROM t2 INTO @sql;
        WHILE @@FETCH_STATUS = 0 BEGIN EXEC sys.sp_executesql @sql; FETCH NEXT FROM t2 INTO @sql; END
        CLOSE t2; DEALLOCATE t2;
        DECLARE @nt INT = (SELECT COUNT(*) FROM @trg);
        PRINT CONCAT('A. T_M_EMPLOYEE_DETAILS_V1 built with EMP_IS_API_USER after EMP_IS_TRAVEL_APPROVER (', @max, ' keys, indexes, checks, defaults; ', @nt, ' triggers)');
    END
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH
GO
/* ------------------------------------------------------------------ PART B: book type codes T/D/C -> EB/TD/TC */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @map TABLE (o VARCHAR(2) PRIMARY KEY, n VARCHAR(2));
    INSERT @map VALUES ('T', 'EB'), ('D', 'TD'), ('C', 'TC');

    -- lookup
    UPDATE l SET l.LKP_CODE = m.n
    FROM dbo.T_M_LOOKUP_CODES l JOIN @map m ON RTRIM(l.LKP_CODE) = m.o
    WHERE l.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE'
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES x WHERE x.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE' AND RTRIM(x.LKP_CODE) = m.n);   -- no tenant column on every database
    PRINT CONCAT('B. lookup EMPLOYEE_BOOK_TYPE codes changed: ', @@ROWCOUNT);

    -- T_M_EMPLOYEE_DETAILS_V1: check constraint and data
    EXEC (N'IF OBJECT_ID(''dbo.CK_EMP_V1_BOOK_TYPE'', ''C'') IS NOT NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 DROP CONSTRAINT CK_EMP_V1_BOOK_TYPE;');
    UPDATE e SET e.EMP_BOOK_TYPE = m.n FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e JOIN @map m ON UPPER(LTRIM(RTRIM(e.EMP_BOOK_TYPE))) = m.o;
    PRINT CONCAT('B. T_M_EMPLOYEE_DETAILS_V1 book types changed: ', @@ROWCOUNT);
    EXEC (N'ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT CK_EMP_V1_BOOK_TYPE
             CHECK (EMP_BOOK_TYPE IS NULL OR EMP_BOOK_TYPE IN ('''', ''EB'', ''TD'', ''TC''));');

    -- T_M_EMPLOYEE (sign-in reads its EMP_BOOK_TYPE): wide enough for two letters, data, default EB
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE', 'U') IS NOT NULL AND COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_BOOK_TYPE') IS NOT NULL
    BEGIN
        DECLARE @df SYSNAME = (SELECT d.name FROM sys.default_constraints d JOIN sys.columns c ON c.object_id = d.parent_object_id AND c.column_id = d.parent_column_id
                               WHERE d.parent_object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND c.name = 'EMP_BOOK_TYPE');
        DECLARE @s NVARCHAR(MAX);
        IF @df IS NOT NULL BEGIN SET @s = N'ALTER TABLE dbo.T_M_EMPLOYEE DROP CONSTRAINT ' + QUOTENAME(@df) + N';'; EXEC sys.sp_executesql @s; END
        IF COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_BOOK_TYPE') < 2
        BEGIN
            SET @s = N'ALTER TABLE dbo.T_M_EMPLOYEE ALTER COLUMN EMP_BOOK_TYPE VARCHAR(2) '
                   + IIF((SELECT is_nullable FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND name = 'EMP_BOOK_TYPE') = 1, N'NULL', N'NOT NULL') + N';';
            EXEC sys.sp_executesql @s;
            PRINT 'B. T_M_EMPLOYEE.EMP_BOOK_TYPE is now varchar(2)';
        END
        EXEC (N'UPDATE e SET e.EMP_BOOK_TYPE = CASE UPPER(LTRIM(RTRIM(e.EMP_BOOK_TYPE))) WHEN ''T'' THEN ''EB'' WHEN ''D'' THEN ''TD'' WHEN ''C'' THEN ''TC'' END
                FROM dbo.T_M_EMPLOYEE e WHERE UPPER(LTRIM(RTRIM(e.EMP_BOOK_TYPE))) IN (''T'', ''D'', ''C'');
                PRINT CONCAT(''B. T_M_EMPLOYEE book types changed: '', @@ROWCOUNT);');
        SET @s = N'ALTER TABLE dbo.T_M_EMPLOYEE ADD CONSTRAINT ' + QUOTENAME(ISNULL(@df, N'DF_EMP_BOOK_TYPE')) + N' DEFAULT (''EB'') FOR EMP_BOOK_TYPE;';
        EXEC sys.sp_executesql @s;
    END

    -- approver rows: comma lists, each code on its own
    IF COL_LENGTH(N'dbo.T_M_APPROVER_DETAILS', 'APD_BOOKING_TYPE') IS NOT NULL
    BEGIN
        EXEC (N'UPDATE a SET a.APD_BOOKING_TYPE = x.v
                FROM dbo.T_M_APPROVER_DETAILS a
                CROSS APPLY (SELECT STRING_AGG(CASE UPPER(LTRIM(RTRIM(s.value))) WHEN ''T'' THEN ''EB'' WHEN ''D'' THEN ''TD'' WHEN ''C'' THEN ''TC'' ELSE LTRIM(RTRIM(s.value)) END, '','')
                                    WITHIN GROUP (ORDER BY s.ordinal) AS v
                             FROM STRING_SPLIT(a.APD_BOOKING_TYPE, '','', 1) s) x
                WHERE EXISTS (SELECT 1 FROM STRING_SPLIT(a.APD_BOOKING_TYPE, '','') s WHERE UPPER(LTRIM(RTRIM(s.value))) IN (''T'', ''D'', ''C''));
                PRINT CONCAT(''B. T_M_APPROVER_DETAILS booking types changed: '', @@ROWCOUNT);');
    END

    -- invitations and upload staging (one code per row)
    IF COL_LENGTH(N'dbo.T_EBU_INVITATION', 'INV_BOOKING_TYPE') IS NOT NULL
        EXEC (N'UPDATE dbo.T_EBU_INVITATION SET INV_BOOKING_TYPE = CASE UPPER(LTRIM(RTRIM(INV_BOOKING_TYPE))) WHEN ''T'' THEN ''EB'' WHEN ''D'' THEN ''TD'' ELSE ''TC'' END
                WHERE UPPER(LTRIM(RTRIM(INV_BOOKING_TYPE))) IN (''T'', ''D'', ''C''); PRINT CONCAT(''B. T_EBU_INVITATION changed: '', @@ROWCOUNT);');
    IF COL_LENGTH(N'dbo.T_EBU_INVITATION_STAGING', 'BOOKING_TYPE') IS NOT NULL
        EXEC (N'UPDATE dbo.T_EBU_INVITATION_STAGING SET BOOKING_TYPE = CASE UPPER(LTRIM(RTRIM(BOOKING_TYPE))) WHEN N''T'' THEN N''EB'' WHEN N''D'' THEN N''TD'' ELSE N''TC'' END
                WHERE UPPER(LTRIM(RTRIM(BOOKING_TYPE))) IN (N''T'', N''D'', N''C''); PRINT CONCAT(''B. T_EBU_INVITATION_STAGING changed: '', @@ROWCOUNT);');
    IF COL_LENGTH(N'dbo.T_EBU_EMPLOYEE_STAGING', 'EMP_BOOK_TYPE') IS NOT NULL
        EXEC (N'UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET EMP_BOOK_TYPE = CASE UPPER(LTRIM(RTRIM(EMP_BOOK_TYPE))) WHEN N''T'' THEN N''EB'' WHEN N''D'' THEN N''TD'' ELSE N''TC'' END
                WHERE UPPER(LTRIM(RTRIM(EMP_BOOK_TYPE))) IN (N''T'', N''D'', N''C''); PRINT CONCAT(''B. T_EBU_EMPLOYEE_STAGING changed: '', @@ROWCOUNT);');

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH
GO
/* ------------------------------------------------------------------ PART C: procedures */
BEGIN TRY
    BEGIN TRANSACTION;
    -- r = 1: required (Employee Creation's own procedures; a missing text stops the script), 0: a warning only (usp_RP_ManageApprovers is installed again, already changed, by Approver_Mapping_Procedures.sql)
    DECLARE @p TABLE (ord INT IDENTITY(1, 1), proc_name SYSNAME, old NVARCHAR(400), new NVARCHAR(400), r BIT);
    INSERT @p (proc_name, old, new, r) VALUES
     (N'P_EMP_V1_SAVE', N'@IsTravelApprover BIT          = 0,',
                        N'@IsTravelApprover BIT          = 0,' + CHAR(13) + CHAR(10) + N'    @IsApiUser        BIT          = NULL,   -- API user: INSERT NULL = 0, UPDATE NULL = keep', 1),
     (N'P_EMP_V1_SAVE', N'EMP_IS_TRAVEL_APPROVER = @IsTravelApprover,',
                        N'EMP_IS_TRAVEL_APPROVER = @IsTravelApprover, EMP_IS_API_USER = ISNULL(@IsApiUser, EMP_IS_API_USER),', 1),
     (N'P_EMP_V1_SAVE', N'EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER, EMP_MEAL_PREFERENCE',
                        N'EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER, EMP_IS_API_USER, EMP_MEAL_PREFERENCE', 1),
     (N'P_EMP_V1_SAVE', N'@PassengerType, @IsTravelApprover, @Meal',
                        N'@PassengerType, @IsTravelApprover, ISNULL(@IsApiUser, 0), @Meal', 1),
     (N'P_EMP_V1_GET',  N'e.EMP_IS_TRAVEL_APPROVER, e.EMP_LOGIN_STATUS',
                        N'e.EMP_IS_TRAVEL_APPROVER, e.EMP_IS_API_USER, e.EMP_LOGIN_STATUS', 1),
     (N'usp_RP_ManageApprovers', N'bt NOT IN ('''', ''T'', ''D'', ''C'')', N'bt NOT IN ('''', ''EB'', ''TD'', ''TC'')', 0),
     (N'P_FETCH_UPDATE_EMPLOYEES', N'@EMP_BOOK_TYPE                  CHAR(1)        = NULL,   -- v140d lookup EMPLOYEE_BOOK_TYPE (T self, C coordinator, D travel desk); INSERT: NULL = T; UPDATE: NULL = keep',
                                   N'@EMP_BOOK_TYPE                  VARCHAR(2)     = NULL,   -- lookup EMPLOYEE_BOOK_TYPE (EB self, TC coordinator, TD travel desk); INSERT: NULL = EB; UPDATE: NULL = keep', 0),
     (N'P_FETCH_UPDATE_EMPLOYEES', N'ISNULL(@EMP_BOOK_TYPE, ''T'')', N'ISNULL(@EMP_BOOK_TYPE, ''EB'')', 0),
     (N'P_FETCH_BOOKING_TRAVELLER_OPTIONS', N'E.EMP_BOOK_TYPE IN (''C'', ''D'')', N'E.EMP_BOOK_TYPE IN (''TC'', ''TD'')', 0),
     (N'P_T_FETCH_PNR_DETAILS', N'CASE E.EMP_BOOK_TYPE WHEN ''C'' THEN ''Coordinator booking'' WHEN ''D'' THEN',
                                N'CASE E.EMP_BOOK_TYPE WHEN ''TC'' THEN ''Coordinator booking'' WHEN ''TD'' THEN', 0),
     (N'P_FETCH_AIR_VIEW_PNR_DETAILS_B2E', N'CASE E.EMP_BOOK_TYPE WHEN ''C'' THEN ''Coordinator booking'' WHEN ''D'' THEN',
                                           N'CASE E.EMP_BOOK_TYPE WHEN ''TC'' THEN ''Coordinator booking'' WHEN ''TD'' THEN', 0),
     (N'P_FETCH_TICKET_COPY_B2E', N'CASE E.EMP_BOOK_TYPE WHEN ''C'' THEN ''Coordinator booking'' WHEN ''D'' THEN',
                                  N'CASE E.EMP_BOOK_TYPE WHEN ''TC'' THEN ''Coordinator booking'' WHEN ''TD'' THEN', 0);

    DECLARE @name SYSNAME, @def NVARCHAR(MAX), @changed BIT, @old NVARCHAR(400), @new NVARCHAR(400), @req BIT, @warn NVARCHAR(MAX) = N'';
    DECLARE pc CURSOR LOCAL STATIC FOR SELECT DISTINCT proc_name FROM @p;
    OPEN pc; FETCH NEXT FROM pc INTO @name;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @def = OBJECT_DEFINITION(OBJECT_ID(N'dbo.' + @name));
        SET @changed = 0;
        IF @def IS NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM @p WHERE proc_name = @name AND r = 1) THROW 50130, 'A required procedure is missing (P_EMP_V1_SAVE or P_EMP_V1_GET): rolled back.', 1;
            SET @warn += N' ' + @name + N' (not on this database);';
        END
        ELSE
        BEGIN
            DECLARE ec CURSOR LOCAL STATIC FOR SELECT old, new, r FROM @p WHERE proc_name = @name ORDER BY ord;
            OPEN ec; FETCH NEXT FROM ec INTO @old, @new, @req;
            WHILE @@FETCH_STATUS = 0
            BEGIN
                IF CHARINDEX(@new, @def) > 0 OR (@name = N'P_EMP_V1_SAVE' AND @old LIKE N'@IsTravelApprover%' AND CHARINDEX(N'@IsApiUser ', @def) > 0)
                    SET @changed = @changed;                                -- already done
                ELSE IF CHARINDEX(@old, @def) > 0
                BEGIN SET @def = REPLACE(@def, @old, @new); SET @changed = 1; END
                ELSE IF @req = 1
                BEGIN
                    DECLARE @msg NVARCHAR(600) = CONCAT(N'Stopped, rolled back: ', @name, N' does not contain the expected text: ', LEFT(@old, 120));
                    THROW 50131, @msg, 1;
                END
                ELSE SET @warn += N' ' + @name + N' (text differs: ' + LEFT(@old, 60) + N');';
                FETCH NEXT FROM ec INTO @old, @new, @req;
            END
            CLOSE ec; DEALLOCATE ec;

            IF @changed = 1
            BEGIN
                -- the first CREATE that starts the object becomes CREATE OR ALTER (keeps its permissions)
                DECLARE @at INT = CHARINDEX(N'CREATE', @def), @rest NVARCHAR(40), @ok BIT = 0;
                WHILE @at > 0 AND @ok = 0
                BEGIN
                    SET @rest = UPPER(LTRIM(REPLACE(REPLACE(REPLACE(SUBSTRING(@def, @at + 6, 40), CHAR(9), N' '), CHAR(13), N' '), CHAR(10), N' ')));
                    IF SUBSTRING(@def, @at + 6, 1) IN (N' ', CHAR(9), CHAR(13), CHAR(10)) AND (@rest LIKE N'PROC%' OR @rest LIKE N'OR ALTER%') SET @ok = 1;
                    ELSE SET @at = CHARINDEX(N'CREATE', @def, @at + 6);
                END
                IF @ok = 0 THROW 50132, 'A procedure could not be rewritten (no CREATE PROCEDURE found): rolled back.', 1;
                IF @rest NOT LIKE N'OR ALTER%' SET @def = STUFF(@def, @at, 6, N'CREATE OR ALTER');
                EXEC sys.sp_executesql @def;
                PRINT CONCAT('C. changed: ', @name);
            END
            ELSE PRINT CONCAT('C. already up to date: ', @name);
        END
        FETCH NEXT FROM pc INTO @name;
    END
    CLOSE pc; DEALLOCATE pc;
    IF @warn <> N'' PRINT CONCAT('C. WARNING, not changed (check by hand):', @warn);
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH
GO
GO

-- ## check: employee change finished
IF COL_LENGTH('dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_IS_API_USER') IS NULL OR EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES WHERE LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE' AND RTRIM(LKP_CODE) IN ('T', 'D', 'C'))
BEGIN
    RAISERROR('Stopped: the employee change (API user column / book type codes) did not finish (see the error above). Nothing after this runs.', 16, 1);
    SET NOEXEC ON;
END
GO
-- ##########################################################################################################
-- ## Beta_Employee_Id_Sequence_20261218.sql
-- ##########################################################################################################
/* ==========================================================================================================
   Employee ids (P_EMP_V1_SAVE -> P_UPDATE_NEXT_REFERENCE_CODE, entity E): every tenant needs one row in
   T_M_REFERENCE_SEQUENCE, or a new employee fails with "Reference sequence not configured for this tenant/entity"
   (the app shows: We could not save the profile). Adds the missing rows: prefix <tenant>E, 6 digits, counting on
   from the tenant's highest employee id already used (T_M_EMPLOYEE_DETAILS_V1 and T_M_EMPLOYEE). Existing rows are
   not touched. Safe to run again.
   ========================================================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.T_M_REFERENCE_SEQUENCE', N'U') IS NULL
    RAISERROR('T_M_REFERENCE_SEQUENCE is missing on this database: employee ids cannot be made.', 16, 1);
ELSE
BEGIN
    DECLARE @t TABLE (tenant CHAR(4) PRIMARY KEY);
    -- the tenants this database knows: those with any reference sequence, and those with corporates
    INSERT @t SELECT DISTINCT RSQ_TENANT_ID FROM dbo.T_M_REFERENCE_SEQUENCE WHERE RSQ_TENANT_ID LIKE 'AA[0-9][0-9]';
    IF OBJECT_ID(N'dbo.T_M_CLIENT', N'U') IS NOT NULL
        INSERT @t SELECT DISTINCT CLI_TENANT_ID FROM dbo.T_M_CLIENT c
        WHERE CLI_TENANT_ID LIKE 'AA[0-9][0-9]' AND NOT EXISTS (SELECT 1 FROM @t x WHERE x.tenant = c.CLI_TENANT_ID);

    DECLARE @used TABLE (tenant CHAR(4), n INT);
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'U') IS NOT NULL
        INSERT @used EXEC (N'SELECT EMP_TENANT_ID, TRY_CAST(SUBSTRING(EMP_ID, 6, 10) AS INT) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WHERE EMP_ID LIKE ''AA[0-9][0-9]E%''');
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_ID') IS NOT NULL
        INSERT @used EXEC (N'SELECT LEFT(EMP_ID, 4), TRY_CAST(SUBSTRING(EMP_ID, 6, 10) AS INT) FROM dbo.T_M_EMPLOYEE WHERE EMP_ID LIKE ''AA[0-9][0-9]E%''');

    INSERT INTO dbo.T_M_REFERENCE_SEQUENCE (RSQ_TENANT_ID, RSQ_ENTITY_TYPE, RSQ_PREFIX, RSQ_CURRENT_VALUE, RSQ_WIDTH, RSQ_CREATED_BY)
    SELECT t.tenant, 'E', t.tenant + 'E', ISNULL((SELECT MAX(u.n) FROM @used u WHERE u.tenant = t.tenant), 0), 6, 'deploy'
    FROM @t t
    WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_REFERENCE_SEQUENCE r WHERE r.RSQ_TENANT_ID = t.tenant AND r.RSQ_ENTITY_TYPE = 'E');
    PRINT CONCAT('S. employee id sequences added: ', @@ROWCOUNT);

    -- a row that exists but is behind the ids already used would hand out a taken id: move it forward
    UPDATE r SET RSQ_CURRENT_VALUE = m.n
    FROM dbo.T_M_REFERENCE_SEQUENCE r
    JOIN (SELECT tenant, MAX(n) n FROM @used GROUP BY tenant) m ON m.tenant = r.RSQ_TENANT_ID
    WHERE r.RSQ_ENTITY_TYPE = 'E' AND r.RSQ_CURRENT_VALUE < m.n;
    PRINT CONCAT('S. employee id sequences moved forward: ', @@ROWCOUNT);
END
GO

-- ##########################################################################################################
-- ## Approver_Mapping_Procedures.sql
-- ##########################################################################################################
/* ==========================================================================================================
   Rights & Policies: Approver Details mapping stored in dbo.T_M_APPROVER_DETAILS (2026-12-18).
   Run the whole file (SSMS: F5). Safe to run again.

   T_M_APPROVER_DETAILS holds the approver mapping of three writers, each touching only its own rows:
     - Rights & Policies (api/user/corporate-approvers/manage, dbo.usp_RP_ManageApprovers): its product codes
       ('ALL' = every product, or AIRD, AIRI, ANCI, RES, BUSD, ... sent by the app), for an employee
       (APD_EMP_CODE = employee code, APD_LEVELS NULL) or a hierarchy combination: one copy per employee it reaches
       (APD_EMP_CODE = that employee's code, APD_LEVELS = the level ids), or APD_EMP_CODE = '' while it reaches nobody.
     - Employee Creation (P_EMP_V1_SAVE / P_EMP_V1_GET) and Employee Bulk Upload / Update: the tenant's
       products (T_M_TENANT_PRODUCT: AIR, HTL, ...), per employee.
   Nothing else of the Rights & Policies approver set-up is stored here (no escalation / booking options).
   ========================================================================================================== */
SET NOCOUNT ON;
GO
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_LEVELS') IS NULL
    ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD APD_LEVELS VARCHAR(500) NULL;   -- hierarchy combination (level ids), Rights & Policies only
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.T_M_APPROVER_DETAILS') AND name = 'IX_APD_RP_TARGET')
    CREATE INDEX IX_APD_RP_TARGET ON dbo.T_M_APPROVER_DETAILS (APD_TENANT_ID, APD_STATUS, APD_CLIENT_ID, APD_EMP_CODE)
        INCLUDE (APD_LEVELS, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_BOOKING_TYPE);
GO
/* ---------------------------------------------------------------------------------------------------------
   usp_RP_ManageApprovers
     @Action   GET  : the active mapping rows of @Products (two result sets: status, rows).
               SAVE : replaces the mapping of every target in @Targets with @Rows (all or nothing).
     @Products JSON ["ALL","AIRD",...]: the products the Rights & Policies screen owns. Rows of other products
               (Employee Creation's AIR / HTL) are never read or changed here.
     @Targets  JSON [{"c":client,"e":empCode,"l":levels}]: exactly one of e / l per target. A target sent with
               no rows loses its mapping.
     @Rows     JSON [{"c","e","l","p":product,"ap":approver email,"b":behalf-of email,"t":"APPROVAL|INTIMATION",
               "s":serial 1-9,"o":"OP,WP,...","bt":"T|D|C"}]
   Unchanged rows are not touched; changed or removed rows are set inactive (APD_STATUS 'I'); new rows are inserted.
   Result 1: STATUS 1 done / 0 refused (MESSAGE, CODE), CREATED, UPDATED. Result 2: the rows (GET) or nothing.
   --------------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RP_ManageApprovers
    @Action   VARCHAR(10),
    @TenantId CHAR(4),
    @UserId   VARCHAR(100) = NULL,
    @Products NVARCHAR(MAX) = NULL,
    @Targets  NVARCHAR(MAX) = NULL,
    @Rows     NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;

    DECLARE @p TABLE (p VARCHAR(20) NOT NULL PRIMARY KEY);
    IF ISJSON(ISNULL(@Products, N'[]')) = 1
        INSERT @p SELECT DISTINCT CAST(value AS VARCHAR(20)) FROM OPENJSON(ISNULL(@Products, N'[]')) WHERE NULLIF(LTRIM(value), '') IS NOT NULL;

    IF @Action = 'GET'
    BEGIN
        SELECT 1 AS STATUS, CAST(NULL AS NVARCHAR(400)) AS MESSAGE, CAST(NULL AS VARCHAR(20)) AS CODE, CAST(NULL AS INT) AS CREATED, CAST(NULL AS INT) AS UPDATED;
        SELECT a.APD_CLIENT_ID AS CLIENT_ID, ISNULL(a.APD_EMP_CODE, '') AS EMP_CODE, ISNULL(a.APD_LEVELS, '') AS LEVELS, a.APD_PRODUCT AS PRODUCT,
               a.APD_APPROVER AS APPROVER, a.APD_BEHALF_OF AS BEHALF_OF, ISNULL(a.APD_TYPE, 'APPROVAL') AS TYPE, ISNULL(a.APD_SERIAL, 1) AS SERIAL,
               a.APD_POLICIES AS POLICIES, a.APD_BOOKING_TYPE AS BOOKING_TYPE
        FROM dbo.T_M_APPROVER_DETAILS a WITH (NOLOCK)
        JOIN @p p ON p.p = a.APD_PRODUCT
        WHERE a.APD_TENANT_ID = @TenantId AND a.APD_STATUS = 'A'
        ORDER BY a.APD_CLIENT_ID, a.APD_EMP_CODE, a.APD_LEVELS, a.APD_PRODUCT, ISNULL(a.APD_SERIAL, 1), a.APD_RCODE;
        RETURN;
    END

    DECLARE @msg NVARCHAR(400) = NULL;
    IF @Action <> 'SAVE' SET @msg = N'Unknown action.';
    ELSE IF NOT EXISTS (SELECT 1 FROM @p) SET @msg = N'Name the products of the mapping.';
    ELSE IF ISJSON(ISNULL(@Targets, N'[]')) = 0 OR ISJSON(ISNULL(@Rows, N'[]')) = 0 SET @msg = N'The mapping is not valid JSON.';

    DECLARE @t TABLE (c VARCHAR(50) NOT NULL, e VARCHAR(50) NOT NULL, l VARCHAR(500) NOT NULL, PRIMARY KEY (c, e, l));
    DECLARE @r TABLE (i INT NOT NULL, c VARCHAR(50) NOT NULL, e VARCHAR(50) NOT NULL, l VARCHAR(500) NOT NULL, p VARCHAR(20) NOT NULL, ap VARCHAR(50) NOT NULL,
                      b VARCHAR(50) NOT NULL, t VARCHAR(20) NOT NULL, s INT NOT NULL, o VARCHAR(500) NOT NULL, bt VARCHAR(50) NOT NULL);
    IF @msg IS NULL
    BEGIN
        INSERT @t (c, e, l)
        SELECT DISTINCT LTRIM(RTRIM(ISNULL(j.c, ''))), LTRIM(RTRIM(ISNULL(j.e, ''))), LTRIM(RTRIM(ISNULL(j.l, '')))
        FROM OPENJSON(ISNULL(@Targets, N'[]')) WITH (c VARCHAR(50) '$.c', e VARCHAR(50) '$.e', l VARCHAR(500) '$.l') j;

        -- i: the row's position in the request, so approvers sharing a serial number keep their order (APD_RCODE)
        INSERT @r (i, c, e, l, p, ap, b, t, s, o, bt)
        SELECT MIN(x.i), x.c, x.e, x.l, x.p, x.ap, x.b, x.t, x.s, x.o, x.bt
        FROM (SELECT CAST(k.[key] AS INT) AS i, LTRIM(RTRIM(ISNULL(j.c, ''))) AS c, LTRIM(RTRIM(ISNULL(j.e, ''))) AS e, LTRIM(RTRIM(ISNULL(j.l, ''))) AS l,
                     ISNULL(j.p, '') AS p, LTRIM(RTRIM(ISNULL(j.ap, ''))) AS ap, LTRIM(RTRIM(ISNULL(j.b, ''))) AS b, UPPER(ISNULL(NULLIF(j.t, ''), 'APPROVAL')) AS t,
                     ISNULL(j.s, 1) AS s, ISNULL(j.o, '') AS o, ISNULL(j.bt, '') AS bt
              FROM OPENJSON(ISNULL(@Rows, N'[]')) k
              CROSS APPLY OPENJSON(k.value)
                   WITH (c VARCHAR(50) '$.c', e VARCHAR(50) '$.e', l VARCHAR(500) '$.l', p VARCHAR(20) '$.p', ap VARCHAR(50) '$.ap', b VARCHAR(50) '$.b',
                         t VARCHAR(20) '$.t', s INT '$.s', o VARCHAR(500) '$.o', bt VARCHAR(50) '$.bt') j) x
        GROUP BY x.c, x.e, x.l, x.p, x.ap, x.b, x.t, x.s, x.o, x.bt;

        IF NOT EXISTS (SELECT 1 FROM @t) SET @msg = N'There is nothing to save.';
        ELSE IF EXISTS (SELECT 1 FROM @t WHERE c = '' OR (e = '' AND l = ''))
            SET @msg = N'A mapping is for an employee and / or a hierarchy combination of a corporate.';
        ELSE IF EXISTS (SELECT 1 FROM @t t WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT x WITH (NOLOCK) WHERE x.CLI_TENANT_ID = @TenantId AND x.CLI_ID = t.c))
            SET @msg = N'A corporate of the mapping was not found.';
        ELSE IF EXISTS (SELECT 1 FROM @r r WHERE NOT EXISTS (SELECT 1 FROM @t t WHERE t.c = r.c AND t.e = r.e AND t.l = r.l))
            SET @msg = N'A mapping row is not for one of the targets sent.';
        ELSE IF EXISTS (SELECT 1 FROM @r r WHERE NOT EXISTS (SELECT 1 FROM @p p WHERE p.p = r.p))
            SET @msg = N'A mapping row has a product this screen does not manage.';
        ELSE IF EXISTS (SELECT 1 FROM @r WHERE ap = '' OR t NOT IN ('APPROVAL', 'INTIMATION') OR s NOT BETWEEN 1 AND 9 OR bt NOT IN ('', 'EB', 'TD', 'TC') OR b = ap)
            SET @msg = N'A mapping row is not valid (approver, type, serial 1-9, book type T / D / C).';
    END

    IF @msg IS NOT NULL
    BEGIN
        SELECT 0 AS STATUS, @msg AS MESSAGE, 'VALIDATION' AS CODE, CAST(NULL AS INT) AS CREATED, CAST(NULL AS INT) AS UPDATED;
        SELECT TOP (0) CAST(NULL AS VARCHAR(50)) AS CLIENT_ID;
        RETURN;
    END

    DECLARE @Now DATETIME = GETDATE(), @By VARCHAR(100) = LEFT(ISNULL(@UserId, 'Rights & Policies'), 100), @upd INT = 0, @ins INT = 0;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @lock INT;
        EXEC @lock = sp_getapplock @Resource = N'RP_APPROVERS', @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @lock < 0
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT 0 AS STATUS, N'Another approver save is running. Try again.' AS MESSAGE, 'BUSY' AS CODE, CAST(NULL AS INT) AS CREATED, CAST(NULL AS INT) AS UPDATED;
            SELECT TOP (0) CAST(NULL AS VARCHAR(50)) AS CLIENT_ID;
            RETURN;
        END

        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @By, APD_UPDATED_DATE = @Now
        FROM dbo.T_M_APPROVER_DETAILS x
        JOIN @t t ON t.c = x.APD_CLIENT_ID AND t.e = ISNULL(x.APD_EMP_CODE, '') AND t.l = ISNULL(x.APD_LEVELS, '')
        JOIN @p p ON p.p = x.APD_PRODUCT
        WHERE x.APD_TENANT_ID = @TenantId AND x.APD_STATUS = 'A'
          AND NOT EXISTS (SELECT 1 FROM @r r
                          WHERE r.c = x.APD_CLIENT_ID AND r.e = ISNULL(x.APD_EMP_CODE, '') AND r.l = ISNULL(x.APD_LEVELS, '') AND r.p = x.APD_PRODUCT
                            AND r.ap = x.APD_APPROVER AND r.b = ISNULL(x.APD_BEHALF_OF, '') AND r.t = ISNULL(x.APD_TYPE, 'APPROVAL')
                            AND r.s = ISNULL(x.APD_SERIAL, 1) AND r.o = ISNULL(x.APD_POLICIES, '') AND r.bt = ISNULL(x.APD_BOOKING_TYPE, ''));
        SET @upd = @@ROWCOUNT;

        INSERT INTO dbo.T_M_APPROVER_DETAILS
            (APD_EMP_CODE, APD_LEVELS, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS,
             APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
        SELECT r.e, NULLIF(r.l, ''), r.c, r.p, r.ap, NULLIF(r.b, ''), r.t, r.s, NULLIF(r.o, ''), 'A', @By, @Now, NULLIF(r.bt, ''), @TenantId
        FROM @r r
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                          WHERE x.APD_TENANT_ID = @TenantId AND x.APD_STATUS = 'A' AND x.APD_CLIENT_ID = r.c AND ISNULL(x.APD_EMP_CODE, '') = r.e
                            AND ISNULL(x.APD_LEVELS, '') = r.l AND x.APD_PRODUCT = r.p AND x.APD_APPROVER = r.ap AND ISNULL(x.APD_BEHALF_OF, '') = r.b
                            AND ISNULL(x.APD_TYPE, 'APPROVAL') = r.t AND ISNULL(x.APD_SERIAL, 1) = r.s AND ISNULL(x.APD_POLICIES, '') = r.o
                            AND ISNULL(x.APD_BOOKING_TYPE, '') = r.bt)
        ORDER BY r.i;
        SET @ins = @@ROWCOUNT;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH

    SELECT 1 AS STATUS, CAST(NULL AS NVARCHAR(400)) AS MESSAGE, CAST(NULL AS VARCHAR(20)) AS CODE, @ins AS CREATED, @upd AS UPDATED;
    SELECT TOP (0) CAST(NULL AS VARCHAR(50)) AS CLIENT_ID;
END
GO

/* ---------------------------------------------------------------------------------------------------------
   Employee Creation keeps to its own products (the tenant's, T_M_TENANT_PRODUCT): P_EMP_V1_SAVE no longer sets the
   Rights & Policies mapping rows of the employee inactive, P_EMP_V1_GET no longer returns them.
   Live TENANT_APP_DEV definitions of 2026-12-18 with only those lines added.
   --------------------------------------------------------------------------------------------------------- */

/* ----------------------------------------------------------------------------------------------------- SAVE (insert / update) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_SAVE
    @TenantId         CHAR(4),
    @UserId           VARCHAR(15),            -- OTA user (scope)
    @ByName           VARCHAR(100),           -- app user written to *_CREATED_BY / *_UPDATED_BY
    @EmpRcode         BIGINT       = NULL,    -- NULL = insert, else the employee to update
    @Version          INT          = NULL,    -- update: EMP_VERSION the form was loaded with (NULL = no check)
    @ClientId         VARCHAR(15)  = NULL,    -- insert only: corporate (read-only afterwards)
    @EmployeeCode     VARCHAR(50)  = NULL,    -- insert only: employee code (read-only afterwards)
    @Title            VARCHAR(10)  = NULL,
    @FirstName        VARCHAR(100) = NULL,
    @LastName         VARCHAR(100) = NULL,
    @Email            VARCHAR(150) = NULL,
    @Phone            VARCHAR(20)  = NULL,    -- "+91 9876543210"
    @AltEmail         VARCHAR(150) = NULL,
    @OfficePhone      VARCHAR(20)  = NULL,
    @Address          VARCHAR(250) = NULL,    -- address line 1 + CHAR(10) + line 2
    @AddressLandmark  VARCHAR(150) = NULL,
    @AddressCity      VARCHAR(100) = NULL,
    @AddressState     VARCHAR(100) = NULL,
    @AddressPin       VARCHAR(20)  = NULL,
    @AddressCountry   VARCHAR(100) = NULL,    -- ISO-2
    @AddressType      VARCHAR(20)  = NULL,    -- HOME | BUSINESS
    @Gender           VARCHAR(10)  = NULL,
    @EmergencyName    VARCHAR(100) = NULL,
    @EmergencyRelation VARCHAR(50) = NULL,
    @EmergencyPhone   VARCHAR(20)  = NULL,    -- "+91 9876543210"
    @DateOfBirth      DATE         = NULL,
    @Nationality      VARCHAR(100) = NULL,
    @Language         VARCHAR(10)  = NULL,
    @PassengerType    VARCHAR(20)  = NULL,
    @DateOfJoining    DATE         = NULL,
    @Par              VARCHAR(50)  = NULL,
    @NcDomTitle       VARCHAR(10)  = NULL,
    @NcDomFirstName   VARCHAR(100) = NULL,
    @NcDomLastName    VARCHAR(100) = NULL,    -- @NcDom* = domestic name
    @NcIntlTitle      VARCHAR(10)  = NULL,    -- international name
    @NcIntlFirstName  VARCHAR(100) = NULL,
    @NcIntlLastName   VARCHAR(100) = NULL,
    @BookType         VARCHAR(50)  = NULL,
    @IsTravelArranger BIT          = 0,
    @IsTravelApprover BIT          = 0,
    @IsApiUser        BIT          = NULL,   -- API user: INSERT NULL = 0, UPDATE NULL = keep
    @AllowLogin       BIT          = 0,
    @Meal             VARCHAR(50)  = NULL,
    @Wheelchair       BIT          = 0,
    @SeatWindow       INT          = NULL,    -- NULL not chosen, 0 chosen without priority, 1..3 priority
    @SeatMiddle       INT          = NULL,
    @SeatAisle        INT          = NULL,
    @OnBehalfEmail    VARCHAR(150) = NULL,    -- also gets the employee's confirmations and notifications
    @Hierarchy        NVARCHAR(MAX) = NULL,   -- [{"k":"<LVM_ID>","v":"<LVL_CODE>"}]
    @Documents        NVARCHAR(MAX) = NULL,   -- [{"t":"P","n":"<number>","c":"IN","e":"2031-01-31"}]: all documents; stored ones not listed are soft-deleted
    @Ffn              NVARCHAR(MAX) = NULL,   -- [{"a":"<airline>","n":"<number>"}]
    @Approvals        NVARCHAR(MAX) = NULL,   -- all approvers, one entry each, in order (i):
                                              -- [{"i":0,"p":"AIR","ap":"<email>","t":"APPROVAL","s":1,"b":"<behalf of email>","o":"OP,NC","bt":"T,D"}]
    @Result           INT          OUTPUT,    -- 0 ok, 1 not found / no access, 2 changed by someone else, 3 email taken, 4 code taken, 5 invalid hierarchy value
    @NewRcode         BIGINT       OUTPUT,
    @NewEmpId         VARCHAR(50)  OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @Result = NULL, @NewRcode = NULL, @NewEmpId = NULL;

    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NULLIF(@Email, '') IS NULL OR NULLIF(@FirstName, '') IS NULL OR NULLIF(@LastName, '') IS NULL
        THROW 50202, 'First name, last name and email are required.', 1;

    -- travel documents
    DECLARE @NoExpiry DATE = CASE WHEN COLUMNPROPERTY(OBJECT_ID('dbo.T_M_TRAVELLER_DOCUMENT'), 'PDO_EXPIRY_DATE', 'AllowsNull') = 1 THEN NULL ELSE '99991231' END;
    DECLARE @dj TABLE (t VARCHAR(10), n VARCHAR(50), c CHAR(2), e DATE);
    INSERT INTO @dj (t, n, c, e)
    SELECT NULLIF(j.t, ''), NULLIF(j.n, ''), NULLIF(j.c, ''), j.e
    FROM OPENJSON(ISNULL(@Documents, N'[]')) WITH (t VARCHAR(10) '$.t', n VARCHAR(50) '$.n', c CHAR(2) '$.c', e DATE '$.e') j;
    IF EXISTS (SELECT 1 FROM @dj WHERE t IS NULL OR t NOT IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T') OR n IS NULL OR c IS NULL OR (t IN ('P', 'V') AND e IS NULL))
        THROW 50203, 'A travel document needs a known type, its number and issuing country; a passport or visa also needs its expiry date.', 1;
    DECLARE @d TABLE (t VARCHAR(10) NOT NULL, n VARBINARY(512) NOT NULL, c CHAR(2) NOT NULL, e DATE NULL);
    INSERT INTO @d (t, n, c, e) SELECT t, CAST(n AS VARBINARY(512)), c, ISNULL(MAX(e), @NoExpiry) FROM @dj GROUP BY t, CAST(n AS VARBINARY(512)), c;

    DECLARE @Now  DATETIME     = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME);
    DECLARE @Now2 DATETIME2(7) = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME2(7));
    DECLARE @By15 VARCHAR(15)  = LEFT(@ByName, 15);

    -- an update keeps the stored corporate and code, whatever was passed
    IF @EmpRcode IS NOT NULL
    BEGIN
        SELECT @ClientId = NULL, @EmployeeCode = NULL;
        SELECT @ClientId = EMP_CLIENT_ID, @EmployeeCode = EMP_EMPLOYEE_CODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1
        WHERE EMP_RCODE = @EmpRcode AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
    END
    ELSE IF NULLIF(@EmployeeCode, '') IS NULL
        THROW 50204, 'Employee code is required.', 1;

    IF @ClientId IS NULL OR NOT EXISTS (
        SELECT 1 FROM dbo.T_M_CLIENT c
        WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = @ClientId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
    BEGIN
        SET @Result = 1; RETURN;
    END

    -- hierarchy: every chosen value must be one of the corporate's mapped values (same list the screen shows)
    CREATE TABLE #lv (CorporateId VARCHAR(15), LevelMasterId VARCHAR(20), LevelName NVARCHAR(400), DisplayOrder BIGINT, IsCostCenter BIT,
                      ValueId VARCHAR(20), ValueRcode BIGINT, ValueCode NVARCHAR(100), ValueName NVARCHAR(400));
    INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TenantId, @UserId = @UserId, @ClientId = @ClientId;

    DECLARE @h TABLE (k VARCHAR(20) NOT NULL, v VARCHAR(20) NOT NULL);
    INSERT INTO @h (k, v)
    SELECT DISTINCT j.k, j.v FROM OPENJSON(ISNULL(@Hierarchy, N'[]')) WITH (k VARCHAR(20) '$.k', v VARCHAR(20) '$.v') j
    WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL;

    IF EXISTS (SELECT 1 FROM @h h WHERE NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = h.k AND l.ValueCode = h.v))
       OR EXISTS (SELECT 1 FROM @h GROUP BY k HAVING COUNT(*) > 1)          -- one value per level heading
    BEGIN
        SET @Result = 5; RETURN;
    END

    -- every chosen level, however many the corporate has, in the corporate's display order:
    -- [{"levelMasterId":"<LVM_ID>","levelCode":"<LVL_CODE>"}, ...]; NULL when none was chosen
    DECLARE @LevelDetails NVARCHAR(4000) = (
        SELECT h.k AS levelMasterId, h.v AS levelCode
        FROM @h h JOIN (SELECT LevelMasterId, MIN(DisplayOrder) AS d FROM #lv GROUP BY LevelMasterId) m ON m.LevelMasterId = h.k
        ORDER BY m.d, h.k
        FOR JSON PATH);

    DECLARE @CostCenter VARCHAR(50), @OrgUnit VARCHAR(50), @Grade VARCHAR(50);
    WITH m AS (SELECT LevelMasterId, MIN(DisplayOrder) AS d, MAX(CAST(IsCostCenter AS INT)) AS cc FROM #lv GROUP BY LevelMasterId),
         r AS (SELECT LevelMasterId, cc, ROW_NUMBER() OVER (PARTITION BY cc ORDER BY d, LevelMasterId) AS rn FROM m)
    SELECT @CostCenter = MAX(CASE WHEN r.cc = 1 AND r.rn = 1 THEN h.v END),
           @OrgUnit    = MAX(CASE WHEN r.cc = 0 AND r.rn = 1 THEN h.v END),
           @Grade      = MAX(CASE WHEN r.cc = 0 AND r.rn = 2 THEN h.v END)
    FROM @h h JOIN r ON r.LevelMasterId = h.k;

    DECLARE @f TABLE (a VARCHAR(10) NOT NULL, n VARCHAR(50) NOT NULL);
    INSERT INTO @f (a, n)
    SELECT DISTINCT j.a, j.n FROM OPENJSON(ISNULL(@Ffn, N'[]')) WITH (a VARCHAR(10) '$.a', n VARCHAR(50) '$.n') j
    WHERE NULLIF(j.a, '') IS NOT NULL AND NULLIF(j.n, '') IS NOT NULL;

    -- approvers, in the format the Rights & Policies console and the bulk upload use: product AIR / HTL, type APPROVAL / INTIMATION,
    -- serial = level (same level = in parallel), policies ALL or codes, book types as codes
    DECLARE @a TABLE (i INT NOT NULL, p VARCHAR(20) NOT NULL, ap VARCHAR(50) NOT NULL, t VARCHAR(20) NOT NULL, s INT NOT NULL, b VARCHAR(50) NOT NULL, o VARCHAR(500) NOT NULL, bt VARCHAR(50) NOT NULL);
    INSERT INTO @a (i, p, ap, t, s, b, o, bt)
    SELECT MIN(ISNULL(j.i, 0)), j.p, j.ap, ISNULL(NULLIF(j.t, ''), 'APPROVAL'), ISNULL(j.s, 1), ISNULL(j.b, ''), ISNULL(NULLIF(j.o, ''), 'ALL'), ISNULL(j.bt, '')
    FROM OPENJSON(ISNULL(@Approvals, N'[]'))
         WITH (i INT '$.i', p VARCHAR(20) '$.p', ap VARCHAR(50) '$.ap', t VARCHAR(20) '$.t', s INT '$.s', b VARCHAR(50) '$.b', o VARCHAR(500) '$.o', bt VARCHAR(50) '$.bt') j
    WHERE NULLIF(j.p, '') IS NOT NULL AND NULLIF(j.ap, '') IS NOT NULL
    GROUP BY j.p, j.ap, ISNULL(NULLIF(j.t, ''), 'APPROVAL'), ISNULL(j.s, 1), ISNULL(j.b, ''), ISNULL(NULLIF(j.o, ''), 'ALL'), ISNULL(j.bt, '');
    IF EXISTS (SELECT 1 FROM @a WHERE t NOT IN ('APPROVAL', 'INTIMATION'))
        THROW 50205, 'Approver type must be APPROVAL or INTIMATION.', 1;

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpV1;

        -- uniqueness (no unique index exists on these columns, so it is checked here under a range lock)
        IF EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
                   WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_EMAIL = @Email
                     AND (@EmpRcode IS NULL OR EMP_RCODE <> @EmpRcode))
        BEGIN
            SET @Result = 3; GOTO Undo;
        END
        IF @EmpRcode IS NULL AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
                   WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_CLIENT_ID = @ClientId AND EMP_EMPLOYEE_CODE = @EmployeeCode)
        BEGIN
            SET @Result = 4; GOTO Undo;
        END

        IF @EmpRcode IS NOT NULL
        BEGIN
            DECLARE @Current INT;
            SELECT @Current = ISNULL(EMP_VERSION, 1) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
            WHERE EMP_RCODE = @EmpRcode AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
            IF @Current IS NULL BEGIN SET @Result = 1; GOTO Undo; END
            IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END

            UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1
            SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END,
                EMP_TITLE = @Title, EMP_FIRST_NAME = @FirstName, EMP_LAST_NAME = @LastName, EMP_EMAIL = @Email, EMP_PHONE_NO = @Phone,
                EMP_ORG_UNIT_ID = @OrgUnit, EMP_GRADE_ID = @Grade, EMP_DEFAULT_COST_CENTER_ID = @CostCenter,
                EMP_LEVEL_DETAILS = @LevelDetails,
                EMP_IS_TRAVEL_ARRANGER = @IsTravelArranger,
                EMP_LANGUAGE_ID = @Language, EMP_BOOK_TYPE = @BookType, EMP_DATE_OF_BIRTH = @DateOfBirth, EMP_NATIONALITY = @Nationality,
                EMP_ALT_EMAIL = @AltEmail, EMP_OFFICE_PHONE_NO = @OfficePhone, EMP_ADDRESS_LINE = @Address,
                EMP_ADDRESS_LANDMARK = @AddressLandmark, EMP_ADDRESS_CITY = @AddressCity, EMP_ADDRESS_STATE = @AddressState,
                EMP_ADDRESS_PIN = @AddressPin, EMP_ADDRESS_COUNTRY = @AddressCountry, EMP_ADDRESS_TYPE = @AddressType,
                EMP_GENDER = @Gender, EMP_EMERGENCY_NAME = @EmergencyName, EMP_EMERGENCY_RELATION = @EmergencyRelation, EMP_EMERGENCY_PHONE_NO = @EmergencyPhone,
                EMP_DATE_OF_JOINING = @DateOfJoining, EMP_PAR = @Par,
                EMP_DOM_TITLE = @NcDomTitle, EMP_DOM_FIRST_NAME = @NcDomFirstName, EMP_DOM_LAST_NAME = @NcDomLastName,
                EMP_INTL_TITLE = @NcIntlTitle, EMP_INTL_FIRST_NAME = @NcIntlFirstName, EMP_INTL_LAST_NAME = @NcIntlLastName,
                EMP_PASSENGER_TYPE = @PassengerType, EMP_IS_TRAVEL_APPROVER = @IsTravelApprover, EMP_IS_API_USER = ISNULL(@IsApiUser, EMP_IS_API_USER),
                EMP_MEAL_PREFERENCE = @Meal, EMP_WHEELCHAIR = CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                EMP_SEAT_WINDOW_PRIORITY = @SeatWindow, EMP_SEAT_MIDDLE_PRIORITY = @SeatMiddle, EMP_SEAT_AISLE_PRIORITY = @SeatAisle,
                EMP_ON_BEHALF_EMAIL = @OnBehalfEmail,
                EMP_UPDATED_BY = @ByName, EMP_UPDATED_DATE = @Now, EMP_VERSION = @Current + 1
            WHERE EMP_RCODE = @EmpRcode;
        END
        ELSE
        BEGIN
            DECLARE @EmpId VARCHAR(15);
            EXEC dbo.P_UPDATE_NEXT_REFERENCE_CODE @TenantCode = @TenantId, @EntityType = 'E', @Code = @EmpId OUTPUT;

            INSERT INTO dbo.T_M_EMPLOYEE_DETAILS_V1
                (EMP_TENANT_ID, EMP_ID, EMP_CLIENT_ID, EMP_USERNAME, EMP_LOGIN_STATUS, EMP_SECURITY_STAMP,
                 EMP_TITLE, EMP_FIRST_NAME, EMP_LAST_NAME, EMP_EMAIL, EMP_PHONE_NO, EMP_EMPLOYEE_CODE,
                 EMP_ORG_UNIT_ID, EMP_GRADE_ID, EMP_DEFAULT_COST_CENTER_ID, EMP_IS_TRAVEL_ARRANGER, EMP_STATUS,
                 EMP_CREATED_BY, EMP_CREATED_DATE, EMP_IS_DELETED, EMP_VERSION, EMP_LANGUAGE_ID, EMP_BOOK_TYPE,
                 EMP_DATE_OF_BIRTH, EMP_NATIONALITY, EMP_ALT_EMAIL, EMP_OFFICE_PHONE_NO, EMP_ADDRESS_LINE,
                 EMP_DATE_OF_JOINING, EMP_PAR, EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME,
                 EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER, EMP_IS_API_USER, EMP_MEAL_PREFERENCE, EMP_WHEELCHAIR,
                 EMP_SEAT_WINDOW_PRIORITY, EMP_SEAT_MIDDLE_PRIORITY, EMP_SEAT_AISLE_PRIORITY,
                 EMP_ADDRESS_LANDMARK, EMP_ADDRESS_CITY, EMP_ADDRESS_STATE, EMP_ADDRESS_PIN, EMP_ADDRESS_COUNTRY, EMP_ADDRESS_TYPE,
                 EMP_GENDER, EMP_EMERGENCY_NAME, EMP_EMERGENCY_RELATION, EMP_EMERGENCY_PHONE_NO, EMP_LEVEL_DETAILS,
                 EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME, EMP_ON_BEHALF_EMAIL)
            VALUES
                (@TenantId, @EmpId, @ClientId, @Email, CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END, CONVERT(VARCHAR(36), NEWID()),
                 @Title, @FirstName, @LastName, @Email, @Phone, @EmployeeCode,
                 @OrgUnit, @Grade, @CostCenter, @IsTravelArranger, 'A',
                 @ByName, @Now, 0, 1, @Language, @BookType,
                 @DateOfBirth, @Nationality, @AltEmail, @OfficePhone, @Address,
                 @DateOfJoining, @Par, @NcDomTitle, @NcDomFirstName, @NcDomLastName,
                 @PassengerType, @IsTravelApprover, ISNULL(@IsApiUser, 0), @Meal, CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                 @SeatWindow, @SeatMiddle, @SeatAisle,
                 @AddressLandmark, @AddressCity, @AddressState, @AddressPin, @AddressCountry, @AddressType,
                 @Gender, @EmergencyName, @EmergencyRelation, @EmergencyPhone, @LevelDetails,
                 @NcIntlTitle, @NcIntlFirstName, @NcIntlLastName, @OnBehalfEmail);

            SET @EmpRcode = CAST(SCOPE_IDENTITY() AS BIGINT);
            SET @NewEmpId = @EmpId;
        END

        DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10));    -- PDO_TRAVELLER_ID / FFN_USD_CODE

        -- travel documents, matched on type + number + country: removed (or renumbered) ones are soft-deleted,
        -- a changed expiry date is updated, new ones are inserted; unchanged rows are not touched
        UPDATE x SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND x.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
          AND NOT EXISTS (SELECT 1 FROM @d d WHERE d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID);
        UPDATE x SET PDO_EXPIRY_DATE = d.e, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x JOIN @d d ON d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND ISNULL(x.PDO_EXPIRY_DATE, '99991231') <> ISNULL(d.e, '99991231');
        INSERT INTO dbo.T_M_TRAVELLER_DOCUMENT
            (PDO_TENANT_ID, PDO_TRAVELLER_ID, PDO_DOCUMENT_TYPE, PDO_DOCUMENT_NUMBER, PDO_ISSUING_COUNTRY_ID, PDO_EXPIRY_DATE, PDO_IS_PRIMARY, PDO_CREATED_BY)
        SELECT @TenantId, @Owner, d.t, d.n, d.c, d.e, CASE WHEN d.t = 'P' THEN 1 ELSE 0 END, @By15
        FROM @d d
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_TRAVELLER_DOCUMENT x
                          WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
                            AND x.PDO_DOCUMENT_TYPE = d.t AND x.PDO_DOCUMENT_NUMBER = d.n AND x.PDO_ISSUING_COUNTRY_ID = d.c);

        -- frequent flyer numbers: removed ones are deactivated, returning ones reactivated, new ones inserted
        UPDATE x SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_USD_CODE = @Owner AND x.FFN_ACTIVE_STATUS = 1
          AND NOT EXISTS (SELECT 1 FROM @f f WHERE f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE AND x.FFN_COMPANY_CODE = @ClientId);
        UPDATE x SET FFN_ACTIVE_STATUS = 1, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x JOIN @f f ON f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_COMPANY_CODE = @ClientId AND x.FFN_USD_CODE = @Owner AND x.FFN_ACTIVE_STATUS = 0;
        INSERT INTO dbo.T_M_FFN (FFN_TENANT_ID, FFN_COMPANY_CODE, FFN_USD_CODE, FFN_AIRLINE_ID, FFN_CODE, FFN_CREATED_DATE, FFN_ACTIVE_STATUS, FFN_CREATED_BY)
        SELECT @TenantId, @ClientId, @Owner, f.a, f.n, @Now, 1, @ByName
        FROM @f f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_FFN x WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_COMPANY_CODE = @ClientId
                            AND x.FFN_USD_CODE = @Owner AND x.FFN_AIRLINE_ID = f.a AND x.FFN_CODE = f.n);

        -- approvers: unchanged rows are not touched, changed or removed ones are set inactive, new ones are inserted
        -- (APD_BEHALF_OF of some uploaded rows holds 'N' for "nobody": anything that is not an email counts as empty)
        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        FROM dbo.T_M_APPROVER_DETAILS x
        WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @EmployeeCode AND x.APD_STATUS = 'A'
          -- only Employee Creation's products (the tenant's): Rights & Policies mapping rows of this employee are left alone
          AND (x.APD_PRODUCT IN (SELECT tp.TPD_PRODUCT_ID FROM dbo.T_M_TENANT_PRODUCT tp WHERE tp.TPD_TENANT_ID = @TenantId) OR x.APD_PRODUCT IN (SELECT a2.p FROM @a a2))
          AND NOT EXISTS (SELECT 1 FROM @a a WHERE a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''));
        INSERT INTO dbo.T_M_APPROVER_DETAILS
            (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
        SELECT @EmployeeCode, @ClientId, a.p, a.ap, NULLIF(a.b, ''), a.t, a.s, a.o, 'A', @ByName, @Now, NULLIF(a.bt, ''), @TenantId
        FROM @a a
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                          WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @EmployeeCode AND x.APD_STATUS = 'A'
                            AND a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''))
        ORDER BY a.i;

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SELECT @Result = 0, @NewRcode = @EmpRcode;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
        THROW;
    END CATCH

Undo:   -- an expected outcome (duplicate, conflict, not found): undo only this procedure's own work
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
END
GO


/* ----------------------------------------------------------------------------------------------------- FETCH ONE (edit screen) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_GET
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @EmpRcode BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;

    DECLARE @ClientId VARCHAR(50), @Code VARCHAR(50), @Org VARCHAR(50), @Grade VARCHAR(50), @Cc VARCHAR(50), @Levels NVARCHAR(4000);
    SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_EMPLOYEE_CODE, @Org = e.EMP_ORG_UNIT_ID, @Grade = e.EMP_GRADE_ID, @Cc = e.EMP_DEFAULT_COST_CENTER_ID,
           @Levels = e.EMP_LEVEL_DETAILS
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
    IF @ClientId IS NULL SET @EmpRcode = -1;              -- not found or out of scope: every result set comes back empty

    DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10));

    -- 1. employee
    SELECT e.EMP_RCODE, e.EMP_ID, e.EMP_CLIENT_ID, e.EMP_EMPLOYEE_CODE, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_PHONE_NO, e.EMP_ALT_EMAIL, e.EMP_OFFICE_PHONE_NO, e.EMP_ADDRESS_LINE, e.EMP_DATE_OF_BIRTH, e.EMP_NATIONALITY,
           e.EMP_LANGUAGE_ID, e.EMP_PASSENGER_TYPE, e.EMP_DATE_OF_JOINING, e.EMP_PAR,
           e.EMP_DOM_TITLE, e.EMP_DOM_FIRST_NAME, e.EMP_DOM_LAST_NAME, e.EMP_INTL_TITLE, e.EMP_INTL_FIRST_NAME, e.EMP_INTL_LAST_NAME,
           e.EMP_BOOK_TYPE, e.EMP_IS_TRAVEL_ARRANGER, e.EMP_IS_TRAVEL_APPROVER, e.EMP_IS_API_USER, e.EMP_LOGIN_STATUS,
           e.EMP_MEAL_PREFERENCE, e.EMP_WHEELCHAIR, e.EMP_SEAT_WINDOW_PRIORITY, e.EMP_SEAT_MIDDLE_PRIORITY, e.EMP_SEAT_AISLE_PRIORITY,
           e.EMP_ON_BEHALF_EMAIL, ISNULL(e.EMP_VERSION, 1) AS EMP_VERSION,
           e.EMP_ADDRESS_LANDMARK, e.EMP_ADDRESS_CITY, e.EMP_ADDRESS_STATE, e.EMP_ADDRESS_PIN, e.EMP_ADDRESS_COUNTRY, e.EMP_ADDRESS_TYPE,
           e.EMP_GENDER, e.EMP_EMERGENCY_NAME, e.EMP_EMERGENCY_RELATION, e.EMP_EMERGENCY_PHONE_NO
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode;

    -- 2. hierarchy (level master, LVL_CODE): every level from EMP_LEVEL_DETAILS; rows saved before that column
    --    existed fall back to matching the three fixed columns
    SELECT j.k, j.v
    FROM OPENJSON(CASE WHEN @ClientId IS NOT NULL THEN @Levels END)
         WITH (k VARCHAR(20) '$.levelMasterId', v VARCHAR(20) '$.levelCode') j
    WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL
    UNION ALL
    SELECT DISTINCT l.LVL_LEVEL_MASTER_ID, l.LVL_CODE
    FROM dbo.T_M_LEVEL l
    WHERE @Levels IS NULL AND @ClientId IS NOT NULL AND l.LVL_TENANT_ID = @TenantId AND l.LVL_CLIENT_ID = @ClientId AND l.LVL_IS_DELETED = 0
      AND l.LVL_CODE IN (@Org, @Grade, @Cc);

    -- 3. travel documents (the primary one of a type first, else the newest)
    SELECT d.PDO_DOCUMENT_TYPE, CAST(d.PDO_DOCUMENT_NUMBER AS VARCHAR(512)) AS Number, d.PDO_ISSUING_COUNTRY_ID,
           CAST(NULLIF(d.PDO_EXPIRY_DATE, '99991231') AS DATE) AS ExpiryDate
    FROM dbo.T_M_TRAVELLER_DOCUMENT d
    WHERE d.PDO_TENANT_ID = @TenantId AND d.PDO_TRAVELLER_ID = @Owner AND d.PDO_IS_DELETED = 0
      AND d.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
    ORDER BY d.PDO_IS_PRIMARY DESC, d.PDO_RCODE DESC;

    -- 4. frequent flyer numbers
    SELECT f.FFN_AIRLINE_ID, f.FFN_CODE
    FROM dbo.T_M_FFN f
    WHERE f.FFN_TENANT_ID = @TenantId AND f.FFN_COMPANY_CODE = @ClientId AND f.FFN_USD_CODE = @Owner AND f.FFN_ACTIVE_STATUS = 1
    ORDER BY f.FFN_CREATED_DATE, f.FFN_AIRLINE_ID;

    -- 5. approvers
    SELECT a.APD_PRODUCT, ISNULL(a.APD_SERIAL, 1) AS APD_SERIAL, a.APD_APPROVER, ISNULL(a.APD_TYPE, 'APPROVAL') AS APD_TYPE,
           CASE WHEN a.APD_BEHALF_OF LIKE '%@%' THEN a.APD_BEHALF_OF END AS APD_BEHALF_OF, ISNULL(a.APD_POLICIES, 'ALL') AS APD_POLICIES, a.APD_BOOKING_TYPE
    FROM dbo.T_M_APPROVER_DETAILS a
    WHERE a.APD_TENANT_ID = @TenantId AND a.APD_CLIENT_ID = @ClientId AND a.APD_EMP_CODE = @Code AND a.APD_STATUS = 'A'
      AND a.APD_PRODUCT IN (SELECT tp.TPD_PRODUCT_ID FROM dbo.T_M_TENANT_PRODUCT tp WHERE tp.TPD_TENANT_ID = @TenantId)   -- Employee Creation's products only
    ORDER BY a.APD_PRODUCT, a.APD_SERIAL, a.APD_RCODE;
END
GO
GO

-- ##########################################################################################################
-- ## Approver_Details_Reset_20261218.sql
-- ##########################################################################################################
/* ==========================================================================================================
   ONE-TIME (2026-12-18): sets every approver row that existed before the Rights & Policies approver mapping
   moved into dbo.T_M_APPROVER_DETAILS inactive (APD_STATUS 'I'). Nothing is deleted; a row can be made active again.
   Only rows created before 2026-12-18T15:16:57 are touched, so running it again changes nothing new.
   ========================================================================================================== */
SET NOCOUNT ON;
SELECT APD_STATUS, COUNT(*) AS Rows_Before FROM dbo.T_M_APPROVER_DETAILS GROUP BY APD_STATUS;
UPDATE dbo.T_M_APPROVER_DETAILS
SET APD_STATUS = 'I', APD_UPDATED_BY = 'Approver mapping reset 2026-12-18', APD_UPDATED_DATE = GETDATE()
WHERE APD_STATUS = 'A' AND (APD_CREATED_DATE IS NULL OR APD_CREATED_DATE < '2026-12-18T15:16:57');
PRINT CONCAT('Rows set inactive: ', @@ROWCOUNT);
SELECT APD_STATUS, COUNT(*) AS Rows_After FROM dbo.T_M_APPROVER_DETAILS GROUP BY APD_STATUS;
GO
GO
SET NOEXEC OFF;
GO
