/* =====================================================================================================
   T_M_CORPORATE_RIGHTS_V2 - POLICY and APPROVER insert queries                      (SQL Server 2016 SP1+)
   -----------------------------------------------------------------------------------------------------
   Policies and approvers are stored in the same table as the rights, with their own product:

     CPR_PRODUCT_ID = 'POLICY'     CPR_MODULE_ID = the policy rule   (POLICY_BASED_ON_AMOUNT, POLICY_FARE_TYPE...)
                                   CPR_RIGHTS_VALUE = 'N' (rule off) or
                                     {"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{...}}
     CPR_PRODUCT_ID = 'APPROVER'   CPR_MODULE_ID = 'APPROVER_SETUP'
                                   CPR_RIGHTS_VALUE = the approver set-up (groups of products, book type, approvers)

   Same "who" columns as the rights, and the same inheritance: Employee > Hierarchy > Corporate > Group.
       group default      CPR_CLIENT_ID = ''          CPR_LEVELS = ''             CPR_EMP_ID = ''
       corporate          CPR_CLIENT_ID = client id   CPR_LEVELS = ''             CPR_EMP_ID = ''
       hierarchy          CPR_CLIENT_ID = client id   CPR_LEVELS = '30564,0,0,0'  CPR_EMP_ID = ''
       specific employee  CPR_CLIENT_ID = client id   CPR_LEVELS = ''             CPR_EMP_ID = 'U001923'

   Every INSERT below skips a row that already exists (NOT EXISTS), so running the file twice adds nothing.
   To change a saved value use the UPDATE examples, or dbo.usp_SaveCorporateRights.
   Edit the ids in the DECLARE lines of each part; run the parts you need (each ends with GO).
   ===================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================================================
   PART 1. POLICIES - all 17 policy rules ON for one GROUP (group default)
   ===================================================================================================== */
DECLARE @GroupId VARCHAR(20) = 'GRP001',
        @User    VARCHAR(50) = 'admin';

INSERT dbo.T_M_CORPORATE_RIGHTS_V2
    (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
     CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
SELECT @GroupId, NULL, '', '', NULL, '', NULL, 'POLICY', v.MODULE_ID, v.RIGHTS_VALUE, @User
FROM (VALUES
    -- Fare controls
    ('POLICY_BASED_ON_AMOUNT',          N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"operator":"Greater than","amount":10000,"amountTo":25000}}'),
    ('POLICY_BASED_ON_L1',              N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"allowed":10,"unit":"%"}}'),
    ('POLICY_FARE_TYPE',                N'{"action":"Exceptional Approval","products":["AIR"],"params":{"condition":"Block selected","fareTypes":["Promo"]}}'),
    ('POLICY_FARE_DESCRIPTION',         N'{"action":"Exceptional Approval","products":["AIR"],"params":{"keywords":[]}}'),
    ('POLICY_TIME_WINDOW',              N'{"action":"Exceptional Approval","products":["AIR"],"params":{"from":"06:00","to":"22:00"}}'),
    ('POLICY_COMPLIANT_FARE',           N'{"action":"Exceptional Approval","products":["AIR"],"params":{"hours":2,"tolerance":1000}}'),
    ('POLICY_FARE_COMPARISON',          N'{"products":["AIR"],"params":{"savings":500}}'),
    ('POLICY_BLOCK_RBD',                N'{"products":["AIR"],"params":{"airlines":[],"rbds":[]}}'),
    ('POLICY_UPGRADE_CLASS',            N'{"products":["AIR"],"params":{"hours":6,"upgradeTo":"Business"}}'),
    -- Booking window
    ('POLICY_BOOKING_RESTRICTION_DAYS', N'{"products":["ALL"],"params":{"minDays":3,"mode":"Alert only"}}'),
    ('POLICY_TRAVEL_DAYS',              N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"days":7}}'),
    ('POLICY_TRAVEL_DATE_POLICIES',     N'{"products":["AIR","HOTEL"],"params":{"days":2,"notify":"Alert traveller"}}'),
    -- Hotel controls
    ('POLICY_HOTEL_CHAIN',              N'{"action":"Exceptional Approval","products":["HOTEL"],"params":{"mode":"Preferred","chains":[]}}'),
    ('POLICY_CAPPING_LIMIT',            N'{"action":"Exceptional Approval","products":["HOTEL"],"params":{"tier1":6000,"tier2":4500,"tier3":3000}}'),
    -- Products & search
    ('POLICY_CHOOSE_PRODUCT',           N'{"products":["ALL"],"params":{"products":["Car"],"message":""}}'),
    ('POLICY_SEARCH_PRODUCT',           N'{"products":["ALL"],"params":{"sectors":[],"response":"Alert"}}'),
    ('POLICY_DOCUMENT_UPLOAD',          N'{"products":["ALL"],"params":{"products":["Air"],"mandatory":false}}')
) AS v (MODULE_ID, RIGHTS_VALUE)
WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
                  WHERE r.CPR_GROUP_ID = @GroupId AND r.CPR_CLIENT_ID = '' AND r.CPR_PRODUCT_ID = 'POLICY'
                    AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_MODULE_ID = v.MODULE_ID);

PRINT CONCAT('Part 1. Group policies: ', @@ROWCOUNT, ' rule(s) added.');
GO

/* =====================================================================================================
   PART 2. POLICIES - all 17 rules ON for EVERY group (8,000+ groups), from the module catalogue
   Needs dbo.T_M_RIGHTS_MODULE_V2 (created by T_M_CORPORATE_RIGHTS_V2_SeedAll.sql). Commented out: remove
   the comment marks and point the group list at your group master table.
   ===================================================================================================== */
/*
DECLARE @User VARCHAR(50) = 'admin';

INSERT dbo.T_M_CORPORATE_RIGHTS_V2
    (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
     CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
SELECT g.GROUP_ID, NULL, '', '', NULL, '', NULL, m.MOD_PRODUCT_ID, m.MOD_MODULE_ID, m.MOD_ON_VALUE, @User
FROM (SELECT DISTINCT GROUP_ID = <GROUP_ID column> FROM dbo.<your group master table>) g     -- EDIT
CROSS JOIN dbo.T_M_RIGHTS_MODULE_V2 m
WHERE m.MOD_KIND = 'POLICY' AND m.MOD_IS_ACTIVE = 1
  AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
                  WHERE r.CPR_GROUP_ID = g.GROUP_ID AND r.CPR_CLIENT_ID = '' AND r.CPR_PRODUCT_ID = m.MOD_PRODUCT_ID
                    AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_MODULE_ID = m.MOD_MODULE_ID);
GO
*/

/* =====================================================================================================
   PART 3. POLICIES - set below the group (corporate / hierarchy / specific employee)
   Only the rules that differ from the group need a row; the rest are inherited.
   ===================================================================================================== */
DECLARE @GroupId  VARCHAR(20)    = 'GRP001',
        @BranchId VARCHAR(20)    = 'BNH001',
        @ClientId VARCHAR(20)    = 'RCMAA1100049',
        @Levels   VARCHAR(400)   = '30564,0,0,0',
        @LevelTxt NVARCHAR(1000) = N'Location|Bangalore,Department|All,Job band|All,Cost center|All,',
        @EmpId    VARCHAR(20)    = 'U001923',
        @EmpMail  NVARCHAR(256)  = N'employee@example.com',
        @User     VARCHAR(50)    = 'admin';

INSERT dbo.T_M_CORPORATE_RIGHTS_V2
    (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
     CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
SELECT @GroupId, @BranchId, @ClientId, v.LEVELS, v.LEVEL_TEXT, v.EMP_ID, v.EMP_MAILID, 'POLICY', v.MODULE_ID, v.RIGHTS_VALUE, @User
FROM (VALUES
    -- Corporate: approval above 15,000 (instead of the group's 10,000), hotel caps higher
    ('',      NULL,      '',     NULL,     'POLICY_BASED_ON_AMOUNT', N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"operator":"Greater than","amount":15000,"amountTo":25000}}'),
    ('',      NULL,      '',     NULL,     'POLICY_CAPPING_LIMIT',   N'{"action":"Exceptional Approval","products":["HOTEL"],"params":{"tier1":8000,"tier2":6000,"tier3":4000}}'),
    -- Hierarchy (Bangalore): Promo fares allowed, only flagged as outside policy
    (@Levels, @LevelTxt, '',     NULL,     'POLICY_FARE_TYPE',       N'{"action":"Outside Policy","products":["AIR"],"params":{"condition":"Block selected","fareTypes":["Promo"]}}'),
    -- Specific employee: no time window and no booking-days restriction
    ('',      NULL,      @EmpId, @EmpMail, 'POLICY_TIME_WINDOW',     N'N'),
    ('',      NULL,      @EmpId, @EmpMail, 'POLICY_BOOKING_RESTRICTION_DAYS', N'N')
) AS v (LEVELS, LEVEL_TEXT, EMP_ID, EMP_MAILID, MODULE_ID, RIGHTS_VALUE)
WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
                  WHERE r.CPR_GROUP_ID = @GroupId AND r.CPR_CLIENT_ID = @ClientId AND r.CPR_PRODUCT_ID = 'POLICY'
                    AND r.CPR_LEVELS = v.LEVELS AND r.CPR_EMP_ID = v.EMP_ID AND r.CPR_MODULE_ID = v.MODULE_ID);

PRINT CONCAT('Part 3. Corporate / hierarchy / employee policies: ', @@ROWCOUNT, ' row(s) added.');
GO

/* =====================================================================================================
   PART 4. APPROVERS - one set-up per hierarchy or specific employee (like the Approvers screen)
   -----------------------------------------------------------------------------------------------------
   Set-up JSON:
     productWise  false = one group for every product
                  true  = several groups, each with its own products and book type (a product in one group only)
     products     Airline           AIRD, AIRI, ANCI, RES
                  Other products    BUSD, INSD, TRND, CARD, VISAD, FOREXD, OFFH
                  Corporate rates   GCRD, CHOD, CGHD, CSAD  /  GCRI, CHOI, CGHI, CSAI
                  Riya rates        ONLINED, GRRD, GRED, RHOD, RGHD, RSAD  /  ONLINEI, GRRI, GREI, RHOI, RGHI, RSAI
     bookType     T = Self booking, D = Travel desk, C = Travel co-ordinator
     approvers    1 to 6, in order:
                    empId      the approver's employee id
                    type       Approval | Intimation (informed only)
                    serial     true = approves after the one before (never for an Intimation)
                    behalfOf   optional: the employee this approver approves on behalf of
                    policies   OP Outside policy, WP Within policy, CF Compliant, NC Non-compliant,
                               EA Exceptional / Deviation, CS Chargeable SSR
   T_M_CORPORATE_RIGHTS_V2_SeedAll.sql (section 4) loads many set-ups and checks every rule first.
   ===================================================================================================== */
DECLARE @GroupId  VARCHAR(20)    = 'GRP001',
        @BranchId VARCHAR(20)    = 'BNH001',
        @ClientId VARCHAR(20)    = 'RCMAA1100049',
        @User     VARCHAR(50)    = 'admin';

INSERT dbo.T_M_CORPORATE_RIGHTS_V2
    (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
     CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
SELECT @GroupId, @BranchId, @ClientId, v.LEVELS, v.LEVEL_TEXT, v.EMP_ID, v.EMP_MAILID, 'APPROVER', 'APPROVER_SETUP', v.SETUP, @User
FROM (VALUES
    -- Hierarchy "Bangalore, all departments": product wise.
    --   Flights (self booking): U001923 approves, then U001924 (serial); outside-policy and exceptional trips only for the second.
    --   Hotels (travel desk):   U001925 is informed (intimation).
    ('30564,0,0,0', N'Location|Bangalore,Department|All,Job band|All,Cost center|All,', '', NULL,
     N'{"productWise":true,"groups":[
         {"products":["AIRD","AIRI","ANCI","RES"],"bookType":"T","approvers":[
             {"empId":"U001923","type":"Approval","serial":false,"behalfOf":null,"policies":["OP","WP","CF","NC","EA","CS"]},
             {"empId":"U001924","type":"Approval","serial":true, "behalfOf":null,"policies":["OP","EA"]}]},
         {"products":["CHOD","CHOI","GCRD","GCRI"],"bookType":"D","approvers":[
             {"empId":"U001925","type":"Intimation","serial":false,"behalfOf":null,"policies":["OP"]}]}]}'),

    -- Hierarchy "Bangalore + Department 12": one group for every product.
    ('30564,12,0,0', N'Location|Bangalore,Department|Sales,Job band|All,Cost center|All,', '', NULL,
     N'{"productWise":false,"groups":[{"products":[],"bookType":null,"approvers":[
             {"empId":"U001926","type":"Approval","serial":false,"behalfOf":null,"policies":["OP","WP"]},
             {"empId":"U001927","type":"Approval","serial":true, "behalfOf":null,"policies":["OP"]}]}]}'),

    -- Specific employee U001930: their own approver, U001931 approving on behalf of U001923.
    ('', NULL, 'U001930', N'employee@example.com',
     N'{"productWise":false,"groups":[{"products":[],"bookType":null,"approvers":[
             {"empId":"U001931","type":"Approval","serial":false,"behalfOf":"U001923","policies":["OP","WP","CF","NC","EA","CS"]}]}]}')
) AS v (LEVELS, LEVEL_TEXT, EMP_ID, EMP_MAILID, SETUP)
WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
                  WHERE r.CPR_GROUP_ID = @GroupId AND r.CPR_CLIENT_ID = @ClientId AND r.CPR_PRODUCT_ID = 'APPROVER'
                    AND r.CPR_LEVELS = v.LEVELS AND r.CPR_EMP_ID = v.EMP_ID AND r.CPR_MODULE_ID = 'APPROVER_SETUP');

PRINT CONCAT('Part 4. Approver set-ups: ', @@ROWCOUNT, ' added.');
GO

/* =====================================================================================================
   PART 5. CHANGE OR REMOVE (examples, commented out)
   ===================================================================================================== */
/*
-- Change a policy rule for the corporate (e.g. approval above 20,000)
UPDATE dbo.T_M_CORPORATE_RIGHTS_V2
SET CPR_RIGHTS_VALUE = N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"operator":"Greater than","amount":20000,"amountTo":25000}}',
    CPR_UPDATED_BY = 'admin', CPR_UPDATED_DATE = GETDATE()
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID = 'RCMAA1100049' AND CPR_PRODUCT_ID = 'POLICY'
  AND CPR_LEVELS = '' AND CPR_EMP_ID = '' AND CPR_MODULE_ID = 'POLICY_BASED_ON_AMOUNT';

-- Switch a rule off for the whole group
UPDATE dbo.T_M_CORPORATE_RIGHTS_V2
SET CPR_RIGHTS_VALUE = N'N', CPR_UPDATED_BY = 'admin', CPR_UPDATED_DATE = GETDATE()
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID = '' AND CPR_PRODUCT_ID = 'POLICY'
  AND CPR_LEVELS = '' AND CPR_EMP_ID = '' AND CPR_MODULE_ID = 'POLICY_UPGRADE_CLASS';

-- Reset (inherit again): delete the row
DELETE dbo.T_M_CORPORATE_RIGHTS_V2
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID = 'RCMAA1100049' AND CPR_PRODUCT_ID = 'POLICY'
  AND CPR_LEVELS = '' AND CPR_EMP_ID = '' AND CPR_MODULE_ID = 'POLICY_CAPPING_LIMIT';

-- Remove an employee's own approvers (they use their hierarchy's again)
DELETE dbo.T_M_CORPORATE_RIGHTS_V2
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID = 'RCMAA1100049' AND CPR_PRODUCT_ID = 'APPROVER'
  AND CPR_EMP_ID = 'U001930' AND CPR_MODULE_ID = 'APPROVER_SETUP';
*/

/* =====================================================================================================
   PART 6. SEE WHAT IS SAVED
   ===================================================================================================== */

-- Policies of the group and the corporate, readable.
SELECT Who = CASE WHEN r.CPR_EMP_ID <> '' THEN 'Employee ' + r.CPR_EMP_ID
                  WHEN r.CPR_LEVELS <> '' THEN 'Hierarchy ' + ISNULL(r.CPR_LEVEL_TEXT, r.CPR_LEVELS)
                  WHEN r.CPR_CLIENT_ID <> '' THEN 'Corporate ' + r.CPR_CLIENT_ID ELSE 'Group ' + r.CPR_GROUP_ID END,
       r.CPR_MODULE_ID,
       IsOn     = CASE WHEN r.CPR_RIGHTS_VALUE = N'N' THEN 'OFF' ELSE 'ON' END,
       Action   = CASE WHEN ISJSON(r.CPR_RIGHTS_VALUE) = 1 THEN JSON_VALUE(r.CPR_RIGHTS_VALUE, '$.action') END,
       Products = CASE WHEN ISJSON(r.CPR_RIGHTS_VALUE) = 1 THEN JSON_QUERY(r.CPR_RIGHTS_VALUE, '$.products') END,
       Params   = CASE WHEN ISJSON(r.CPR_RIGHTS_VALUE) = 1 THEN JSON_QUERY(r.CPR_RIGHTS_VALUE, '$.params') END
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
WHERE r.CPR_GROUP_ID = 'GRP001' AND r.CPR_CLIENT_ID IN ('', 'RCMAA1100049') AND r.CPR_PRODUCT_ID = 'POLICY'
ORDER BY r.CPR_CLIENT_ID, r.CPR_LEVELS, r.CPR_EMP_ID, r.CPR_MODULE_ID;

-- Approver set-ups of the corporate: one line per approver.
SELECT Who        = CASE WHEN r.CPR_EMP_ID <> '' THEN 'Employee ' + r.CPR_EMP_ID ELSE 'Hierarchy ' + ISNULL(r.CPR_LEVEL_TEXT, r.CPR_LEVELS) END,
       ProductWise = JSON_VALUE(r.CPR_RIGHTS_VALUE, '$.productWise'),
       GroupNo    = CAST(g.[key] AS INT) + 1,
       Products   = JSON_QUERY(g.value, '$.products'),
       BookType   = JSON_VALUE(g.value, '$.bookType'),
       ApproverNo = CAST(a.[key] AS INT) + 1,
       Approver   = JSON_VALUE(a.value, '$.empId'),
       [Type]     = JSON_VALUE(a.value, '$.type'),
       Serial     = JSON_VALUE(a.value, '$.serial'),
       BehalfOf   = JSON_VALUE(a.value, '$.behalfOf'),
       Policies   = JSON_QUERY(a.value, '$.policies')
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
CROSS APPLY OPENJSON(r.CPR_RIGHTS_VALUE, '$.groups') g
CROSS APPLY OPENJSON(g.value, '$.approvers') a
WHERE r.CPR_GROUP_ID = 'GRP001' AND r.CPR_CLIENT_ID = 'RCMAA1100049' AND r.CPR_PRODUCT_ID = 'APPROVER'
  AND ISJSON(r.CPR_RIGHTS_VALUE) = 1
ORDER BY Who, GroupNo, ApproverNo;

/* What applies to one employee, and where it comes from (procedure in T_M_CORPORATE_RIGHTS_V2_Procedures.sql).
   @EmpLevels = the employee's own hierarchy value ids, in hierarchy order.
EXEC dbo.usp_GetCorporateRights @GroupId = 'GRP001', @ClientId = 'RCMAA1100049',
     @EmpId = 'U001923', @EmpLevels = '30564,12,40,7', @ProductId = 'POLICY';
EXEC dbo.usp_GetCorporateRights @GroupId = 'GRP001', @ClientId = 'RCMAA1100049',
     @EmpId = 'U001923', @EmpLevels = '30564,12,40,7', @ProductId = 'APPROVER';
*/
GO
