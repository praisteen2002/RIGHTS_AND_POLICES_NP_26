/* =====================================================================================================
   T_M_CORPORATE_RIGHTS_V2 - CPR_TENANT_ID, the tenant                                (SQL Server 2016 SP1+)
   -----------------------------------------------------------------------------------------------------
   CPR_TENANT_ID (the first column) is the tenant - the product the rights belong to: RBT, Riya...
   It leads the primary key, so the same group / corporate / employee can hold different rights in each
   tenant, and one tenant's saves never change another's rows.

   The app passes its tenant (the setting AppSettings:TenantId; RBT when not set) to the procedures:
     dbo.usp_RP_GetRights, dbo.usp_RP_SaveRightsMenu   (T_M_CORPORATE_RIGHTS_V2_AppProcedures.sql)
     dbo.usp_RP_GetRightsFor, dbo.usp_RP_SaveRightsBulk (T_M_CORPORATE_RIGHTS_V2_Scale.sql)
   Each takes @TenantId (default RBT), so a caller that does not send it keeps working on the RBT rows.
   An INSERT that does not name CPR_TENANT_ID gets RBT (the column's default).

   Run on the database (RBT_APP_BETA) BEFORE re-running those two procedure files. Safe to run again.
   An existing table without CPR_TENANT_ID is rebuilt with it as the first column (SQL Server can only add
   a column at the end): every row keeps its values and gets the tenant RBT. Run it at a quiet time.
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'dbo.T_M_CORPORATE_RIGHTS_V2', N'U') IS NOT NULL
   AND COL_LENGTH(N'dbo.T_M_CORPORATE_RIGHTS_V2', N'CPR_TENANT_ID') IS NULL
    EXEC (N'
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    DECLARE @before INT = (SELECT COUNT(*) FROM dbo.T_M_CORPORATE_RIGHTS_V2 WITH (TABLOCKX, HOLDLOCK));
    SELECT * INTO #old FROM dbo.T_M_CORPORATE_RIGHTS_V2;
    DROP TABLE dbo.T_M_CORPORATE_RIGHTS_V2;

    CREATE TABLE dbo.T_M_CORPORATE_RIGHTS_V2
    (
        CPR_TENANT_ID        VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_TENANT DEFAULT (''RBT''),   -- RBT, Riya...
        CPR_GROUP_ID         VARCHAR(20)     NOT NULL,
        CPR_BRANCH_ID        VARCHAR(20)     NULL,
        CPR_CLIENT_ID        VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_CLIENT DEFAULT (''''),
        CPR_LEVELS           VARCHAR(400)    NOT NULL CONSTRAINT DF_CPR_V2_LEVELS DEFAULT (''''),
        CPR_LEVEL_TEXT       NVARCHAR(1000)  NULL,
        CPR_EMP_ID           VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_EMP DEFAULT (''''),
        CPR_EMP_MAILID       NVARCHAR(256)   NULL,
        CPR_PRODUCT_ID       VARCHAR(30)     NOT NULL,
        CPR_MODULE_ID        VARCHAR(100)    NOT NULL,
        CPR_RIGHTS_VALUE     NVARCHAR(MAX)   NOT NULL,
        CPR_CREATED_BY       VARCHAR(50)     NOT NULL,
        CPR_CREATED_DATE     DATETIME        NOT NULL CONSTRAINT DF_CPR_V2_CREATED DEFAULT (GETDATE()),
        CPR_UPDATED_BY       VARCHAR(50)     NULL,
        CPR_UPDATED_DATE     DATETIME        NULL,

        CONSTRAINT PK_T_M_CORPORATE_RIGHTS_V2 PRIMARY KEY CLUSTERED
            (CPR_TENANT_ID, CPR_GROUP_ID, CPR_CLIENT_ID, CPR_PRODUCT_ID, CPR_LEVELS, CPR_EMP_ID, CPR_MODULE_ID),
        CONSTRAINT CK_CPR_V2_TENANT CHECK (CPR_TENANT_ID <> ''''),
        CONSTRAINT CK_CPR_V2_WHO CHECK (
                NOT (CPR_LEVELS <> '''' AND CPR_EMP_ID <> '''')
            AND (CPR_CLIENT_ID <> '''' OR (CPR_LEVELS = '''' AND CPR_EMP_ID = ''''))),
        CONSTRAINT CK_CPR_V2_BRANCH CHECK (CPR_BRANCH_ID IS NULL OR CPR_CLIENT_ID <> ''''),
        CONSTRAINT CK_CPR_V2_EMP_MAIL CHECK (CPR_EMP_MAILID IS NULL
                                          OR (CPR_EMP_ID <> '''' AND CPR_EMP_MAILID LIKE ''_%@_%._%'' AND CPR_EMP_MAILID NOT LIKE ''% %'')),
        CONSTRAINT CK_CPR_V2_PRODUCT_CODE CHECK (CPR_PRODUCT_ID LIKE ''[A-Z]%'' COLLATE Latin1_General_BIN
                                             AND CPR_PRODUCT_ID NOT LIKE ''%[^A-Z0-9_]%'' COLLATE Latin1_General_BIN),
        CONSTRAINT CK_CPR_V2_MODULE_CODE  CHECK (CPR_MODULE_ID  LIKE ''[A-Z]%'' COLLATE Latin1_General_BIN
                                             AND CPR_MODULE_ID  NOT LIKE ''%[^A-Z0-9_]%'' COLLATE Latin1_General_BIN),
        CONSTRAINT CK_CPR_V2_LEVELS CHECK (CPR_LEVELS = ''''
            OR (CPR_LEVELS NOT LIKE ''%[^0-9,]%'' AND CPR_LEVELS NOT LIKE '',%'' AND CPR_LEVELS NOT LIKE ''%,''
                AND CPR_LEVELS NOT LIKE ''%,,%'' AND CPR_LEVELS NOT LIKE ''0[0-9]%'' AND CPR_LEVELS NOT LIKE ''%,0[0-9]%'')),
        CONSTRAINT CK_CPR_V2_LEVEL_TEXT CHECK (CPR_LEVEL_TEXT IS NULL OR CPR_LEVELS <> ''''),
        CONSTRAINT CK_CPR_V2_RIGHTS_VALUE CHECK (CPR_RIGHTS_VALUE COLLATE Latin1_General_BIN IN (N''Y'', N''N'')
            OR (ISJSON(CPR_RIGHTS_VALUE) = 1 AND LEFT(LTRIM(CPR_RIGHTS_VALUE), 1) IN (N''{'', N''[''))),
        CONSTRAINT CK_CPR_V2_UPDATED CHECK ((CPR_UPDATED_BY IS NULL AND CPR_UPDATED_DATE IS NULL)
                                         OR (CPR_UPDATED_DATE IS NOT NULL AND CPR_UPDATED_DATE >= CPR_CREATED_DATE))
    );

    INSERT dbo.T_M_CORPORATE_RIGHTS_V2
        (CPR_TENANT_ID, CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
         CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY, CPR_CREATED_DATE, CPR_UPDATED_BY, CPR_UPDATED_DATE)
    SELECT ''RBT'', CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
           CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY, CPR_CREATED_DATE, CPR_UPDATED_BY, CPR_UPDATED_DATE
    FROM #old;

    IF (SELECT COUNT(*) FROM dbo.T_M_CORPORATE_RIGHTS_V2) <> @before
        THROW 50001, ''T_M_CORPORATE_RIGHTS_V2_Tenant.sql: the row count changed while copying; nothing was changed.'', 1;

    CREATE INDEX IX_CPR_V2_EMP
        ON dbo.T_M_CORPORATE_RIGHTS_V2 (CPR_EMP_ID, CPR_CLIENT_ID)
        INCLUDE (CPR_TENANT_ID, CPR_BRANCH_ID, CPR_EMP_MAILID, CPR_PRODUCT_ID, CPR_MODULE_ID)
        WHERE CPR_EMP_ID <> '''';
    CREATE INDEX IX_CPR_V2_BRANCH
        ON dbo.T_M_CORPORATE_RIGHTS_V2 (CPR_BRANCH_ID, CPR_CLIENT_ID)
        INCLUDE (CPR_TENANT_ID)
        WHERE CPR_BRANCH_ID IS NOT NULL;

    COMMIT TRANSACTION;');
GO
