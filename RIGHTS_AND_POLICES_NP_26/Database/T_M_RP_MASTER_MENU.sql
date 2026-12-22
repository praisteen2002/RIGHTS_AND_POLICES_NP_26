/* =====================================================================================================
   Master Menu of the Rights & Policies app                                         (SQL Server 2017+)
   -----------------------------------------------------------------------------------------------------
   The menus the app shows are read from this table (nothing about them is hard-coded in the screens):

     Level 1  Module    General Rights, Policies, Approvers.
     Level 2  Tab       Under a General Rights module: the product tabs (General Rights, Air, Hotel, Car...).
                        MM_PRODUCT = Common, Air, Hotel, Car, Bus, Train, Insurance or Visa.
                        Under the Policies module: the products of the policy screens
                        (MM_PRODUCT = ALL, Air, Hotel, Bus or Car).
     Level 3  Submenu   Under a General Rights tab: the left / category menu (Booking actions, Domestic Flight...).
                        MM_TRIP = Domestic or International makes it a trip-type menu: its rights show only
                        that trip's settings.
                        Under a Policies tab: the rule groups of the policy editor (Fare controls...).

   MM_TENANT_ID (the first column) is the tenant - the product the menu belongs to: RBT, Riya... Each tenant
   has its own menu tree (MM_CODE is unique within a tenant). An app reads and saves only the rows of its
   tenant, the setting AppSettings:TenantId (RBT when not set). A tenant with no rows yet shows the built-in
   menus; its first Save on the Master Menu screen stores them under that tenant.

   MM_SCREEN is on EVERY row: the module the row belongs to - RIGHTS, POLICIES or APPROVERS.
   (A module row says which screen it opens; its tabs and submenus carry the same value.)

   MM_RIGHTS (submenus) is JSON: the rights (or, under Policies, the rules) the submenu shows, in order,
   and for each its options (Y shown, N hidden). One without options is just "Y":

       {"paymentModeConfig": {"Allowed cards":"Y", "Payment authentication type":"Y",
                              "Airline":"Y", "Accommodation":"Y", "Bus":"Y", "Train":"Y",
                              "Insurance":"Y", "Car":"N"},
        "airItinerary":      {"Template":"Y", "With CO2":"Y"},
        "allowCancellation": "Y"}

   A right that is not listed (or is "N") is not shown in that submenu.

   Order: siblings show in MM_ID order (the order they were added). Icons are chosen by the app.
   Only rows with MM_ACTIVE = 'Y' (and an active parent) are shown.
   MM_SHOW_IN_NAV = 'N' keeps a module out of the left navigation (its screen still opens from its links).

   Where a right is SHOWN does not change where its value is SAVED: rights keep being stored in
   T_M_CORPORATE_RIGHTS_V2 exactly as before, so moving a right, hiding an option, renaming, hiding or
   deleting menus never loses or moves saved data.

     dbo.usp_RP_GetMasterMenu    every menu row with its MM_RIGHTS
     dbo.usp_RP_SaveMasterMenu   saves the whole menu tree at once (JSON from the Master Menu screen)

   While dbo.T_M_RP_MASTER_MENU is empty, the app shows its built-in menus; the first Save on the Master
   Menu screen stores them.

   Run on the database (RBT_APP_BETA). Safe to run again. An older install is upgraded in place:
   T_M_RP_MASTER_MENU_RIGHT is moved into MM_RIGHTS and dropped; MM_ICON and MM_SORT are dropped (the rows
   are first renumbered in their MM_SORT order, so the menus keep their order); MM_SCREEN is filled in;
   the table is rebuilt with MM_TENANT_ID as its first column, every existing row getting the tenant RBT.
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'dbo.T_M_RP_MASTER_MENU', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_RP_MASTER_MENU
    (
        MM_TENANT_ID     VARCHAR(20)    NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_TENANT DEFAULT ('RBT'),  -- tenant: RBT, Riya...
        MM_ID           INT IDENTITY(1, 1) NOT NULL,         -- also the order of siblings
        MM_CODE         VARCHAR(60)    NOT NULL,             -- unique key within a tenant, e.g. RIGHTS, AIR, DOMESTIC_FLIGHT
        MM_PARENT_ID    INT            NULL,                 -- NULL for a module
        MM_LEVEL        TINYINT        NOT NULL,             -- 1 module, 2 tab, 3 submenu
        MM_NAME         NVARCHAR(150)  NOT NULL,             -- shown on screen
        MM_SCREEN       VARCHAR(20)    NULL,                 -- every row: RIGHTS / POLICIES / APPROVERS (its module)
        MM_PRODUCT      VARCHAR(20)    NULL,                 -- tabs: Common, Air, Hotel... (Policies: ALL, Air...)
        MM_TRIP         VARCHAR(20)    NULL,                 -- General Rights submenus: Domestic / International / NULL
        MM_SHOW_IN_NAV  CHAR(1)        NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_NAV DEFAULT ('Y'),
        MM_ACTIVE       CHAR(1)        NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_ACTIVE DEFAULT ('Y'),
        MM_CREATED_BY   VARCHAR(100)   NULL,
        MM_CREATED_ON   DATETIME       NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_CREATED DEFAULT (GETDATE()),
        MM_UPDATED_BY   VARCHAR(100)   NULL,
        MM_UPDATED_ON   DATETIME       NULL,
        CONSTRAINT PK_T_M_RP_MASTER_MENU PRIMARY KEY CLUSTERED (MM_ID),
        CONSTRAINT UQ_T_M_RP_MASTER_MENU_CODE UNIQUE (MM_TENANT_ID, MM_CODE),
        CONSTRAINT FK_T_M_RP_MASTER_MENU_PARENT FOREIGN KEY (MM_PARENT_ID) REFERENCES dbo.T_M_RP_MASTER_MENU (MM_ID),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_LEVEL CHECK (MM_LEVEL IN (1, 2, 3)),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_PARENT CHECK ((MM_LEVEL = 1 AND MM_PARENT_ID IS NULL) OR (MM_LEVEL > 1)),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_NAV CHECK (MM_SHOW_IN_NAV IN ('Y', 'N')),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_ACTIVE CHECK (MM_ACTIVE IN ('Y', 'N')),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_TENANT CHECK (MM_TENANT_ID <> '')
    );
END
GO

-- Submenus: the rights shown and their options, as JSON (see the header).
IF COL_LENGTH(N'dbo.T_M_RP_MASTER_MENU', N'MM_RIGHTS') IS NULL
    ALTER TABLE dbo.T_M_RP_MASTER_MENU ADD MM_RIGHTS NVARCHAR(MAX) NULL
        CONSTRAINT CK_T_M_RP_MASTER_MENU_RIGHTS CHECK (MM_RIGHTS IS NULL OR ISJSON(MM_RIGHTS) = 1);
GO

-- Older install: copy the rights of each submenu from dbo.T_M_RP_MASTER_MENU_RIGHT (every right "Y";
-- the app adds the options of each right, all "Y", the next time the menu is saved), then drop that table.
IF OBJECT_ID(N'dbo.T_M_RP_MASTER_MENU_RIGHT', N'U') IS NOT NULL
BEGIN
    EXEC (N'
    UPDATE m SET MM_RIGHTS = x.J
    FROM dbo.T_M_RP_MASTER_MENU m
    CROSS APPLY (SELECT N''{'' + STRING_AGG(CONVERT(NVARCHAR(MAX), N''"'' + STRING_ESCAPE(r.MMR_RIGHT_KEY, ''json'') + N''":"Y"''), N'','')
                             WITHIN GROUP (ORDER BY r.MMR_SORT, r.MMR_RIGHT_KEY) + N''}'' AS J
                 FROM dbo.T_M_RP_MASTER_MENU_RIGHT r WHERE r.MMR_MENU_ID = m.MM_ID) x
    WHERE m.MM_LEVEL = 3 AND m.MM_RIGHTS IS NULL AND x.J IS NOT NULL;');
    DROP TABLE dbo.T_M_RP_MASTER_MENU_RIGHT;
END
GO

-- Older install with MM_SORT: renumber the rows in their MM_SORT order (MM_ID is the order from now on),
-- then drop MM_SORT and MM_ICON.
IF COL_LENGTH(N'dbo.T_M_RP_MASTER_MENU', N'MM_SORT') IS NOT NULL
    EXEC (N'
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    SELECT * INTO #old FROM dbo.T_M_RP_MASTER_MENU;
    SELECT MM_ID AS OldId, ROW_NUMBER() OVER (ORDER BY MM_LEVEL, MM_SORT, MM_ID) AS NewId INTO #map FROM #old;
    UPDATE dbo.T_M_RP_MASTER_MENU SET MM_PARENT_ID = NULL;
    DELETE FROM dbo.T_M_RP_MASTER_MENU;
    SET IDENTITY_INSERT dbo.T_M_RP_MASTER_MENU ON;
    INSERT INTO dbo.T_M_RP_MASTER_MENU (MM_ID, MM_CODE, MM_PARENT_ID, MM_LEVEL, MM_NAME, MM_ICON, MM_SCREEN, MM_PRODUCT, MM_TRIP,
                                        MM_SORT, MM_SHOW_IN_NAV, MM_ACTIVE, MM_CREATED_BY, MM_CREATED_ON, MM_UPDATED_BY, MM_UPDATED_ON, MM_RIGHTS)
    SELECT mp.NewId, o.MM_CODE, NULL, o.MM_LEVEL, o.MM_NAME, o.MM_ICON, o.MM_SCREEN, o.MM_PRODUCT, o.MM_TRIP,
           o.MM_SORT, o.MM_SHOW_IN_NAV, o.MM_ACTIVE, o.MM_CREATED_BY, o.MM_CREATED_ON, o.MM_UPDATED_BY, o.MM_UPDATED_ON, o.MM_RIGHTS
    FROM #old o JOIN #map mp ON mp.OldId = o.MM_ID;
    SET IDENTITY_INSERT dbo.T_M_RP_MASTER_MENU OFF;
    UPDATE t SET MM_PARENT_ID = pm.NewId
    FROM dbo.T_M_RP_MASTER_MENU t
    JOIN #old o ON o.MM_CODE = t.MM_CODE
    JOIN #map pm ON pm.OldId = o.MM_PARENT_ID;
    COMMIT TRANSACTION;
    DECLARE @max INT = (SELECT ISNULL(MAX(MM_ID), 0) FROM dbo.T_M_RP_MASTER_MENU);
    DBCC CHECKIDENT (''dbo.T_M_RP_MASTER_MENU'', RESEED, @max) WITH NO_INFOMSGS;

    IF INDEXPROPERTY(OBJECT_ID(''dbo.T_M_RP_MASTER_MENU''), ''IX_T_M_RP_MASTER_MENU_PARENT'', ''IndexID'') IS NOT NULL
        DROP INDEX IX_T_M_RP_MASTER_MENU_PARENT ON dbo.T_M_RP_MASTER_MENU;
    IF OBJECT_ID(''dbo.DF_T_M_RP_MASTER_MENU_SORT'', ''D'') IS NOT NULL
        ALTER TABLE dbo.T_M_RP_MASTER_MENU DROP CONSTRAINT DF_T_M_RP_MASTER_MENU_SORT;
    ALTER TABLE dbo.T_M_RP_MASTER_MENU DROP COLUMN MM_SORT;');
GO

IF COL_LENGTH(N'dbo.T_M_RP_MASTER_MENU', N'MM_ICON') IS NOT NULL
    ALTER TABLE dbo.T_M_RP_MASTER_MENU DROP COLUMN MM_ICON;
GO

-- Older install without MM_TENANT_ID: rebuild the table with MM_TENANT_ID as its first column (SQL Server can
-- only add a column at the end). Every row keeps its MM_ID and values and gets the tenant RBT.
IF COL_LENGTH(N'dbo.T_M_RP_MASTER_MENU', N'MM_TENANT_ID') IS NULL
    EXEC (N'
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    SELECT * INTO #old FROM dbo.T_M_RP_MASTER_MENU;
    DROP TABLE dbo.T_M_RP_MASTER_MENU;
    CREATE TABLE dbo.T_M_RP_MASTER_MENU
    (
        MM_TENANT_ID     VARCHAR(20)    NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_TENANT DEFAULT (''RBT''),
        MM_ID           INT IDENTITY(1, 1) NOT NULL,
        MM_CODE         VARCHAR(60)    NOT NULL,
        MM_PARENT_ID    INT            NULL,
        MM_LEVEL        TINYINT        NOT NULL,
        MM_NAME         NVARCHAR(150)  NOT NULL,
        MM_SCREEN       VARCHAR(20)    NULL,
        MM_PRODUCT      VARCHAR(20)    NULL,
        MM_TRIP         VARCHAR(20)    NULL,
        MM_SHOW_IN_NAV  CHAR(1)        NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_NAV DEFAULT (''Y''),
        MM_ACTIVE       CHAR(1)        NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_ACTIVE DEFAULT (''Y''),
        MM_CREATED_BY   VARCHAR(100)   NULL,
        MM_CREATED_ON   DATETIME       NOT NULL CONSTRAINT DF_T_M_RP_MASTER_MENU_CREATED DEFAULT (GETDATE()),
        MM_UPDATED_BY   VARCHAR(100)   NULL,
        MM_UPDATED_ON   DATETIME       NULL,
        MM_RIGHTS       NVARCHAR(MAX)  NULL CONSTRAINT CK_T_M_RP_MASTER_MENU_RIGHTS CHECK (MM_RIGHTS IS NULL OR ISJSON(MM_RIGHTS) = 1),
        CONSTRAINT PK_T_M_RP_MASTER_MENU PRIMARY KEY CLUSTERED (MM_ID),
        CONSTRAINT UQ_T_M_RP_MASTER_MENU_CODE UNIQUE (MM_TENANT_ID, MM_CODE),
        CONSTRAINT FK_T_M_RP_MASTER_MENU_PARENT FOREIGN KEY (MM_PARENT_ID) REFERENCES dbo.T_M_RP_MASTER_MENU (MM_ID),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_LEVEL CHECK (MM_LEVEL IN (1, 2, 3)),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_PARENT CHECK ((MM_LEVEL = 1 AND MM_PARENT_ID IS NULL) OR (MM_LEVEL > 1)),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_NAV CHECK (MM_SHOW_IN_NAV IN (''Y'', ''N'')),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_ACTIVE CHECK (MM_ACTIVE IN (''Y'', ''N'')),
        CONSTRAINT CK_T_M_RP_MASTER_MENU_TENANT CHECK (MM_TENANT_ID <> '''')
    );
    SET IDENTITY_INSERT dbo.T_M_RP_MASTER_MENU ON;
    INSERT INTO dbo.T_M_RP_MASTER_MENU (MM_TENANT_ID, MM_ID, MM_CODE, MM_PARENT_ID, MM_LEVEL, MM_NAME, MM_SCREEN, MM_PRODUCT, MM_TRIP,
                                        MM_SHOW_IN_NAV, MM_ACTIVE, MM_CREATED_BY, MM_CREATED_ON, MM_UPDATED_BY, MM_UPDATED_ON, MM_RIGHTS)
    SELECT ''RBT'', MM_ID, MM_CODE, MM_PARENT_ID, MM_LEVEL, MM_NAME, MM_SCREEN, MM_PRODUCT, MM_TRIP,
           MM_SHOW_IN_NAV, MM_ACTIVE, MM_CREATED_BY, MM_CREATED_ON, MM_UPDATED_BY, MM_UPDATED_ON, MM_RIGHTS
    FROM #old ORDER BY MM_LEVEL, MM_ID;
    SET IDENTITY_INSERT dbo.T_M_RP_MASTER_MENU OFF;
    COMMIT TRANSACTION;
    DECLARE @max INT = (SELECT ISNULL(MAX(MM_ID), 0) FROM dbo.T_M_RP_MASTER_MENU);
    DBCC CHECKIDENT (''dbo.T_M_RP_MASTER_MENU'', RESEED, @max) WITH NO_INFOMSGS;');
GO

IF INDEXPROPERTY(OBJECT_ID(N'dbo.T_M_RP_MASTER_MENU'), N'IX_T_M_RP_MASTER_MENU_PARENT', 'IndexID') IS NULL
    CREATE INDEX IX_T_M_RP_MASTER_MENU_PARENT ON dbo.T_M_RP_MASTER_MENU (MM_PARENT_ID, MM_ID);
GO

-- MM_SCREEN on every row: the screen of the module it is under.
UPDATE t SET MM_SCREEN = m.MM_SCREEN
FROM dbo.T_M_RP_MASTER_MENU t
JOIN dbo.T_M_RP_MASTER_MENU p ON p.MM_ID = t.MM_PARENT_ID
JOIN dbo.T_M_RP_MASTER_MENU m ON m.MM_ID = CASE WHEN p.MM_LEVEL = 1 THEN p.MM_ID ELSE p.MM_PARENT_ID END
WHERE t.MM_LEVEL > 1 AND ISNULL(t.MM_SCREEN, '') <> ISNULL(m.MM_SCREEN, '');
GO

/* -----------------------------------------------------------------------------------------------------
   dbo.usp_RP_GetMasterMenu
     Result 1: every menu row (by level, then MM_ID: the order siblings show in), with MM_RIGHTS.
     Result 2: the same rights one row each (code, key, order), for older builds of the app.
     @TenantId  the tenant whose menu to read (RBT, Riya...); default RBT.
   EXEC dbo.usp_RP_GetMasterMenu @TenantId = 'RBT';
   ----------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetMasterMenu
    @TenantId VARCHAR(20) = 'RBT'
AS
BEGIN
    SET NOCOUNT ON;

    SELECT m.MM_TENANT_ID, m.MM_ID, m.MM_CODE, p.MM_CODE AS MM_PARENT_CODE, m.MM_LEVEL, m.MM_NAME, m.MM_SCREEN,
           m.MM_PRODUCT, m.MM_TRIP, m.MM_SHOW_IN_NAV, m.MM_ACTIVE,
           CONVERT(VARCHAR(19), ISNULL(m.MM_UPDATED_ON, m.MM_CREATED_ON), 126) AS MM_CHANGED_ON,
           ISNULL(m.MM_UPDATED_BY, m.MM_CREATED_BY) AS MM_CHANGED_BY,
           m.MM_RIGHTS
    FROM dbo.T_M_RP_MASTER_MENU m
    LEFT JOIN dbo.T_M_RP_MASTER_MENU p ON p.MM_ID = m.MM_PARENT_ID
    WHERE m.MM_TENANT_ID = @TenantId
    ORDER BY m.MM_LEVEL, m.MM_ID;

    SELECT m.MM_CODE, j.[key] AS MMR_RIGHT_KEY, ROW_NUMBER() OVER (PARTITION BY m.MM_ID ORDER BY (SELECT NULL)) AS MMR_SORT
    FROM dbo.T_M_RP_MASTER_MENU m
    CROSS APPLY OPENJSON(m.MM_RIGHTS) j
    WHERE m.MM_TENANT_ID = @TenantId AND m.MM_LEVEL = 3 AND m.MM_RIGHTS IS NOT NULL AND NOT (j.[type] = 1 AND j.[value] = 'N')
    ORDER BY m.MM_CODE, MMR_SORT;
END
GO

/* -----------------------------------------------------------------------------------------------------
   dbo.usp_RP_SaveMasterMenu  -  the whole tree at once
     @Json  {"menus":[{"code":"RIGHTS","parent":null,"level":1,"name":"General Rights","screen":"RIGHTS",
                       "product":null,"trip":null,"nav":"Y","active":"Y","rights":null},
                      {"code":"BOOKING_ACTIONS", ..., "screen":"RIGHTS", "rights":"{\"allowCancellation\":\"Y\", ...}"}, ...]}
            "rights" is the submenu's MM_RIGHTS JSON, as a string. Rows are matched by code: changed rows are
            updated, new codes inserted (in the order given, so they show after the rows already there), and
            rows whose code is not in @Json are deleted. Only the rows of @TenantId are read, changed or deleted.
     @TenantId  the tenant whose menu this is (RBT, Riya...); default RBT.
     Returns  Inserted, Updated, Deleted (menu rows), Rights (rights listed in all submenus)
   ----------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RP_SaveMasterMenu
    @Json NVARCHAR(MAX),
    @User VARCHAR(100) = NULL,
    @TenantId VARCHAR(20) = 'RBT'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF ISNULL(@TenantId, '') = '' THROW 50004, 'usp_RP_SaveMasterMenu: @TenantId is required.', 1;
    IF ISJSON(@Json) <> 1 THROW 50001, 'usp_RP_SaveMasterMenu: @Json is not valid JSON.', 1;

    CREATE TABLE #m
    (
        Code VARCHAR(60) NOT NULL PRIMARY KEY, Ord INT NOT NULL, Parent VARCHAR(60) NULL, Lvl TINYINT NOT NULL,
        Name NVARCHAR(150) NOT NULL, Screen VARCHAR(20) NULL, Product VARCHAR(20) NULL, Trip VARCHAR(20) NULL,
        Nav CHAR(1) NOT NULL, Active CHAR(1) NOT NULL, Rights NVARCHAR(MAX) NULL
    );
    INSERT INTO #m (Code, Ord, Parent, Lvl, Name, Screen, Product, Trip, Nav, Active, Rights)
    SELECT j.code, CONVERT(INT, a.[key]), NULLIF(j.parent, ''), j.lvl, j.name, NULLIF(j.screen, ''), NULLIF(j.product, ''),
           NULLIF(j.trip, ''), ISNULL(NULLIF(j.nav, ''), 'Y'), ISNULL(NULLIF(j.active, ''), 'Y'),
           CASE WHEN j.lvl = 3 THEN NULLIF(j.rights, '') END
    FROM OPENJSON(@Json, '$.menus') a
    CROSS APPLY OPENJSON(a.[value]) WITH
    (
        code VARCHAR(60) '$.code', parent VARCHAR(60) '$.parent', lvl TINYINT '$.level', name NVARCHAR(150) '$.name',
        screen VARCHAR(20) '$.screen', product VARCHAR(20) '$.product', trip VARCHAR(20) '$.trip',
        nav CHAR(1) '$.nav', active CHAR(1) '$.active', rights NVARCHAR(MAX) '$.rights'
    ) j;

    -- An older build of the app sends the rights as a separate list: "rights":[{"menu":"BOOKING_ACTIONS","key":"...","sort":1}].
    -- Turn that into MM_RIGHTS (every right "Y") so such a save never empties the submenus.
    IF ISJSON(JSON_QUERY(@Json, '$.rights')) = 1
        UPDATE m SET Rights = x.J
        FROM #m m
        CROSS APPLY (SELECT N'{' + STRING_AGG(CONVERT(NVARCHAR(MAX), N'"' + STRING_ESCAPE(j.rkey, 'json') + N'":"Y"'), N',')
                                 WITHIN GROUP (ORDER BY j.sort, j.rkey) + N'}' AS J
                     FROM OPENJSON(@Json, '$.rights') WITH (menu VARCHAR(60) '$.menu', rkey VARCHAR(100) '$.key', sort INT '$.sort') j
                     WHERE j.menu = m.Code AND j.rkey IS NOT NULL) x
        WHERE m.Lvl = 3 AND m.Rights IS NULL AND x.J IS NOT NULL;

    IF EXISTS (SELECT 1 FROM #m a WHERE a.Parent IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #m b WHERE b.Code = a.Parent))
        THROW 50002, 'usp_RP_SaveMasterMenu: a menu refers to a parent that is not in the list.', 1;
    IF EXISTS (SELECT 1 FROM #m WHERE Rights IS NOT NULL AND ISJSON(Rights) <> 1)
        THROW 50003, 'usp_RP_SaveMasterMenu: the rights of a submenu are not valid JSON.', 1;

    -- MM_SCREEN on every row: the module's screen (whatever the caller sent for tabs and submenus).
    UPDATE t SET Screen = m.Screen
    FROM #m t
    JOIN #m p ON p.Code = t.Parent
    JOIN #m m ON m.Code = CASE WHEN p.Lvl = 1 THEN p.Code ELSE p.Parent END
    WHERE t.Lvl > 1;

    DECLARE @Inserted INT = 0, @Updated INT = 0, @Deleted INT = 0, @Now DATETIME = GETDATE();

    BEGIN TRANSACTION;

    -- Changed rows (only when something differs, so MM_UPDATED_ON says when a row really changed).
    UPDATE t SET MM_LEVEL = s.Lvl, MM_NAME = s.Name, MM_SCREEN = s.Screen, MM_PRODUCT = s.Product,
                 MM_TRIP = s.Trip, MM_SHOW_IN_NAV = s.Nav, MM_ACTIVE = s.Active, MM_RIGHTS = s.Rights,
                 MM_UPDATED_BY = @User, MM_UPDATED_ON = @Now
    FROM dbo.T_M_RP_MASTER_MENU t
    JOIN #m s ON s.Code = t.MM_CODE AND t.MM_TENANT_ID = @TenantId
    LEFT JOIN dbo.T_M_RP_MASTER_MENU tp ON tp.MM_ID = t.MM_PARENT_ID
    WHERE EXISTS (SELECT t.MM_LEVEL, t.MM_NAME, t.MM_SCREEN, t.MM_PRODUCT, t.MM_TRIP, t.MM_SHOW_IN_NAV, t.MM_ACTIVE, tp.MM_CODE, t.MM_RIGHTS
                  EXCEPT
                  SELECT s.Lvl, s.Name, s.Screen, s.Product, s.Trip, s.Nav, s.Active, s.Parent, s.Rights);
    SET @Updated = @@ROWCOUNT;

    -- New rows, in the order given (MM_ID sets where they show); parents are linked below.
    INSERT INTO dbo.T_M_RP_MASTER_MENU (MM_TENANT_ID, MM_CODE, MM_PARENT_ID, MM_LEVEL, MM_NAME, MM_SCREEN, MM_PRODUCT, MM_TRIP,
                                        MM_SHOW_IN_NAV, MM_ACTIVE, MM_RIGHTS, MM_CREATED_BY, MM_CREATED_ON)
    SELECT @TenantId, s.Code, NULL, s.Lvl, s.Name, s.Screen, s.Product, s.Trip, s.Nav, s.Active, s.Rights, @User, @Now
    FROM #m s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_RP_MASTER_MENU t WHERE t.MM_TENANT_ID = @TenantId AND t.MM_CODE = s.Code)
    ORDER BY s.Lvl, s.Ord;
    SET @Inserted = @@ROWCOUNT;

    UPDATE t SET MM_PARENT_ID = p.MM_ID
    FROM dbo.T_M_RP_MASTER_MENU t
    JOIN #m s ON s.Code = t.MM_CODE AND t.MM_TENANT_ID = @TenantId
    LEFT JOIN dbo.T_M_RP_MASTER_MENU p ON p.MM_CODE = s.Parent AND p.MM_TENANT_ID = @TenantId
    WHERE ISNULL(t.MM_PARENT_ID, -1) <> ISNULL(p.MM_ID, -1);

    -- Rows no longer in the tree.
    UPDATE dbo.T_M_RP_MASTER_MENU SET MM_PARENT_ID = NULL
    WHERE MM_TENANT_ID = @TenantId AND MM_CODE NOT IN (SELECT Code FROM #m) AND MM_PARENT_ID IS NOT NULL;
    DELETE FROM dbo.T_M_RP_MASTER_MENU WHERE MM_TENANT_ID = @TenantId AND MM_CODE NOT IN (SELECT Code FROM #m);
    SET @Deleted = @@ROWCOUNT;

    COMMIT TRANSACTION;

    SELECT @Inserted AS Inserted, @Updated AS Updated, @Deleted AS Deleted,
           (SELECT COUNT(*) FROM dbo.T_M_RP_MASTER_MENU m CROSS APPLY OPENJSON(m.MM_RIGHTS) WHERE m.MM_TENANT_ID = @TenantId AND m.MM_RIGHTS IS NOT NULL) AS Rights;
END
GO
