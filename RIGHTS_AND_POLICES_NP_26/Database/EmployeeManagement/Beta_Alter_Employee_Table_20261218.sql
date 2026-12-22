/* ==========================================================================================================
   BETA, 2026-12-18: today's changes to the employee tables, as ALTER statements only (no rebuild, nothing dropped).
   Run on the BETA database. Safe to run again: each change is made only when it is not there yet.

   T_M_EMPLOYEE_DETAILS_V1
     + EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME        varchar   name for domestic travel
     + EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME     varchar   name for international travel
     + EMP_ON_BEHALF_EMAIL                                         varchar(150)
     + EMP_LEVEL_DETAILS                                           nvarchar(4000), JSON (check CK_EMP_V1_LEVEL_DETAILS_JSON)
     + EMP_IS_API_USER                                             bit NOT NULL default 0 (DF_EMP_V1_IS_API_USER)
       EMP_BOOK_TYPE data T/D/C -> EB/TD/TC, check CK_EMP_V1_BOOK_TYPE allows '', EB, TD, TC
   T_M_EMPLOYEE
       EMP_BOOK_TYPE char(1) -> varchar(2), data T/D/C -> EB/TD/TC, default 'EB'
   T_M_LOOKUP_CODES
       EMPLOYEE_BOOK_TYPE codes T/D/C -> EB/TD/TC

   NOTE: ALTER TABLE adds a column at the END of the table. To have EMP_IS_API_USER right after
   EMP_IS_TRAVEL_APPROVER (as on development), run Beta_Deploy_20261218.sql instead: it rebuilds the table in order.
   The procedures (P_EMP_V1_SAVE / P_EMP_V1_GET ...) are in Beta_Deploy_20261218.sql, not here.
   ========================================================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'U') IS NULL
BEGIN
    RAISERROR('T_M_EMPLOYEE_DETAILS_V1 does not exist on this database: run Beta_Deploy_20261218.sql (it creates it).', 16, 1);
    SET NOEXEC ON;
END
GO

/* ---------- 1. new columns ---------- */
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_TITLE')       IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_TITLE       VARCHAR(10)  NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_FIRST_NAME')  IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_FIRST_NAME  VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_LAST_NAME')   IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_LAST_NAME   VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_TITLE')      IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_TITLE      VARCHAR(10)  NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_FIRST_NAME') IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_FIRST_NAME VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_LAST_NAME')  IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_LAST_NAME  VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_ON_BEHALF_EMAIL') IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_ON_BEHALF_EMAIL VARCHAR(150) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_LEVEL_DETAILS')   IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_LEVEL_DETAILS   NVARCHAR(4000) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_IS_API_USER')     IS NULL
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_IS_API_USER BIT NOT NULL CONSTRAINT DF_EMP_V1_IS_API_USER DEFAULT ((0));
GO
IF OBJECT_ID(N'dbo.CK_EMP_V1_LEVEL_DETAILS_JSON', N'C') IS NULL
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT CK_EMP_V1_LEVEL_DETAILS_JSON
        CHECK (EMP_LEVEL_DETAILS IS NULL OR ISJSON(EMP_LEVEL_DETAILS) = 1);
PRINT '1. T_M_EMPLOYEE_DETAILS_V1 columns: done';
GO

/* ---------- 2. book type codes T/D/C -> EB/TD/TC ---------- */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @map TABLE (o VARCHAR(2) PRIMARY KEY, n VARCHAR(2));
    INSERT @map VALUES ('T', 'EB'), ('D', 'TD'), ('C', 'TC');

    -- lookup
    UPDATE l SET l.LKP_CODE = m.n
    FROM dbo.T_M_LOOKUP_CODES l JOIN @map m ON RTRIM(l.LKP_CODE) = m.o
    WHERE l.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE'
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES x WHERE x.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE' AND RTRIM(x.LKP_CODE) = m.n);
    PRINT CONCAT('2. lookup EMPLOYEE_BOOK_TYPE codes changed: ', @@ROWCOUNT);

    -- T_M_EMPLOYEE_DETAILS_V1: data and check
    IF OBJECT_ID(N'dbo.CK_EMP_V1_BOOK_TYPE', N'C') IS NOT NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 DROP CONSTRAINT CK_EMP_V1_BOOK_TYPE;
    UPDATE e SET e.EMP_BOOK_TYPE = m.n FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e JOIN @map m ON UPPER(LTRIM(RTRIM(e.EMP_BOOK_TYPE))) = m.o;
    PRINT CONCAT('2. T_M_EMPLOYEE_DETAILS_V1 book types changed: ', @@ROWCOUNT);
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT CK_EMP_V1_BOOK_TYPE
        CHECK (EMP_BOOK_TYPE IS NULL OR EMP_BOOK_TYPE IN ('', 'EB', 'TD', 'TC'));

    -- T_M_EMPLOYEE (sign-in reads EMP_BOOK_TYPE): two letters, data, default EB
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_BOOK_TYPE') IS NOT NULL
    BEGIN
        DECLARE @df SYSNAME = (SELECT d.name FROM sys.default_constraints d JOIN sys.columns c ON c.object_id = d.parent_object_id AND c.column_id = d.parent_column_id
                               WHERE d.parent_object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND c.name = 'EMP_BOOK_TYPE');
        DECLARE @nullable BIT = (SELECT is_nullable FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND name = 'EMP_BOOK_TYPE');
        IF @df IS NOT NULL EXEC (N'ALTER TABLE dbo.T_M_EMPLOYEE DROP CONSTRAINT ' + @df);
        IF COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_BOOK_TYPE') < 2 OR TYPE_NAME((SELECT user_type_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND name = 'EMP_BOOK_TYPE')) = 'char'
        BEGIN
            DECLARE @alter NVARCHAR(200) = N'ALTER TABLE dbo.T_M_EMPLOYEE ALTER COLUMN EMP_BOOK_TYPE VARCHAR(2) ' + CASE WHEN @nullable = 1 THEN N'NULL' ELSE N'NOT NULL' END;
            EXEC (@alter);
        END
        EXEC (N'UPDATE dbo.T_M_EMPLOYEE SET EMP_BOOK_TYPE = CASE UPPER(LTRIM(RTRIM(EMP_BOOK_TYPE))) WHEN ''T'' THEN ''EB'' WHEN ''D'' THEN ''TD'' WHEN ''C'' THEN ''TC'' END
               WHERE UPPER(LTRIM(RTRIM(EMP_BOOK_TYPE))) IN (''T'', ''D'', ''C'');');
        EXEC (N'ALTER TABLE dbo.T_M_EMPLOYEE ADD CONSTRAINT ' + N'DF_EMP_BOOK_TYPE' + N' DEFAULT (''EB'') FOR EMP_BOOK_TYPE;');
        PRINT '2. T_M_EMPLOYEE.EMP_BOOK_TYPE is varchar(2), codes EB/TD/TC, default EB';
    END

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH
GO

/* ---------- 3. result ---------- */
SELECT c.column_id, c.name, TYPE_NAME(c.user_type_id) AS type, c.max_length, c.is_nullable
FROM sys.columns c
WHERE c.object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1')
  AND c.name IN ('EMP_BOOK_TYPE', 'EMP_DOM_TITLE', 'EMP_DOM_FIRST_NAME', 'EMP_DOM_LAST_NAME', 'EMP_INTL_TITLE', 'EMP_INTL_FIRST_NAME',
                 'EMP_INTL_LAST_NAME', 'EMP_IS_TRAVEL_APPROVER', 'EMP_IS_API_USER', 'EMP_ON_BEHALF_EMAIL', 'EMP_LEVEL_DETAILS')
ORDER BY c.column_id;
SELECT ISNULL(EMP_BOOK_TYPE, '(none)') AS book_type, COUNT(*) AS employees FROM dbo.T_M_EMPLOYEE_DETAILS_V1 GROUP BY EMP_BOOK_TYPE;
GO
SET NOEXEC OFF;
GO
