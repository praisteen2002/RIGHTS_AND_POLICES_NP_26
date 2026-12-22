/* =====================================================================================================
   T_M_CORPORATE_RIGHTS_V2 - seed every right ON, plus policies and approvers        (SQL Server 2016 SP1+)
   -----------------------------------------------------------------------------------------------------
   Run after T_M_CORPORATE_RIGHTS_V2.sql (and T_M_CORPORATE_RIGHTS_V2_Procedures.sql).
   Run the whole file in one SSMS window: the sections share #temp tables.

   What it does
     1. dbo.T_M_RIGHTS_MODULE_V2       the module catalogue, keyed by CPR_PRODUCT_ID + CPR_MODULE_ID, with the value
                                       to write. Generated from the app's catalogue (Models/Catalog.cs):
                                       18 rights modules (one per left-menu item of the General Rights screen),
                                       17 policy rules, 1 approver module.
     2. Rights      every right ON for every group in #SeedGroups (group default rows).

   RIGHTS: ONE MODULE PER LEFT-MENU ITEM, ALL ITS RIGHTS IN ONE JSON
       CPR_PRODUCT_ID  CPR_MODULE_ID                 menu on the screen
       COMMON          PAYMENT_MODE_CONFIGURATION    General Rights > Payment mode configuration
       COMMON          BOOKING_ACTIONS               General Rights > Booking actions
       COMMON          TRIP, APPROVER_OPTION, NOTIFICATIONS_ALERTS, GST_BILLING, BRANDING_DOCUMENTS,
                       INTEGRATIONS_REPORTS, LOGIN_SECURITY
       AIR             DOMESTIC_FLIGHT, INTERNATIONAL_FLIGHT
       HOTEL           DOMESTIC_HOTEL, INTERNATIONAL_HOTEL
       CAR / BUS / TRAIN / INSURANCE    DOMESTIC_CAR, DOMESTIC_BUS, DOMESTIC_TRAIN, DOMESTIC_INSURANCE
       VISA            INTERNATIONAL_VISA

     CPR_RIGHTS_VALUE = one key per right, by its screen name:
       {"Allow Cancellation":"Y","Allow Reschedule":"Y","Accept Fare Rule":"N", ...}
     A right with settings holds them in an object, "Enabled" being its switch:
       {"Bypass Approval Close to Departure":{"Enabled":"Y","When departure is within":12}, ...}
     Read one right:   JSON_VALUE(CPR_RIGHTS_VALUE, '$."Allow Cancellation"')
                       JSON_VALUE(CPR_RIGHTS_VALUE, '$."Bypass Approval Close to Departure".Enabled')
     Change one right: JSON_MODIFY(CPR_RIGHTS_VALUE, '$."Accept Fare Rule"', 'N')
     A corporate / hierarchy / employee row for a module holds the whole menu's JSON and replaces the
     group's for that menu (other menus are still inherited).
     3. Policies    optional: every policy rule ON with its default settings (off unless you switch it on).
     4. Approvers   the set-ups you put in #SeedApprovers, checked first, for hierarchies or employees.
     5. Checks and ready-made SELECTs.

   Why group rows only (and not one row per corporate / level / employee)
     No row = inherited: Employee > Hierarchy > Corporate > Group. Writing ON at the group is enough for every
     corporate, hierarchy and employee under it, and keeps the table small:
         rights rows per group = 18,   so 8,000 groups = 144,000 rows   (one clustered-index seek per tab load)
         copying them to every corporate as well would multiply that by the corporates per group, for no gain.
     Corporate rows can still be written (@CorporateRows = 1) if you really need them.

   Safe to run again
     * The catalogue is MERGEd: new modules are added, changed names / defaults are updated, modules no longer
       listed (e.g. the earlier one-row-per-right AIR_SEARCH, TRF_AIR...) are retired (MOD_IS_ACTIVE = 0).
       Rows saved under those old module ids are not touched; section 5 has a DELETE for them.
     * A right already set for a group is left as it is (unless @Overwrite = 1), so no duplicates and no
       lost choices. The primary key makes duplicates impossible anyway.
     * Big runs are cut into batches of @BatchSize groups, one transaction each.

   Adding a right or module later: add one row to section 1 (or INSERT dbo.T_M_RIGHTS_MODULE_V2) and run
   section 2 again; only the new module is inserted. Retire one with MOD_IS_ACTIVE = 0.

   CPR_RIGHTS_VALUE:  'N' = OFF,  'Y' = ON,  '{...}' = ON with these settings (as in T_M_CORPORATE_RIGHTS_V2.sql)
   ===================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;          -- any error rolls the open batch back (stays on for the whole window)
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================================================
   0. SETTINGS AND SOURCE LISTS  -  edit this part
   ===================================================================================================== */
IF OBJECT_ID('tempdb..#SeedOptions')    IS NOT NULL DROP TABLE #SeedOptions;
IF OBJECT_ID('tempdb..#SeedGroups')     IS NOT NULL DROP TABLE #SeedGroups;
IF OBJECT_ID('tempdb..#SeedCorporates') IS NOT NULL DROP TABLE #SeedCorporates;
IF OBJECT_ID('tempdb..#SeedApprovers')  IS NOT NULL DROP TABLE #SeedApprovers;

CREATE TABLE #SeedOptions
(
    UserId        VARCHAR(50) NOT NULL,
    SeedRights    BIT NOT NULL,   -- 1 = write every right ON for the groups
    SeedPolicies  BIT NOT NULL,   -- 1 = also write every policy rule ON (see section 3 before you do)
    CorporateRows BIT NOT NULL,   -- 1 = also write the rights ON for every corporate in #SeedCorporates
    Overwrite     BIT NOT NULL,   -- 1 = turn ON rights that are already saved OFF / with other settings
    BatchSize     INT NOT NULL    -- groups (or corporates) per transaction
);
INSERT #SeedOptions VALUES ('admin', 1, 0, 0, 0, 500);

-- Groups to seed. EDIT: fill it from your group master, e.g.
--   INSERT #SeedGroups (GROUP_ID) SELECT DISTINCT <GROUP_ID column> FROM dbo.<group master table> WHERE <active>;
CREATE TABLE #SeedGroups (GROUP_ID VARCHAR(20) NOT NULL PRIMARY KEY);
INSERT #SeedGroups (GROUP_ID) VALUES ('GRP001');

-- Corporates (only used when CorporateRows = 1). EDIT the same way from your corporate master.
CREATE TABLE #SeedCorporates
(
    GROUP_ID  VARCHAR(20) NOT NULL,
    BRANCH_ID VARCHAR(20) NULL,
    CLIENT_ID VARCHAR(20) NOT NULL,
    PRIMARY KEY (GROUP_ID, CLIENT_ID)
);
-- INSERT #SeedCorporates (GROUP_ID, BRANCH_ID, CLIENT_ID) VALUES ('GRP001', 'BNH001', 'RCMAA1100049');

-- Approver set-ups (section 4). One row per hierarchy choice OR specific employee.
CREATE TABLE #SeedApprovers
(
    RowNo      INT IDENTITY PRIMARY KEY,
    GROUP_ID   VARCHAR(20)    NOT NULL,
    BRANCH_ID  VARCHAR(20)    NULL,
    CLIENT_ID  VARCHAR(20)    NOT NULL,
    LEVELS     VARCHAR(400)   NOT NULL DEFAULT (''),     -- hierarchy: '30564,0,0,0'
    LEVEL_TEXT NVARCHAR(1000) NULL,                      -- 'Location|Bangalore,Department|All,Job band|All,Cost center|All,'
    EMP_ID     VARCHAR(20)    NOT NULL DEFAULT (''),     -- specific employee: 'U001923'
    EMP_MAILID NVARCHAR(256)  NULL,
    SETUP_JSON NVARCHAR(MAX)  NOT NULL
);
/* Example (remove the comment marks to use it). SETUP_JSON is the screen's set-up:
     productWise  false = one group for every product;  true = groups with their own products and book type
     products     approver product codes (only when productWise):
                    Airline           AIRD, AIRI, ANCI, RES
                    Other products    BUSD, INSD, TRND, CARD, VISAD, FOREXD, OFFH
                    Corporate rates   GCRD, CHOD, CGHD, CSAD  (domestic)   GCRI, CHOI, CGHI, CSAI  (international)
                    Riya rates        ONLINED, GRRD, GRED, RHOD, RGHD, RSAD  /  ONLINEI, GRRI, GREI, RHOI, RGHI, RSAI
     bookType     T = Self booking, D = Travel desk, C = Travel co-ordinator  (required when productWise)
     approvers    1 to 6, in order. type Approval | Intimation; serial true = approves after the one before
                  (never for an Intimation); policies: OP, WP, CF, NC, EA, CS; behalfOf optional (an employee id)

INSERT #SeedApprovers (GROUP_ID, BRANCH_ID, CLIENT_ID, LEVELS, LEVEL_TEXT, EMP_ID, EMP_MAILID, SETUP_JSON) VALUES
    ('GRP001', 'BNH001', 'RCMAA1100049', '30564,0,0,0', N'Location|Bangalore,Department|All,Job band|All,Cost center|All,', '', NULL,
     N'{"productWise":true,"groups":[
          {"products":["AIRD","AIRI"],"bookType":"T","approvers":[
              {"empId":"U001923","serial":false,"type":"Approval","policies":["OP","WP","CF","NC","EA","CS"]},
              {"empId":"U001924","serial":true, "type":"Approval","policies":["OP","EA"]}]},
          {"products":["CHOD","CHOI"],"bookType":"D","approvers":[
              {"empId":"U001925","serial":false,"type":"Intimation","policies":["OP"]}]}]}'),
    ('GRP001', 'BNH001', 'RCMAA1100049', '', NULL, 'U001930', N'employee@example.com',
     N'{"productWise":false,"groups":[{"products":[],"bookType":null,"approvers":[
              {"empId":"U001923","serial":false,"type":"Approval","policies":["OP","WP"]}]}]}');
*/
GO

/* =====================================================================================================
   1. MODULE CATALOGUE  -  dbo.T_M_RIGHTS_MODULE_V2
   ===================================================================================================== */
IF OBJECT_ID(N'dbo.T_M_RIGHTS_MODULE_V2', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_RIGHTS_MODULE_V2
    (
        MOD_PRODUCT_ID     VARCHAR(30)    NOT NULL,      -- = CPR_PRODUCT_ID: COMMON, AIR, HOTEL..., POLICY, APPROVER
        MOD_MODULE_ID      VARCHAR(100)   NOT NULL,      -- = CPR_MODULE_ID:  BOOKING_ACTIONS, DOMESTIC_FLIGHT, POLICY_BASED_ON_AMOUNT...
        MOD_KIND           VARCHAR(10)    NOT NULL,      -- RIGHT | POLICY | APPROVER
        MOD_NAME           NVARCHAR(200)  NOT NULL,      -- the left-menu item: Booking actions, Domestic Flight...
        MOD_CATEGORY       NVARCHAR(100)  NULL,          -- the product tab: General Rights, Air, Hotel...
        MOD_SCOPES         VARCHAR(10)    NOT NULL,      -- where it can be set: G,C = group / corporate only;
                                                         -- G,C,L,E = down to hierarchy and employee; L,E = approvers
        MOD_APP_KEY        VARCHAR(100)   NOT NULL,      -- the app's name for it (menu label / policy key)
        MOD_APP_DEFAULT_ON BIT            NOT NULL,      -- the app's default switch (for reference)
        MOD_ON_VALUE       NVARCHAR(MAX)  NULL,          -- CPR_RIGHTS_VALUE to seed: {"Allow Cancellation":"Y",...}
        MOD_SORT           INT            NOT NULL,
        MOD_IS_ACTIVE      BIT            NOT NULL CONSTRAINT DF_MOD_V2_ACTIVE  DEFAULT (1),
        MOD_CREATED_BY     VARCHAR(50)    NOT NULL,
        MOD_CREATED_DATE   DATETIME       NOT NULL CONSTRAINT DF_MOD_V2_CREATED DEFAULT (GETDATE()),
        MOD_UPDATED_BY     VARCHAR(50)    NULL,
        MOD_UPDATED_DATE   DATETIME       NULL,

        CONSTRAINT PK_T_M_RIGHTS_MODULE_V2 PRIMARY KEY CLUSTERED (MOD_PRODUCT_ID, MOD_MODULE_ID),
        CONSTRAINT CK_MOD_V2_KIND     CHECK (MOD_KIND IN ('RIGHT', 'POLICY', 'APPROVER')),
        CONSTRAINT CK_MOD_V2_SCOPES   CHECK (MOD_SCOPES IN ('G,C', 'G,C,L,E', 'L,E')),
        CONSTRAINT CK_MOD_V2_CODES    CHECK (MOD_PRODUCT_ID LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                                         AND MOD_PRODUCT_ID NOT LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN
                                         AND MOD_MODULE_ID  LIKE '[A-Z]%' COLLATE Latin1_General_BIN
                                         AND MOD_MODULE_ID  NOT LIKE '%[^A-Z0-9_]%' COLLATE Latin1_General_BIN),
        CONSTRAINT CK_MOD_V2_ON_VALUE CHECK (MOD_ON_VALUE IS NULL
                                          OR MOD_ON_VALUE COLLATE Latin1_General_BIN = N'Y'
                                          OR (ISJSON(MOD_ON_VALUE) = 1 AND LEFT(LTRIM(MOD_ON_VALUE), 1) IN (N'{', N'[')))
    );
    CREATE UNIQUE INDEX UX_MOD_V2_KIND ON dbo.T_M_RIGHTS_MODULE_V2 (MOD_KIND, MOD_PRODUCT_ID, MOD_MODULE_ID) INCLUDE (MOD_IS_ACTIVE);
END
GO

DECLARE @User VARCHAR(50) = (SELECT UserId FROM #SeedOptions);
DECLARE @Changes TABLE (Act NVARCHAR(10));

MERGE dbo.T_M_RIGHTS_MODULE_V2 AS t
USING (VALUES
    ('COMMON', 'PAYMENT_MODE_CONFIGURATION', 'RIGHT', N'Payment mode configuration', N'General Rights', 'G,C,L,E', N'Payment mode configuration', 1, N'{"Payment Mode Configuration":{"Enabled":"Y","Allowed cards":["Corporate card","Personal card"],"Payment authentication type":"Without OTP","Airline - Business trip":{"modes":["Topup"],"cards":[],"passThrough":"Pay at hotel"},"Airline - Personal trip":{"modes":[],"cards":[],"passThrough":"Pay at hotel"},"Accommodation - Business trip":{"modes":["Topup"],"cards":[],"passThrough":"Pay at hotel"},"Accommodation - Personal trip":{"modes":[],"cards":[],"passThrough":"Pay at hotel"},"Bus - Business trip":{"modes":["Non-UATP"],"cards":[],"passThrough":"Pay at hotel"},"Bus - Personal trip":{"modes":[],"cards":[],"passThrough":"Pay at hotel"},"Train - Business trip":{"modes":["Topup"],"cards":[],"passThrough":"Pay at hotel"},"Train - Personal trip":{"modes":[],"cards":[],"passThrough":"Pay at hotel"},"Insurance - Business trip":{"modes":["Non-UATP"],"cards":[],"passThrough":"Pay at hotel"},"Insurance - Personal trip":{"modes":[],"cards":[],"passThrough":"Pay at hotel"},"Car - Business trip":{"modes":["Non-UATP"],"cards":[],"passThrough":"Pay at hotel"},"Car - Personal trip":{"modes":[],"cards":[],"passThrough":"Pay at hotel"}}}', 1),
    ('COMMON', 'BOOKING_ACTIONS', 'RIGHT', N'Booking actions', N'General Rights', 'G,C,L,E', N'Booking actions', 1, N'{"Allow Cancellation":"Y","Allow Reschedule":"Y","Allow Ticketing":"Y","Accept Fare Rule":"Y","Assign Delegates":"Y","Access Delegates":"Y","Invoice / Credit Note":"Y","Colleague / Family":"Y","Allow ByPass (SBT)":"Y","Past Trip Alert":"Y","Display Visa Information":"Y"}', 2),
    ('COMMON', 'TRIP', 'RIGHT', N'Trip', N'General Rights', 'G,C', N'Trip', 1, N'{"Close Trip (Indesk)":"Y","Allow Feedback":"Y","Change Cost Center Approval":"Y","Auto Email Approval":"Y","E-Mail Book Option":"Y","Booking Remarks Mandatory":"Y","Billable / Non-Billable":"Y","Trip Expenses":"Y"}', 3),
    ('COMMON', 'APPROVER_OPTION', 'RIGHT', N'Approver Option', N'General Rights', 'G,C,L,E', N'Approver Option', 1, N'{"Approve and Book":"Y","Bypass Approval Close to Departure":{"Enabled":"Y","When departure is within":12},"Pre-Approval Issuance":{"Enabled":"Y","When departure is within":24,"Hide the PNR until the trip is approved":"Y"},"Re-route When the Cost Center Changes":"Y"}', 4),
    ('COMMON', 'NOTIFICATIONS_ALERTS', 'RIGHT', N'Notifications & alerts', N'General Rights', 'G,C', N'Notifications & alerts', 1, N'{"SMS Notification (Trip)":"Y","Email Notification (Trip)":"Y","Disaster Alert":"Y","Low Balance Alert":"Y","WAAS (WhatsApp)":"Y","Email Alerts and Reminder":"Y","Invoice and Credit Note Trigger":"Y","Restrict Attributes on Email":"Y"}', 5),
    ('COMMON', 'GST_BILLING', 'RIGHT', N'GST & billing', N'General Rights', 'G,C', N'GST & billing', 1, N'{"GST Non Mandatory":"Y","GST Auto Pick Up (Indesk)":"Y","RM Element Non-Mandatory (Billing API)":"Y","Block Balance Check":"Y"}', 6),
    ('COMMON', 'BRANDING_DOCUMENTS', 'RIGHT', N'Branding & documents', N'General Rights', 'G,C', N'Branding & documents', 1, N'{"Theme":"Y","Availability Theme":"Y","Display Corporate Logo":"Y","Display Corporate Name":"Y","Display Commission":"Y","Booking Disclaimer / Terms and Conditions":"Y"}', 7),
    ('COMMON', 'INTEGRATIONS_REPORTS', 'RIGHT', N'Integrations & reports', N'General Rights', 'G,C', N'Integrations & reports', 1, N'{"Push Booking Feed":"Y","Reverse Data Push (Happay)":"Y","Data Push WelExpense":"Y","GDS Profile Creation":"Y","Adoc Link Status (Reports)":"Y"}', 8),
    ('COMMON', 'LOGIN_SECURITY', 'RIGHT', N'Login & security', N'General Rights', 'G,C', N'Login & security', 1, N'{"Update Profile (First Login)":"Y","Change Password (First Login)":"Y","Accept Terms & Conditions (First Login)":"Y","SSO Login":"Y"}', 9),
    ('AIR', 'DOMESTIC_FLIGHT', 'RIGHT', N'Domestic Flight', N'Air', 'G,C,L,E', N'Domestic Flight', 1, N'{"Airline in Travel Request Form":{"Enabled":"Y","Domestic requests":"Y","Domestic approval":"Without approver","Domestic cabin type":["Economy","Premium Economy","Business"]},"Airline search":{"Enabled":"Y","Allow airline filter":"Y","Allow multicity":"Y","All airlines":"Y","Airlines":"Include","Airline codes":[]},"All-Fare Types":{"Enabled":"Y","Apply to":"All airlines","Fare types":["Normal","Corporate","Special","E-Coupon","Retail","Flat","SME","SME Corporate","SME Retail","Adjacent Seat","Super 6E"],"Sub fare type":["Refundable","Non-Refundable","Hand Baggage (Zero Baggage)"],"Airline wise fare type (exclude)":[]},"Business trip SSR":{"Enabled":"Y","SSR":["Baggage","Meals","Seat Map","Other SSR"],"Chargeable SSR":["Baggage","Meals","Seat Map","Other SSR"]},"Personal trip SSR":{"Enabled":"Y","SSR":["Baggage","Meals","Seat Map","Other SSR"],"Chargeable SSR":["Baggage","Meals","Seat Map","Other SSR"]},"Departure time filter":{"Enabled":"Y","Time slots":["00 - 02","02 - 04","04 - 06","06 - 08","08 - 10","10 - 12","12 - 14","14 - 16","16 - 18","18 - 20","20 - 22","22 - 24"]},"Departure time filter (based on user input)":{"Enabled":"Y","\u00b1 hours":"--Select--"},"Fare display order":{"Enabled":"Y","Show first":"Corporate"},"Allow Rebook":{"Enabled":"Y","App type":"--Select--","Based on":"--Select--","Traveller limit":null,"Approver limit":null},"Layover time":{"Enabled":"Y","Hours":"--","Minutes":"--"},"Stop over":{"Enabled":"Y","Allowed":"2+","Default display":["Non Stop","1","2","2+"]},"Airline communication":{"Enabled":"Y","Email id":"","Allow edit while booking":"N","Mobile no.":"","Allow edit while booking (mobileEditable)":"N"},"Itinerary template":{"Enabled":"Y","Template":"Default","With CO2":"N"},"Allow guest booking":{"Enabled":"Y","Level":"Booking level"},"Airline availability restriction":{"Enabled":"Y","Restriction":"All"},"Zero Baggage Alert":"Y","Non-refundable Fare Alert":"Y","Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Sector Wise GST":"Y","Airline Ticket Copy":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Personal Booking (Exclude Fares)":"Y","Book Different Flight (Indesk)":"Y","Product Wise Configuration":"Y","Verify Passport Details":"Y","Choose Suggested Flight":"Y","Block Suggested Flight":"Y","Suggested Flights (Ticketing & Accounting)":"Y","Carbon Emission":"Y","Auto Select Seat":"Y","Auto Save FFN / Hotel Membership":"Y"}', 10),
    ('AIR', 'INTERNATIONAL_FLIGHT', 'RIGHT', N'International Flight', N'Air', 'G,C,L,E', N'International Flight', 1, N'{"Airline in Travel Request Form":{"Enabled":"Y","International requests":"Y","International approval":"Without approver","International cabin type":["Economy","Premium Economy","Business"]},"Airline search":{"Enabled":"Y","Allow airline filter":"Y","Allow multicity":"Y","All airlines":"Y","Airlines":"Include","Airline codes":[]},"All-Fare Types":{"Enabled":"Y","Apply to":"All airlines","Fare types":["Normal","Corporate","Special","E-Coupon","Retail","Flat","SME","SME Corporate","SME Retail","Adjacent Seat","Super 6E"],"Sub fare type":["Refundable","Non-Refundable","Hand Baggage (Zero Baggage)"],"Airline wise fare type (exclude)":[]},"Business trip SSR":{"Enabled":"Y","SSR":["Baggage","Meals","Seat Map","Other SSR"],"Chargeable SSR":["Baggage","Meals","Seat Map","Other SSR"]},"Personal trip SSR":{"Enabled":"Y","SSR":["Baggage","Meals","Seat Map","Other SSR"],"Chargeable SSR":["Baggage","Meals","Seat Map","Other SSR"]},"Departure time filter":{"Enabled":"Y","Time slots":["00 - 02","02 - 04","04 - 06","06 - 08","08 - 10","10 - 12","12 - 14","14 - 16","16 - 18","18 - 20","20 - 22","22 - 24"]},"Departure time filter (based on user input)":{"Enabled":"Y","\u00b1 hours":"--Select--"},"Fare display order":{"Enabled":"Y","Show first":"Corporate"},"Allow Rebook":{"Enabled":"Y","App type":"--Select--","Based on":"--Select--","Traveller limit":null,"Approver limit":null},"Layover time":{"Enabled":"Y","Hours":"--","Minutes":"--"},"Stop over":{"Enabled":"Y","Allowed":"2+","Default display":["Non Stop","1","2","2+"]},"Airline communication":{"Enabled":"Y","Email id":"","Allow edit while booking":"N","Mobile no.":"","Allow edit while booking (mobileEditable)":"N"},"Itinerary template":{"Enabled":"Y","Template":"Default","With CO2":"N"},"Allow guest booking":{"Enabled":"Y","Level":"Booking level"},"Airline availability restriction":{"Enabled":"Y","Restriction":"All"},"Zero Baggage Alert":"Y","Non-refundable Fare Alert":"Y","Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Sector Wise GST":"Y","Single Invoice For Roundtrip LCC":"Y","Airline Ticket Copy":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Personal Booking (Exclude Fares)":"Y","Book Different Flight (Indesk)":"Y","Product Wise Configuration":"Y","Verify Passport Details":"Y","Choose Suggested Flight":"Y","Block Suggested Flight":"Y","Suggested Flights (Ticketing & Accounting)":"Y","Carbon Emission":"Y","Auto Select Seat":"Y","Auto Save FFN / Hotel Membership":"Y"}', 11),
    ('HOTEL', 'DOMESTIC_HOTEL', 'RIGHT', N'Domestic Hotel', N'Hotel', 'G,C,L,E', N'Domestic Hotel', 1, N'{"Accommodation in Travel Request Form":{"Enabled":"Y","Domestic requests":"Y","Domestic approval":"Without approver"},"Corporate contracted rate":{"Enabled":"Y","Categories / Star rating":[{"code":"GCR","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"CHO","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"CGH","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"CSA","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"HRS","on":false,"stars":[1,2,3,4,5],"corpCode":""},{"code":"TRV","on":true,"stars":[1,2,3,4,5],"corpCode":""}]},"Riya contracted rate":{"Enabled":"Y","Categories / Star rating":[{"code":"GRR","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"GRE","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"RHO","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"RGH","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"RSA","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"TRV","on":true,"stars":[1,2,3,4,5],"corpCode":""}]},"Radius search":{"Enabled":"Y","Distance":null,"Unit":"Select","Allow display":"N"},"Accommodation email alert":{"Enabled":"Y","Send to":"--Select--"},"Hotel itinerary template":{"Enabled":"Y","Template":"--Select--"},"Hotel block":{"Enabled":"Y","Blocked hotels":""},"Company location":{"Enabled":"Y","Company location":""},"Availability display":{"Enabled":"Y","Display":"Single","Display order":"Default","Number of tabs":"2","Tabs":[]},"Hotel PAN Rates":"Y","Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Hotel Voucher":"Y","Display Hotel Rate (Ticket Copy)":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Inventory Gradewise Mapping":"Y","Product Wise Configuration":"Y","Verify Passport Details":"Y","Auto Save FFN / Hotel Membership":"Y"}', 12),
    ('HOTEL', 'INTERNATIONAL_HOTEL', 'RIGHT', N'International Hotel', N'Hotel', 'G,C,L,E', N'International Hotel', 1, N'{"Accommodation in Travel Request Form":{"Enabled":"Y","International requests":"Y","International approval":"Without approver"},"Corporate contracted rate":{"Enabled":"Y","Categories / Star rating":[{"code":"GCR","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"CHO","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"CGH","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"CSA","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"HRS","on":false,"stars":[1,2,3,4,5],"corpCode":""},{"code":"TRV","on":true,"stars":[1,2,3,4,5],"corpCode":""}]},"Riya contracted rate":{"Enabled":"Y","Categories / Star rating":[{"code":"GRR","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"GRE","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"RHO","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"RGH","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"RSA","on":true,"stars":[1,2,3,4,5],"corpCode":""},{"code":"TRV","on":true,"stars":[1,2,3,4,5],"corpCode":""}]},"Radius search":{"Enabled":"Y","Distance":null,"Unit":"Select","Allow display":"N"},"Accommodation email alert":{"Enabled":"Y","Send to":"--Select--"},"Hotel itinerary template":{"Enabled":"Y","Template":"--Select--"},"Hotel block":{"Enabled":"Y","Blocked hotels":""},"Company location":{"Enabled":"Y","Company location":""},"Availability display":{"Enabled":"Y","Display":"Single","Display order":"Default","Number of tabs":"2","Tabs":[]},"Hotel PAN Rates":"Y","Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Hotel Voucher":"Y","Display Hotel Rate (Ticket Copy)":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Inventory Gradewise Mapping":"Y","Product Wise Configuration":"Y","Verify Passport Details":"Y","Auto Save FFN / Hotel Membership":"Y"}', 13),
    ('CAR', 'DOMESTIC_CAR', 'RIGHT', N'Domestic Car', N'Car', 'G,C,L,E', N'Domestic Car', 1, N'{"Car in Travel Request Form":{"Enabled":"Y","Domestic approval":"Without approver"},"Car email alert":{"Enabled":"Y","Send to":"--Select--"},"Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Product Wise Configuration":"Y"}', 14),
    ('BUS', 'DOMESTIC_BUS', 'RIGHT', N'Domestic Bus', N'Bus', 'G,C,L,E', N'Domestic Bus', 1, N'{"Bus in Travel Request Form":{"Enabled":"Y","Domestic approval":"Without approver"},"Bus type":{"Enabled":"Y","Bus type":["AC","NON-AC"]},"Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Product Wise Configuration":"Y"}', 15),
    ('TRAIN', 'DOMESTIC_TRAIN', 'RIGHT', N'Domestic Train', N'Train', 'G,C,L,E', N'Domestic Train', 1, N'{"Train in Travel Request Form":{"Enabled":"Y","Domestic approval":"Without approver"},"Train type":{"Enabled":"Y","Train type":["Sleeper Class","Third AC","Second AC","First AC","Second Seating","AC Chair Car","Third AC Economy","Anubhuti Class","Exec. Chair Car","First Class"]},"Train quota":{"Enabled":"Y","Train quota":["GENERAL","TATKAL","PREMIUM TATKAL"]},"Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Product Wise Configuration":"Y"}', 16),
    ('INSURANCE', 'DOMESTIC_INSURANCE', 'RIGHT', N'Domestic Insurance', N'Insurance', 'G,C,L,E', N'Domestic Insurance', 1, N'{"Insurance in Travel Request Form":{"Enabled":"Y","Domestic approval":"Without approver"},"Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Product Wise Configuration":"Y"}', 17),
    ('VISA', 'INTERNATIONAL_VISA', 'RIGHT', N'International Visa', N'Visa', 'G,C,L,E', N'International Visa', 1, N'{"Visa in Travel Request Form":{"Enabled":"Y","International approval":"Without approver"},"Failed & Pending Alert Mail":"Y","PG Booking Alert":"Y","Reminder Alert":"Y","Ticket Copy Format":"Y","Print Ticket":"Y","Hide Service Fee and GST":"Y","Product Wise Configuration":"Y"}', 18),
    ('POLICY', 'POLICY_BASED_ON_AMOUNT', 'POLICY', N'Based on Amount', N'Fare controls', 'G,C,L,E', 'basedOnAmount', 0, N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"operator":"Greater than","amount":10000,"amountTo":25000}}', 19),
    ('POLICY', 'POLICY_BASED_ON_L1', 'POLICY', N'Based on L1 (Lowest Fare)', N'Fare controls', 'G,C,L,E', 'basedOnL1', 0, N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"allowed":10,"unit":"%"}}', 20),
    ('POLICY', 'POLICY_FARE_TYPE', 'POLICY', N'Based on Fare Type', N'Fare controls', 'G,C,L,E', 'fareType', 0, N'{"action":"Exceptional Approval","products":["AIR"],"params":{"condition":"Block selected","fareTypes":["Promo"]}}', 21),
    ('POLICY', 'POLICY_FARE_DESCRIPTION', 'POLICY', N'Based on Fare Description', N'Fare controls', 'G,C,L,E', 'fareDescription', 0, N'{"action":"Exceptional Approval","products":["AIR"],"params":{"keywords":[]}}', 22),
    ('POLICY', 'POLICY_TIME_WINDOW', 'POLICY', N'Based on Time Window', N'Fare controls', 'G,C,L,E', 'timeWindow', 0, N'{"action":"Exceptional Approval","products":["AIR"],"params":{"from":"06:00","to":"22:00"}}', 23),
    ('POLICY', 'POLICY_COMPLIANT_FARE', 'POLICY', N'Compliant / Non-Compliant', N'Fare controls', 'G,C,L,E', 'compliantFare', 0, N'{"action":"Exceptional Approval","products":["AIR"],"params":{"hours":2,"tolerance":1000}}', 24),
    ('POLICY', 'POLICY_FARE_COMPARISON', 'POLICY', N'Fare Comparison', N'Fare controls', 'G,C,L,E', 'fareComparison', 0, N'{"products":["AIR"],"params":{"savings":500}}', 25),
    ('POLICY', 'POLICY_BLOCK_RBD', 'POLICY', N'Block RBD', N'Fare controls', 'G,C,L,E', 'blockRbd', 0, N'{"products":["AIR"],"params":{"airlines":[],"rbds":[]}}', 26),
    ('POLICY', 'POLICY_UPGRADE_CLASS', 'POLICY', N'Upgrade Class', N'Fare controls', 'G,C,L,E', 'upgradeClass', 0, N'{"products":["AIR"],"params":{"hours":6,"upgradeTo":"Business"}}', 27),
    ('POLICY', 'POLICY_BOOKING_RESTRICTION_DAYS', 'POLICY', N'Booking Restriction Days', N'Booking window', 'G,C,L,E', 'bookingRestrictionDays', 0, N'{"products":["ALL"],"params":{"minDays":3,"mode":"Alert only"}}', 28),
    ('POLICY', 'POLICY_TRAVEL_DAYS', 'POLICY', N'Based on Travel Days', N'Booking window', 'G,C,L,E', 'travelDays', 0, N'{"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"days":7}}', 29),
    ('POLICY', 'POLICY_TRAVEL_DATE_POLICIES', 'POLICY', N'Travel Date Policies', N'Booking window', 'G,C,L,E', 'travelDatePolicies', 0, N'{"products":["AIR","HOTEL"],"params":{"days":2,"notify":"Alert traveller"}}', 30),
    ('POLICY', 'POLICY_HOTEL_CHAIN', 'POLICY', N'Based on Hotel Chain / Name', N'Hotel controls', 'G,C,L,E', 'hotelChain', 0, N'{"action":"Exceptional Approval","products":["HOTEL"],"params":{"mode":"Preferred","chains":[]}}', 31),
    ('POLICY', 'POLICY_CAPPING_LIMIT', 'POLICY', N'Capping Limit (Hotel)', N'Hotel controls', 'G,C,L,E', 'cappingLimit', 0, N'{"action":"Exceptional Approval","products":["HOTEL"],"params":{"tier1":6000,"tier2":4500,"tier3":3000}}', 32),
    ('POLICY', 'POLICY_CHOOSE_PRODUCT', 'POLICY', N'Choose Product', N'Products & search', 'G,C,L,E', 'chooseProduct', 0, N'{"products":["ALL"],"params":{"products":["Car"],"message":""}}', 33),
    ('POLICY', 'POLICY_SEARCH_PRODUCT', 'POLICY', N'Search Product', N'Products & search', 'G,C,L,E', 'searchProduct', 0, N'{"products":["ALL"],"params":{"sectors":[],"response":"Alert"}}', 34),
    ('POLICY', 'POLICY_DOCUMENT_UPLOAD', 'POLICY', N'Document Upload', N'Products & search', 'G,C,L,E', 'documentUpload', 0, N'{"products":["ALL"],"params":{"products":["Air"],"mandatory":false}}', 35),
    ('APPROVER', 'APPROVER_SETUP', 'APPROVER', N'Approver set-up (Actions & approvals)', N'Approvers', 'L,E', 'approverSetup', 0, NULL, 36)
) AS s (PRODUCT_ID, MODULE_ID, KIND, NAME, CATEGORY, SCOPES, APP_KEY, APP_DEFAULT_ON, ON_VALUE, SORT)
    ON t.MOD_PRODUCT_ID = s.PRODUCT_ID AND t.MOD_MODULE_ID = s.MODULE_ID
WHEN MATCHED AND (t.MOD_KIND <> s.KIND OR t.MOD_NAME <> s.NAME OR ISNULL(t.MOD_CATEGORY, N'') <> ISNULL(s.CATEGORY, N'')
               OR t.MOD_SCOPES <> s.SCOPES OR t.MOD_APP_KEY <> s.APP_KEY OR t.MOD_APP_DEFAULT_ON <> s.APP_DEFAULT_ON
               OR ISNULL(t.MOD_ON_VALUE, N'') <> ISNULL(s.ON_VALUE, N'') OR t.MOD_SORT <> s.SORT
               OR t.MOD_IS_ACTIVE = 0) THEN
    UPDATE SET MOD_IS_ACTIVE = 1, MOD_KIND = s.KIND, MOD_NAME = s.NAME, MOD_CATEGORY = s.CATEGORY, MOD_SCOPES = s.SCOPES,
               MOD_APP_KEY = s.APP_KEY, MOD_APP_DEFAULT_ON = s.APP_DEFAULT_ON, MOD_ON_VALUE = s.ON_VALUE, MOD_SORT = s.SORT,
               MOD_UPDATED_BY = @User, MOD_UPDATED_DATE = GETDATE()
WHEN NOT MATCHED BY TARGET THEN
    INSERT (MOD_PRODUCT_ID, MOD_MODULE_ID, MOD_KIND, MOD_NAME, MOD_CATEGORY, MOD_SCOPES, MOD_APP_KEY, MOD_APP_DEFAULT_ON,
            MOD_ON_VALUE, MOD_SORT, MOD_CREATED_BY)
    VALUES (s.PRODUCT_ID, s.MODULE_ID, s.KIND, s.NAME, s.CATEGORY, s.SCOPES, s.APP_KEY, s.APP_DEFAULT_ON,
            s.ON_VALUE, s.SORT, @User)
-- Modules no longer in the list (e.g. the old one-row-per-right modules AIR_SEARCH, TRF_AIR...) are retired, not deleted.
WHEN NOT MATCHED BY SOURCE AND t.MOD_IS_ACTIVE = 1 THEN
    UPDATE SET MOD_IS_ACTIVE = 0, MOD_UPDATED_BY = @User, MOD_UPDATED_DATE = GETDATE()
OUTPUT CASE WHEN $action = 'UPDATE' AND inserted.MOD_IS_ACTIVE = 0 AND deleted.MOD_IS_ACTIVE = 1 THEN N'RETIRE' ELSE $action END
INTO @Changes;

DECLARE @Ins INT = (SELECT COUNT(*) FROM @Changes WHERE Act = 'INSERT'),
        @Upd INT = (SELECT COUNT(*) FROM @Changes WHERE Act = 'UPDATE'),
        @Ret INT = (SELECT COUNT(*) FROM @Changes WHERE Act = 'RETIRE'),
        @All INT = (SELECT COUNT(*) FROM dbo.T_M_RIGHTS_MODULE_V2 WHERE MOD_IS_ACTIVE = 1);
PRINT CONCAT('1. Module catalogue: ', @Ins, ' added, ', @Upd, ' updated, ', @Ret, ' old module(s) retired, ', @All, ' active.');
GO

/* =====================================================================================================
   2. RIGHTS  -  every active right ON, for every group (and optionally every corporate)
   ===================================================================================================== */
DECLARE @User VARCHAR(50), @SeedRights BIT, @CorpRows BIT, @Overwrite BIT, @Batch INT;
SELECT @User = UserId, @SeedRights = SeedRights, @CorpRows = CorporateRows, @Overwrite = Overwrite,
       @Batch = CASE WHEN BatchSize > 0 THEN BatchSize ELSE 500 END
FROM #SeedOptions;

IF @SeedRights = 1
BEGIN
    IF NOT EXISTS (SELECT 1 FROM #SeedGroups)
        THROW 50301, '#SeedGroups is empty: fill it in section 0 from your group master.', 1;

    IF OBJECT_ID('tempdb..#G') IS NOT NULL DROP TABLE #G;
    SELECT GROUP_ID, Rn = ROW_NUMBER() OVER (ORDER BY GROUP_ID) INTO #G FROM #SeedGroups;
    CREATE UNIQUE CLUSTERED INDEX IX_G ON #G (Rn);

    DECLARE @Total INT = (SELECT COUNT(*) FROM #G), @From INT = 1, @Added INT = 0, @Updated INT = 0;
    WHILE @From <= @Total
    BEGIN
        BEGIN TRAN;

        IF @Overwrite = 1
        BEGIN
            UPDATE r
            SET CPR_RIGHTS_VALUE = m.MOD_ON_VALUE, CPR_UPDATED_BY = @User,
                CPR_UPDATED_DATE = CASE WHEN GETDATE() < r.CPR_CREATED_DATE THEN r.CPR_CREATED_DATE ELSE GETDATE() END
            FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
            JOIN #G g ON g.GROUP_ID = r.CPR_GROUP_ID AND g.Rn BETWEEN @From AND @From + @Batch - 1
            JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
            WHERE r.CPR_CLIENT_ID = '' AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = ''
              AND m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 1 AND r.CPR_RIGHTS_VALUE <> m.MOD_ON_VALUE;
            SET @Updated += @@ROWCOUNT;
        END

        INSERT dbo.T_M_CORPORATE_RIGHTS_V2
            (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
             CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
        SELECT g.GROUP_ID, NULL, '', '', NULL, '', NULL, m.MOD_PRODUCT_ID, m.MOD_MODULE_ID, m.MOD_ON_VALUE, @User
        FROM #G g
        CROSS JOIN dbo.T_M_RIGHTS_MODULE_V2 m
        WHERE g.Rn BETWEEN @From AND @From + @Batch - 1
          AND m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 1
          AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (UPDLOCK, HOLDLOCK)
                          WHERE r.CPR_GROUP_ID = g.GROUP_ID AND r.CPR_CLIENT_ID = '' AND r.CPR_PRODUCT_ID = m.MOD_PRODUCT_ID
                            AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_MODULE_ID = m.MOD_MODULE_ID);
        SET @Added += @@ROWCOUNT;

        COMMIT;
        SET @From += @Batch;
    END
    PRINT CONCAT('2. Rights ON for ', @Total, ' group(s): ', @Added, ' rows added, ', @Updated, ' turned ON.');

    -- Corporate rows (optional; normally not needed: corporates inherit the group rows).
    IF @CorpRows = 1
    BEGIN
        IF OBJECT_ID('tempdb..#C') IS NOT NULL DROP TABLE #C;
        SELECT GROUP_ID, BRANCH_ID = NULLIF(LTRIM(RTRIM(BRANCH_ID)), ''), CLIENT_ID,
               Rn = ROW_NUMBER() OVER (ORDER BY GROUP_ID, CLIENT_ID)
        INTO #C FROM #SeedCorporates WHERE CLIENT_ID <> '';
        CREATE UNIQUE CLUSTERED INDEX IX_C ON #C (Rn);

        SELECT @Total = COUNT(*), @From = 1, @Added = 0, @Updated = 0 FROM #C;
        WHILE @From <= @Total
        BEGIN
            BEGIN TRAN;

            IF @Overwrite = 1
            BEGIN
                UPDATE r
                SET CPR_RIGHTS_VALUE = m.MOD_ON_VALUE, CPR_UPDATED_BY = @User,
                    CPR_UPDATED_DATE = CASE WHEN GETDATE() < r.CPR_CREATED_DATE THEN r.CPR_CREATED_DATE ELSE GETDATE() END
                FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
                JOIN #C c ON c.GROUP_ID = r.CPR_GROUP_ID AND c.CLIENT_ID = r.CPR_CLIENT_ID AND c.Rn BETWEEN @From AND @From + @Batch - 1
                JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
                WHERE r.CPR_LEVELS = '' AND r.CPR_EMP_ID = ''
                  AND m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 1 AND r.CPR_RIGHTS_VALUE <> m.MOD_ON_VALUE;
                SET @Updated += @@ROWCOUNT;
            END

            INSERT dbo.T_M_CORPORATE_RIGHTS_V2
                (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
                 CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
            SELECT c.GROUP_ID, c.BRANCH_ID, c.CLIENT_ID, '', NULL, '', NULL, m.MOD_PRODUCT_ID, m.MOD_MODULE_ID, m.MOD_ON_VALUE, @User
            FROM #C c
            CROSS JOIN dbo.T_M_RIGHTS_MODULE_V2 m
            WHERE c.Rn BETWEEN @From AND @From + @Batch - 1
              AND m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 1
              AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (UPDLOCK, HOLDLOCK)
                              WHERE r.CPR_GROUP_ID = c.GROUP_ID AND r.CPR_CLIENT_ID = c.CLIENT_ID AND r.CPR_PRODUCT_ID = m.MOD_PRODUCT_ID
                                AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_MODULE_ID = m.MOD_MODULE_ID);
            SET @Added += @@ROWCOUNT;

            COMMIT;
            SET @From += @Batch;
        END
        PRINT CONCAT('   Corporate rows for ', @Total, ' corporate(s): ', @Added, ' added, ', @Updated, ' turned ON.');
    END
END
ELSE PRINT '2. Rights: skipped (SeedRights = 0).';
GO

/* =====================================================================================================
   3. POLICIES  -  CPR_PRODUCT_ID = 'POLICY', one module per policy rule
   -----------------------------------------------------------------------------------------------------
   Stored like rights, so they inherit the same way (Employee > Hierarchy > Corporate > Group):
       CPR_MODULE_ID     POLICY_BASED_ON_AMOUNT, POLICY_FARE_TYPE, POLICY_CAPPING_LIMIT...
       CPR_RIGHTS_VALUE  'N' = rule off here
                         {"action":"Exceptional Approval","products":["AIR","HOTEL"],"params":{"operator":"Greater than",...}}
                         = rule on, with what happens when it is breached, the products and its settings.
   Off by default (SeedPolicies = 0): every rule ON means, for example, approval for every fare above 10,000 and
   blocked Promo fares for all 8,000 groups. Switch it on only if that is what you want; otherwise set policies
   per corporate / hierarchy with dbo.usp_SaveCorporateRights @ProductId = 'POLICY'.
   ===================================================================================================== */
DECLARE @User VARCHAR(50), @SeedPolicies BIT, @Batch INT;
SELECT @User = UserId, @SeedPolicies = SeedPolicies, @Batch = CASE WHEN BatchSize > 0 THEN BatchSize ELSE 500 END
FROM #SeedOptions;

IF @SeedPolicies = 1
BEGIN
    IF OBJECT_ID('tempdb..#GP') IS NOT NULL DROP TABLE #GP;
    SELECT GROUP_ID, Rn = ROW_NUMBER() OVER (ORDER BY GROUP_ID) INTO #GP FROM #SeedGroups;
    CREATE UNIQUE CLUSTERED INDEX IX_GP ON #GP (Rn);

    DECLARE @Total INT = (SELECT COUNT(*) FROM #GP), @From INT = 1, @Added INT = 0;
    WHILE @From <= @Total
    BEGIN
        BEGIN TRAN;
        INSERT dbo.T_M_CORPORATE_RIGHTS_V2
            (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
             CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
        SELECT g.GROUP_ID, NULL, '', '', NULL, '', NULL, m.MOD_PRODUCT_ID, m.MOD_MODULE_ID, m.MOD_ON_VALUE, @User
        FROM #GP g
        CROSS JOIN dbo.T_M_RIGHTS_MODULE_V2 m
        WHERE g.Rn BETWEEN @From AND @From + @Batch - 1
          AND m.MOD_KIND = 'POLICY' AND m.MOD_IS_ACTIVE = 1
          AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (UPDLOCK, HOLDLOCK)
                          WHERE r.CPR_GROUP_ID = g.GROUP_ID AND r.CPR_CLIENT_ID = '' AND r.CPR_PRODUCT_ID = m.MOD_PRODUCT_ID
                            AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_MODULE_ID = m.MOD_MODULE_ID);
        SET @Added += @@ROWCOUNT;
        COMMIT;
        SET @From += @Batch;
    END
    PRINT CONCAT('3. Policies ON for ', @Total, ' group(s): ', @Added, ' rows added.');
END
ELSE PRINT '3. Policies: catalogue loaded; no policy rows written (SeedPolicies = 0).';
GO

/* =====================================================================================================
   4. APPROVERS  -  CPR_PRODUCT_ID = 'APPROVER', CPR_MODULE_ID = 'APPROVER_SETUP'
   -----------------------------------------------------------------------------------------------------
   One row per hierarchy choice (CPR_LEVELS) or specific employee (CPR_EMP_ID), like the Approvers screen.
   Every set-up in #SeedApprovers is checked first; a set-up with a problem is listed and not saved.
   ===================================================================================================== */
DECLARE @User VARCHAR(50), @Overwrite BIT;
SELECT @User = UserId, @Overwrite = Overwrite FROM #SeedOptions;

IF NOT EXISTS (SELECT 1 FROM #SeedApprovers)
    PRINT '4. Approvers: #SeedApprovers is empty, nothing to save.';
ELSE
BEGIN
    DECLARE @Err TABLE (RowNo INT, Problem NVARCHAR(400));

    -- The "who" and the JSON itself.
    INSERT @Err SELECT RowNo, N'Client id is required.' FROM #SeedApprovers WHERE ISNULL(CLIENT_ID, '') = '';
    INSERT @Err SELECT RowNo, N'Give a hierarchy (LEVELS) or a specific employee (EMP_ID): approvers are not set for a whole corporate or group.'
                FROM #SeedApprovers WHERE LEVELS = '' AND EMP_ID = '';
    INSERT @Err SELECT RowNo, N'Give a hierarchy or an employee, not both.' FROM #SeedApprovers WHERE LEVELS <> '' AND EMP_ID <> '';
    INSERT @Err SELECT RowNo, N'LEVELS must be whole numbers separated by commas, e.g. 30564,0,0,0.' FROM #SeedApprovers
                WHERE LEVELS <> '' AND (LEVELS LIKE '%[^0-9,]%' OR LEVELS LIKE ',%' OR LEVELS LIKE '%,' OR LEVELS LIKE '%,,%'
                                        OR LEVELS LIKE '0[0-9]%' OR LEVELS LIKE '%,0[0-9]%');
    INSERT @Err SELECT RowNo, N'EMP_MAILID is not a valid email.' FROM #SeedApprovers
                WHERE EMP_ID <> '' AND NULLIF(EMP_MAILID, N'') IS NOT NULL AND (EMP_MAILID NOT LIKE '_%@_%._%' OR EMP_MAILID LIKE '% %');
    INSERT @Err SELECT RowNo, N'SETUP_JSON is not a JSON object.' FROM #SeedApprovers
                WHERE ISJSON(SETUP_JSON) = 0 OR LEFT(LTRIM(SETUP_JSON), 1) <> N'{';

    IF OBJECT_ID('tempdb..#ApG') IS NOT NULL DROP TABLE #ApG;
    IF OBJECT_ID('tempdb..#ApL') IS NOT NULL DROP TABLE #ApL;
    IF OBJECT_ID('tempdb..#ApP') IS NOT NULL DROP TABLE #ApP;

    -- Groups of the set-ups whose JSON is valid.
    SELECT s.RowNo, ProductWise = CASE WHEN JSON_VALUE(s.SETUP_JSON, '$.productWise') = 'true' THEN 1 ELSE 0 END,
           GroupNo = CAST(g.[key] AS INT), BookType = JSON_VALUE(g.value, '$.bookType'), GroupJson = g.value
    INTO #ApG
    FROM (SELECT * FROM #SeedApprovers WHERE ISJSON(SETUP_JSON) = 1 AND LEFT(LTRIM(SETUP_JSON), 1) = N'{') s
    CROSS APPLY OPENJSON(s.SETUP_JSON, '$.groups') g;

    SELECT g.RowNo, g.GroupNo, ApproverNo = CAST(a.[key] AS INT),
           EmpId = LTRIM(RTRIM(ISNULL(JSON_VALUE(a.value, '$.empId'), ''))),
           Serial = CASE WHEN JSON_VALUE(a.value, '$.serial') = 'true' THEN 1 ELSE 0 END,
           LineType = JSON_VALUE(a.value, '$.type'),
           BehalfOf = NULLIF(LTRIM(RTRIM(JSON_VALUE(a.value, '$.behalfOf'))), ''),
           Policies = JSON_QUERY(a.value, '$.policies')
    INTO #ApL
    FROM #ApG g CROSS APPLY OPENJSON(g.GroupJson, '$.approvers') a;

    SELECT g.RowNo, g.GroupNo, Product = UPPER(LTRIM(RTRIM(p.value)))
    INTO #ApP
    FROM #ApG g CROSS APPLY OPENJSON(g.GroupJson, '$.products') p;

    -- Groups.
    INSERT @Err SELECT s.RowNo, N'Add at least one group.' FROM #SeedApprovers s
                WHERE ISJSON(s.SETUP_JSON) = 1 AND NOT EXISTS (SELECT 1 FROM #ApG g WHERE g.RowNo = s.RowNo);
    INSERT @Err SELECT RowNo, N'Not product wise: use exactly one group.' FROM #ApG
                WHERE ProductWise = 0 GROUP BY RowNo HAVING COUNT(*) > 1;
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N': choose the book type (T, D or C).') FROM #ApG
                WHERE ProductWise = 1 AND ISNULL(BookType, '') NOT IN ('T', 'D', 'C');
    INSERT @Err SELECT g.RowNo, CONCAT(N'Group ', g.GroupNo + 1, N': choose at least one product.') FROM #ApG g
                WHERE g.ProductWise = 1 AND NOT EXISTS (SELECT 1 FROM #ApP p WHERE p.RowNo = g.RowNo AND p.GroupNo = g.GroupNo);
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N': unknown product code ', Product, N'.') FROM #ApP
                WHERE Product NOT IN ('AIRD','AIRI','ANCI','RES','BUSD','INSD','TRND','CARD','VISAD','FOREXD','OFFH',
                                      'GCRD','CHOD','CGHD','CSAD','GCRI','CHOI','CGHI','CSAI',
                                      'ONLINED','GRRD','GRED','RHOD','RGHD','RSAD','ONLINEI','GRRI','GREI','RHOI','RGHI','RSAI');
    INSERT @Err SELECT RowNo, CONCAT(Product, N' is in more than one group: a product can be in one group only.') FROM #ApP
                GROUP BY RowNo, Product HAVING COUNT(DISTINCT GroupNo) > 1;

    -- Approver lines.
    INSERT @Err SELECT g.RowNo, CONCAT(N'Group ', g.GroupNo + 1, N': add 1 to 6 approvers.') FROM #ApG g
                OUTER APPLY (SELECT n = COUNT(*) FROM #ApL l WHERE l.RowNo = g.RowNo AND l.GroupNo = g.GroupNo) c
                WHERE c.n = 0 OR c.n > 6;
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N', approver ', ApproverNo + 1, N': choose the approver (empId).') FROM #ApL WHERE EmpId = '';
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N', approver ', ApproverNo + 1, N': type must be Approval or Intimation.') FROM #ApL
                WHERE ISNULL(LineType, '') NOT IN ('Approval', 'Intimation');
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N', approver ', ApproverNo + 1, N': an Intimation cannot be serial.') FROM #ApL
                WHERE LineType = 'Intimation' AND Serial = 1;
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N', approver ', ApproverNo + 1, N': nobody approves on behalf of themselves.') FROM #ApL
                WHERE BehalfOf = EmpId;
    INSERT @Err SELECT RowNo, CONCAT(N'Group ', GroupNo + 1, N': ', EmpId, N' is listed more than once.') FROM #ApL
                WHERE EmpId <> '' GROUP BY RowNo, GroupNo, EmpId HAVING COUNT(*) > 1;
    INSERT @Err SELECT l.RowNo, CONCAT(N'Group ', l.GroupNo + 1, N', approver ', l.ApproverNo + 1, N': choose the policies (OP, WP, CF, NC, EA, CS).') FROM #ApL l
                WHERE l.Policies IS NULL OR NOT EXISTS (SELECT 1 FROM OPENJSON(l.Policies))
                   OR EXISTS (SELECT 1 FROM OPENJSON(l.Policies) p WHERE p.value NOT IN ('OP', 'WP', 'CF', 'NC', 'EA', 'CS'));

    -- Save the good ones (one row per hierarchy / employee; existing set-ups are kept unless Overwrite = 1).
    DECLARE @Added INT = 0, @Replaced INT = 0;
    BEGIN TRAN;

    IF @Overwrite = 1
    BEGIN
        UPDATE r
        SET CPR_RIGHTS_VALUE = s.SETUP_JSON, CPR_BRANCH_ID = NULLIF(LTRIM(RTRIM(s.BRANCH_ID)), ''),
            CPR_LEVEL_TEXT = CASE WHEN s.LEVELS <> '' THEN NULLIF(s.LEVEL_TEXT, N'') END,
            CPR_EMP_MAILID = CASE WHEN s.EMP_ID <> '' THEN NULLIF(s.EMP_MAILID, N'') END,
            CPR_UPDATED_BY = @User,
            CPR_UPDATED_DATE = CASE WHEN GETDATE() < r.CPR_CREATED_DATE THEN r.CPR_CREATED_DATE ELSE GETDATE() END
        FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
        JOIN #SeedApprovers s ON r.CPR_GROUP_ID = s.GROUP_ID AND r.CPR_CLIENT_ID = s.CLIENT_ID AND r.CPR_LEVELS = s.LEVELS
                             AND r.CPR_EMP_ID = s.EMP_ID
        WHERE r.CPR_PRODUCT_ID = 'APPROVER' AND r.CPR_MODULE_ID = 'APPROVER_SETUP'
          AND NOT EXISTS (SELECT 1 FROM @Err e WHERE e.RowNo = s.RowNo)
          AND r.CPR_RIGHTS_VALUE <> s.SETUP_JSON;
        SET @Replaced = @@ROWCOUNT;
    END

    INSERT dbo.T_M_CORPORATE_RIGHTS_V2
        (CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
         CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
    SELECT s.GROUP_ID, NULLIF(LTRIM(RTRIM(s.BRANCH_ID)), ''), s.CLIENT_ID, s.LEVELS,
           CASE WHEN s.LEVELS <> '' THEN NULLIF(s.LEVEL_TEXT, N'') END, s.EMP_ID,
           CASE WHEN s.EMP_ID <> '' THEN NULLIF(s.EMP_MAILID, N'') END,
           'APPROVER', 'APPROVER_SETUP', s.SETUP_JSON, @User
    FROM #SeedApprovers s
    WHERE NOT EXISTS (SELECT 1 FROM @Err e WHERE e.RowNo = s.RowNo)
      AND s.RowNo = (SELECT MIN(d.RowNo) FROM #SeedApprovers d        -- the same "who" twice: the first one
                     WHERE d.GROUP_ID = s.GROUP_ID AND d.CLIENT_ID = s.CLIENT_ID AND d.LEVELS = s.LEVELS AND d.EMP_ID = s.EMP_ID)
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (UPDLOCK, HOLDLOCK)
                      WHERE r.CPR_GROUP_ID = s.GROUP_ID AND r.CPR_CLIENT_ID = s.CLIENT_ID AND r.CPR_PRODUCT_ID = 'APPROVER'
                        AND r.CPR_LEVELS = s.LEVELS AND r.CPR_EMP_ID = s.EMP_ID AND r.CPR_MODULE_ID = 'APPROVER_SETUP');
    SET @Added = @@ROWCOUNT;

    COMMIT;

    DECLARE @Bad INT = (SELECT COUNT(DISTINCT RowNo) FROM @Err);
    PRINT CONCAT('4. Approvers: ', @Added, ' set-up(s) added, ', @Replaced, ' replaced, ', @Bad, ' not saved (listed below).');
    IF EXISTS (SELECT 1 FROM @Err)
        SELECT e.RowNo, s.GROUP_ID, s.CLIENT_ID, s.LEVELS, s.EMP_ID, e.Problem
        FROM @Err e JOIN #SeedApprovers s ON s.RowNo = e.RowNo
        ORDER BY e.RowNo, e.Problem;
END
GO

/* =====================================================================================================
   5. CHECKS AND READY-MADE SELECTS
   ===================================================================================================== */

-- Groups missing any active right (should return no rows after section 2).
SELECT g.GROUP_ID, Missing = COUNT(*)
FROM #SeedGroups g
CROSS JOIN dbo.T_M_RIGHTS_MODULE_V2 m
WHERE m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 1
  AND NOT EXISTS (SELECT 1 FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
                  WHERE r.CPR_GROUP_ID = g.GROUP_ID AND r.CPR_CLIENT_ID = '' AND r.CPR_PRODUCT_ID = m.MOD_PRODUCT_ID
                    AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_MODULE_ID = m.MOD_MODULE_ID)
GROUP BY g.GROUP_ID;

-- Rows per product and kind of "who".
SELECT r.CPR_PRODUCT_ID,
       Who = CASE WHEN r.CPR_EMP_ID <> '' THEN 'Employee' WHEN r.CPR_LEVELS <> '' THEN 'Hierarchy'
                  WHEN r.CPR_CLIENT_ID <> '' THEN 'Corporate' ELSE 'Group' END,
       Rows = COUNT(*), [On] = SUM(CASE WHEN r.CPR_RIGHTS_VALUE <> N'N' THEN 1 ELSE 0 END)
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
GROUP BY r.CPR_PRODUCT_ID,
         CASE WHEN r.CPR_EMP_ID <> '' THEN 'Employee' WHEN r.CPR_LEVELS <> '' THEN 'Hierarchy'
              WHEN r.CPR_CLIENT_ID <> '' THEN 'Corporate' ELSE 'Group' END
ORDER BY r.CPR_PRODUCT_ID, Who;

/* More (edit the ids):

-- One product tab of a corporate with its group defaults, readable: one index seek.
SELECT m.MOD_CATEGORY, m.MOD_NAME, r.CPR_CLIENT_ID, r.CPR_MODULE_ID, r.CPR_RIGHTS_VALUE
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
WHERE r.CPR_GROUP_ID = 'GRP001' AND r.CPR_CLIENT_ID IN ('', 'RCMAA1100049') AND r.CPR_PRODUCT_ID = 'AIR'
  AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = ''
ORDER BY m.MOD_SORT, r.CPR_CLIENT_ID;

-- One line per right of a group (menu JSON opened up): Y / N, and the settings of rights that have them.
SELECT Tab = m.MOD_CATEGORY, Menu = m.MOD_NAME, r.CPR_MODULE_ID, [Right] = j.[key],
       IsOn     = CASE WHEN j.[type] = 5 THEN JSON_VALUE(j.value, '$.Enabled') ELSE j.value END,
       Settings = CASE WHEN j.[type] = 5 THEN j.value END
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
CROSS APPLY OPENJSON(r.CPR_RIGHTS_VALUE) j
WHERE r.CPR_GROUP_ID = 'GRP001' AND r.CPR_CLIENT_ID = '' AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = ''
  AND m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 1 AND ISJSON(r.CPR_RIGHTS_VALUE) = 1
ORDER BY m.MOD_SORT;

-- Switch one right of a menu off for a group (the other rights of the menu are kept).
UPDATE dbo.T_M_CORPORATE_RIGHTS_V2
SET CPR_RIGHTS_VALUE = JSON_MODIFY(CPR_RIGHTS_VALUE, '$."Accept Fare Rule"', 'N'),
    CPR_UPDATED_BY = 'admin', CPR_UPDATED_DATE = GETDATE()
WHERE CPR_GROUP_ID = 'GRP001' AND CPR_CLIENT_ID = '' AND CPR_LEVELS = '' AND CPR_EMP_ID = ''
  AND CPR_PRODUCT_ID = 'COMMON' AND CPR_MODULE_ID = 'BOOKING_ACTIONS';

-- Remove rows saved under the old one-row-per-right module ids (AIR_SEARCH, TRF_AIR...), now retired.
-- Check the SELECT first; the DELETE cannot be undone.
SELECT r.CPR_PRODUCT_ID, r.CPR_MODULE_ID, Rows = COUNT(*)
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
WHERE m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 0
GROUP BY r.CPR_PRODUCT_ID, r.CPR_MODULE_ID;

DELETE r
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r
JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
WHERE m.MOD_KIND = 'RIGHT' AND m.MOD_IS_ACTIVE = 0;

-- Everything that applies to one employee, with where it comes from (procedure in T_M_CORPORATE_RIGHTS_V2_Procedures.sql).
EXEC dbo.usp_GetCorporateRights @GroupId = 'GRP001', @ClientId = 'RCMAA1100049',
     @EmpId = 'U001923', @EmpLevels = '30564,12,40,7';                    -- the employee's own hierarchy value ids
EXEC dbo.usp_GetCorporateRights @GroupId = 'GRP001', @ClientId = 'RCMAA1100049',
     @EmpId = 'U001923', @EmpLevels = '30564,12,40,7', @ProductId = 'APPROVER';   -- who approves for them

-- Approver set-ups of a corporate, one row per approver.
SELECT r.CPR_LEVEL_TEXT, r.CPR_EMP_ID, GroupNo = CAST(g.[key] AS INT) + 1,
       Products = JSON_QUERY(g.value, '$.products'), BookType = JSON_VALUE(g.value, '$.bookType'),
       Approver = CAST(a.[key] AS INT) + 1, ApproverEmpId = JSON_VALUE(a.value, '$.empId'),
       Type = JSON_VALUE(a.value, '$.type'), Serial = JSON_VALUE(a.value, '$.serial'),
       Policies = JSON_QUERY(a.value, '$.policies')
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
CROSS APPLY OPENJSON(r.CPR_RIGHTS_VALUE, '$.groups') g
CROSS APPLY OPENJSON(g.value, '$.approvers') a
WHERE r.CPR_GROUP_ID = 'GRP001' AND r.CPR_CLIENT_ID = 'RCMAA1100049' AND r.CPR_PRODUCT_ID = 'APPROVER';

-- Policy rules switched on for a corporate (own or group default).
SELECT r.CPR_CLIENT_ID, m.MOD_NAME, Action = JSON_VALUE(r.CPR_RIGHTS_VALUE, '$.action'),
       Products = JSON_QUERY(r.CPR_RIGHTS_VALUE, '$.products'), Params = JSON_QUERY(r.CPR_RIGHTS_VALUE, '$.params')
FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
JOIN dbo.T_M_RIGHTS_MODULE_V2 m ON m.MOD_PRODUCT_ID = r.CPR_PRODUCT_ID AND m.MOD_MODULE_ID = r.CPR_MODULE_ID
WHERE r.CPR_GROUP_ID = 'GRP001' AND r.CPR_CLIENT_ID IN ('', 'RCMAA1100049') AND r.CPR_PRODUCT_ID = 'POLICY'
  AND r.CPR_LEVELS = '' AND r.CPR_EMP_ID = '' AND r.CPR_RIGHTS_VALUE <> N'N';
*/
GO
