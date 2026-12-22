/* Beta deploy, 2026-12-21: dbo.usp_RP_ManageAttributes (Rights & Policies, Attribute Mapping).
   Change: Booking Type can be one or several types, comma-separated ('Accounting,Ticketing'); each is checked against the list,
   stored in list order in ATM_BOOKING_TYPES (varchar 250); ALL, or every type, is stored as ALL. A single type works as before.
   Same text as on TENANT_APP_DEV (CBT database/dev/Attribute_Mapping_Group_Scope_20261219.sql).
   Needs the 2026-12-19 group-scope changes on the database (that file in full: dedupe + UX_T_M_ATTRIBUTE_MAPPING_Scope + this procedure).
   Run on the Beta database, F5. */
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.usp_RP_ManageAttributes
    @ACTION                   VARCHAR(30),
    @TENANT_ID                VARCHAR(4)    = '',
    @MASTER_TENANT_ID         VARCHAR(4)    = NULL,
    @USER_ID                  VARCHAR(15)   = NULL,

    -- Attribute Creation. Parameters are wider than the columns so that a long value is rejected, never cut off.
    @ATT_DATA_ID              INT           = NULL,
    @ATT_DATA_NAME            VARCHAR(1000) = NULL,
    @ATT_CORP_ID              VARCHAR(MAX)  = NULL,   -- one ID, or several separated by commas: 'AA04C00001,AA04C00002'
    @ATT_GROUP_ID             VARCHAR(100)  = NULL,
    @ATT_GROUPING_NAME        VARCHAR(1000) = NULL,   -- optional, as on the screen
    @ATT_DATA_TYPES           VARCHAR(200)  = NULL,
    @ATT_DATA_VALUES          NVARCHAR(MAX) = NULL,   -- '[{"value":"Values1","header":"Header1","format":"Numeric","min":1,"max":10}]'

    -- Hierarchy and Attribute Grouping
    @AHG_NO                   INT           = NULL,
    @AHG_GROUP_NAME           VARCHAR(1000) = NULL,
    @AHG_TYPE                 VARCHAR(50)   = NULL,   -- 'A' = Attribute, 'H' = Hierarchy
    @AHG_REC_POSITION         INT           = NULL,
    @AHG_GROUP_ID             VARCHAR(100)  = NULL,
    @AHG_CORP_ID              VARCHAR(100)  = NULL,

    -- Attribute Mapping. The DROPDOWN actions use @ATM_GROUP_ID, @ATM_CLIENT_ID, @ATM_GROUPING_NAME and @ATM_RCODE as filters.
    @ATM_RCODE                INT           = NULL,
    @ATM_GROUP_ID             VARCHAR(100)  = NULL,
    @ATM_CLIENT_ID            VARCHAR(100)  = NULL,   -- one corporate (CLI_ID)
    @ATT_SCOPE                VARCHAR(10)   = NULL,   -- ATTRIBUTE_*: 'GROUP' = one attribute of the whole group (ATT_CLIENT_ID empty); ATTRIBUTE_GET also 'ALL' = group and corporate ones
    @ATM_SCOPE                VARCHAR(10)   = NULL,   -- MAPPING_*: 'GROUP' = the group's own mappings (ATM_CLIENT_ID empty), inherited by its corporates; otherwise one corporate's
    @ATM_DATA_ID              INT           = NULL,   -- ATT_DATA_ID of the attribute
    @ATM_GROUPING_NAME        VARCHAR(1000) = NULL,   -- optional: the attribute's own grouping is stored; when given it must match
    @ATM_ALLOW_APP_TYPE       VARCHAR(50)   = NULL,
    @ATM_BOOKING_TYPE         VARCHAR(500)  = NULL,
    @ATM_PRODUCT              VARCHAR(500)  = NULL,   -- 'ALL', or PRD_IDs separated by commas: 'AIR,HTL'
    @ATM_AIRPORT              VARCHAR(50)   = NULL,   -- 'ALL', 'D' or 'I' (stored in ATM_AIRPORT_TYPE as A / D / I)
    @ATM_MANDATORY            VARCHAR(5)    = 'N',    -- buttons: Y = clicked, N = not clicked
    @ATM_COMPLIANCE           VARCHAR(5)    = 'N',
    @ATM_POLICY               VARCHAR(5)    = 'N',
    @ATM_PNRWISE              VARCHAR(5)    = 'N',
    @ATM_PAXWISE              VARCHAR(5)    = 'N',
    @ATM_BILLABLE             VARCHAR(10)   = 'N|N',  -- Billable|Non-Billable as Y / N (stored as ATM_BILLABLE Y / N and ATM_NON_BILLABLE Y / N)
    @ATM_CUST_INFO            VARCHAR(10)   = '',
    @ATM_RM_ELEMENT           VARCHAR(5)    = '',     -- '' = N; Y / N for the screen's RM Element button
    @ATM_ORDER                INT           = NULL,   -- row position; without it a new mapping goes after the last one

    -- GET only: paging. Without @PAGE_SIZE every matching record is returned.
    @PAGE_NUMBER              INT           = 1,
    @PAGE_SIZE                INT           = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @USER        VARCHAR(15)  = 'np6_system',
            @NOW         DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time'),   -- as the tables' own defaults
            @MSG         VARCHAR(500) = NULL,          -- first validation problem; NULL = none
            @OWN_TRAN    BIT          = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END,
            @LOCK_NAME   NVARCHAR(255),
            @LOCK_RESULT INT,
            @CORP_COUNT  INT          = 0,
            @BAD_CORP    VARCHAR(100),
            @STATE       VARCHAR(1),
            @ROWS        INT,
            @OLD_GROUP   VARCHAR(50),                  -- the stored record, read by UPDATE / DELETE
            @OLD_CORP    VARCHAR(30),
            @OLD_GROUPING VARCHAR(250),
            @OLD_CAT_ID  VARCHAR(10),
            @OLD_DATA_ID INT,
            @OLD_CAG_ID  VARCHAR(10),
            @GROUPING    VARCHAR(250),                 -- grouping of the attribute being mapped
            @GROUPING_CID VARCHAR(10),
            @CAT_ID      VARCHAR(10),                  -- ATT_ID of the attribute being mapped
            @PRODUCTS    VARCHAR(500),
            @TYPE_CODE   VARCHAR(40),                  -- ATT_DATA_TYPE of @ATT_DATA_TYPES
            @DB_VALUES   NVARCHAR(MAX),                -- ATT_VALUES
            @CORP        VARCHAR(100),
            @NEWID       VARCHAR(10),
            @SEQ         BIGINT,
            @TRIES       INT,
            @AIRPORT_CODE CHAR(1),                     -- ATM_AIRPORT_TYPE: A / D / I
            @BILL_CODE    CHAR(1),                     -- ATM_BILLABLE: Y / N
            @NONBILL_CODE CHAR(1);                     -- ATM_NON_BILLABLE: Y / N
    DECLARE @CORPS TABLE (CORP_ID VARCHAR(100) NOT NULL PRIMARY KEY, GROUPING_CID VARCHAR(10) NULL, ATT_ID VARCHAR(10) NULL);
    DECLARE @NEW   TABLE (RECORD_ID INT NOT NULL PRIMARY KEY);
    -- the entries of @ATT_DATA_VALUES; BIN2 as in OPENJSON, so values that differ only in case are different
    DECLARE @VALS  TABLE (K INT NOT NULL PRIMARY KEY, IS_OBJECT BIT NOT NULL, V NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL, H NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL,
                          F NVARCHAR(4000) COLLATE Latin1_General_BIN2 NULL, MN NVARCHAR(4000) NULL, MX NVARCHAR(4000) NULL);
    DECLARE @LIST  TABLE (KIND VARCHAR(12) NOT NULL, SORT INT NOT NULL, ID VARCHAR(30) NOT NULL, PRIMARY KEY (KIND, ID));

    -- ---------------------------------------------------------------- input: trimmed, and '' treated like NULL
    SELECT @ACTION                   = UPPER(LTRIM(RTRIM(@ACTION))),
           @TENANT_ID                = LTRIM(RTRIM(ISNULL(@TENANT_ID, ''))),
           @USER                     = ISNULL(NULLIF(LTRIM(RTRIM(@USER_ID)), ''), @USER),
           @ATT_DATA_NAME            = NULLIF(LTRIM(RTRIM(@ATT_DATA_NAME)), ''),
           @ATT_CORP_ID              = NULLIF(LTRIM(RTRIM(@ATT_CORP_ID)), ''),
           @ATT_GROUP_ID             = NULLIF(LTRIM(RTRIM(@ATT_GROUP_ID)), ''),
           @ATT_GROUPING_NAME        = NULLIF(LTRIM(RTRIM(@ATT_GROUPING_NAME)), ''),
           @ATT_DATA_TYPES           = NULLIF(LTRIM(RTRIM(@ATT_DATA_TYPES)), ''),
           @ATT_DATA_VALUES          = NULLIF(LTRIM(RTRIM(@ATT_DATA_VALUES)), ''),
           @AHG_GROUP_NAME           = NULLIF(LTRIM(RTRIM(@AHG_GROUP_NAME)), ''),
           @AHG_TYPE                 = NULLIF(UPPER(LTRIM(RTRIM(@AHG_TYPE))), ''),
           @AHG_GROUP_ID             = NULLIF(LTRIM(RTRIM(@AHG_GROUP_ID)), ''),
           @AHG_CORP_ID              = NULLIF(LTRIM(RTRIM(@AHG_CORP_ID)), ''),
           @ATM_GROUP_ID             = NULLIF(LTRIM(RTRIM(@ATM_GROUP_ID)), ''),
           @ATM_CLIENT_ID            = NULLIF(LTRIM(RTRIM(@ATM_CLIENT_ID)), ''),
           @ATT_SCOPE                = CASE UPPER(LTRIM(RTRIM(@ATT_SCOPE))) WHEN 'GROUP' THEN 'GROUP' WHEN 'ALL' THEN 'ALL' END,
           @ATM_SCOPE                = CASE UPPER(LTRIM(RTRIM(@ATM_SCOPE))) WHEN 'GROUP' THEN 'GROUP' WHEN 'EFFECTIVE' THEN 'EFFECTIVE' END,
           @ATM_GROUPING_NAME        = NULLIF(LTRIM(RTRIM(@ATM_GROUPING_NAME)), ''),
           @ATM_ALLOW_APP_TYPE       = NULLIF(LTRIM(RTRIM(@ATM_ALLOW_APP_TYPE)), ''),
           @ATM_BOOKING_TYPE         = NULLIF(LTRIM(RTRIM(@ATM_BOOKING_TYPE)), ''),
           @ATM_PRODUCT              = NULLIF(UPPER(REPLACE(@ATM_PRODUCT, ' ', '')), ''),
           @ATM_AIRPORT              = NULLIF(UPPER(LTRIM(RTRIM(@ATM_AIRPORT))), ''),
           -- buttons: nothing sent = not clicked; optional text: '' instead of NULL
           @ATM_MANDATORY            = ISNULL(NULLIF(UPPER(LTRIM(RTRIM(@ATM_MANDATORY))), ''), 'N'),
           @ATM_COMPLIANCE           = ISNULL(NULLIF(UPPER(LTRIM(RTRIM(@ATM_COMPLIANCE))), ''), 'N'),
           @ATM_POLICY               = ISNULL(NULLIF(UPPER(LTRIM(RTRIM(@ATM_POLICY))), ''), 'N'),
           @ATM_PNRWISE              = ISNULL(NULLIF(UPPER(LTRIM(RTRIM(@ATM_PNRWISE))), ''), 'N'),
           @ATM_PAXWISE              = ISNULL(NULLIF(UPPER(LTRIM(RTRIM(@ATM_PAXWISE))), ''), 'N'),
           @ATM_BILLABLE             = UPPER(REPLACE(ISNULL(@ATM_BILLABLE, ''), ' ', '')),
           @ATM_CUST_INFO            = ISNULL(LTRIM(RTRIM(@ATM_CUST_INFO)), ''),
           @ATM_RM_ELEMENT           = ISNULL(UPPER(LTRIM(RTRIM(@ATM_RM_ELEMENT))), ''),
           @MASTER_TENANT_ID         = COALESCE(NULLIF(LTRIM(RTRIM(@MASTER_TENANT_ID)), ''), NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));

    BEGIN TRY
        IF @ATM_SCOPE = 'GROUP' SET @ATM_CLIENT_ID = NULL;   -- a group mapping has no corporate
        IF @ATM_SCOPE = 'EFFECTIVE' AND @ACTION <> 'MAPPING_GET' SET @ATM_SCOPE = NULL;   -- EFFECTIVE only reads
        -- EFFECTIVE: what one corporate uses: its own mappings, then the group's mappings of attribute names it does not map itself
        IF @ATM_SCOPE = 'EFFECTIVE' AND @ATM_CLIENT_ID IS NOT NULL AND @ATM_GROUP_ID IS NULL
            SELECT @ATM_GROUP_ID = CLI_CLIENT_GROUP_ID FROM dbo.T_M_CLIENT WHERE CLI_ID = @ATM_CLIENT_ID AND CLI_TENANT_ID = @TENANT_ID;

        IF @ACTION IS NULL OR @ACTION NOT IN ('ATTRIBUTE_INSERT', 'ATTRIBUTE_UPDATE', 'ATTRIBUTE_DELETE', 'ATTRIBUTE_GET',
                                              'GROUPING_INSERT', 'GROUPING_UPDATE', 'GROUPING_DELETE', 'GROUPING_GET',
                                              'MAPPING_INSERT', 'MAPPING_UPDATE', 'MAPPING_DELETE', 'MAPPING_GET',
                                              'DROPDOWN_GROUP', 'DROPDOWN_CORPORATE', 'DROPDOWN_GROUPING', 'DROPDOWN_ATTRIBUTE', 'DROPDOWN_APP_TYPE',
                                              'DROPDOWN_PRODUCT', 'DROPDOWN_AIRPORT', 'DROPDOWN_BOOKING_TYPE', 'DROPDOWN_CUSTOM_INFO')
        BEGIN
            SET @MSG = 'Invalid ACTION. Use ATTRIBUTE_, GROUPING_ or MAPPING_ followed by INSERT, UPDATE, DELETE or GET, or one of the DROPDOWN_ actions.';
            GOTO Failed;
        END;

        IF @ACTION NOT LIKE '%GET' AND @ACTION NOT LIKE 'DROPDOWN%' AND @TENANT_ID = ''
        BEGIN SET @MSG = 'The tenant is required.'; GOTO Failed; END;

        -- The comma-separated corporates as a set: blanks and repeats removed.
        IF @ACTION LIKE 'ATTRIBUTE%' AND @ATT_CORP_ID IS NOT NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM STRING_SPLIT(@ATT_CORP_ID, ',') WHERE LEN(LTRIM(RTRIM(value))) > 15)
            BEGIN SET @MSG = 'A Corporate ID must not exceed 15 characters. Separate several IDs with commas.'; GOTO Failed; END;

            INSERT @CORPS (CORP_ID)
            SELECT DISTINCT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@ATT_CORP_ID, ',') WHERE LTRIM(RTRIM(value)) <> '';
            SET @CORP_COUNT = @@ROWCOUNT;
        END;

        -- A group attribute: one row with no corporate, held in @CORPS as '' so the checks and the write below serve both.
        IF @ACTION IN ('ATTRIBUTE_INSERT', 'ATTRIBUTE_UPDATE') AND @ATT_SCOPE = 'GROUP'
        BEGIN
            DELETE @CORPS;
            INSERT @CORPS (CORP_ID) VALUES ('');
            SET @CORP_COUNT = 1;
        END;

        -- ============================================================ GET: active records only
        IF @ACTION IN ('ATTRIBUTE_GET', 'GROUPING_GET', 'MAPPING_GET')
        BEGIN
            SELECT @PAGE_SIZE   = CASE WHEN @PAGE_SIZE > 0 THEN @PAGE_SIZE ELSE 2147483647 END,
                   @PAGE_NUMBER = CASE WHEN @PAGE_NUMBER > 1 THEN @PAGE_NUMBER ELSE 1 END;
            DECLARE @SKIP BIGINT = (CAST(@PAGE_NUMBER AS BIGINT) - 1) * @PAGE_SIZE;
        END;

        -- Attributes of every group and corporate that the screen can show (a record without a corporate, or of the group ALL, is left out).
        IF @ACTION = 'ATTRIBUTE_GET'
        BEGIN
            SELECT 1 AS STATUS, 'Attributes retrieved successfully' AS MESSAGE, @ATT_DATA_ID AS RECORD_ID;

            SELECT a.ATT_RCODE AS ATT_DATA_ID, a.ATT_TENANT_ID AS ATT_TENANT_ID, a.ATT_NAME AS ATT_DATA_NAME,
                   a.ATT_CLIENT_GROUP_ID AS ATT_GROUP_ID, a.ATT_CLIENT_ID AS ATT_CORP_ID, g.HAT_NAME AS ATT_GROUPING_NAME,
                   t.NAME AS ATT_DATA_TYPES, CASE WHEN ISJSON(a.ATT_VALUES) = 1 THEN a.ATT_VALUES END AS ATT_DATA_VALUES,
                   '1' AS ATT_STATUS, a.ATT_CREATED_BY AS ATT_CREATED_BY, a.ATT_CREATED_DATE AS ATT_CREATED_DATE,
                   a.ATT_UPDATED_BY AS ATT_UPDATED_BY, a.ATT_UPDATED_DATE AS ATT_UPDATED_DATE,
                   COUNT(*) OVER () AS TOTAL_COUNT
            FROM dbo.T_M_ATTRIBUTE a
            LEFT JOIN dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING g ON g.HAT_ID = a.ATT_ATTRIBUTE_GROUP_ID
            CROSS APPLY (VALUES (CASE a.ATT_DATA_TYPE WHEN 'TEXTBOX' THEN 'Text Box' WHEN 'DROPDOWN' THEN 'Dropdown' WHEN 'RADIO' THEN 'Radio'
                                                      WHEN 'CHECKBOX' THEN 'Check Box' WHEN 'DROPDOWN_OTHERS' THEN 'Dropdown with Others'
                                                      WHEN 'CALENDAR' THEN 'Calendar' WHEN 'DROPDOWN_PREDEFINED' THEN 'Dropdown with Predefined Values'
                                                      WHEN 'DROPDOWN_HEADER' THEN 'Dropdown with TextBox Header' ELSE a.ATT_DATA_TYPE END)) t (NAME)
            WHERE a.ATT_IS_DELETED = 0 AND a.ATT_IS_ACTIVE = 'Y'
              AND a.ATT_TENANT_ID = @TENANT_ID
              AND a.ATT_CLIENT_GROUP_ID <> 'ALL'
              AND (   (@ATT_SCOPE IS NULL    AND ISNULL(a.ATT_CLIENT_ID, '') <> '')
                   OR (@ATT_SCOPE = 'GROUP' AND ISNULL(a.ATT_CLIENT_ID, '') = '')
                   OR  @ATT_SCOPE = 'ALL')
              AND (@ATT_DATA_ID       IS NULL OR a.ATT_RCODE = @ATT_DATA_ID)
              AND (@ATT_GROUP_ID      IS NULL OR a.ATT_CLIENT_GROUP_ID = @ATT_GROUP_ID)
              AND (@CORP_COUNT = 0            OR a.ATT_CLIENT_ID IN (SELECT CORP_ID FROM @CORPS) OR (@ATT_SCOPE = 'ALL' AND ISNULL(a.ATT_CLIENT_ID, '') = ''))
              AND (@ATT_DATA_NAME     IS NULL OR a.ATT_NAME = @ATT_DATA_NAME)
              AND (@ATT_GROUPING_NAME IS NULL OR g.HAT_NAME = @ATT_GROUPING_NAME)
              AND (@ATT_DATA_TYPES    IS NULL OR t.NAME = @ATT_DATA_TYPES)
            ORDER BY a.ATT_RCODE
            OFFSET @SKIP ROWS FETCH NEXT @PAGE_SIZE ROWS ONLY
            OPTION (RECOMPILE);
            RETURN;
        END;

        IF @ACTION = 'GROUPING_GET'
        BEGIN
            SELECT 1 AS STATUS, 'Groupings retrieved successfully' AS MESSAGE, @AHG_NO AS RECORD_ID;

            SELECT g.HAT_RCODE AS AHG_NO, g.HAT_TENANT_ID AS AHG_TENANT_ID, g.HAT_NAME AS AHG_GROUP_NAME, g.HAT_TYPE AS AHG_TYPE,
                   CASE g.HAT_TYPE WHEN 'A' THEN 'Attribute' WHEN 'H' THEN 'Hierarchy' END AS AHG_TYPE_NAME,
                   ISNULL(g.HAT_POSITION, 0) AS AHG_REC_POSITION, CAST('ALL' AS VARCHAR(15)) AS AHG_GROUP_ID, CAST(NULL AS VARCHAR(15)) AS AHG_CORP_ID, 1 AS AHG_STATUS,
                   g.HAT_CREATED_BY AS AHG_CREATED_BY, g.HAT_CREATED_DATE AS AHG_CREATED_DATE,
                   g.HAT_UPDATED_BY AS AHG_UPDATED_BY, g.HAT_UPDATED_DATE AS AHG_UPDATED_DATE,
                   COUNT(*) OVER () AS TOTAL_COUNT
            FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING g
            WHERE g.HAT_IS_DELETED = 0 AND g.HAT_IS_ACTIVE = 'Y'
              AND g.HAT_TENANT_ID = @TENANT_ID   -- a master table: the groupings of the tenant serve every group and corporate
              AND (@AHG_NO         IS NULL OR g.HAT_RCODE = @AHG_NO)
              AND (@AHG_GROUP_NAME IS NULL OR g.HAT_NAME = @AHG_GROUP_NAME)
              AND (@AHG_TYPE       IS NULL OR g.HAT_TYPE = @AHG_TYPE)
            ORDER BY g.HAT_POSITION, g.HAT_RCODE
            OFFSET @SKIP ROWS FETCH NEXT @PAGE_SIZE ROWS ONLY
            OPTION (RECOMPILE);
            RETURN;
        END;

        -- LEFT JOINs: a mapping stays visible even when its group or corporate was made inactive later.
        IF @ACTION = 'MAPPING_GET'
        BEGIN
            SELECT 1 AS STATUS, 'Mappings retrieved successfully' AS MESSAGE, @ATM_RCODE AS RECORD_ID;

            SELECT m.ATM_RCODE AS ATM_RCODE, a.ATT_RCODE AS ATM_DATA_ID, a.ATT_NAME AS ATTRIBUTE_NAME, t.NAME AS ATTRIBUTE_TYPE,
                   m.ATM_CLIENT_GROUP_ID AS ATM_GROUP_ID, cg.CGR_NAME AS GROUP_NAME, m.ATM_CLIENT_ID AS ATM_CLIENT_ID, c.CLI_LEGAL_NAME AS CORPORATE_NAME,
                   ag.HAT_NAME AS ATM_GROUPING_NAME,
                   m.ATM_APP_TYPES AS ATM_ALLOW_APP_TYPE, m.ATM_BOOKING_TYPES AS ATM_BOOKING_TYPE, m.ATM_PRODUCT_IDS AS ATM_PRODUCT,
                   ISNULL(p.NAMES, m.ATM_PRODUCT_IDS) AS PRODUCT_NAMES,
                   CASE WHEN m.ATM_AIRPORT_TYPE IN ('D', 'I') THEN m.ATM_AIRPORT_TYPE ELSE 'ALL' END AS ATM_AIRPORT,
                   CASE WHEN m.ATM_AIRPORT_TYPE IN ('D', 'I') THEN ISNULL(l.LKP_LABEL, m.ATM_AIRPORT_TYPE) ELSE 'ALL' END AS AIRPORT_TYPE_NAME,
                   m.ATM_IS_MANDATORY AS ATM_MANDATORY, m.ATM_IS_COMPLIANCE AS ATM_COMPLIANCE, m.ATM_IS_POLICY AS ATM_POLICY,
                   m.ATM_IS_PNR_WISE AS ATM_PNRWISE, m.ATM_IS_PAX_WISE AS ATM_PAXWISE,
                   -- the screens' Billable|Non-Billable shape, from the code
                   CASE WHEN m.ATM_BILLABLE = 'Y' THEN 'Y' ELSE 'N' END + '|' + CASE WHEN m.ATM_NON_BILLABLE = 'Y' THEN 'Y' ELSE 'N' END AS ATM_BILLABLE,
                   CASE WHEN m.ATM_BILLABLE = 'Y' THEN 'Y' ELSE 'N' END AS BILLABLE, CASE WHEN m.ATM_NON_BILLABLE = 'Y' THEN 'Y' ELSE 'N' END AS NON_BILLABLE,
                   CASE WHEN m.ATM_IS_CUSTOMER_INFO = 'N' THEN '' ELSE m.ATM_IS_CUSTOMER_INFO END AS ATM_CUST_INFO,
                   m.ATM_IS_RM_ELEMENT AS ATM_RM_ELEMENT, m.ATM_DISPLAY_ORDER AS ATM_ORDER, '1' AS ATM_STATUS,
                   m.ATM_CREATED_BY AS ATM_CREATED_BY, m.ATM_CREATED_DATE AS ATM_CREATED_DATE, m.ATM_UPDATED_BY AS ATM_UPDATED_BY, m.ATM_UPDATED_DATE AS ATM_UPDATED_DATE,
                   CASE WHEN ISNULL(m.ATM_CLIENT_ID, '') = '' THEN 'GROUP' ELSE 'CORPORATE' END AS MAPPING_SOURCE,
                   COUNT(*) OVER () AS TOTAL_COUNT
            FROM dbo.T_M_ATTRIBUTE_MAPPING m
            LEFT JOIN dbo.T_M_ATTRIBUTE a0 ON a0.ATT_ID = m.ATM_ATTRIBUTE_ID
            -- EFFECTIVE: a group mapping uses the corporate's own attribute of the same name when it has one (its own type and values,
            -- e.g. a Drop Down where the group's is a Text Box); without one, the group's attribute
            OUTER APPLY (SELECT TOP (1) ca.ATT_ID FROM dbo.T_M_ATTRIBUTE ca
                         WHERE @ATM_SCOPE = 'EFFECTIVE' AND ISNULL(m.ATM_CLIENT_ID, '') = '' AND ca.ATT_TENANT_ID = a0.ATT_TENANT_ID
                           AND ca.ATT_CLIENT_ID = @ATM_CLIENT_ID AND ca.ATT_IS_DELETED = 0 AND REPLACE(ca.ATT_NAME, ' ', '') = REPLACE(a0.ATT_NAME, ' ', '')
                         ORDER BY ca.ATT_RCODE) own
            LEFT JOIN dbo.T_M_ATTRIBUTE a ON a.ATT_ID = ISNULL(own.ATT_ID, a0.ATT_ID)
            LEFT JOIN dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING ag ON ag.HAT_ID = ISNULL(m.ATM_ATTRIBUTE_GROUP_ID, a.ATT_ATTRIBUTE_GROUP_ID)
            LEFT JOIN dbo.T_M_CLIENT_GROUP cg ON cg.CGR_ID = m.ATM_CLIENT_GROUP_ID
            LEFT JOIN dbo.T_M_CLIENT c ON c.CLI_ID = m.ATM_CLIENT_ID
            OUTER APPLY (SELECT TOP (1) LKP_LABEL FROM dbo.T_M_LOOKUP_CODES
                         WHERE LKP_CATEGORY = 'ROUTE_TYPE' AND LKP_IS_DELETED = 0 AND LKP_CODE = m.ATM_AIRPORT_TYPE) l
            OUTER APPLY (SELECT CASE a.ATT_DATA_TYPE WHEN 'TEXTBOX' THEN 'Text Box' WHEN 'DROPDOWN' THEN 'Dropdown' WHEN 'RADIO' THEN 'Radio'
                                                     WHEN 'CHECKBOX' THEN 'Check Box' WHEN 'DROPDOWN_OTHERS' THEN 'Dropdown with Others'
                                                     WHEN 'CALENDAR' THEN 'Calendar' WHEN 'DROPDOWN_PREDEFINED' THEN 'Dropdown with Predefined Values'
                                                     WHEN 'DROPDOWN_HEADER' THEN 'Dropdown with TextBox Header' ELSE a.ATT_DATA_TYPE END AS NAME) t
            OUTER APPLY (SELECT STRING_AGG(d.PRD_NAME, ', ') WITHIN GROUP (ORDER BY d.PRD_RCODE) AS NAMES
                         FROM STRING_SPLIT(m.ATM_PRODUCT_IDS, ',') s JOIN dbo.T_M_PRODUCT d ON d.PRD_ID = s.value) p
            WHERE m.ATM_IS_DELETED = 0 AND m.ATM_IS_ACTIVE = 'Y'
              AND m.ATM_TENANT_ID = @TENANT_ID
              AND ((@ATM_SCOPE = 'GROUP' AND ISNULL(m.ATM_CLIENT_ID, '') = '') OR (@ATM_SCOPE IS NULL AND ISNULL(m.ATM_CLIENT_ID, '') <> '')
                   OR (@ATM_SCOPE = 'EFFECTIVE' AND (m.ATM_CLIENT_ID = @ATM_CLIENT_ID
                       OR (ISNULL(m.ATM_CLIENT_ID, '') = '' AND NOT EXISTS (   -- the corporate's own mapping of the same attribute name wins
                               SELECT 1 FROM dbo.T_M_ATTRIBUTE_MAPPING o JOIN dbo.T_M_ATTRIBUTE oa ON oa.ATT_ID = o.ATM_ATTRIBUTE_ID
                               WHERE o.ATM_CLIENT_ID = @ATM_CLIENT_ID AND o.ATM_TENANT_ID = @TENANT_ID AND o.ATM_IS_DELETED = 0 AND o.ATM_IS_ACTIVE = 'Y'
                                 AND REPLACE(oa.ATT_NAME, ' ', '') = REPLACE(a.ATT_NAME, ' ', ''))))))
              AND (@ATM_RCODE         IS NULL OR m.ATM_RCODE = @ATM_RCODE)
              AND (@ATM_GROUP_ID      IS NULL OR m.ATM_CLIENT_GROUP_ID = @ATM_GROUP_ID)
              AND (@ATM_CLIENT_ID     IS NULL OR @ATM_SCOPE = 'EFFECTIVE' OR m.ATM_CLIENT_ID = @ATM_CLIENT_ID)
              AND (@ATM_GROUPING_NAME IS NULL OR ag.HAT_NAME = @ATM_GROUPING_NAME)
            ORDER BY m.ATM_CLIENT_GROUP_ID, m.ATM_CLIENT_ID, m.ATM_DISPLAY_ORDER, m.ATM_RCODE
            OFFSET @SKIP ROWS FETCH NEXT @PAGE_SIZE ROWS ONLY
            OPTION (RECOMPILE);
            RETURN;
        END;

        -- ============================================================ DROPDOWNS that depend on the selection
        IF @ACTION IN ('DROPDOWN_GROUP', 'DROPDOWN_CORPORATE') AND @MASTER_TENANT_ID IS NULL
        BEGIN SET @MSG = 'MASTER_TENANT_ID is required to list groups and corporates.'; GOTO Failed; END;

        IF @ACTION IN ('DROPDOWN_GROUPING', 'DROPDOWN_ATTRIBUTE') AND (@ATM_GROUP_ID IS NULL OR @ATM_CLIENT_ID IS NULL)
        BEGIN SET @MSG = 'Select a Group and a Corporate first.'; GOTO Failed; END;

        -- Active groups that have at least one active corporate (of the selected corporate, when one is selected).
        IF @ACTION = 'DROPDOWN_GROUP'
        BEGIN
            SELECT 1 AS STATUS, 'Groups retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT g.CGR_ID AS ID, g.CGR_NAME AS NAME
            FROM dbo.T_M_CLIENT_GROUP g
            WHERE g.CGR_TENANT_ID = @MASTER_TENANT_ID AND g.CGR_IS_ACTIVE = 'Y' AND g.CGR_IS_DELETED = 0
              AND EXISTS (SELECT 1 FROM dbo.T_M_CLIENT c
                          WHERE c.CLI_CLIENT_GROUP_ID = g.CGR_ID AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0 AND c.CLI_TENANT_ID = @MASTER_TENANT_ID
                            AND (@ATM_CLIENT_ID IS NULL OR c.CLI_ID = @ATM_CLIENT_ID))
            ORDER BY g.CGR_NAME
            OPTION (RECOMPILE);
            RETURN;
        END;

        -- Active corporates of the tenant; only those of the group, when one is selected. GROUP_ID lets the screen fill in the group.
        IF @ACTION = 'DROPDOWN_CORPORATE'
        BEGIN
            SELECT 1 AS STATUS, 'Corporates retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT c.CLI_ID AS ID, c.CLI_LEGAL_NAME AS NAME, c.CLI_CLIENT_GROUP_ID AS GROUP_ID
            FROM dbo.T_M_CLIENT c
            JOIN dbo.T_M_CLIENT_GROUP g ON g.CGR_ID = c.CLI_CLIENT_GROUP_ID AND g.CGR_IS_ACTIVE = 'Y' AND g.CGR_IS_DELETED = 0
            WHERE c.CLI_TENANT_ID = @MASTER_TENANT_ID AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
              AND (@ATM_GROUP_ID IS NULL OR c.CLI_CLIENT_GROUP_ID = @ATM_GROUP_ID)
            ORDER BY c.CLI_LEGAL_NAME
            OPTION (RECOMPILE);
            RETURN;
        END;

        -- Groupings of the tenant (master), of type Attribute unless @AHG_TYPE = 'H' is sent.
        IF @ACTION = 'DROPDOWN_GROUPING'
        BEGIN
            SET @AHG_TYPE = ISNULL(@AHG_TYPE, 'A');
            SELECT 1 AS STATUS, 'Groupings retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT HAT_RCODE AS ID, HAT_NAME AS NAME
            FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
            WHERE HAT_IS_DELETED = 0 AND HAT_IS_ACTIVE = 'Y' AND HAT_TYPE = @AHG_TYPE
              AND HAT_TENANT_ID = @TENANT_ID
            ORDER BY HAT_POSITION, HAT_RCODE;
            RETURN;
        END;

        -- Active attributes of the selection that no other active mapping uses. @ATM_RCODE = the mapping being edited: its own
        -- attribute stays in the list. Without @ATM_GROUPING_NAME the attributes of every grouping are listed.
        IF @ACTION = 'DROPDOWN_ATTRIBUTE'
        BEGIN
            SELECT 1 AS STATUS, 'Attributes retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT a.ATT_RCODE AS ID, a.ATT_NAME AS NAME,
                   CASE a.ATT_DATA_TYPE WHEN 'TEXTBOX' THEN 'Text Box' WHEN 'DROPDOWN' THEN 'Dropdown' WHEN 'RADIO' THEN 'Radio'
                                        WHEN 'CHECKBOX' THEN 'Check Box' WHEN 'DROPDOWN_OTHERS' THEN 'Dropdown with Others'
                                        WHEN 'CALENDAR' THEN 'Calendar' WHEN 'DROPDOWN_PREDEFINED' THEN 'Dropdown with Predefined Values'
                                        WHEN 'DROPDOWN_HEADER' THEN 'Dropdown with TextBox Header' ELSE a.ATT_DATA_TYPE END AS ATTRIBUTE_TYPE,
                   ISNULL(g.HAT_NAME, '') AS GROUPING_NAME
            FROM dbo.T_M_ATTRIBUTE a
            LEFT JOIN dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING g ON g.HAT_ID = a.ATT_ATTRIBUTE_GROUP_ID
            WHERE a.ATT_CLIENT_GROUP_ID = @ATM_GROUP_ID AND a.ATT_CLIENT_ID = @ATM_CLIENT_ID AND a.ATT_IS_DELETED = 0 AND a.ATT_IS_ACTIVE = 'Y'
              AND a.ATT_TENANT_ID = @TENANT_ID
              AND (@ATM_GROUPING_NAME IS NULL OR g.HAT_NAME = @ATM_GROUPING_NAME)
              AND NOT EXISTS (SELECT 1 FROM dbo.T_M_ATTRIBUTE_MAPPING m
                              WHERE m.ATM_CLIENT_GROUP_ID = @ATM_GROUP_ID AND m.ATM_CLIENT_ID = @ATM_CLIENT_ID AND m.ATM_ATTRIBUTE_ID = a.ATT_ID
                                AND m.ATM_IS_DELETED = 0 AND m.ATM_TENANT_ID = @TENANT_ID
                                AND (@ATM_RCODE IS NULL OR m.ATM_RCODE <> @ATM_RCODE))
            ORDER BY a.ATT_NAME, a.ATT_RCODE
            OPTION (RECOMPILE);
            RETURN;
        END;

        -- ============================================================ DROPDOWNS with a master table. 'ALL' is the screen's "any" choice.
        IF @ACTION = 'DROPDOWN_PRODUCT'
        BEGIN
            SELECT 1 AS STATUS, 'Products retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT x.ID, x.NAME
            FROM (SELECT 0 AS SORT, 'ALL' AS ID, N'ALL' AS NAME
                  UNION ALL SELECT PRD_RCODE, PRD_ID, PRD_NAME FROM dbo.T_M_PRODUCT WHERE PRD_IS_ACTIVE = 'Y' AND PRD_IS_DELETED = 0) x
            ORDER BY x.SORT;
            RETURN;
        END;

        IF @ACTION = 'DROPDOWN_AIRPORT'
        BEGIN
            SELECT 1 AS STATUS, 'Airport types retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT x.ID, x.NAME
            FROM (SELECT -1 AS SORT, 'ALL' AS ID, 'ALL' AS NAME
                  UNION ALL SELECT LKP_SORT_ORDER, LKP_CODE, LKP_LABEL FROM dbo.T_M_LOOKUP_CODES
                  WHERE LKP_CATEGORY = 'ROUTE_TYPE' AND LKP_IS_ACTIVE = 'Y' AND LKP_IS_DELETED = 0) x
            ORDER BY x.SORT;
            RETURN;
        END;

        -- ============================================================ DROPDOWNS without a master table in TENANT_APP_DEV
        -- The values the Attribute Mapping screen offers (AttributeMappingCatalog.cs). This is their only place in the
        -- procedure: the dropdowns and the check before saving both read @LIST. Once a master table exists, select from it here.
        IF @ACTION IN ('DROPDOWN_APP_TYPE', 'DROPDOWN_BOOKING_TYPE', 'DROPDOWN_CUSTOM_INFO', 'MAPPING_INSERT', 'MAPPING_UPDATE')
            INSERT @LIST (KIND, SORT, ID)
            VALUES ('APP_TYPE', 1, 'ALL'), ('APP_TYPE', 2, 'CBT'), ('APP_TYPE', 3, 'INDESK'),
                   ('BOOKING_TYPE', 1, 'ALL'), ('BOOKING_TYPE', 2, 'Accounting'), ('BOOKING_TYPE', 3, 'Ticketing'), ('BOOKING_TYPE', 4, 'Trip'),
                   ('BOOKING_TYPE', 5, 'Manualticket'), ('BOOKING_TYPE', 6, 'Cancellation'), ('BOOKING_TYPE', 7, 'Reschedule'),
                   ('BOOKING_TYPE', 8, 'Booking/XXNL'), ('BOOKING_TYPE', 9, 'Booking/Reissue'), ('BOOKING_TYPE', 10, 'Book/XXNL/Reissue'),
                   ('CUSTOM_INFO', 1, '1'), ('CUSTOM_INFO', 2, '2'), ('CUSTOM_INFO', 3, '3'), ('CUSTOM_INFO', 4, '4'), ('CUSTOM_INFO', 5, '5'),
                   ('CUSTOM_INFO', 6, '6'), ('CUSTOM_INFO', 7, '7'), ('CUSTOM_INFO', 8, '8'), ('CUSTOM_INFO', 9, '9'), ('CUSTOM_INFO', 10, '10');

        IF @ACTION LIKE 'DROPDOWN%'
        BEGIN
            SELECT 1 AS STATUS, 'Options retrieved successfully' AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
            SELECT ID, ID AS NAME FROM @LIST WHERE KIND = STUFF(@ACTION, 1, 9, '') ORDER BY SORT;
            RETURN;
        END;

        -- ============================================================ every action below writes
        -- Saves of one tenant wait for each other for these few milliseconds, so what is checked here (duplicate, mapped, deleted)
        -- is still true when the row is written, with or without the indexes. GET and DROPDOWN never wait. COMMIT / ROLLBACK releases it.
        SET @LOCK_NAME = UPPER(CONCAT(N'usp_RP_ManageAttributes|', @TENANT_ID));
        IF @OWN_TRAN = 1 BEGIN TRANSACTION;
        EXEC @LOCK_RESULT = sys.sp_getapplock @Resource = @LOCK_NAME, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @LOCK_RESULT < 0 BEGIN SET @MSG = 'Another save is in progress. Please try again.'; GOTO Failed; END;

        -- ============================================================ UPDATE / DELETE: the record must exist and be active
        IF @ACTION IN ('ATTRIBUTE_UPDATE', 'ATTRIBUTE_DELETE')
        BEGIN
            IF @ATT_DATA_ID IS NULL BEGIN SET @MSG = 'ATT_DATA_ID is required.'; GOTO Failed; END;
            SELECT @STATE = CASE WHEN a.ATT_IS_DELETED = 0 AND a.ATT_IS_ACTIVE = 'Y' THEN '1' ELSE '0' END, @OLD_CAT_ID = a.ATT_ID,
                   @OLD_GROUP = a.ATT_CLIENT_GROUP_ID, @OLD_CORP = a.ATT_CLIENT_ID, @OLD_CAG_ID = a.ATT_ATTRIBUTE_GROUP_ID, @OLD_GROUPING = ISNULL(g.HAT_NAME, '')
            FROM dbo.T_M_ATTRIBUTE a
            LEFT JOIN dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING g ON g.HAT_ID = a.ATT_ATTRIBUTE_GROUP_ID
            WHERE a.ATT_RCODE = @ATT_DATA_ID AND a.ATT_TENANT_ID = @TENANT_ID;
            SET @MSG = CASE WHEN @STATE IS NULL THEN 'Attribute not found.' WHEN @STATE <> '1' THEN 'Attribute is already deleted.' END;
            IF @MSG IS NOT NULL GOTO Failed;
        END
        ELSE IF @ACTION IN ('GROUPING_UPDATE', 'GROUPING_DELETE')
        BEGIN
            IF @AHG_NO IS NULL BEGIN SET @MSG = 'AHG_NO is required.'; GOTO Failed; END;
            SELECT @STATE = CASE WHEN HAT_IS_DELETED = 0 AND HAT_IS_ACTIVE = 'Y' THEN '1' ELSE '0' END FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
            WHERE HAT_RCODE = @AHG_NO AND HAT_TENANT_ID = @TENANT_ID;
            SET @MSG = CASE WHEN @STATE IS NULL THEN 'Grouping not found.' WHEN @STATE <> '1' THEN 'Grouping is already deleted.' END;
            IF @MSG IS NOT NULL GOTO Failed;
        END
        ELSE IF @ACTION IN ('MAPPING_UPDATE', 'MAPPING_DELETE')
        BEGIN
            IF @ATM_RCODE IS NULL BEGIN SET @MSG = 'ATM_RCODE is required.'; GOTO Failed; END;
            SELECT @STATE = CASE WHEN m.ATM_IS_DELETED = 0 AND m.ATM_IS_ACTIVE = 'Y' THEN '1' ELSE '0' END, @OLD_DATA_ID = a.ATT_RCODE
            FROM dbo.T_M_ATTRIBUTE_MAPPING m
            LEFT JOIN dbo.T_M_ATTRIBUTE a ON a.ATT_ID = m.ATM_ATTRIBUTE_ID
            WHERE m.ATM_RCODE = @ATM_RCODE AND m.ATM_TENANT_ID = @TENANT_ID;
            SET @MSG = CASE WHEN @STATE IS NULL THEN 'Mapping not found.' WHEN @STATE <> '1' THEN 'Mapping is already deleted.' END;
            IF @MSG IS NOT NULL GOTO Failed;
        END;

        -- A mapped attribute may not be deleted, nor moved to another Group, Corporate or Grouping: its mapping would point at nothing.
        IF (@ACTION = 'ATTRIBUTE_DELETE'
            OR (@ACTION = 'ATTRIBUTE_UPDATE' AND (@OLD_GROUP <> ISNULL(@ATT_GROUP_ID, @OLD_GROUP) OR @OLD_GROUPING <> ISNULL(@ATT_GROUPING_NAME, '')
                                                  OR (@CORP_COUNT > 0 AND NOT EXISTS (SELECT 1 FROM @CORPS WHERE CORP_ID = ISNULL(@OLD_CORP, ''))))))
           AND EXISTS (SELECT 1 FROM dbo.T_M_ATTRIBUTE_MAPPING
                       WHERE ATM_ATTRIBUTE_ID = @OLD_CAT_ID AND ATM_TENANT_ID = @TENANT_ID AND ATM_IS_DELETED = 0)
        BEGIN
            SET @MSG = CASE WHEN @ACTION = 'ATTRIBUTE_DELETE' THEN 'This attribute is mapped. Delete its mapping first.'
                            ELSE 'This attribute is mapped. Delete its mapping before changing its Group, Corporate or Grouping Name.' END;
            GOTO Failed;
        END;

        -- ============================================================ DELETE: soft delete, one statement
        -- The status is tested again in the WHERE, so of two simultaneous deletes only one succeeds.
        IF @ACTION = 'ATTRIBUTE_DELETE'
        BEGIN
            UPDATE dbo.T_M_ATTRIBUTE
            SET ATT_IS_DELETED = 1, ATT_IS_ACTIVE = 'N', ATT_UPDATED_BY = @USER, ATT_UPDATED_DATE = @NOW
            WHERE ATT_RCODE = @ATT_DATA_ID AND ATT_IS_DELETED = 0;
            IF @@ROWCOUNT = 0 BEGIN SET @MSG = 'Attribute is already deleted.'; GOTO Failed; END;
            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Attribute deleted successfully' AS MESSAGE, @ATT_DATA_ID AS RECORD_ID;
            RETURN;
        END;

        IF @ACTION = 'GROUPING_DELETE'
        BEGIN
            UPDATE dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
            SET HAT_IS_DELETED = 1, HAT_IS_ACTIVE = 'N', HAT_UPDATED_BY = @USER, HAT_UPDATED_DATE = @NOW
            WHERE HAT_RCODE = @AHG_NO AND HAT_IS_DELETED = 0;
            IF @@ROWCOUNT = 0 BEGIN SET @MSG = 'Grouping is already deleted.'; GOTO Failed; END;
            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Grouping deleted successfully' AS MESSAGE, @AHG_NO AS RECORD_ID;
            RETURN;
        END;

        -- The attribute is free for a new mapping as soon as this is committed.
        IF @ACTION = 'MAPPING_DELETE'
        BEGIN
            UPDATE dbo.T_M_ATTRIBUTE_MAPPING
            SET ATM_IS_DELETED = 1, ATM_IS_ACTIVE = 'N', ATM_UPDATED_BY = @USER, ATM_UPDATED_DATE = @NOW
            WHERE ATM_RCODE = @ATM_RCODE AND ATM_IS_DELETED = 0;
            IF @@ROWCOUNT = 0 BEGIN SET @MSG = 'Mapping is already deleted.'; GOTO Failed; END;
            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Mapping deleted successfully' AS MESSAGE, @ATM_RCODE AS RECORD_ID;
            RETURN;
        END;

        -- ============================================================ INSERT / UPDATE: validation
        IF @ACTION IN ('ATTRIBUTE_INSERT', 'ATTRIBUTE_UPDATE')
        BEGIN
            -- mandatory fields and column sizes
            SET @MSG = CASE
                WHEN @ATT_DATA_NAME IS NULL            THEN 'Attribute Name is required.'
                WHEN LEN(@ATT_DATA_NAME) > 250         THEN 'Attribute Name must not exceed 250 characters.'
                WHEN @ATT_GROUP_ID IS NULL             THEN 'Group Name is required.'
                WHEN LEN(@ATT_GROUP_ID) > 15           THEN 'Group ID must not exceed 15 characters.'
                WHEN @CORP_COUNT = 0                   THEN 'Select at least one Corporate.'
                WHEN @CORP_COUNT > 1 AND @ACTION = 'ATTRIBUTE_UPDATE'
                                                       THEN 'A record belongs to one Corporate. Update one Corporate at a time; use ATTRIBUTE_INSERT to add others.'
                WHEN LEN(@ATT_GROUPING_NAME) > 50      THEN 'Grouping Name must not exceed 50 characters.'
                WHEN @ATT_DATA_TYPES IS NULL           THEN 'Attribute Type is required.'
                WHEN LEN(@ATT_DATA_TYPES) > 50         THEN 'Attribute Type must not exceed 50 characters.'
                WHEN ISJSON(@ATT_DATA_VALUES) = 0 OR LEFT(@ATT_DATA_VALUES, 1) <> '['
                                                       THEN 'ATT_DATA_VALUES must be a JSON array, for example [{"value":"Values1"}].'
            END;
            IF @MSG IS NOT NULL GOTO Failed;

            SET @TYPE_CODE = CASE UPPER(@ATT_DATA_TYPES)
                WHEN 'TEXT BOX' THEN 'TEXTBOX'                 WHEN 'TEXTBOX' THEN 'TEXTBOX'
                WHEN 'DROPDOWN' THEN 'DROPDOWN'                WHEN 'RADIO' THEN 'RADIO'
                WHEN 'CHECK BOX' THEN 'CHECKBOX'               WHEN 'CHECKBOX' THEN 'CHECKBOX'
                WHEN 'DROPDOWN WITH OTHERS' THEN 'DROPDOWN_OTHERS'                 WHEN 'DROPDOWN_OTHERS' THEN 'DROPDOWN_OTHERS'
                WHEN 'CALENDAR' THEN 'CALENDAR'
                WHEN 'DROPDOWN WITH PREDEFINED VALUES' THEN 'DROPDOWN_PREDEFINED'  WHEN 'DROPDOWN_PREDEFINED' THEN 'DROPDOWN_PREDEFINED'
                WHEN 'DROPDOWN WITH TEXTBOX HEADER' THEN 'DROPDOWN_HEADER'         WHEN 'DROPDOWN_HEADER' THEN 'DROPDOWN_HEADER' END;
            IF @TYPE_CODE IS NULL BEGIN SET @MSG = 'Attribute Type is not in the list.'; GOTO Failed; END;

            -- ---- what the table holds (see the header): ATT_VALUES, built from the entries sent. A Calendar has none.
            SET @DB_VALUES = NULL;
            IF @TYPE_CODE <> 'CALENDAR'
            BEGIN
                IF @ATT_DATA_VALUES IS NOT NULL
                    INSERT @VALS (K, IS_OBJECT, V, H, F, MN, MX)
                    SELECT CAST(j.[key] AS INT), CASE WHEN j.[type] = 5 THEN 1 ELSE 0 END,
                           CASE WHEN j.[type] = 5 THEN NULLIF(LTRIM(RTRIM(JSON_VALUE(j.[value], '$.value'))), '') END,
                           CASE WHEN j.[type] = 5 THEN NULLIF(LTRIM(RTRIM(JSON_VALUE(j.[value], '$.header'))), '') END,
                           ISNULL(CASE WHEN j.[type] = 5 THEN NULLIF(LTRIM(RTRIM(JSON_VALUE(j.[value], '$.format'))), '') END,
                                  CASE WHEN @TYPE_CODE = 'DROPDOWN_PREDEFINED' THEN N'No Restriction' END),   -- its format is optional
                           ISNULL(CASE WHEN j.[type] = 5 THEN JSON_VALUE(j.[value], '$.min') END, N'0'),
                           ISNULL(CASE WHEN j.[type] = 5 THEN JSON_VALUE(j.[value], '$.max') END, N'4000')
                    FROM OPENJSON(@ATT_DATA_VALUES) j;

                SELECT @MSG = CASE
                    WHEN COUNT(*) = 0                                          THEN 'ATT_DATA_VALUES must hold at least one entry.'
                    WHEN COUNT(CASE WHEN IS_OBJECT = 0 THEN 1 END) > 0         THEN 'Every ATT_DATA_VALUES entry must be an object, for example {"value":"Values1"}.'
                    WHEN @TYPE_CODE = 'TEXTBOX' AND COUNT(*) <> 1              THEN 'A Text Box has exactly one ATT_DATA_VALUES entry: its format, min and max.'
                    WHEN @TYPE_CODE IN ('TEXTBOX', 'DROPDOWN_HEADER') AND COUNT(F) <> COUNT(*)
                                                                               THEN 'Every entry needs its format.'
                    WHEN @TYPE_CODE <> 'TEXTBOX' AND COUNT(V) <> COUNT(*)      THEN 'Every entry needs its value.'
                    WHEN @TYPE_CODE = 'DROPDOWN_HEADER' AND COUNT(H) <> COUNT(*) THEN 'Every entry needs its header.'
                    WHEN @TYPE_CODE <> 'TEXTBOX'
                     AND COUNT(*) <> COUNT(DISTINCT CASE WHEN @TYPE_CODE = 'DROPDOWN_HEADER' THEN CONCAT(H, N'||', V) ELSE V END)
                                                                               THEN 'ATT_DATA_VALUES contains the same value more than once.'
                    WHEN @TYPE_CODE IN ('TEXTBOX', 'DROPDOWN_PREDEFINED', 'DROPDOWN_HEADER')
                     AND COUNT(CASE WHEN MN NOT LIKE '%[^0-9]%' AND MX NOT LIKE '%[^0-9]%' AND TRY_CONVERT(INT, MN) <= TRY_CONVERT(INT, MX) THEN 1 END) <> COUNT(*)
                                                                               THEN 'min and max must be whole numbers, with min not above max.' END
                FROM @VALS;
                IF @MSG IS NOT NULL GOTO Failed;

                SELECT @DB_VALUES = '[' + STRING_AGG(CAST(CASE
                           WHEN @TYPE_CODE IN ('DROPDOWN', 'RADIO', 'CHECKBOX', 'DROPDOWN_OTHERS') THEN CONCAT(N'"', STRING_ESCAPE(V, 'json'), N'"')
                           ELSE CONCAT(N'{"value":"', CASE WHEN @TYPE_CODE <> 'TEXTBOX' THEN STRING_ESCAPE(V, 'json') END, N'"',
                                       CASE @TYPE_CODE WHEN 'TEXTBOX' THEN N',"header":""' WHEN 'DROPDOWN_HEADER' THEN CONCAT(N',"header":"', STRING_ESCAPE(H, 'json'), N'"') END,
                                       N',"format":"', STRING_ESCAPE(F, 'json'), N'","min":', TRY_CONVERT(INT, MN), N',"max":', TRY_CONVERT(INT, MX), N'}') END AS NVARCHAR(MAX)), N',')
                           WITHIN GROUP (ORDER BY K) + ']'
                FROM @VALS;
            END;
        END
        ELSE IF @ACTION IN ('GROUPING_INSERT', 'GROUPING_UPDATE')
        BEGIN
            SET @MSG = CASE
                WHEN @AHG_GROUP_NAME IS NULL          THEN 'Grouping Name is required.'
                WHEN LEN(@AHG_GROUP_NAME) > 50         THEN 'Grouping Name must not exceed 50 characters.'
                WHEN @AHG_TYPE IS NULL                 THEN 'Grouping Type is required.'
                WHEN @AHG_TYPE NOT IN ('A', 'H')       THEN 'Grouping Type must be A (Attribute) or H (Hierarchy).'
                WHEN @AHG_REC_POSITION IS NULL         THEN 'Row position is required.'
                WHEN @AHG_REC_POSITION < 1             THEN 'Row position must be 1 or higher.'
            END;
            IF @MSG IS NOT NULL GOTO Failed;
            -- a grouping is a master record of the tenant: the Group and Corporate sent (if any) are not stored
        END
        ELSE
        BEGIN
            -- Products: every ID must be an active product. Stored in master order, without repeats; ALL replaces the others.
            IF ',' + @ATM_PRODUCT + ',' LIKE '%,ALL,%' SET @ATM_PRODUCT = 'ALL';
            ELSE IF @ATM_PRODUCT IS NOT NULL
            BEGIN
                IF EXISTS (SELECT 1 FROM STRING_SPLIT(@ATM_PRODUCT, ',') s
                           WHERE s.value <> '' AND NOT EXISTS (SELECT 1 FROM dbo.T_M_PRODUCT WHERE PRD_ID = s.value AND PRD_IS_ACTIVE = 'Y' AND PRD_IS_DELETED = 0))
                BEGIN SET @MSG = 'Product is not in the product list.'; GOTO Failed; END;
                SELECT @PRODUCTS = STRING_AGG(RTRIM(PRD_ID), ',') WITHIN GROUP (ORDER BY PRD_RCODE) FROM dbo.T_M_PRODUCT
                WHERE PRD_ID IN (SELECT value FROM STRING_SPLIT(@ATM_PRODUCT, ','));
                -- every active product selected = ALL (the full list would not fit ATM_PRODUCT_IDS)
                IF (SELECT COUNT(*) FROM dbo.T_M_PRODUCT WHERE PRD_IS_ACTIVE = 'Y' AND PRD_IS_DELETED = 0)
                   = (SELECT COUNT(*) FROM dbo.T_M_PRODUCT WHERE PRD_IS_ACTIVE = 'Y' AND PRD_IS_DELETED = 0 AND PRD_ID IN (SELECT value FROM STRING_SPLIT(@ATM_PRODUCT, ',')))
                    SET @PRODUCTS = 'ALL';
                SET @ATM_PRODUCT = @PRODUCTS;
            END;

            -- Booking Types: one or several, separated by commas ('Accounting,Ticketing'); each must be in @LIST.
            -- Stored in list order, in the list's spelling, without repeats; ALL (or every type) is stored as ALL.
            IF @ATM_BOOKING_TYPE IS NOT NULL
            BEGIN
                IF EXISTS (SELECT 1 FROM STRING_SPLIT(@ATM_BOOKING_TYPE, ',') s
                           WHERE LTRIM(RTRIM(s.value)) <> ''
                             AND NOT EXISTS (SELECT 1 FROM @LIST WHERE KIND = 'BOOKING_TYPE' AND ID = LTRIM(RTRIM(s.value))))
                BEGIN SET @MSG = 'Booking Type is not in the list.'; GOTO Failed; END;
                IF EXISTS (SELECT 1 FROM STRING_SPLIT(@ATM_BOOKING_TYPE, ',') s WHERE LTRIM(RTRIM(s.value)) = 'ALL')
                   OR (SELECT COUNT(*) FROM @LIST WHERE KIND = 'BOOKING_TYPE' AND ID <> 'ALL')
                      = (SELECT COUNT(*) FROM @LIST WHERE KIND = 'BOOKING_TYPE' AND ID <> 'ALL'
                                                      AND ID IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@ATM_BOOKING_TYPE, ',')))
                    SET @ATM_BOOKING_TYPE = 'ALL';
                ELSE
                    SELECT @ATM_BOOKING_TYPE = STRING_AGG(l.ID, ',') WITHIN GROUP (ORDER BY l.SORT) FROM @LIST l
                    WHERE l.KIND = 'BOOKING_TYPE' AND l.ID IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@ATM_BOOKING_TYPE, ','));
            END;

            SET @MSG = CASE
                WHEN @ATM_GROUP_ID IS NULL             THEN 'Group Name is required.'
                WHEN LEN(@ATM_GROUP_ID) > 15           THEN 'Group ID must not exceed 15 characters.'
                WHEN @ATM_CLIENT_ID IS NULL AND @ATM_SCOPE IS NULL THEN 'Corporate is required.'
                WHEN LEN(@ATM_CLIENT_ID) > 15          THEN 'Corporate ID must not exceed 15 characters.'
                WHEN @ATM_DATA_ID IS NULL              THEN 'Attribute Name is required.'
                WHEN @ATM_ALLOW_APP_TYPE IS NULL       THEN 'App Type is required.'
                WHEN NOT EXISTS (SELECT 1 FROM @LIST WHERE KIND = 'APP_TYPE' AND ID = @ATM_ALLOW_APP_TYPE)
                                                       THEN 'App Type is not in the list.'
                WHEN @ATM_BOOKING_TYPE IS NULL         THEN 'Booking Type is required.'
                WHEN @ATM_PRODUCT IS NULL              THEN 'Select at least one Product.'
                WHEN LEN(@ATM_PRODUCT) > 50            THEN 'Too many Products for the column (50 characters). Use ALL.'
                WHEN @ATM_AIRPORT IS NULL              THEN 'Airport Type is required.'
                WHEN @ATM_AIRPORT NOT IN ('ALL', 'A', 'D', 'I')
                  OR (@ATM_AIRPORT IN ('D', 'I') AND NOT EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES WHERE LKP_CATEGORY = 'ROUTE_TYPE' AND LKP_CODE = @ATM_AIRPORT
                                                                 AND LKP_IS_ACTIVE = 'Y' AND LKP_IS_DELETED = 0))
                                                       THEN 'Airport Type must be ALL, D (Domestic) or I (International).'
                WHEN @ATM_MANDATORY NOT IN ('Y', 'N') OR @ATM_COMPLIANCE NOT IN ('Y', 'N') OR @ATM_POLICY NOT IN ('Y', 'N')
                  OR @ATM_PNRWISE NOT IN ('Y', 'N') OR @ATM_PAXWISE NOT IN ('Y', 'N')
                                                       THEN 'Mandatory, Non Compliance, Outside Policy, PNR Wise and Pax Wise must be Y or N.'
                WHEN @ATM_BILLABLE NOT IN ('Y|N', 'N|Y', 'Y|Y', 'N|N', '')
                                                       THEN 'Billable must be Y|N, N|Y, Y|Y or N|N (Billable|Non-Billable).'
                WHEN @ATM_CUST_INFO <> '' AND NOT EXISTS (SELECT 1 FROM @LIST WHERE KIND = 'CUSTOM_INFO' AND ID = @ATM_CUST_INFO)
                                                       THEN 'Custom Info is not in the list.'
                WHEN @ATM_RM_ELEMENT NOT IN ('', 'Y', 'N') THEN 'RM Element must be empty, Y or N.'
                WHEN @ATM_ORDER < 1                    THEN 'Row position must be 1 or higher.'
            END;
            IF @MSG IS NOT NULL GOTO Failed;

            -- stored in the spelling of the list
            SELECT @ATM_ALLOW_APP_TYPE = ID FROM @LIST WHERE KIND = 'APP_TYPE' AND ID = @ATM_ALLOW_APP_TYPE;
            IF @ATM_CLIENT_ID IS NOT NULL INSERT @CORPS (CORP_ID) VALUES (@ATM_CLIENT_ID);
        END;

        -- The group must be active, and every corporate must be active and belong to that group.
        DECLARE @GROUP_ID VARCHAR(30) = CASE WHEN @ACTION LIKE 'ATTRIBUTE%' THEN @ATT_GROUP_ID WHEN @ACTION LIKE 'GROUPING%' THEN @AHG_GROUP_ID ELSE @ATM_GROUP_ID END;

        IF @ACTION NOT LIKE 'GROUPING%' AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT_GROUP
                       WHERE CGR_ID = @GROUP_ID AND CGR_IS_DELETED = 0 AND CGR_IS_ACTIVE = 'Y' AND (@MASTER_TENANT_ID IS NULL OR CGR_TENANT_ID = @MASTER_TENANT_ID))
        BEGIN SET @MSG = 'The selected Group does not exist or is inactive.'; GOTO Failed; END;

        SELECT TOP (1) @BAD_CORP = c.CORP_ID FROM @CORPS c
        WHERE c.CORP_ID <> '' AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT k
                          WHERE k.CLI_ID = c.CORP_ID AND k.CLI_STATUS = 'A' AND k.CLI_IS_DELETED = 0 AND k.CLI_CLIENT_GROUP_ID = @GROUP_ID
                            AND (@MASTER_TENANT_ID IS NULL OR k.CLI_TENANT_ID = @MASTER_TENANT_ID))
        ORDER BY c.CORP_ID;
        IF @BAD_CORP IS NOT NULL
        BEGIN SET @MSG = 'Corporate ' + @BAD_CORP + ' does not exist, is not active or does not belong to the selected Group.'; GOTO Failed; END;

        -- ============================================================ INSERT / UPDATE: duplicate check, then the write

        IF @ACTION IN ('ATTRIBUTE_INSERT', 'ATTRIBUTE_UPDATE')
        BEGIN
            -- duplicate: same tenant + group + corporate + name among the records not deleted, other than the record itself; names compare without their spaces ("Job Width" = "JobWidth")
            SET @BAD_CORP = NULL;
            SELECT TOP (1) @BAD_CORP = ISNULL(a.ATT_CLIENT_ID, '')
            FROM @CORPS c
            JOIN dbo.T_M_ATTRIBUTE a
              ON a.ATT_CLIENT_GROUP_ID = @ATT_GROUP_ID AND ISNULL(a.ATT_CLIENT_ID, '') = c.CORP_ID AND REPLACE(a.ATT_NAME, ' ', '') = REPLACE(@ATT_DATA_NAME, ' ', '') AND a.ATT_IS_DELETED = 0
            WHERE a.ATT_TENANT_ID = @TENANT_ID
              AND (@ACTION = 'ATTRIBUTE_INSERT' OR a.ATT_RCODE <> @ATT_DATA_ID)
            ORDER BY a.ATT_CLIENT_ID;
            IF @BAD_CORP IS NOT NULL BEGIN SET @MSG = CASE WHEN @BAD_CORP = '' THEN 'Attribute already exists for this Group.' ELSE 'Attribute already exists for Corporate ' + @BAD_CORP + '.' END; GOTO Failed; END;

            -- The grouping is a master record of the tenant (one for every corporate): found by name among the Attribute groupings,
            -- or created once when there is none (the screens create it first, so this rarely does).
            IF @ATT_GROUPING_NAME IS NOT NULL
            BEGIN
                SET @CORP = NULL;
                SELECT TOP (1) @CORP = HAT_ID FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
                WHERE HAT_TENANT_ID = @TENANT_ID AND HAT_NAME = @ATT_GROUPING_NAME AND HAT_TYPE = 'A' AND HAT_IS_DELETED = 0
                ORDER BY CASE WHEN HAT_IS_ACTIVE = 'Y' THEN 0 ELSE 1 END, HAT_RCODE;

                IF @CORP IS NULL
                BEGIN
                    SELECT @NEWID = NULL, @TRIES = 0;
                    WHILE @NEWID IS NULL
                    BEGIN
                        SET @SEQ = NEXT VALUE FOR dbo.SEQ_CAG;
                        SET @NEWID = dbo.F_ROW_ID(@TENANT_ID, @SEQ);
                        SET @TRIES += 1;
                        IF @NEWID IS NULL OR @TRIES > 100000 OR EXISTS (SELECT 1 FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING WHERE HAT_ID = @NEWID)
                        BEGIN
                            IF @NEWID IS NULL OR @TRIES > 100000 BEGIN SET @MSG = 'No free Grouping code could be made.'; GOTO Failed; END;
                            SET @NEWID = NULL;
                        END;
                    END;

                    INSERT dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
                          (HAT_TENANT_ID, HAT_ID, HAT_NAME, HAT_TYPE, HAT_POSITION, HAT_IS_ACTIVE, HAT_CREATED_BY)
                    SELECT @TENANT_ID, @NEWID, @ATT_GROUPING_NAME, 'A', ISNULL(MAX(HAT_POSITION), 0) + 1, 'Y', @USER
                    FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
                    WHERE HAT_TENANT_ID = @TENANT_ID AND HAT_TYPE = 'A' AND HAT_IS_DELETED = 0;

                    SET @CORP = @NEWID;
                END;

                UPDATE @CORPS SET GROUPING_CID = @CORP;   -- the same master grouping for every corporate
            END;
        END
        ELSE IF @ACTION IN ('GROUPING_INSERT', 'GROUPING_UPDATE')
             AND EXISTS (SELECT 1 FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
                        WHERE HAT_NAME = @AHG_GROUP_NAME AND HAT_TYPE = @AHG_TYPE AND HAT_IS_DELETED = 0
                          AND HAT_TENANT_ID = @TENANT_ID
                          AND (@ACTION = 'GROUPING_INSERT' OR HAT_RCODE <> @AHG_NO))
        BEGIN SET @MSG = 'Grouping Name already exists.'; GOTO Failed; END;

        -- ---------------------------------------------------------------- MAPPING_INSERT / MAPPING_UPDATE
        IF @ACTION IN ('MAPPING_INSERT', 'MAPPING_UPDATE')
        BEGIN
            -- The attribute must be active and belong to this tenant, group and corporate.
            SELECT @CAT_ID = a.ATT_ID, @GROUPING_CID = a.ATT_ATTRIBUTE_GROUP_ID, @GROUPING = ISNULL(g.HAT_NAME, '')
            FROM dbo.T_M_ATTRIBUTE a
            LEFT JOIN dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING g ON g.HAT_ID = a.ATT_ATTRIBUTE_GROUP_ID
            WHERE a.ATT_RCODE = @ATM_DATA_ID AND a.ATT_IS_DELETED = 0 AND a.ATT_IS_ACTIVE = 'Y' AND a.ATT_CLIENT_GROUP_ID = @ATM_GROUP_ID
              AND (a.ATT_CLIENT_ID = @ATM_CLIENT_ID OR @ATM_SCOPE = 'GROUP' OR ISNULL(a.ATT_CLIENT_ID, '') = '') AND a.ATT_TENANT_ID = @TENANT_ID;   -- GROUP: any attribute of the group; a corporate: its own or a group attribute
            SET @MSG = CASE WHEN @CAT_ID IS NULL THEN 'The selected Attribute does not exist, is deleted or does not belong to this Group and Corporate.'
                            WHEN @GROUPING <> ISNULL(@ATM_GROUPING_NAME, @GROUPING) THEN 'The selected Attribute does not belong to the selected Grouping Name.' END;
            IF @MSG IS NOT NULL GOTO Failed;

            -- Its grouping must be an active Attribute grouping of the corporate. Not asked again while the attribute stays the same.
            IF @GROUPING <> '' AND (@OLD_DATA_ID IS NULL OR @OLD_DATA_ID <> @ATM_DATA_ID)
               AND NOT EXISTS (SELECT 1 FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
                               WHERE HAT_ID = @GROUPING_CID AND HAT_IS_DELETED = 0 AND HAT_IS_ACTIVE = 'Y' AND HAT_TYPE = 'A' AND HAT_TENANT_ID = @TENANT_ID)
            BEGIN SET @MSG = 'Grouping Name ' + LEFT(@GROUPING, 100) + ' is not an active Attribute grouping of this Corporate.'; GOTO Failed; END;

            -- duplicate: same tenant + group + corporate + attribute among the mappings not deleted (the table's unique index), other than the mapping itself
            IF EXISTS (SELECT 1 FROM dbo.T_M_ATTRIBUTE_MAPPING WITH (UPDLOCK, HOLDLOCK)   -- held to the insert: a double click cannot add a second row
                       WHERE ATM_CLIENT_GROUP_ID = @ATM_GROUP_ID AND ISNULL(ATM_CLIENT_ID, '') = ISNULL(@ATM_CLIENT_ID, '') AND ATM_IS_DELETED = 0
                         AND (ATM_ATTRIBUTE_ID = @CAT_ID   -- GROUP: one mapping per attribute name (an attribute has a row per corporate)
                              OR (@ATM_SCOPE = 'GROUP' AND EXISTS (SELECT 1 FROM dbo.T_M_ATTRIBUTE x JOIN dbo.T_M_ATTRIBUTE y ON y.ATT_ID = @CAT_ID
                                                                   WHERE x.ATT_ID = ATM_ATTRIBUTE_ID AND REPLACE(x.ATT_NAME, ' ', '') = REPLACE(y.ATT_NAME, ' ', ''))))
                         AND ATM_TENANT_ID = @TENANT_ID
                         AND (@ACTION = 'MAPPING_INSERT' OR ATM_RCODE <> @ATM_RCODE))
            BEGIN SET @MSG = 'This attribute is already mapped. Please select a different attribute.'; GOTO Failed; END;

            -- the stored codes: Airport Type D / I / A (All); Billable and Non-Billable Y (checked) / N each
            SELECT @AIRPORT_CODE = CASE WHEN @ATM_AIRPORT IN ('D', 'I') THEN @ATM_AIRPORT ELSE 'A' END,
                   @BILL_CODE    = CASE WHEN LEFT(@ATM_BILLABLE, 2) = 'Y|' THEN 'Y' ELSE 'N' END,
                   @NONBILL_CODE = CASE WHEN RIGHT(@ATM_BILLABLE, 2) = '|Y' THEN 'Y' ELSE 'N' END;

            IF @ACTION = 'MAPPING_INSERT'
            BEGIN
                IF @ATM_ORDER IS NULL
                    SELECT @ATM_ORDER = ISNULL(MAX(ATM_DISPLAY_ORDER), 0) + 1 FROM dbo.T_M_ATTRIBUTE_MAPPING
                    WHERE ATM_CLIENT_GROUP_ID = @ATM_GROUP_ID AND ISNULL(ATM_CLIENT_ID, '') = ISNULL(@ATM_CLIENT_ID, '') AND ATM_IS_DELETED = 0 AND ATM_TENANT_ID = @TENANT_ID;

                INSERT dbo.T_M_ATTRIBUTE_MAPPING
                      (ATM_TENANT_ID, ATM_CLIENT_GROUP_ID, ATM_CLIENT_ID, ATM_ATTRIBUTE_ID, ATM_ATTRIBUTE_GROUP_ID, ATM_PRODUCT_IDS, ATM_APP_TYPES, ATM_BOOKING_TYPES,
                       ATM_IS_MANDATORY, ATM_IS_COMPLIANCE, ATM_IS_POLICY, ATM_IS_PNR_WISE, ATM_IS_PAX_WISE, ATM_AIRPORT_TYPE, ATM_IS_CUSTOMER_INFO, ATM_IS_RM_ELEMENT,
                       ATM_BILLABLE, ATM_NON_BILLABLE, ATM_DISPLAY_ORDER, ATM_HEADER, ATM_HEADER_ORDER, ATM_IS_ACTIVE, ATM_CREATED_BY)
                OUTPUT INSERTED.ATM_RCODE INTO @NEW (RECORD_ID)
                VALUES (@TENANT_ID, @ATM_GROUP_ID, @ATM_CLIENT_ID, @CAT_ID, @GROUPING_CID, @ATM_PRODUCT, @ATM_ALLOW_APP_TYPE, @ATM_BOOKING_TYPE,
                        @ATM_MANDATORY, @ATM_COMPLIANCE, @ATM_POLICY, @ATM_PNRWISE, @ATM_PAXWISE, @AIRPORT_CODE,
                        CASE WHEN @ATM_CUST_INFO = '' THEN 'N' ELSE @ATM_CUST_INFO END, CASE WHEN @ATM_RM_ELEMENT = 'Y' THEN 'Y' ELSE 'N' END,
                        @BILL_CODE, @NONBILL_CODE, @ATM_ORDER, NULL, NULL, 'Y', @USER);

                IF @OWN_TRAN = 1 COMMIT TRANSACTION;
                SELECT 1 AS STATUS, 'Mapping saved successfully' AS MESSAGE, RECORD_ID FROM @NEW;
                RETURN;
            END;

            -- ID, tenant and created fields are kept; the row position too, unless a new one is sent
            UPDATE dbo.T_M_ATTRIBUTE_MAPPING
            SET ATM_CLIENT_GROUP_ID = @ATM_GROUP_ID, ATM_CLIENT_ID = @ATM_CLIENT_ID, ATM_ATTRIBUTE_ID = @CAT_ID, ATM_ATTRIBUTE_GROUP_ID = @GROUPING_CID,
                ATM_APP_TYPES = @ATM_ALLOW_APP_TYPE, ATM_BOOKING_TYPES = @ATM_BOOKING_TYPE, ATM_PRODUCT_IDS = @ATM_PRODUCT,
                ATM_AIRPORT_TYPE = @AIRPORT_CODE,
                ATM_IS_MANDATORY = @ATM_MANDATORY, ATM_IS_COMPLIANCE = @ATM_COMPLIANCE, ATM_IS_POLICY = @ATM_POLICY, ATM_IS_PNR_WISE = @ATM_PNRWISE,
                ATM_IS_PAX_WISE = @ATM_PAXWISE, ATM_BILLABLE = @BILL_CODE, ATM_NON_BILLABLE = @NONBILL_CODE, ATM_IS_CUSTOMER_INFO = CASE WHEN @ATM_CUST_INFO = '' THEN 'N' ELSE @ATM_CUST_INFO END,
                ATM_IS_RM_ELEMENT = CASE WHEN @ATM_RM_ELEMENT = 'Y' THEN 'Y' ELSE 'N' END,
                ATM_DISPLAY_ORDER = ISNULL(@ATM_ORDER, ATM_DISPLAY_ORDER), ATM_UPDATED_BY = @USER, ATM_UPDATED_DATE = @NOW
            WHERE ATM_RCODE = @ATM_RCODE AND ATM_IS_DELETED = 0;

            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Mapping updated successfully' AS MESSAGE, @ATM_RCODE AS RECORD_ID;
            RETURN;
        END;

        -- ---------------------------------------------------------------- ATTRIBUTE_INSERT: one row per corporate
        IF @ACTION = 'ATTRIBUTE_INSERT'
        BEGIN
            -- ATT_ID: the table's sequence, skipping the codes that exist (the sequence may be behind rows made by other tools)
            WHILE 1 = 1
            BEGIN
                SET @CORP = NULL;
                SELECT TOP (1) @CORP = CORP_ID FROM @CORPS WHERE ATT_ID IS NULL ORDER BY CORP_ID;
                IF @CORP IS NULL BREAK;

                SELECT @NEWID = NULL, @TRIES = 0;
                WHILE @NEWID IS NULL
                BEGIN
                    SET @SEQ = NEXT VALUE FOR dbo.SEQ_CAT;
                    SET @NEWID = dbo.F_ROW_ID(@TENANT_ID, @SEQ);
                    SET @TRIES += 1;
                    IF @NEWID IS NULL OR @TRIES > 100000 OR EXISTS (SELECT 1 FROM dbo.T_M_ATTRIBUTE WHERE ATT_ID = @NEWID)
                    BEGIN
                        IF @NEWID IS NULL OR @TRIES > 100000 BEGIN SET @MSG = 'No free Attribute code could be made.'; GOTO Failed; END;
                        SET @NEWID = NULL;
                    END;
                END;
                UPDATE @CORPS SET ATT_ID = @NEWID WHERE CORP_ID = @CORP;
            END;

            INSERT dbo.T_M_ATTRIBUTE
                  (ATT_TENANT_ID, ATT_ID, ATT_CLIENT_GROUP_ID, ATT_CLIENT_ID, ATT_NAME, ATT_DATA_TYPE, ATT_VALUES,
                   ATT_ATTRIBUTE_GROUP_ID, ATT_IS_ACTIVE, ATT_CREATED_BY)
            OUTPUT INSERTED.ATT_RCODE INTO @NEW (RECORD_ID)
            SELECT @TENANT_ID, c.ATT_ID, @ATT_GROUP_ID, NULLIF(c.CORP_ID, ''), @ATT_DATA_NAME, @TYPE_CODE, @DB_VALUES, c.GROUPING_CID, 'Y', @USER
            FROM @CORPS c ORDER BY c.CORP_ID;

            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Attribute inserted successfully' AS MESSAGE, RECORD_ID FROM @NEW ORDER BY RECORD_ID;
            RETURN;
        END;

        -- ---------------------------------------------------------------- ATTRIBUTE_UPDATE: ID, tenant and created fields are kept
        IF @ACTION = 'ATTRIBUTE_UPDATE'
        BEGIN
            UPDATE dbo.T_M_ATTRIBUTE
            SET ATT_NAME = @ATT_DATA_NAME, ATT_CLIENT_ID = (SELECT NULLIF(CORP_ID, '') FROM @CORPS), ATT_CLIENT_GROUP_ID = @ATT_GROUP_ID,
                ATT_ATTRIBUTE_GROUP_ID = (SELECT GROUPING_CID FROM @CORPS), ATT_DATA_TYPE = @TYPE_CODE, ATT_VALUES = @DB_VALUES,
                ATT_UPDATED_BY = @USER, ATT_UPDATED_DATE = @NOW
            WHERE ATT_RCODE = @ATT_DATA_ID AND ATT_IS_DELETED = 0;
            SET @ROWS = @@ROWCOUNT;
            IF @ROWS = 0 BEGIN SET @MSG = 'Attribute is already deleted.'; GOTO Failed; END;   -- deleted by someone else meanwhile

            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Attribute updated successfully' AS MESSAGE, @ATT_DATA_ID AS RECORD_ID;
            RETURN;
        END;

        -- ---------------------------------------------------------------- GROUPING_INSERT
        IF @ACTION = 'GROUPING_INSERT'
        BEGIN
            SELECT @NEWID = NULL, @TRIES = 0;
            WHILE @NEWID IS NULL
            BEGIN
                SET @SEQ = NEXT VALUE FOR dbo.SEQ_CAG;
                SET @NEWID = dbo.F_ROW_ID(@TENANT_ID, @SEQ);
                SET @TRIES += 1;
                IF @NEWID IS NULL OR @TRIES > 100000 OR EXISTS (SELECT 1 FROM dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING WHERE HAT_ID = @NEWID)
                BEGIN
                    IF @NEWID IS NULL OR @TRIES > 100000 BEGIN SET @MSG = 'No free Grouping code could be made.'; GOTO Failed; END;
                    SET @NEWID = NULL;
                END;
            END;

            INSERT dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
                  (HAT_TENANT_ID, HAT_ID, HAT_NAME, HAT_TYPE, HAT_POSITION, HAT_IS_ACTIVE, HAT_CREATED_BY)
            OUTPUT INSERTED.HAT_RCODE INTO @NEW (RECORD_ID)
            VALUES (@TENANT_ID, @NEWID, @AHG_GROUP_NAME, @AHG_TYPE, @AHG_REC_POSITION, 'Y', @USER);

            IF @OWN_TRAN = 1 COMMIT TRANSACTION;
            SELECT 1 AS STATUS, 'Grouping inserted successfully' AS MESSAGE, RECORD_ID FROM @NEW;
            RETURN;
        END;

        -- ---------------------------------------------------------------- GROUPING_UPDATE: ID, tenant and created fields are kept
        UPDATE dbo.T_M_HIERARCHY_ATTRIBUTE_GROUPING
        SET HAT_NAME = @AHG_GROUP_NAME, HAT_TYPE = @AHG_TYPE, HAT_POSITION = @AHG_REC_POSITION,
            HAT_UPDATED_BY = @USER, HAT_UPDATED_DATE = @NOW
        WHERE HAT_RCODE = @AHG_NO AND HAT_IS_DELETED = 0;
        SET @ROWS = @@ROWCOUNT;
        IF @ROWS = 0 BEGIN SET @MSG = 'Grouping is already deleted.'; GOTO Failed; END;

        IF @OWN_TRAN = 1 COMMIT TRANSACTION;
        SELECT 1 AS STATUS, 'Grouping updated successfully' AS MESSAGE, @AHG_NO AS RECORD_ID;
        RETURN;

        -- ================================================================ a rule was broken: nothing was written
        Failed:
        IF @OWN_TRAN = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT 0 AS STATUS, @MSG AS MESSAGE, CAST(NULL AS INT) AS RECORD_ID;
    END TRY
    BEGIN CATCH
        -- Inside a caller's own transaction the error is passed on: only the caller may roll that back.
        IF @OWN_TRAN = 0 THROW;
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;

        SELECT 0 AS STATUS,
               CASE WHEN ERROR_NUMBER() IN (2601, 2627)
                        THEN CASE WHEN @ACTION LIKE 'ATTRIBUTE%' THEN 'Attribute already exists.'
                                  WHEN @ACTION LIKE 'MAPPING%' THEN 'This attribute is already mapped. Please select a different attribute.'
                                  ELSE 'Grouping Name already exists.' END
                    WHEN ERROR_NUMBER() IN (1205, 1222) THEN 'The server is busy. Nothing was saved. Please try again.'
                    ELSE CONCAT('Nothing was saved. Error ', ERROR_NUMBER(), ', line ', ERROR_LINE(), ': ', LEFT(ERROR_MESSAGE(), 400)) END AS MESSAGE,
               CAST(NULL AS INT) AS RECORD_ID;
    END CATCH
END

GO
-- check: should say 'new procedure'
SELECT CASE WHEN m.definition LIKE '%Booking Types: one or several%' THEN 'new procedure' ELSE 'OLD procedure' END AS state, o.modify_date
FROM sys.sql_modules m JOIN sys.objects o ON o.object_id = m.object_id WHERE m.object_id = OBJECT_ID('dbo.usp_RP_ManageAttributes');
GO