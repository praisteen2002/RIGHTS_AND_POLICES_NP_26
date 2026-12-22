/* =====================================================================================================
   T_M_RP_POLICY: moves RPP_CLIENT_ID to directly after RPP_TENANT_ID.
   Run RP_Policy_Client_ID_20261222.sql first (it adds the column).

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
IF COL_LENGTH('dbo.T_M_RP_POLICY', 'RPP_CLIENT_ID') IS NULL THROW 50021, 'Run RP_Policy_Client_ID_20261222.sql first: RPP_CLIENT_ID does not exist.', 1;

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
SELECT TOP 10 * FROM dbo.T_M_RP_POLICY WITH (NOLOCK);
GO
