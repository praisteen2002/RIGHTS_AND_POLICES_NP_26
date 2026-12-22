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
