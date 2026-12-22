/* =====================================================================================================
   Convert an existing dbo.T_M_CORPORATE_RIGHTS_V2 to the single CPR_RIGHTS_VALUE column
   -----------------------------------------------------------------------------------------------------
   For a database where the table was created with an earlier layout:
     layout A  CPR_IS_ENABLED (1/0) + CPR_RIGHT_VALUE (settings)
     layout B  CPR_RIGHTS_VALUE (Y/N) + CPR_RIGHTS_SETTINGS (settings)
   (A new database: just run T_M_CORPORATE_RIGHTS_V2.sql.)

   New CPR_RIGHTS_VALUE:   OFF                    -> 'N'
                           ON, no settings        -> 'Y'
                           ON, with settings      -> the settings JSON
   Every other column is kept as it is.

   Steps, in one transaction:
     1. copy the rows to a backup table dbo.T_M_CORPORATE_RIGHTS_V2_BAK_<date time>
        (drop it yourself once you are happy)
     2. drop and re-create dbo.T_M_CORPORATE_RIGHTS_V2, in the right column order
     3. copy the rows back
   Safe to run again: when the table already has the single column, nothing is changed.
   Then run T_M_CORPORATE_RIGHTS_V2_Procedures.sql again.
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;

DECLARE @Layout CHAR(1) =
    CASE WHEN COL_LENGTH(N'dbo.T_M_CORPORATE_RIGHTS_V2', N'CPR_IS_ENABLED') IS NOT NULL      THEN 'A'
         WHEN COL_LENGTH(N'dbo.T_M_CORPORATE_RIGHTS_V2', N'CPR_RIGHTS_SETTINGS') IS NOT NULL THEN 'B' END;

IF OBJECT_ID(N'dbo.T_M_CORPORATE_RIGHTS_V2', N'U') IS NULL
BEGIN
    PRINT 'dbo.T_M_CORPORATE_RIGHTS_V2 does not exist: run T_M_CORPORATE_RIGHTS_V2.sql instead.';
    RETURN;
END
IF @Layout IS NULL
BEGIN
    PRINT 'dbo.T_M_CORPORATE_RIGHTS_V2 already has the single CPR_RIGHTS_VALUE column. Nothing to do.';
    RETURN;
END

DECLARE @Bak SYSNAME = N'T_M_CORPORATE_RIGHTS_V2_BAK_' + FORMAT(GETDATE(), 'yyyyMMdd_HHmmss');
DECLARE @Sql NVARCHAR(MAX);

BEGIN TRAN;

-- 1. backup
SET @Sql = N'SELECT * INTO dbo.' + QUOTENAME(@Bak) + N' FROM dbo.T_M_CORPORATE_RIGHTS_V2;';
EXEC sys.sp_executesql @Sql;

-- 2. re-create (same as T_M_CORPORATE_RIGHTS_V2.sql)
DROP TABLE dbo.T_M_CORPORATE_RIGHTS_V2;

CREATE TABLE dbo.T_M_CORPORATE_RIGHTS_V2
(
    CPR_GROUP_ID         VARCHAR(20)     NOT NULL,
    CPR_BRANCH_ID        VARCHAR(20)     NULL,
    CPR_CLIENT_ID        VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_CLIENT DEFAULT (''),
    CPR_LEVELS           VARCHAR(400)    NOT NULL CONSTRAINT DF_CPR_V2_LEVELS DEFAULT (''),
    CPR_LEVEL_TEXT       NVARCHAR(1000)  NULL,
    CPR_EMP_ID           VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_EMP DEFAULT (''),
    CPR_EMP_MAILID       NVARCHAR(256)   NULL,
    CPR_PRODUCT_ID       VARCHAR(30)     NOT NULL,
    CPR_MODULE_ID        VARCHAR(100)    NOT NULL,
    CPR_RIGHTS_VALUE     NVARCHAR(MAX)   NOT NULL,
    CPR_CREATED_BY       VARCHAR(50)     NOT NULL,
    CPR_CREATED_DATE     DATETIME        NOT NULL CONSTRAINT DF_CPR_V2_CREATED DEFAULT (GETDATE()),
    CPR_UPDATED_BY       VARCHAR(50)     NULL,
    CPR_UPDATED_DATE     DATETIME        NULL,

    CONSTRAINT PK_T_M_CORPORATE_RIGHTS_V2 PRIMARY KEY CLUSTERED
        (CPR_GROUP_ID, CPR_CLIENT_ID, CPR_PRODUCT_ID, CPR_LEVELS, CPR_EMP_ID, CPR_MODULE_ID),
    CONSTRAINT CK_CPR_V2_WHO CHECK (
            NOT (CPR_LEVELS <> '' AND CPR_EMP_ID <> '')
        AND (CPR_CLIENT_ID <> '' OR (CPR_LEVELS = '' AND CPR_EMP_ID = ''))),
    CONSTRAINT CK_CPR_V2_BRANCH CHECK (CPR_BRANCH_ID IS NULL OR CPR_CLIENT_ID <> ''),
    CONSTRAINT CK_CPR_V2_EMP_MAIL CHECK (CPR_EMP_MAILID IS NULL
                                      OR (CPR_EMP_ID <> '' AND CPR_EMP_MAILID LIKE '_%@_%._%' AND CPR_EMP_MAILID NOT LIKE '% %')),
    CONSTRAINT CK_CPR_V2_PRODUCT_CODE CHECK (CPR_PRODUCT_ID LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                                         AND CPR_PRODUCT_ID NOT LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN),
    CONSTRAINT CK_CPR_V2_MODULE_CODE  CHECK (CPR_MODULE_ID  LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                                         AND CPR_MODULE_ID  NOT LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN),
    CONSTRAINT CK_CPR_V2_LEVELS CHECK (CPR_LEVELS = ''
        OR (CPR_LEVELS NOT LIKE '%[^0-9,]%' AND CPR_LEVELS NOT LIKE ',%' AND CPR_LEVELS NOT LIKE '%,'
            AND CPR_LEVELS NOT LIKE '%,,%' AND CPR_LEVELS NOT LIKE '0[0-9]%' AND CPR_LEVELS NOT LIKE '%,0[0-9]%')),
    CONSTRAINT CK_CPR_V2_LEVEL_TEXT CHECK (CPR_LEVEL_TEXT IS NULL OR CPR_LEVELS <> ''),
    CONSTRAINT CK_CPR_V2_RIGHTS_VALUE CHECK (CPR_RIGHTS_VALUE COLLATE Latin1_General_BIN IN (N'Y', N'N')
        OR (ISJSON(CPR_RIGHTS_VALUE) = 1 AND LEFT(LTRIM(CPR_RIGHTS_VALUE), 1) IN (N'{', N'['))),
    CONSTRAINT CK_CPR_V2_UPDATED CHECK ((CPR_UPDATED_BY IS NULL AND CPR_UPDATED_DATE IS NULL)
                                     OR (CPR_UPDATED_DATE IS NOT NULL AND CPR_UPDATED_DATE >= CPR_CREATED_DATE))
);

CREATE INDEX IX_CPR_V2_EMP
    ON dbo.T_M_CORPORATE_RIGHTS_V2 (CPR_EMP_ID, CPR_CLIENT_ID)
    INCLUDE (CPR_BRANCH_ID, CPR_EMP_MAILID, CPR_PRODUCT_ID, CPR_MODULE_ID)
    WHERE CPR_EMP_ID <> '';

CREATE INDEX IX_CPR_V2_BRANCH
    ON dbo.T_M_CORPORATE_RIGHTS_V2 (CPR_BRANCH_ID, CPR_CLIENT_ID)
    WHERE CPR_BRANCH_ID IS NOT NULL;

-- 3. copy back
DECLARE @Value NVARCHAR(400) =
    CASE @Layout
        WHEN 'A' THEN N'CASE WHEN CPR_IS_ENABLED = 0 THEN N''N'' ELSE ISNULL(CPR_RIGHT_VALUE, N''Y'') END'
        ELSE          N'CASE WHEN CPR_RIGHTS_VALUE = ''N'' THEN N''N'' ELSE ISNULL(CPR_RIGHTS_SETTINGS, N''Y'') END'
    END;
DECLARE @Bak_ NVARCHAR(300) = N'dbo.' + QUOTENAME(@Bak);

SET @Sql = N'
INSERT dbo.T_M_CORPORATE_RIGHTS_V2
    (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
     CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE,
     CPR_CREATED_BY, CPR_CREATED_DATE, CPR_UPDATED_BY, CPR_UPDATED_DATE)
SELECT CPR_GROUP_ID, '
     + CASE WHEN COL_LENGTH(@Bak_, N'CPR_BRANCH_ID')  IS NULL THEN N'NULL' ELSE N'CPR_BRANCH_ID'  END
     + N', CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, '
     + CASE WHEN COL_LENGTH(@Bak_, N'CPR_EMP_MAILID') IS NULL THEN N'NULL' ELSE N'CPR_EMP_MAILID' END
     + N',
       CPR_PRODUCT_ID, CPR_MODULE_ID, ' + @Value + N',
       CPR_CREATED_BY, CPR_CREATED_DATE, CPR_UPDATED_BY, CPR_UPDATED_DATE
FROM ' + @Bak_ + N';';
EXEC sys.sp_executesql @Sql;

COMMIT;

DECLARE @Rows INT = (SELECT COUNT(*) FROM dbo.T_M_CORPORATE_RIGHTS_V2);
PRINT CONCAT('Converted ', @Rows, ' rows. The old rows are kept in dbo.', @Bak, '.');
PRINT 'Now run T_M_CORPORATE_RIGHTS_V2_Procedures.sql again.';
GO

SELECT * FROM dbo.T_M_CORPORATE_RIGHTS_V2 WITH (NOLOCK);
