/* =====================================================================================================
   T_M_CORPORATE_RIGHTS_V2 - every configured right, in one table
   -----------------------------------------------------------------------------------------------------
   One row = one right (module), of one product, for one "who".

     TENANT   CPR_TENANT_ID  the product the rights belong to: RBT, Riya... (default RBT; leads the key)
     WHO      CPR_GROUP_ID + CPR_CLIENT_ID + CPR_LEVELS + CPR_EMP_ID
                CPR_CLIENT_ID  CPR_LEVELS       CPR_EMP_ID   means
                ''             ''               ''           group default
                client id      ''               ''           whole corporate
                client id      '30564,0,0,0'    ''           hierarchy choice
                client id      ''               'U001923'    one specific employee

              CPR_BRANCH_ID   the corporate's branch, e.g. 'BNH001' (as in V1); NULL on group default rows.
                              Stored for filtering and reports; not part of the key.
              CPR_EMP_MAILID  the specific employee's email (as in V1); only on employee rows; not part of the key.

              CPR_LEVELS      hierarchy value ids, one per hierarchy, in hierarchy order, 0 = ALL   (as in V1)
              CPR_LEVEL_TEXT  the same choice as names, for display:                                (as in V1)
                              'Location|Bangalore,Department|All,Job band|All,Cost center|All,'
     WHAT     CPR_PRODUCT_ID (tab: COMMON, AIR, HOTEL, ...) + CPR_MODULE_ID (the right, e.g. AIR_SEARCH)
              Both are codes in capital letters, digits and underscores (checked by the table).
              The screen's keys map one to one: airSearch -> AIR_SEARCH, trfAir -> TRF_AIR.
     VALUE    CPR_RIGHTS_VALUE  'N'             = right OFF
                                'Y'             = right ON (a right with no settings)
                                '{"hours":12}'  = right ON, with these settings (JSON object or array)
     AUDIT    CPR_CREATED_BY / CPR_CREATED_DATE  - who first set the right here, and when (kept on every save)
              CPR_UPDATED_BY / CPR_UPDATED_DATE  - who last changed it, and when (NULL until changed)

   No row = the right is inherited: Employee > Hierarchy > Corporate > Group > the right's default.
   Reset  = delete the row.

   The primary key is the natural key, ordered group > corporate > product, so
     * loading one product tab is one index seek, and
     * saving one product tab is one DELETE + one INSERT on the same key range
       (dbo.usp_SaveCorporateRights in T_M_CORPORATE_RIGHTS_V2_Procedures.sql).
   New products and rights need no table change.
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE TABLE dbo.T_M_CORPORATE_RIGHTS_V2
(
    CPR_TENANT_ID        VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_TENANT DEFAULT ('RBT'),  -- tenant: RBT, Riya... (T_M_CORPORATE_RIGHTS_V2_Tenant.sql)
    CPR_GROUP_ID         VARCHAR(20)     NOT NULL,
    CPR_BRANCH_ID        VARCHAR(20)     NULL,                                                -- 'BNH001'
    CPR_CLIENT_ID        VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_CLIENT DEFAULT (''),   -- '' = group default
    CPR_LEVELS           VARCHAR(400)    NOT NULL CONSTRAINT DF_CPR_V2_LEVELS DEFAULT (''),   -- '30564,0,0,0'
    CPR_LEVEL_TEXT       NVARCHAR(1000)  NULL,                                                -- 'Location|Bangalore,Department|All,'
    CPR_EMP_ID           VARCHAR(20)     NOT NULL CONSTRAINT DF_CPR_V2_EMP DEFAULT (''),      -- specific employee: 'U001923'
    CPR_EMP_MAILID       NVARCHAR(256)   NULL,                                                -- that employee's email
    CPR_PRODUCT_ID       VARCHAR(30)     NOT NULL,                                            -- COMMON, AIR, HOTEL...
    CPR_MODULE_ID        VARCHAR(100)    NOT NULL,                                            -- the right: AIR_SEARCH, TRF_AIR...
    CPR_RIGHTS_VALUE     NVARCHAR(MAX)   NOT NULL,                                            -- N = OFF, Y = ON, {...} = ON with settings
    CPR_CREATED_BY       VARCHAR(50)     NOT NULL,
    CPR_CREATED_DATE     DATETIME        NOT NULL CONSTRAINT DF_CPR_V2_CREATED DEFAULT (GETDATE()),
    CPR_UPDATED_BY       VARCHAR(50)     NULL,
    CPR_UPDATED_DATE     DATETIME        NULL,

    CONSTRAINT PK_T_M_CORPORATE_RIGHTS_V2 PRIMARY KEY CLUSTERED
        (CPR_TENANT_ID, CPR_GROUP_ID, CPR_CLIENT_ID, CPR_PRODUCT_ID, CPR_LEVELS, CPR_EMP_ID, CPR_MODULE_ID),
    CONSTRAINT CK_CPR_V2_TENANT CHECK (CPR_TENANT_ID <> ''),

    -- A row is for a hierarchy OR an employee, never both; both need a corporate.
    CONSTRAINT CK_CPR_V2_WHO CHECK (
            NOT (CPR_LEVELS <> '' AND CPR_EMP_ID <> '')
        AND (CPR_CLIENT_ID <> '' OR (CPR_LEVELS = '' AND CPR_EMP_ID = ''))),
    -- A branch belongs to a corporate: group default rows have none.
    CONSTRAINT CK_CPR_V2_BRANCH CHECK (CPR_BRANCH_ID IS NULL OR CPR_CLIENT_ID <> ''),
    -- The email belongs to the specific employee: only on employee rows, and it must look like an email.
    CONSTRAINT CK_CPR_V2_EMP_MAIL CHECK (CPR_EMP_MAILID IS NULL
                                      OR (CPR_EMP_ID <> '' AND CPR_EMP_MAILID LIKE '_%@_%._%' AND CPR_EMP_MAILID NOT LIKE '% %')),
    -- Codes are capital letters, digits and underscores only, starting with a letter: AIR, AIR_SEARCH, TRF_AIR.
    CONSTRAINT CK_CPR_V2_PRODUCT_CODE CHECK (CPR_PRODUCT_ID LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                                         AND CPR_PRODUCT_ID NOT LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN),
    CONSTRAINT CK_CPR_V2_MODULE_CODE  CHECK (CPR_MODULE_ID  LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                                         AND CPR_MODULE_ID  NOT LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN),
    -- Levels are whole numbers separated by commas: '30564,0,0,0'.
    CONSTRAINT CK_CPR_V2_LEVELS CHECK (CPR_LEVELS = ''
        OR (CPR_LEVELS NOT LIKE '%[^0-9,]%' AND CPR_LEVELS NOT LIKE ',%' AND CPR_LEVELS NOT LIKE '%,'
            AND CPR_LEVELS NOT LIKE '%,,%' AND CPR_LEVELS NOT LIKE '0[0-9]%' AND CPR_LEVELS NOT LIKE '%,0[0-9]%')),
    CONSTRAINT CK_CPR_V2_LEVEL_TEXT CHECK (CPR_LEVEL_TEXT IS NULL OR CPR_LEVELS <> ''),
    -- A capital Y or N, or the settings as a JSON object / array.
    CONSTRAINT CK_CPR_V2_RIGHTS_VALUE CHECK (CPR_RIGHTS_VALUE COLLATE Latin1_General_BIN IN (N'Y', N'N')
        OR (ISJSON(CPR_RIGHTS_VALUE) = 1 AND LEFT(LTRIM(CPR_RIGHTS_VALUE), 1) IN (N'{', N'['))),
    CONSTRAINT CK_CPR_V2_UPDATED CHECK ((CPR_UPDATED_BY IS NULL AND CPR_UPDATED_DATE IS NULL)
                                     OR (CPR_UPDATED_DATE IS NOT NULL AND CPR_UPDATED_DATE >= CPR_CREATED_DATE))
);
GO

-- A specific employee's own rights, across all products (the employee screen / booking check).
CREATE INDEX IX_CPR_V2_EMP
    ON dbo.T_M_CORPORATE_RIGHTS_V2 (CPR_EMP_ID, CPR_CLIENT_ID)
    INCLUDE (CPR_TENANT_ID, CPR_BRANCH_ID, CPR_EMP_MAILID, CPR_PRODUCT_ID, CPR_MODULE_ID)
    WHERE CPR_EMP_ID <> '';
GO

-- All rights of one branch.
CREATE INDEX IX_CPR_V2_BRANCH
    ON dbo.T_M_CORPORATE_RIGHTS_V2 (CPR_BRANCH_ID, CPR_CLIENT_ID)
    INCLUDE (CPR_TENANT_ID)
    WHERE CPR_BRANCH_ID IS NOT NULL;
GO

/* -----------------------------------------------------------------------------------------------------
   Example rows - one INSERT. Remove this part if you only want the table.
   (The screen saves through dbo.usp_SaveCorporateRights, which also keeps the audit columns right.)
   ----------------------------------------------------------------------------------------------------- */
INSERT dbo.T_M_CORPORATE_RIGHTS_V2
    (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
     CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
VALUES
    -- group default
    ('GRP001', NULL,     '',             '',            NULL, '',        NULL,
     'COMMON', 'BYPASS_APPROVAL_WINDOW', N'{"hours":12}', 'admin'),
    -- corporate, AIR tab
    ('GRP001', 'BNH001', 'RCMAA1100049', '',            NULL, '',        NULL,
     'AIR',    'AIR_SEARCH',             N'{"domAirlineFilter":true,"domMulticity":true,"domAirlines":["6E","AI"]}', 'admin'),
    ('GRP001', 'BNH001', 'RCMAA1100049', '',            NULL, '',        NULL,
     'AIR',    'AIR_LAYOVER',            N'{"domHours":"03","domMinutes":"00","intlHours":"08","intlMinutes":"30"}', 'admin'),
    ('GRP001', 'BNH001', 'RCMAA1100049', '',            NULL, '',        NULL,
     'AIR',    'AIR_ALLOW_REBOOK',       N'N', 'admin'),
    ('GRP001', 'BNH001', 'RCMAA1100049', '',            NULL, '',        NULL,
     'AIR',    'TRF_AIR',                N'Y', 'admin'),
    -- hierarchy: Bangalore, all departments, all job bands, all cost centers
    ('GRP001', 'BNH001', 'RCMAA1100049', '30564,0,0,0', N'Location|Bangalore,Department|All,Job band|All,Cost center|All,', '', NULL,
     'COMMON', 'AIR_ALLOW_CANCELLATION', N'N', 'admin'),
    -- one specific employee
    ('GRP001', 'BNH001', 'RCMAA1100049', '',            NULL, 'U001923', N'employee@example.com',
     'COMMON', 'AIR_ALLOW_CANCELLATION', N'Y', 'admin');
GO

-- Load the AIR tab of the corporate (its own values and the group defaults): one seek.
SELECT *
FROM dbo.T_M_CORPORATE_RIGHTS_V2 WITH (NOLOCK)
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID IN ('', 'RCMAA1100049') AND CPR_PRODUCT_ID = 'AIR';

-- Every hierarchy row of the corporate, readable.
SELECT CPR_LEVELS, CPR_LEVEL_TEXT, CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE
FROM dbo.T_M_CORPORATE_RIGHTS_V2 WITH (NOLOCK)
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID = 'RCMAA1100049' AND CPR_LEVELS <> '';

-- A specific employee's own rights.
SELECT CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_EMP_ID, CPR_EMP_MAILID, CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE
FROM dbo.T_M_CORPORATE_RIGHTS_V2 WITH (NOLOCK)
WHERE CPR_EMP_ID = 'U001923';
