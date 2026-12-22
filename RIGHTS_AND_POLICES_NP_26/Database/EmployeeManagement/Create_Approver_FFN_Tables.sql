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
