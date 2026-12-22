/* =====================================================================================================
   BETA: Rights & Policies changes of 22 Dec 2026. Run the whole file once, on the Beta tenant database.
   Take a backup of T_M_RP_POLICY first (part 2 rebuilds that table).

   Part 1  T_M_RP_POLICY: new column RPP_CLIENT_ID; usp_RP_GetPolicies and usp_RP_SavePolicy use it
   Part 2  T_M_RP_POLICY: RPP_CLIENT_ID moved to directly after RPP_TENANT_ID (rows kept and compared)
   Part 3  Employee status: P_EMP_V1_STATUS (new); P_EMP_V1_SEARCH returns the status;
           P_EMP_V1_SAVE no longer unblocks a blocked or inactive employee

   Safe to run again. Run it BEFORE the new CBT build is put on Beta; the CBT build that is there now keeps working.
   A last result set shows whether each change is in place.
   ===================================================================================================== */
SET NOEXEC OFF;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
PRINT 'Database: ' + DB_NAME();
DECLARE @Missing NVARCHAR(1000) = N'';
SELECT @Missing = @Missing + CASE WHEN OBJECT_ID(N'dbo.' + n) IS NULL THEN N' ' + n ELSE N'' END
FROM (VALUES (N'T_M_RP_POLICY'), (N'SEQ_RPP'), (N'F_ROW_ID'), (N'T_M_EMPLOYEE_DETAILS_V1'), (N'F_USER_VISIBLE_CLIENTS'),
             (N'P_EMP_V1_SEARCH'), (N'P_EMP_V1_SAVE')) x(n);
IF @Missing <> N''
BEGIN
    RAISERROR (N'Nothing was changed. Missing in this database:%s. Run the earlier scripts first.', 16, 1, @Missing);
    SET NOEXEC ON;      -- skips everything below
END
GO

/* ############################################ PART 1 ############################################ */
GO
/* =====================================================================================================
   T_M_RP_POLICY: adds the client ID (corporate) of a policy.
     RPP_CLIENT_ID VARCHAR(15) NULL, the same type as T_M_CORPORATE_RIGHTS.CPR_CLIENT_ID. NULL = no client set.
   usp_RP_GetPolicies returns it as POL_CLIENT_ID.
   usp_RP_SavePolicy takes it as @ClientId (optional): not sent = the stored value is kept, '' = cleared.
   The current CBT service keeps working: it does not send @ClientId and ignores the extra column.
   No existing row is changed. Safe to run again.
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
PRINT 'Database: ' + DB_NAME();
IF COL_LENGTH('dbo.T_M_RP_POLICY', 'RPP_CLIENT_ID') IS NULL
    ALTER TABLE dbo.T_M_RP_POLICY ADD RPP_CLIENT_ID VARCHAR(15) NULL;
GO
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetPolicies
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT RPP_POLICY_NO AS POL_ID, RPP_NAME AS POL_NAME, RPP_DESCRIPTION AS POL_DESCRIPTION, RPP_COLOR AS POL_COLOR, RPP_STATUS AS POL_STATUS,
           RPP_PRODUCTS AS POL_PRODUCTS, RPP_RULES AS POL_RULES, RPP_CREATED_ON AS POL_CREATED_ON, RPP_UPDATED_ON AS POL_UPDATED_ON,
           RPP_CLIENT_ID AS POL_CLIENT_ID
    FROM dbo.T_M_RP_POLICY WITH (NOLOCK)
    WHERE RPP_TENANT_ID = @TenantId AND RPP_IS_DELETED = 0
    ORDER BY RPP_POLICY_NO;
END
GO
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
    @TenantId    CHAR(4),
    @ClientId    VARCHAR(15)    = NULL   -- the corporate; NULL = keep the stored one, '' = clear it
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
            -- a deleted policy number that is used again is a new policy: it does not keep the old client
            UPDATE dbo.T_M_RP_POLICY
            SET RPP_NAME = @Name, RPP_DESCRIPTION = @Description, RPP_COLOR = @Color, RPP_STATUS = @Status,
                RPP_PRODUCTS = ISNULL(@Products, N'[]'), RPP_RULES = ISNULL(@Rules, N'[]'), RPP_CREATED_ON = @CreatedOn, RPP_UPDATED_ON = @UpdatedOn,
                RPP_CLIENT_ID = CASE WHEN @ClientId IS NULL AND @WasDeleted = 0 THEN RPP_CLIENT_ID ELSE NULLIF(LTRIM(RTRIM(@ClientId)), '') END,
                RPP_IS_DELETED = 0, RPP_UPDATED_BY = @By, RPP_UPDATED_DATE = @Now
            WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id;
            SET @Action = CASE WHEN @WasDeleted = 1 THEN 'INSERT' ELSE 'UPDATE' END;
        END
        ELSE
        BEGIN
            INSERT dbo.T_M_RP_POLICY (RPP_TENANT_ID, RPP_ID, RPP_POLICY_NO, RPP_NAME, RPP_DESCRIPTION, RPP_COLOR, RPP_STATUS, RPP_PRODUCTS, RPP_RULES,
                                      RPP_CREATED_ON, RPP_UPDATED_ON, RPP_CREATED_BY, RPP_CREATED_DATE, RPP_CLIENT_ID)
            VALUES (@TenantId, dbo.F_ROW_ID(@TenantId, NEXT VALUE FOR dbo.SEQ_RPP), @Id, @Name, @Description, @Color, @Status,
                    ISNULL(@Products, N'[]'), ISNULL(@Rules, N'[]'), @CreatedOn, @UpdatedOn, @By, @Now, NULLIF(LTRIM(RTRIM(@ClientId)), ''));
            SET @Action = 'INSERT';
        END
    END
    COMMIT TRANSACTION;
    SELECT Action = @Action;
END
GO
GO

/* ############################################ PART 2 ############################################ */
GO
/* =====================================================================================================
   T_M_RP_POLICY: moves RPP_CLIENT_ID to directly after RPP_TENANT_ID.
   Part 1 adds the column.

   SQL Server cannot move a column, so the table is rebuilt: new table in the wanted order, all rows copied
   (same RPP_RCODE numbers), the copy compared with the original, the original dropped, the new one renamed,
   and every key, default and check created again under its own name.
   One transaction: on any error nothing is changed. The table is locked while it runs.
   Stops without a change when the column is already in place, or when the table has something this script
   does not know (another column, a foreign key, a trigger, its own permissions...).
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
PRINT 'Database: ' + DB_NAME();

DECLARE @T INT = OBJECT_ID('dbo.T_M_RP_POLICY'), @Cols NVARCHAR(MAX), @Rows INT, @Copied INT, @Ident INT;
IF @T IS NULL THROW 50020, 'T_M_RP_POLICY does not exist in this database.', 1;
IF COL_LENGTH('dbo.T_M_RP_POLICY', 'RPP_CLIENT_ID') IS NULL THROW 50021, 'Part 1 did not run: RPP_CLIENT_ID does not exist.', 1;

SELECT @Cols = STUFF((SELECT ',' + name FROM sys.columns WHERE object_id = @T ORDER BY column_id FOR XML PATH('')), 1, 1, '');
IF @Cols LIKE 'RPP[_]RCODE,RPP[_]TENANT[_]ID,RPP[_]CLIENT[_]ID,%'
BEGIN
    PRINT 'RPP_CLIENT_ID is already after RPP_TENANT_ID. Nothing to do.';
    RETURN;
END
IF @Cols <> 'RPP_RCODE,RPP_TENANT_ID,RPP_ID,RPP_POLICY_NO,RPP_NAME,RPP_DESCRIPTION,RPP_COLOR,RPP_STATUS,RPP_PRODUCTS,RPP_RULES,RPP_CREATED_ON,RPP_UPDATED_ON,RPP_IS_ACTIVE,RPP_CREATED_BY,RPP_CREATED_DATE,RPP_UPDATED_BY,RPP_UPDATED_DATE,RPP_REMARKS,RPP_IS_DELETED,RPP_CLIENT_ID'
    THROW 50022, 'The columns of T_M_RP_POLICY are not the ones this script expects. Nothing was changed.', 1;
IF EXISTS (SELECT 1 FROM sys.foreign_keys WHERE parent_object_id = @T OR referenced_object_id = @T)
   OR EXISTS (SELECT 1 FROM sys.triggers WHERE parent_id = @T)
   OR EXISTS (SELECT 1 FROM sys.database_permissions WHERE class = 1 AND major_id = @T)
   OR EXISTS (SELECT 1 FROM sys.extended_properties WHERE class = 1 AND major_id = @T)
   OR (SELECT COUNT(*) FROM sys.indexes WHERE object_id = @T) <> 3
   OR (SELECT COUNT(*) FROM sys.default_constraints WHERE parent_object_id = @T) <> 5
   OR (SELECT COUNT(*) FROM sys.check_constraints WHERE parent_object_id = @T) <> 4
    THROW 50023, 'T_M_RP_POLICY has a key, trigger, permission or description this script does not expect. Nothing was changed.', 1;
IF OBJECT_ID('dbo.T_M_RP_POLICY_NEW') IS NOT NULL THROW 50024, 'T_M_RP_POLICY_NEW already exists. Nothing was changed.', 1;

BEGIN TRANSACTION;

SELECT @Rows = COUNT(*) FROM dbo.T_M_RP_POLICY WITH (TABLOCKX, HOLDLOCK);
SET @Ident = CAST(IDENT_CURRENT('dbo.T_M_RP_POLICY') AS INT);

CREATE TABLE dbo.T_M_RP_POLICY_NEW
(
    RPP_RCODE        INT IDENTITY(1, 1) NOT NULL,
    RPP_TENANT_ID    CHAR(4)        COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_CLIENT_ID    VARCHAR(15)    COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_ID           VARCHAR(10)    COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_POLICY_NO    INT            NOT NULL,
    RPP_NAME         NVARCHAR(200)  COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_DESCRIPTION  NVARCHAR(1000) COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_COLOR        VARCHAR(20)    COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_STATUS       VARCHAR(10)    COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_PRODUCTS     NVARCHAR(400)  COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_RULES        NVARCHAR(MAX)  COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_CREATED_ON   VARCHAR(40)    COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_UPDATED_ON   VARCHAR(40)    COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_IS_ACTIVE    CHAR(1)        COLLATE SQL_Latin1_General_CP1_CI_AS NOT NULL,
    RPP_CREATED_BY   VARCHAR(15)    COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_CREATED_DATE DATETIME2(7)   NOT NULL,
    RPP_UPDATED_BY   VARCHAR(15)    COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_UPDATED_DATE DATETIME2(7)   NULL,
    RPP_REMARKS      VARCHAR(500)   COLLATE SQL_Latin1_General_CP1_CI_AS NULL,
    RPP_IS_DELETED   BIT            NOT NULL
);

SET IDENTITY_INSERT dbo.T_M_RP_POLICY_NEW ON;
INSERT dbo.T_M_RP_POLICY_NEW (RPP_RCODE, RPP_TENANT_ID, RPP_CLIENT_ID, RPP_ID, RPP_POLICY_NO, RPP_NAME, RPP_DESCRIPTION, RPP_COLOR, RPP_STATUS, RPP_PRODUCTS, RPP_RULES,
                              RPP_CREATED_ON, RPP_UPDATED_ON, RPP_IS_ACTIVE, RPP_CREATED_BY, RPP_CREATED_DATE, RPP_UPDATED_BY, RPP_UPDATED_DATE, RPP_REMARKS, RPP_IS_DELETED)
SELECT RPP_RCODE, RPP_TENANT_ID, RPP_CLIENT_ID, RPP_ID, RPP_POLICY_NO, RPP_NAME, RPP_DESCRIPTION, RPP_COLOR, RPP_STATUS, RPP_PRODUCTS, RPP_RULES,
       RPP_CREATED_ON, RPP_UPDATED_ON, RPP_IS_ACTIVE, RPP_CREATED_BY, RPP_CREATED_DATE, RPP_UPDATED_BY, RPP_UPDATED_DATE, RPP_REMARKS, RPP_IS_DELETED
FROM dbo.T_M_RP_POLICY;
SET @Copied = @@ROWCOUNT;
SET IDENTITY_INSERT dbo.T_M_RP_POLICY_NEW OFF;

-- the original is dropped only when the copy holds exactly the same rows (compared byte by byte)
IF @Copied <> @Rows
   OR EXISTS (SELECT 1 FROM dbo.T_M_RP_POLICY o JOIN dbo.T_M_RP_POLICY_NEW n ON n.RPP_RCODE = o.RPP_RCODE
              WHERE CONVERT(VARBINARY(MAX), (SELECT o.RPP_TENANT_ID a, o.RPP_CLIENT_ID b, o.RPP_ID c, o.RPP_POLICY_NO d, o.RPP_NAME e, o.RPP_DESCRIPTION f, o.RPP_COLOR g, o.RPP_STATUS h, o.RPP_PRODUCTS i, o.RPP_RULES j,
                                                    o.RPP_CREATED_ON k, o.RPP_UPDATED_ON l, o.RPP_IS_ACTIVE m, o.RPP_CREATED_BY n, o.RPP_CREATED_DATE o, o.RPP_UPDATED_BY p, o.RPP_UPDATED_DATE q, o.RPP_REMARKS r, o.RPP_IS_DELETED s
                                             FOR JSON PATH, INCLUDE_NULL_VALUES))
                 <> CONVERT(VARBINARY(MAX), (SELECT n.RPP_TENANT_ID a, n.RPP_CLIENT_ID b, n.RPP_ID c, n.RPP_POLICY_NO d, n.RPP_NAME e, n.RPP_DESCRIPTION f, n.RPP_COLOR g, n.RPP_STATUS h, n.RPP_PRODUCTS i, n.RPP_RULES j,
                                                    n.RPP_CREATED_ON k, n.RPP_UPDATED_ON l, n.RPP_IS_ACTIVE m, n.RPP_CREATED_BY n, n.RPP_CREATED_DATE o, n.RPP_UPDATED_BY p, n.RPP_UPDATED_DATE q, n.RPP_REMARKS r, n.RPP_IS_DELETED s
                                             FOR JSON PATH, INCLUDE_NULL_VALUES)))
    THROW 50025, 'The copy does not match the original. Nothing was changed.', 1;

DROP TABLE dbo.T_M_RP_POLICY;
EXEC sys.sp_rename 'dbo.T_M_RP_POLICY_NEW', 'T_M_RP_POLICY';

ALTER TABLE dbo.T_M_RP_POLICY ADD
    CONSTRAINT CIX_T_M_RP_POLICY PRIMARY KEY CLUSTERED (RPP_RCODE),
    CONSTRAINT UX_T_M_RP_POLICY_No UNIQUE NONCLUSTERED (RPP_TENANT_ID, RPP_POLICY_NO),
    CONSTRAINT UX_T_M_RP_POLICY_Id UNIQUE NONCLUSTERED (RPP_ID),
    CONSTRAINT DF_RPP_PRODUCTS DEFAULT (N'[]') FOR RPP_PRODUCTS,
    CONSTRAINT DF_RPP_RULES DEFAULT (N'[]') FOR RPP_RULES,
    CONSTRAINT DF_RPP_IS_ACTIVE DEFAULT ('Y') FOR RPP_IS_ACTIVE,
    CONSTRAINT DF_RPP_CREATED_DATE DEFAULT (CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time')) FOR RPP_CREATED_DATE,
    CONSTRAINT DF_RPP_IS_DELETED DEFAULT ((0)) FOR RPP_IS_DELETED,
    CONSTRAINT CK_RPP_STATUS CHECK (RPP_STATUS = 'Draft' OR RPP_STATUS = 'Active'),
    CONSTRAINT CK_RPP_IS_ACTIVE CHECK (RPP_IS_ACTIVE = 'N' OR RPP_IS_ACTIVE = 'Y'),
    CONSTRAINT CK_RPP_PRODUCTS CHECK (ISJSON(RPP_PRODUCTS) = 1 AND LEFT(LTRIM(RPP_PRODUCTS), 1) = N'['),
    CONSTRAINT CK_RPP_RULES CHECK (ISJSON(RPP_RULES) = 1 AND LEFT(LTRIM(RPP_RULES), 1) = N'[');

-- new rows go on from the same number, also when the last rows had been removed
IF @Rows > 0 AND @Ident > CAST(IDENT_CURRENT('dbo.T_M_RP_POLICY') AS INT) DBCC CHECKIDENT ('dbo.T_M_RP_POLICY', RESEED, @Ident) WITH NO_INFOMSGS;

COMMIT TRANSACTION;
PRINT 'Done: ' + CAST(@Rows AS VARCHAR(10)) + ' row(s) kept, RPP_CLIENT_ID is now after RPP_TENANT_ID.';
GO
GO

SET XACT_ABORT OFF;
SET NOCOUNT OFF;
GO
/* ############################################ PART 3 ############################################ */
GO
/* Employee status on the employee View page (Rights & Policies): Active / Inactive / Blocked.
   1. P_EMP_V1_STATUS (new)   sets EMP_STATUS and EMP_LOGIN_STATUS of one employee.
   2. P_EMP_V1_SEARCH         also returns both columns, after the existing ones.
   3. P_EMP_V1_SAVE           an ordinary edit no longer unblocks a blocked or inactive employee.
   No table or data is changed. Can be run again. Run on the database of the CBT service before the new CBT build is used. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ACTIVE:   status A; a disabled or locked login goes back to I (invited), as in P_EBU_EMPLOYEE_STATUS_PROCESS
   INACTIVE: status E (Exited in the EMPLOYEE_STATUS master), login D (disabled)
   BLOCKED:  status unchanged, login L (locked) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_STATUS
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @ByName   VARCHAR(100),
    @EmpRcode BIGINT,
    @Status   VARCHAR(10),
    @Result   INT OUTPUT                 -- 0 saved, 1 not found / no access
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF @Status IS NULL OR @Status NOT IN ('ACTIVE', 'INACTIVE', 'BLOCKED') THROW 50206, 'Status must be ACTIVE, INACTIVE or BLOCKED.', 1;

    UPDATE e
    SET EMP_STATUS = CASE @Status WHEN 'ACTIVE' THEN 'A' WHEN 'INACTIVE' THEN 'E' ELSE e.EMP_STATUS END,
        EMP_LOGIN_STATUS = CASE WHEN @Status = 'BLOCKED' THEN 'L'
                                WHEN @Status = 'INACTIVE' THEN 'D'
                                WHEN e.EMP_LOGIN_STATUS IN ('D', 'L') THEN 'I'
                                ELSE e.EMP_LOGIN_STATUS END,
        EMP_SECURITY_STAMP = CONVERT(VARCHAR(36), NEWID()),      -- ends any earlier sign-in
        EMP_UPDATED_BY = @ByName,
        EMP_UPDATED_DATE = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME),
        EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
    SET @Result = CASE WHEN @@ROWCOUNT = 1 THEN 0 ELSE 1 END;
END
GO

/* P_EMP_V1_SEARCH: changes one text and keeps everything else as it is in this database. */
DECLARE @d NVARCHAR(MAX) = OBJECT_DEFINITION(OBJECT_ID(N'dbo.P_EMP_V1_SEARCH')), @p INT, @c INT,
        @Old NVARCHAR(400) = N'COUNT(*) OVER () AS Total',
        @New NVARCHAR(400) = N'COUNT(*) OVER () AS Total, e.EMP_STATUS, e.EMP_LOGIN_STATUS';
IF @d IS NULL THROW 50290, 'P_EMP_V1_SEARCH was not found.', 1;
IF CHARINDEX(@New, @d) > 0
    PRINT 'P_EMP_V1_SEARCH: already changed.';
ELSE
BEGIN
    IF (DATALENGTH(@d) - DATALENGTH(REPLACE(@d, @Old, N''))) <> DATALENGTH(@Old)
        THROW 50291, 'P_EMP_V1_SEARCH differs from the expected version; it was not changed.', 1;
    SET @d = REPLACE(@d, @Old, @New);
    SET @p = CHARINDEX(N'PROCEDURE dbo.P_EMP_V1_SEARCH', @d);
    SET @c = CASE WHEN @p > 0 THEN @p - CHARINDEX(N'ETAERC', REVERSE(LEFT(@d, @p - 1))) - 5 ELSE 0 END;   -- the CREATE before it
    IF @p = 0 OR @c < 1 OR SUBSTRING(@d, @c, 6) <> N'CREATE' OR LTRIM(SUBSTRING(@d, @c + 6, @p - @c - 6)) <> N''
        THROW 50292, 'P_EMP_V1_SEARCH: CREATE PROCEDURE was not found; it was not changed.', 1;
    SET @d = STUFF(@d, @c, @p - @c, N'ALTER ');
    EXEC sys.sp_executesql @d;
    PRINT 'P_EMP_V1_SEARCH: changed.';
END
GO

/* P_EMP_V1_SAVE: changes one text and keeps everything else as it is in this database. */
DECLARE @d NVARCHAR(MAX) = OBJECT_DEFINITION(OBJECT_ID(N'dbo.P_EMP_V1_SAVE')), @p INT, @c INT,
        @Old NVARCHAR(400) = N'SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN @AllowLogin = 1 THEN',
        @New NVARCHAR(400) = N'SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN EMP_LOGIN_STATUS = ''L'' OR EMP_STATUS = ''E'' THEN EMP_LOGIN_STATUS WHEN @AllowLogin = 1 THEN';
IF @d IS NULL THROW 50290, 'P_EMP_V1_SAVE was not found.', 1;
IF CHARINDEX(@New, @d) > 0
    PRINT 'P_EMP_V1_SAVE: already changed.';
ELSE
BEGIN
    IF (DATALENGTH(@d) - DATALENGTH(REPLACE(@d, @Old, N''))) <> DATALENGTH(@Old)
        THROW 50291, 'P_EMP_V1_SAVE differs from the expected version; it was not changed.', 1;
    SET @d = REPLACE(@d, @Old, @New);
    SET @p = CHARINDEX(N'PROCEDURE dbo.P_EMP_V1_SAVE', @d);
    SET @c = CASE WHEN @p > 0 THEN @p - CHARINDEX(N'ETAERC', REVERSE(LEFT(@d, @p - 1))) - 5 ELSE 0 END;   -- the CREATE before it
    IF @p = 0 OR @c < 1 OR SUBSTRING(@d, @c, 6) <> N'CREATE' OR LTRIM(SUBSTRING(@d, @c + 6, @p - @c - 6)) <> N''
        THROW 50292, 'P_EMP_V1_SAVE: CREATE PROCEDURE was not found; it was not changed.', 1;
    SET @d = STUFF(@d, @c, @p - @c, N'ALTER ');
    EXEC sys.sp_executesql @d;
    PRINT 'P_EMP_V1_SAVE: changed.';
END
GO


/* ############################################ CHECK ############################################ */
SELECT Change = N'1. T_M_RP_POLICY.RPP_CLIENT_ID', InPlace = CASE WHEN COL_LENGTH('dbo.T_M_RP_POLICY', 'RPP_CLIENT_ID') IS NOT NULL THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'1. usp_RP_GetPolicies returns it', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.usp_RP_GetPolicies')) LIKE '%RPP[_]CLIENT[_]ID%' THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'1. usp_RP_SavePolicy saves it', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.usp_RP_SavePolicy')) LIKE '%@ClientId%' THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'2. RPP_CLIENT_ID after RPP_TENANT_ID', CASE WHEN EXISTS (SELECT 1 FROM sys.columns t JOIN sys.columns c ON c.object_id = t.object_id AND c.column_id = t.column_id + 1
                 WHERE t.object_id = OBJECT_ID('dbo.T_M_RP_POLICY') AND t.name = 'RPP_TENANT_ID' AND c.name = 'RPP_CLIENT_ID') THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'3. P_EMP_V1_STATUS', CASE WHEN OBJECT_ID('dbo.P_EMP_V1_STATUS') IS NOT NULL THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'3. P_EMP_V1_SEARCH returns the status', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.P_EMP_V1_SEARCH')) LIKE '%AS Total, e.EMP[_]STATUS%' THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'3. P_EMP_V1_SAVE keeps a block', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.P_EMP_V1_SAVE')) LIKE '%EMP[_]LOGIN[_]STATUS = ''L'' OR EMP[_]STATUS = ''E''%' THEN 'YES' ELSE 'NO' END;
GO
SET NOEXEC OFF;
GO
