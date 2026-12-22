/* =====================================================================================================================
   Beta: rename the employee document / frequent-flyer columns to the names TENANT_APP_DEV uses.
   Run this FIRST, then Beta_Employee_Procedures_Latest_20261221.sql.

   Fixes:  Invalid column name 'PDO_EMP_ID' / 'FFN_CLIENT_ID' / 'FFN_EMP_ID'
     T_M_TRAVELLER_DOCUMENT.PDO_TRAVELLER_ID  VARCHAR(10)  ->  PDO_EMP_ID    VARCHAR(50) NOT NULL
     T_M_FFN.FFN_COMPANY_CODE                 VARCHAR(50)  ->  FFN_CLIENT_ID (same type, part of PK_T_M_FFN)
     T_M_FFN.FFN_USD_CODE                     VARCHAR(50)  ->  FFN_EMP_ID    (same type, part of PK_T_M_FFN)
   Data is kept (rename, not drop). Indexes end up as on DEV. Safe to run again: each step checks first.
   ===================================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

/* ---------------------------------------------------------------- 1. T_M_TRAVELLER_DOCUMENT: PDO_TRAVELLER_ID -> PDO_EMP_ID */
IF COL_LENGTH(N'dbo.T_M_TRAVELLER_DOCUMENT', N'PDO_EMP_ID') IS NULL AND COL_LENGTH(N'dbo.T_M_TRAVELLER_DOCUMENT', N'PDO_TRAVELLER_ID') IS NOT NULL
BEGIN
    DECLARE @sql NVARCHAR(MAX) = N'';
    -- foreign keys on the column (DEV has none)
    SELECT @sql += N'ALTER TABLE dbo.T_M_TRAVELLER_DOCUMENT DROP CONSTRAINT ' + QUOTENAME(fk.name) + N';'
    FROM sys.foreign_keys fk
    JOIN sys.foreign_key_columns fc ON fc.constraint_object_id = fk.object_id
    JOIN sys.columns c ON c.object_id = fc.parent_object_id AND c.column_id = fc.parent_column_id
    WHERE fk.parent_object_id = OBJECT_ID(N'dbo.T_M_TRAVELLER_DOCUMENT') AND c.name = N'PDO_TRAVELLER_ID';
    EXEC sys.sp_executesql @sql;

    EXEC sys.sp_rename N'dbo.T_M_TRAVELLER_DOCUMENT.PDO_TRAVELLER_ID', N'PDO_EMP_ID', N'COLUMN';
    PRINT '1. PDO_TRAVELLER_ID renamed to PDO_EMP_ID';
END
ELSE PRINT '1. PDO_EMP_ID already present';
GO

/* 1b. widen to VARCHAR(50) NOT NULL (as DEV); indexes on the column are dropped first and rebuilt in 1c. Collation is kept. */
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_TRAVELLER_DOCUMENT') AND name = N'PDO_EMP_ID' AND (max_length < 50 OR is_nullable = 1))
BEGIN
    DECLARE @drop NVARCHAR(MAX) = N'';
    SELECT @drop += N'DROP INDEX ' + QUOTENAME(i.name) + N' ON dbo.T_M_TRAVELLER_DOCUMENT;'
    FROM sys.indexes i
    WHERE i.object_id = OBJECT_ID(N'dbo.T_M_TRAVELLER_DOCUMENT') AND i.is_primary_key = 0 AND i.is_unique_constraint = 0 AND i.name IS NOT NULL
      AND EXISTS (SELECT 1 FROM sys.index_columns ic JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
                  WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND c.name = N'PDO_EMP_ID');
    EXEC sys.sp_executesql @drop;

    DECLARE @coll SYSNAME = (SELECT collation_name FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_TRAVELLER_DOCUMENT') AND name = N'PDO_EMP_ID');
    DECLARE @alter NVARCHAR(400) = N'ALTER TABLE dbo.T_M_TRAVELLER_DOCUMENT ALTER COLUMN PDO_EMP_ID VARCHAR(50) COLLATE ' + @coll + N' NOT NULL;';
    EXEC sys.sp_executesql @alter;
    PRINT '1b. PDO_EMP_ID is now VARCHAR(50) NOT NULL';
END
ELSE PRINT '1b. PDO_EMP_ID already VARCHAR(50) NOT NULL';
GO

/* 1c. indexes as on DEV */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_TRAVELLER_DOCUMENT') AND name = N'IX_T_M_TRAVELLER_DOCUMENT_Emp')
    CREATE NONCLUSTERED INDEX IX_T_M_TRAVELLER_DOCUMENT_Emp ON dbo.T_M_TRAVELLER_DOCUMENT (PDO_EMP_ID);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.T_M_TRAVELLER_DOCUMENT') AND name = N'IX_PDO_EXPIRY')
    CREATE NONCLUSTERED INDEX IX_PDO_EXPIRY ON dbo.T_M_TRAVELLER_DOCUMENT (PDO_TENANT_ID, PDO_EXPIRY_DATE)
        INCLUDE (PDO_EMP_ID, PDO_DOCUMENT_TYPE) WHERE PDO_IS_DELETED = 0;
PRINT '1c. T_M_TRAVELLER_DOCUMENT indexes in place';
GO

/* ---------------------------------------------------------------- 2. T_M_FFN: FFN_COMPANY_CODE -> FFN_CLIENT_ID, FFN_USD_CODE -> FFN_EMP_ID */
IF COL_LENGTH(N'dbo.T_M_FFN', N'FFN_CLIENT_ID') IS NULL AND COL_LENGTH(N'dbo.T_M_FFN', N'FFN_COMPANY_CODE') IS NOT NULL
BEGIN
    EXEC sys.sp_rename N'dbo.T_M_FFN.FFN_COMPANY_CODE', N'FFN_CLIENT_ID', N'COLUMN';
    PRINT '2. FFN_COMPANY_CODE renamed to FFN_CLIENT_ID';
END
ELSE PRINT '2. FFN_CLIENT_ID already present';
GO
IF COL_LENGTH(N'dbo.T_M_FFN', N'FFN_EMP_ID') IS NULL AND COL_LENGTH(N'dbo.T_M_FFN', N'FFN_USD_CODE') IS NOT NULL
BEGIN
    EXEC sys.sp_rename N'dbo.T_M_FFN.FFN_USD_CODE', N'FFN_EMP_ID', N'COLUMN';
    PRINT '2b. FFN_USD_CODE renamed to FFN_EMP_ID';
END
ELSE PRINT '2b. FFN_EMP_ID already present';
GO

/* ---------------------------------------------------------------- check: expect PDO_EMP_ID varchar 50, FFN_CLIENT_ID, FFN_EMP_ID */
SELECT t.name AS table_name, c.name AS column_name, TYPE_NAME(c.user_type_id) AS type_name, c.max_length, c.is_nullable
FROM sys.columns c JOIN sys.tables t ON t.object_id = c.object_id
WHERE (t.name = N'T_M_TRAVELLER_DOCUMENT' AND c.name IN (N'PDO_EMP_ID', N'PDO_TRAVELLER_ID'))
   OR (t.name = N'T_M_FFN' AND c.name IN (N'FFN_CLIENT_ID', N'FFN_EMP_ID', N'FFN_COMPANY_CODE', N'FFN_USD_CODE'))
ORDER BY t.name, c.name;
GO
