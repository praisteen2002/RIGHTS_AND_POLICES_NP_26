/* ==========================================================================================================
   Employee ids (P_EMP_V1_SAVE -> P_UPDATE_NEXT_REFERENCE_CODE, entity E): every tenant needs one row in
   T_M_REFERENCE_SEQUENCE, or a new employee fails with "Reference sequence not configured for this tenant/entity"
   (the app shows: We could not save the profile). Adds the missing rows: prefix <tenant>E, 6 digits, counting on
   from the tenant's highest employee id already used (T_M_EMPLOYEE_DETAILS_V1 and T_M_EMPLOYEE). Existing rows are
   not touched. Safe to run again.
   ========================================================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.T_M_REFERENCE_SEQUENCE', N'U') IS NULL
    RAISERROR('T_M_REFERENCE_SEQUENCE is missing on this database: employee ids cannot be made.', 16, 1);
ELSE
BEGIN
    DECLARE @t TABLE (tenant CHAR(4) PRIMARY KEY);
    -- the tenants this database knows: those with any reference sequence, and those with corporates
    INSERT @t SELECT DISTINCT RSQ_TENANT_ID FROM dbo.T_M_REFERENCE_SEQUENCE WHERE RSQ_TENANT_ID LIKE 'AA[0-9][0-9]';
    IF OBJECT_ID(N'dbo.T_M_CLIENT', N'U') IS NOT NULL
        INSERT @t SELECT DISTINCT CLI_TENANT_ID FROM dbo.T_M_CLIENT c
        WHERE CLI_TENANT_ID LIKE 'AA[0-9][0-9]' AND NOT EXISTS (SELECT 1 FROM @t x WHERE x.tenant = c.CLI_TENANT_ID);

    DECLARE @used TABLE (tenant CHAR(4), n INT);
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'U') IS NOT NULL
        INSERT @used EXEC (N'SELECT EMP_TENANT_ID, TRY_CAST(SUBSTRING(EMP_ID, 6, 10) AS INT) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WHERE EMP_ID LIKE ''AA[0-9][0-9]E%''');
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_ID') IS NOT NULL
        INSERT @used EXEC (N'SELECT LEFT(EMP_ID, 4), TRY_CAST(SUBSTRING(EMP_ID, 6, 10) AS INT) FROM dbo.T_M_EMPLOYEE WHERE EMP_ID LIKE ''AA[0-9][0-9]E%''');

    INSERT INTO dbo.T_M_REFERENCE_SEQUENCE (RSQ_TENANT_ID, RSQ_ENTITY_TYPE, RSQ_PREFIX, RSQ_CURRENT_VALUE, RSQ_WIDTH, RSQ_CREATED_BY)
    SELECT t.tenant, 'E', t.tenant + 'E', ISNULL((SELECT MAX(u.n) FROM @used u WHERE u.tenant = t.tenant), 0), 6, 'deploy'
    FROM @t t
    WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_REFERENCE_SEQUENCE r WHERE r.RSQ_TENANT_ID = t.tenant AND r.RSQ_ENTITY_TYPE = 'E');
    PRINT CONCAT('S. employee id sequences added: ', @@ROWCOUNT);

    -- a row that exists but is behind the ids already used would hand out a taken id: move it forward
    UPDATE r SET RSQ_CURRENT_VALUE = m.n
    FROM dbo.T_M_REFERENCE_SEQUENCE r
    JOIN (SELECT tenant, MAX(n) n FROM @used GROUP BY tenant) m ON m.tenant = r.RSQ_TENANT_ID
    WHERE r.RSQ_ENTITY_TYPE = 'E' AND r.RSQ_CURRENT_VALUE < m.n;
    PRINT CONCAT('S. employee id sequences moved forward: ', @@ROWCOUNT);
END
GO
