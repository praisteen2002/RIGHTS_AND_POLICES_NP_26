/* ==========================================================================================================
   BETA, 2026-12-19: Balance Check inside "Payment mode configuration" (General Rights), as on Local.
   For every tenant's General Rights tab that has a Payment mode configuration submenu:
     1. adds "balanceCheck" to that submenu's rights, right after "paymentModeConfig" (if it is not there);
     2. deletes (soft, RPM_IS_DELETED = 1) the separate "Balance check" submenu (RPM_CODE BALANCE_CHECK) under the same tab.
   Only the menu changes: the Balance Check right and its saved values (module BALANCE_CHECK) are not touched.
   Run on the BETA database (SSMS, F5). Safe to run again.
   ========================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF OBJECT_ID('dbo.T_M_RP_MASTER_MENU', 'U') IS NULL BEGIN PRINT 'Stopped: dbo.T_M_RP_MASTER_MENU is missing.'; RETURN; END;

BEGIN TRANSACTION;

DECLARE @now DATETIME2 = SYSDATETIME(), @added INT = 0, @removed INT = 0;
DECLARE @entry NVARCHAR(100) = N'"balanceCheck":{"Balance check":"Y"}';

-- 1. Payment mode configuration submenus without balanceCheck: insert it right after the paymentModeConfig entry.
;WITH pay AS (
    SELECT m.RPM_RCODE, m.RPM_RIGHTS,
           k = CHARINDEX('"paymentModeConfig"', m.RPM_RIGHTS)
    FROM dbo.T_M_RP_MASTER_MENU m
    WHERE m.RPM_LEVEL = 3 AND m.RPM_IS_DELETED = 0
      AND m.RPM_CODE = 'PAYMENT_MODE_CONFIGURATION'
      AND ISJSON(m.RPM_RIGHTS) = 1
      AND m.RPM_RIGHTS NOT LIKE '%"balanceCheck"%'
), cut AS (
    SELECT p.RPM_RCODE, p.RPM_RIGHTS,
           -- end of the paymentModeConfig value: its object ends at the first "}" (no nested objects), a string at its closing quote
           e = CASE WHEN p.k = 0 THEN 0
                    WHEN SUBSTRING(LTRIM(SUBSTRING(p.RPM_RIGHTS, CHARINDEX(':', p.RPM_RIGHTS, p.k) + 1, 4000)), 1, 1) = '{'
                         THEN CHARINDEX('}', p.RPM_RIGHTS, p.k)
                    ELSE CHARINDEX('"', p.RPM_RIGHTS, CHARINDEX('"', p.RPM_RIGHTS, CHARINDEX(':', p.RPM_RIGHTS, p.k) + 1) + 1) END
    FROM pay p
)
UPDATE m
SET RPM_RIGHTS = CASE WHEN c.e > 0
                      THEN STUFF(c.RPM_RIGHTS, c.e + 1, 0, N',' + @entry)                    -- after paymentModeConfig
                      ELSE STUFF(c.RPM_RIGHTS, LEN(c.RPM_RIGHTS), 0,                            -- no paymentModeConfig: at the end
                                 CASE WHEN c.RPM_RIGHTS LIKE '{%}' AND LEN(c.RPM_RIGHTS) > 2 THEN N',' ELSE N'' END + @entry) END,
    RPM_UPDATED_BY = 'SCRIPT', RPM_UPDATED_DATE = @now
FROM dbo.T_M_RP_MASTER_MENU m
JOIN cut c ON c.RPM_RCODE = m.RPM_RCODE;
SET @added = @@ROWCOUNT;

IF EXISTS (SELECT 1 FROM dbo.T_M_RP_MASTER_MENU WHERE RPM_CODE = 'PAYMENT_MODE_CONFIGURATION' AND RPM_LEVEL = 3 AND RPM_IS_DELETED = 0 AND ISJSON(RPM_RIGHTS) = 0)
BEGIN ROLLBACK TRANSACTION; PRINT 'Stopped: a Payment mode configuration row is not valid JSON after the change. Nothing was changed.'; RETURN; END;

-- 2. The separate Balance check submenu, under a tab that has Payment mode configuration: soft delete.
UPDATE b
SET RPM_IS_DELETED = 1, RPM_UPDATED_BY = 'SCRIPT', RPM_UPDATED_DATE = @now,
    RPM_REMARKS = LEFT(CONCAT(NULLIF(b.RPM_REMARKS, '') + ' | ', 'Balance Check shown inside Payment mode configuration'), 500)
FROM dbo.T_M_RP_MASTER_MENU b
WHERE b.RPM_LEVEL = 3 AND b.RPM_IS_DELETED = 0 AND b.RPM_CODE = 'BALANCE_CHECK'
  AND EXISTS (SELECT 1 FROM dbo.T_M_RP_MASTER_MENU p
              WHERE p.RPM_TENANT_ID = b.RPM_TENANT_ID AND p.RPM_PARENT_ID = b.RPM_PARENT_ID AND p.RPM_LEVEL = 3
                AND p.RPM_IS_DELETED = 0 AND p.RPM_CODE = 'PAYMENT_MODE_CONFIGURATION' AND p.RPM_RIGHTS LIKE '%"balanceCheck"%');
SET @removed = @@ROWCOUNT;

COMMIT TRANSACTION;
PRINT CONCAT('Balance Check added to ', @added, ' Payment mode configuration submenu(s); ', @removed, ' separate Balance check submenu(s) removed.');

-- Check: one row per tenant, should say "inside Payment mode" and separate_menu = 0.
SELECT p.RPM_TENANT_ID AS tenant, p.RPM_NAME AS submenu,
       CASE WHEN p.RPM_RIGHTS LIKE '%"balanceCheck"%' THEN 'inside Payment mode' ELSE 'MISSING' END AS balance_check,
       (SELECT COUNT(*) FROM dbo.T_M_RP_MASTER_MENU b WHERE b.RPM_TENANT_ID = p.RPM_TENANT_ID AND b.RPM_PARENT_ID = p.RPM_PARENT_ID
          AND b.RPM_LEVEL = 3 AND b.RPM_IS_DELETED = 0 AND b.RPM_CODE = 'BALANCE_CHECK') AS separate_menu
FROM dbo.T_M_RP_MASTER_MENU p
WHERE p.RPM_LEVEL = 3 AND p.RPM_IS_DELETED = 0 AND p.RPM_CODE = 'PAYMENT_MODE_CONFIGURATION'
ORDER BY p.RPM_TENANT_ID;
GO