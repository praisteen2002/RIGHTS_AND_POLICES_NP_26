/* ---------------------------------------------------------------------------------------------------------
   Beta: User Role Access (Employee Management) - the tables and P_EMP_ROLE_* procedures behind
   CBT api/user/employee-roles/manage. Without them the endpoint answers HTTP 500 on Beta.
   Taken from TENANT_APP_DEV on 2026-12-21 (procedures modified 2026-12-21 11:59:33). Safe to run again:
   tables, column, keys and indexes are created only when missing; procedures are CREATE OR ALTER.
   Run this BEFORE Beta_Employee_Approvers_As_Normal_Approver (its P_EMP_V1_SAVE uses EMP_SCREEN_ROLE_ID).
   --------------------------------------------------------------------------------------------------------- */
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'dbo.T_M_EMP_ROLE', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_EMP_ROLE (
        ERO_RCODE        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_T_M_EMP_ROLE PRIMARY KEY CLUSTERED,
        ERO_TENANT_ID    CHAR(4)         NOT NULL,
        ERO_ID           VARCHAR(15)     NOT NULL,
        ERO_NAME         NVARCHAR(100)   NOT NULL,
        ERO_IS_ACTIVE    CHAR(1)         NOT NULL CONSTRAINT DF_ERO_ACTIVE DEFAULT ('Y') CONSTRAINT CK_ERO_ACTIVE CHECK (ERO_IS_ACTIVE IN ('Y', 'N')),
        ERO_REMARKS      NVARCHAR(500)   NULL,
        ERO_CREATED_BY   VARCHAR(100)    NULL,
        ERO_CREATED_DATE DATETIME2(7)    NOT NULL CONSTRAINT DF_ERO_CREATED DEFAULT (CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time')),
        ERO_UPDATED_BY   VARCHAR(100)    NULL,
        ERO_UPDATED_DATE DATETIME2(7)    NULL,
        ERO_IS_DELETED   BIT             NOT NULL CONSTRAINT DF_ERO_DELETED DEFAULT ((0)),
        ERO_DELETED_BY   VARCHAR(100)    NULL,
        ERO_DELETED_DATE DATETIME2(7)    NULL,
        ERO_VERSION      ROWVERSION      NOT NULL
    );
END
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_T_M_EMP_ROLE_Id' AND object_id = OBJECT_ID(N'dbo.T_M_EMP_ROLE'))
    CREATE UNIQUE NONCLUSTERED INDEX UX_T_M_EMP_ROLE_Id ON dbo.T_M_EMP_ROLE (ERO_ID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_T_M_EMP_ROLE_Name' AND object_id = OBJECT_ID(N'dbo.T_M_EMP_ROLE'))
    CREATE UNIQUE NONCLUSTERED INDEX UX_T_M_EMP_ROLE_Name ON dbo.T_M_EMP_ROLE (ERO_TENANT_ID, ERO_NAME) WHERE ERO_IS_DELETED = 0;
GO

IF OBJECT_ID(N'dbo.T_M_EMP_ROLE_SCREEN', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_EMP_ROLE_SCREEN (
        ERS_RCODE        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_T_M_EMP_ROLE_SCREEN PRIMARY KEY CLUSTERED,
        ERS_ROLE_ID      VARCHAR(15)     NOT NULL,
        ERS_SCREEN_ID    VARCHAR(30)     NOT NULL CONSTRAINT CK_ERS_SCREEN CHECK (ERS_SCREEN_ID IN ('EMP_CREATE', 'EMP_VIEW', 'EMP_UPDATE_TRANSFER', 'EMP_BULK_UPLOAD', 'CORP_RIGHTS_POLICIES', 'CORP_HIERARCHY', 'CORP_ATTRIBUTE')),
        ERS_ACCESS       CHAR(1)         NOT NULL CONSTRAINT DF_ERS_ACCESS DEFAULT ('F') CONSTRAINT CK_ERS_ACCESS CHECK (ERS_ACCESS IN ('F', 'V')),
        ERS_CREATED_BY   VARCHAR(100)    NULL,
        ERS_CREATED_DATE DATETIME2(7)    NOT NULL CONSTRAINT DF_ERS_CREATED DEFAULT (CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time')),
        ERS_UPDATED_BY   VARCHAR(100)    NULL,
        ERS_UPDATED_DATE DATETIME2(7)    NULL,
        ERS_IS_DELETED   BIT             NOT NULL CONSTRAINT DF_ERS_DELETED DEFAULT ((0))
    );
END
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UX_ERS_ROLE_SCREEN' AND object_id = OBJECT_ID(N'dbo.T_M_EMP_ROLE_SCREEN'))
    CREATE UNIQUE NONCLUSTERED INDEX UX_ERS_ROLE_SCREEN ON dbo.T_M_EMP_ROLE_SCREEN (ERS_ROLE_ID, ERS_SCREEN_ID) WHERE ERS_IS_DELETED = 0;
IF OBJECT_ID(N'dbo.FK_ERS_ROLE', N'F') IS NULL
    ALTER TABLE dbo.T_M_EMP_ROLE_SCREEN ADD CONSTRAINT FK_ERS_ROLE FOREIGN KEY (ERS_ROLE_ID) REFERENCES dbo.T_M_EMP_ROLE (ERO_ID);
GO

/* the role given to a travel co-ordinator on the employee profile */
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'EMP_SCREEN_ROLE_ID') IS NULL
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_SCREEN_ROLE_ID VARCHAR(15) NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_EMP_V1_SCREEN_ROLE' AND object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1'))
    CREATE NONCLUSTERED INDEX IX_EMP_V1_SCREEN_ROLE ON dbo.T_M_EMPLOYEE_DETAILS_V1 (EMP_SCREEN_ROLE_ID) WHERE EMP_SCREEN_ROLE_ID IS NOT NULL;
IF OBJECT_ID(N'dbo.FK_EMP_V1_SCREEN_ROLE', N'F') IS NULL
GO


/* ------------------------------------------------------------------ list */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_LIST
    @TenantId CHAR(4),
    @Term     NVARCHAR(100) = NULL,      -- part of the name or remarks
    @Status   CHAR(1)       = NULL       -- Y active, N inactive, NULL both
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    DECLARE @Like NVARCHAR(210) = CASE WHEN NULLIF(LTRIM(RTRIM(@Term)), N'') IS NULL THEN NULL
        ELSE N'%' + REPLACE(REPLACE(REPLACE(LTRIM(RTRIM(@Term)), N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%' END;

    SELECT r.ERO_ID, r.ERO_NAME, r.ERO_IS_ACTIVE, r.ERO_REMARKS,
           (SELECT COUNT(*) FROM dbo.T_M_EMP_ROLE_SCREEN x
            WHERE x.ERS_ROLE_ID = r.ERO_ID AND x.ERS_IS_DELETED = 0) AS Screens,
           (SELECT COUNT(*) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e WHERE e.EMP_SCREEN_ROLE_ID = r.ERO_ID AND e.EMP_TENANT_ID = r.ERO_TENANT_ID AND e.EMP_IS_DELETED = 0) AS Employees,
           ISNULL(r.ERO_UPDATED_BY, r.ERO_CREATED_BY) AS ChangedBy, ISNULL(r.ERO_UPDATED_DATE, r.ERO_CREATED_DATE) AS ChangedAt,
           r.ERO_VERSION
    FROM dbo.T_M_EMP_ROLE r
    WHERE r.ERO_TENANT_ID = @TenantId AND r.ERO_IS_DELETED = 0
      AND (@Status IS NULL OR r.ERO_IS_ACTIVE = @Status)
      AND (@Like IS NULL OR r.ERO_NAME LIKE @Like OR r.ERO_REMARKS LIKE @Like)
    ORDER BY r.ERO_NAME, r.ERO_RCODE;
END

GO


/* ------------------------------------------------------------------ one role */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_GET
    @TenantId CHAR(4),
    @RoleId   VARCHAR(15)
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.T_M_EMP_ROLE WHERE ERO_ID = @RoleId AND ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0)
        SET @RoleId = NULL;                                  -- not found: both result sets come back empty

    SELECT r.ERO_ID, r.ERO_NAME, r.ERO_IS_ACTIVE, r.ERO_REMARKS, r.ERO_VERSION
    FROM dbo.T_M_EMP_ROLE r WHERE r.ERO_ID = @RoleId;

    SELECT x.ERS_SCREEN_ID, x.ERS_ACCESS
    FROM dbo.T_M_EMP_ROLE_SCREEN x
    WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_IS_DELETED = 0;
END

GO


/* ------------------------------------------------------------------ create / update */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_SAVE
    @TenantId  CHAR(4),
    @ByName    VARCHAR(100),
    @RoleId    VARCHAR(15)   = NULL,     -- NULL = create
    @Name      NVARCHAR(100),
    @IsActive  CHAR(1)       = 'Y',
    @Remarks   NVARCHAR(500) = NULL,
    @Rights    NVARCHAR(MAX) = NULL,     -- every screen the role opens: [{"s":"EMP_CREATE","a":"F"}, ...]; the page sends F (on) only; screen IDs are checked by CK_ERS_SCREEN
    @Version   BINARY(8)     = NULL,     -- update: ERO_VERSION the form was loaded with (NULL = no check)
    @Result    INT           OUTPUT,     -- 0 saved, 1 not found, 2 changed by someone else, 3 name taken, 4 bad screen ID or access
    @NewRoleId VARCHAR(15)   OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @Result = NULL, @NewRoleId = NULL;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SET @Name = NULLIF(LTRIM(RTRIM(@Name)), N'');
    IF @Name IS NULL THROW 50210, 'Role name is required.', 1;
    IF @IsActive NOT IN ('Y', 'N') THROW 50211, 'Status must be Y or N.', 1;
    SET @Remarks = NULLIF(LTRIM(RTRIM(@Remarks)), N'');
    DECLARE @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time');

    DECLARE @r TABLE (s VARCHAR(30) PRIMARY KEY, a CHAR(1) NOT NULL);
    INSERT @r (s, a)
    SELECT j.s, MAX(j.a) FROM OPENJSON(ISNULL(@Rights, N'[]')) WITH (s VARCHAR(30) '$.s', a CHAR(1) '$.a') j
    WHERE NULLIF(j.s, '') IS NOT NULL GROUP BY j.s;
    IF EXISTS (SELECT 1 FROM @r WHERE a IS NULL OR a NOT IN ('V', 'F') OR s LIKE '%[^A-Z0-9_]%')   -- unknown IDs: CK_ERS_SCREEN refuses the insert
    BEGIN SET @Result = 4; RETURN; END

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint, never the caller's work
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpRole;
        IF EXISTS (SELECT 1 FROM dbo.T_M_EMP_ROLE WITH (UPDLOCK, HOLDLOCK)
                   WHERE ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0 AND ERO_NAME = @Name AND (@RoleId IS NULL OR ERO_ID <> @RoleId))
        BEGIN SET @Result = 3; GOTO Undo; END

        IF @RoleId IS NULL
        BEGIN
            INSERT dbo.T_M_EMP_ROLE (ERO_TENANT_ID, ERO_NAME, ERO_IS_ACTIVE, ERO_REMARKS, ERO_CREATED_BY, ERO_CREATED_DATE)
            VALUES (@TenantId, @Name, @IsActive, @Remarks, @ByName, @Now);
            SELECT @RoleId = ERO_ID FROM dbo.T_M_EMP_ROLE WHERE ERO_RCODE = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            DECLARE @Current BINARY(8);
            SELECT @Current = ERO_VERSION FROM dbo.T_M_EMP_ROLE WITH (UPDLOCK, HOLDLOCK)
            WHERE ERO_ID = @RoleId AND ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0;
            IF @Current IS NULL BEGIN SET @Result = 1; GOTO Undo; END
            IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END
            UPDATE dbo.T_M_EMP_ROLE                                  -- always touched, so the version moves when only the rights change
            SET ERO_NAME = @Name, ERO_IS_ACTIVE = @IsActive, ERO_REMARKS = @Remarks, ERO_UPDATED_BY = @ByName, ERO_UPDATED_DATE = @Now
            WHERE ERO_ID = @RoleId;
        END

        -- rights: screens switched Off soft-deleted, changed access updated, new screens inserted; unchanged rows not touched.
        UPDATE x SET ERS_IS_DELETED = 1, ERS_UPDATED_BY = @ByName, ERS_UPDATED_DATE = @Now
        FROM dbo.T_M_EMP_ROLE_SCREEN x
        WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_IS_DELETED = 0 AND NOT EXISTS (SELECT 1 FROM @r r WHERE r.s = x.ERS_SCREEN_ID);
        UPDATE x SET ERS_ACCESS = r.a, ERS_UPDATED_BY = @ByName, ERS_UPDATED_DATE = @Now
        FROM dbo.T_M_EMP_ROLE_SCREEN x JOIN @r r ON r.s = x.ERS_SCREEN_ID
        WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_IS_DELETED = 0 AND x.ERS_ACCESS <> r.a;
        INSERT dbo.T_M_EMP_ROLE_SCREEN (ERS_ROLE_ID, ERS_SCREEN_ID, ERS_ACCESS, ERS_CREATED_BY, ERS_CREATED_DATE)
        SELECT @RoleId, r.s, r.a, @ByName, @Now FROM @r r
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_EMP_ROLE_SCREEN x WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_SCREEN_ID = r.s AND x.ERS_IS_DELETED = 0);

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SELECT @Result = 0, @NewRoleId = @RoleId;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRole;
        IF ERROR_NUMBER() = 547 AND ERROR_MESSAGE() LIKE '%CK_ERS_SCREEN%' BEGIN SET @Result = 4; RETURN; END;   -- a screen ID the database doesn't know
        THROW;
    END CATCH

Undo:   -- an expected outcome (name taken, conflict, not found): undo only this procedure's own work
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRole;
END

GO


/* ------------------------------------------------------------------ delete (soft) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_DELETE
    @TenantId CHAR(4),
    @ByName   VARCHAR(100),
    @RoleId   VARCHAR(15),
    @Version  BINARY(8) = NULL,
    @Result   INT OUTPUT,                -- 0 deleted, 1 not found, 2 changed by someone else, 6 still given to employees
    @InUse    INT OUTPUT                 -- result 6: how many employees have it
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @Result = 1, @InUse = 0;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    DECLARE @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time'), @Current BINARY(8);

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpRoleDel;
        SELECT @Current = ERO_VERSION FROM dbo.T_M_EMP_ROLE WITH (UPDLOCK, HOLDLOCK)
        WHERE ERO_ID = @RoleId AND ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0;
        IF @Current IS NULL GOTO Undo;
        IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END
        SELECT @InUse = COUNT(*) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
        WHERE EMP_SCREEN_ROLE_ID = @RoleId AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
        IF @InUse > 0 BEGIN SET @Result = 6; GOTO Undo; END

        UPDATE dbo.T_M_EMP_ROLE SET ERO_IS_DELETED = 1, ERO_DELETED_BY = @ByName, ERO_DELETED_DATE = @Now WHERE ERO_ID = @RoleId;
        UPDATE dbo.T_M_EMP_ROLE_SCREEN SET ERS_IS_DELETED = 1, ERS_UPDATED_BY = @ByName, ERS_UPDATED_DATE = @Now
        WHERE ERS_ROLE_ID = @RoleId AND ERS_IS_DELETED = 0;
        IF @OwnTran = 1 COMMIT TRANSACTION;
        SET @Result = 0;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRoleDel;
        THROW;
    END CATCH

Undo:
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRoleDel;
END

GO
