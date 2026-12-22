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
