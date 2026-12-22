/* ==========================================================================================================
   BETA, 2026-12-18: why does "New Employee" -> Save fail (CBT 500 "An unexpected error occurred")?
   Run on the BETA database (SSMS, F5). NOTHING IS SAVED: everything runs inside a transaction that is rolled back.

   Grid 1  every object the save needs, and whether this database has it.
   Grid 2  the employee-id sequence (T_M_REFERENCE_SEQUENCE, entity E) of the tenant.
   Grid 3  the corporates the user may create employees in.
   Grid 4  a TEST SAVE through the real procedure P_EMP_V1_SAVE: result, or the exact database error.
   Send the 4 grids back (a screenshot is fine).

   Change the two values below if needed: the tenant and the user you sign in with on Beta (bottom-left of the app).
   ========================================================================================================== */
SET NOCOUNT ON;
DECLARE @Tenant CHAR(4) = 'AA01', @User VARCHAR(15) = 'AA01U000008';

-- Grid 1: objects
SELECT n.kind, n.name, IIF(OBJECT_ID('dbo.' + n.name) IS NULL, 'MISSING', 'ok') AS state
FROM (VALUES ('procedure', 'P_EMP_V1_SAVE'), ('procedure', 'P_EMP_V1_GET'), ('procedure', 'P_FETCH_EMP_CORPORATE_LEVELS'),
             ('procedure', 'P_FETCH_EMP_CORPORATES'), ('procedure', 'P_UPDATE_NEXT_REFERENCE_CODE'),
             ('function', 'F_USER_VISIBLE_CLIENTS'), ('function', 'F_GETMARKETDATE'),
             ('table', 'T_M_EMPLOYEE_DETAILS_V1'), ('table', 'T_M_HIERARCHY_MASTER'), ('table', 'T_M_LEVEL'), ('table', 'T_M_LEVEL_MAPPING'),
             ('table', 'T_M_APPROVER_DETAILS'), ('table', 'T_M_FFN'), ('table', 'T_M_TRAVELLER_DOCUMENT'), ('table', 'T_M_CLIENT'),
             ('table', 'T_M_REFERENCE_SEQUENCE'), ('table', 'T_M_TENANT_PRODUCT'), ('table', 'T_M_TENANT_MARKET'),
             ('table', 'T_M_TIME_ZONE_MASTER'), ('table', 'T_M_USER_ROLE')) n(kind, name)
ORDER BY state DESC, kind, name;

-- Grid 2: employee id sequence
IF OBJECT_ID('dbo.T_M_REFERENCE_SEQUENCE') IS NOT NULL
    EXEC (N'SELECT RSQ_TENANT_ID, RSQ_ENTITY_TYPE, RSQ_PREFIX, RSQ_CURRENT_VALUE, RSQ_WIDTH, RSQ_IS_DELETED,
                   IIF(RSQ_TENANT_ID IS NULL, ''-'', ''row exists'') AS state
            FROM (SELECT 1 x) one LEFT JOIN dbo.T_M_REFERENCE_SEQUENCE ON RSQ_TENANT_ID = ''' + @Tenant + N''' AND RSQ_ENTITY_TYPE = ''E'';');

-- Grid 3: corporates the user can see
DECLARE @Client VARCHAR(15);
IF OBJECT_ID('dbo.F_USER_VISIBLE_CLIENTS') IS NOT NULL
BEGIN
    BEGIN TRY
        EXEC sp_executesql N'SELECT TOP 5 c.CLI_ID, c.CLI_STATUS, c.CLI_IS_DELETED FROM dbo.T_M_CLIENT c
                             WHERE c.CLI_TENANT_ID = @t AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@u, NULL) v WHERE v.CLI_ID = c.CLI_ID)
                             ORDER BY IIF(c.CLI_STATUS = ''A'' AND c.CLI_IS_DELETED = 0, 0, 1), c.CLI_ID;
                             SELECT TOP 1 @c = c.CLI_ID FROM dbo.T_M_CLIENT c
                             WHERE c.CLI_TENANT_ID = @t AND c.CLI_STATUS = ''A'' AND c.CLI_IS_DELETED = 0
                               AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@u, NULL) v WHERE v.CLI_ID = c.CLI_ID) ORDER BY c.CLI_ID;',
            N'@t CHAR(4), @u VARCHAR(15), @c VARCHAR(15) OUTPUT', @t = @Tenant, @u = @User, @c = @Client OUTPUT;
    END TRY
    BEGIN CATCH
        SELECT 'corporates' AS step, ERROR_NUMBER() AS error_number, ERROR_MESSAGE() AS error_message, ERROR_PROCEDURE() AS in_object, ERROR_LINE() AS line;
    END CATCH
END

-- Grid 4: test save (rolled back)
DECLARE @r INT, @rc BIGINT, @id VARCHAR(50), @code VARCHAR(50) = 'DIAG' + FORMAT(SYSDATETIME(), 'HHmmss');
BEGIN TRANSACTION;
BEGIN TRY
    IF OBJECT_ID('dbo.P_EMP_V1_SAVE') IS NULL THROW 50999, 'P_EMP_V1_SAVE is missing: run 2_Beta_Deploy_20261218.sql.', 1;
    EXEC dbo.P_EMP_V1_SAVE @TenantId = @Tenant, @UserId = @User, @ByName = 'diagnose', @ClientId = @Client,
         @EmployeeCode = @code, @Title = 'MR', @FirstName = 'Diagnose', @LastName = 'Test', @Email = 'diagnose.test@example.com',
         @Phone = '+91 9876543210', @Gender = 'M', @BookType = 'EB', @AllowLogin = 0,
         @Result = @r OUTPUT, @NewRcode = @rc OUTPUT, @NewEmpId = @id OUTPUT;
    SELECT 'test save' AS step, @Client AS corporate_used, @r AS result,
           CASE @r WHEN 0 THEN 'SAVE WORKS (rolled back)' WHEN 1 THEN 'corporate not found / user may not use it' WHEN 3 THEN 'email taken'
                   WHEN 4 THEN 'code taken' WHEN 5 THEN 'invalid hierarchy value' ELSE 'other' END AS meaning, @id AS new_emp_id;
END TRY
BEGIN CATCH
    SELECT 'test save' AS step, @Client AS corporate_used, ERROR_NUMBER() AS error_number, ERROR_MESSAGE() AS error_message,
           ERROR_PROCEDURE() AS in_object, ERROR_LINE() AS line;
END CATCH
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
