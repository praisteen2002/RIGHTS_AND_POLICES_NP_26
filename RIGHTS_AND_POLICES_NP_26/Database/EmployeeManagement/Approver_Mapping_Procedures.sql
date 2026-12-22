/* ==========================================================================================================
   Rights & Policies: Approver Details mapping stored in dbo.T_M_APPROVER_DETAILS (2026-12-18).
   Run the whole file (SSMS: F5). Safe to run again.

   T_M_APPROVER_DETAILS holds the approver mapping of three writers, each touching only its own rows:
     - Rights & Policies (api/user/corporate-approvers/manage, dbo.usp_RP_ManageApprovers): its product codes
       ('ALL' = every product, or AIRD, AIRI, ANCI, RES, BUSD, ... sent by the app), for an employee
       (APD_EMP_CODE = employee code, APD_LEVELS NULL) or a hierarchy combination: one copy per employee it reaches
       (APD_EMP_CODE = that employee's code, APD_LEVELS = the level ids), or APD_EMP_CODE = '' while it reaches nobody.
     - Employee Creation (P_EMP_V1_SAVE / P_EMP_V1_GET) and Employee Bulk Upload / Update: the tenant's
       products (T_M_TENANT_PRODUCT: AIR, HTL, ...), per employee.
   Nothing else of the Rights & Policies approver set-up is stored here (no escalation / booking options).
   ========================================================================================================== */
SET NOCOUNT ON;
GO
IF COL_LENGTH('dbo.T_M_APPROVER_DETAILS', 'APD_LEVELS') IS NULL
    ALTER TABLE dbo.T_M_APPROVER_DETAILS ADD APD_LEVELS VARCHAR(500) NULL;   -- hierarchy combination (level ids), Rights & Policies only
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.T_M_APPROVER_DETAILS') AND name = 'IX_APD_RP_TARGET')
    CREATE INDEX IX_APD_RP_TARGET ON dbo.T_M_APPROVER_DETAILS (APD_TENANT_ID, APD_STATUS, APD_CLIENT_ID, APD_EMP_CODE)
        INCLUDE (APD_LEVELS, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_BOOKING_TYPE);
GO
/* ---------------------------------------------------------------------------------------------------------
   usp_RP_ManageApprovers
     @Action   GET  : the active mapping rows of @Products (two result sets: status, rows).
               SAVE : replaces the mapping of every target in @Targets with @Rows (all or nothing).
     @Products JSON ["ALL","AIRD",...]: the products the Rights & Policies screen owns. Rows of other products
               (Employee Creation's AIR / HTL) are never read or changed here.
     @Targets  JSON [{"c":client,"e":empCode,"l":levels}]: exactly one of e / l per target. A target sent with
               no rows loses its mapping.
     @Rows     JSON [{"c","e","l","p":product,"ap":approver email,"b":behalf-of email,"t":"APPROVAL|INTIMATION",
               "s":serial 1-9,"o":"OP,WP,...","bt":"T|D|C"}]
   Unchanged rows are not touched; changed or removed rows are set inactive (APD_STATUS 'I'); new rows are inserted.
   Result 1: STATUS 1 done / 0 refused (MESSAGE, CODE), CREATED, UPDATED. Result 2: the rows (GET) or nothing.
   --------------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RP_ManageApprovers
    @Action   VARCHAR(10),
    @TenantId CHAR(4),
    @UserId   VARCHAR(100) = NULL,
    @Products NVARCHAR(MAX) = NULL,
    @Targets  NVARCHAR(MAX) = NULL,
    @Rows     NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;

    DECLARE @p TABLE (p VARCHAR(20) NOT NULL PRIMARY KEY);
    IF ISJSON(ISNULL(@Products, N'[]')) = 1
        INSERT @p SELECT DISTINCT CAST(value AS VARCHAR(20)) FROM OPENJSON(ISNULL(@Products, N'[]')) WHERE NULLIF(LTRIM(value), '') IS NOT NULL;

    IF @Action = 'GET'
    BEGIN
        SELECT 1 AS STATUS, CAST(NULL AS NVARCHAR(400)) AS MESSAGE, CAST(NULL AS VARCHAR(20)) AS CODE, CAST(NULL AS INT) AS CREATED, CAST(NULL AS INT) AS UPDATED;
        SELECT a.APD_CLIENT_ID AS CLIENT_ID, ISNULL(a.APD_EMP_CODE, '') AS EMP_CODE, ISNULL(a.APD_LEVELS, '') AS LEVELS, a.APD_PRODUCT AS PRODUCT,
               a.APD_APPROVER AS APPROVER, a.APD_BEHALF_OF AS BEHALF_OF, ISNULL(a.APD_TYPE, 'APPROVAL') AS TYPE, ISNULL(a.APD_SERIAL, 1) AS SERIAL,
               a.APD_POLICIES AS POLICIES, a.APD_BOOKING_TYPE AS BOOKING_TYPE
        FROM dbo.T_M_APPROVER_DETAILS a WITH (NOLOCK)
        JOIN @p p ON p.p = a.APD_PRODUCT
        WHERE a.APD_TENANT_ID = @TenantId AND a.APD_STATUS = 'A'
        ORDER BY a.APD_CLIENT_ID, a.APD_EMP_CODE, a.APD_LEVELS, a.APD_PRODUCT, ISNULL(a.APD_SERIAL, 1), a.APD_RCODE;
        RETURN;
    END

    DECLARE @msg NVARCHAR(400) = NULL;
    IF @Action <> 'SAVE' SET @msg = N'Unknown action.';
    ELSE IF NOT EXISTS (SELECT 1 FROM @p) SET @msg = N'Name the products of the mapping.';
    ELSE IF ISJSON(ISNULL(@Targets, N'[]')) = 0 OR ISJSON(ISNULL(@Rows, N'[]')) = 0 SET @msg = N'The mapping is not valid JSON.';

    DECLARE @t TABLE (c VARCHAR(50) NOT NULL, e VARCHAR(50) NOT NULL, l VARCHAR(500) NOT NULL, PRIMARY KEY (c, e, l));
    DECLARE @r TABLE (i INT NOT NULL, c VARCHAR(50) NOT NULL, e VARCHAR(50) NOT NULL, l VARCHAR(500) NOT NULL, p VARCHAR(20) NOT NULL, ap VARCHAR(50) NOT NULL,
                      b VARCHAR(50) NOT NULL, t VARCHAR(20) NOT NULL, s INT NOT NULL, o VARCHAR(500) NOT NULL, bt VARCHAR(50) NOT NULL);
    IF @msg IS NULL
    BEGIN
        INSERT @t (c, e, l)
        SELECT DISTINCT LTRIM(RTRIM(ISNULL(j.c, ''))), LTRIM(RTRIM(ISNULL(j.e, ''))), LTRIM(RTRIM(ISNULL(j.l, '')))
        FROM OPENJSON(ISNULL(@Targets, N'[]')) WITH (c VARCHAR(50) '$.c', e VARCHAR(50) '$.e', l VARCHAR(500) '$.l') j;

        -- i: the row's position in the request, so approvers sharing a serial number keep their order (APD_RCODE)
        INSERT @r (i, c, e, l, p, ap, b, t, s, o, bt)
        SELECT MIN(x.i), x.c, x.e, x.l, x.p, x.ap, x.b, x.t, x.s, x.o, x.bt
        FROM (SELECT CAST(k.[key] AS INT) AS i, LTRIM(RTRIM(ISNULL(j.c, ''))) AS c, LTRIM(RTRIM(ISNULL(j.e, ''))) AS e, LTRIM(RTRIM(ISNULL(j.l, ''))) AS l,
                     ISNULL(j.p, '') AS p, LTRIM(RTRIM(ISNULL(j.ap, ''))) AS ap, LTRIM(RTRIM(ISNULL(j.b, ''))) AS b, UPPER(ISNULL(NULLIF(j.t, ''), 'APPROVAL')) AS t,
                     ISNULL(j.s, 1) AS s, ISNULL(j.o, '') AS o, ISNULL(j.bt, '') AS bt
              FROM OPENJSON(ISNULL(@Rows, N'[]')) k
              CROSS APPLY OPENJSON(k.value)
                   WITH (c VARCHAR(50) '$.c', e VARCHAR(50) '$.e', l VARCHAR(500) '$.l', p VARCHAR(20) '$.p', ap VARCHAR(50) '$.ap', b VARCHAR(50) '$.b',
                         t VARCHAR(20) '$.t', s INT '$.s', o VARCHAR(500) '$.o', bt VARCHAR(50) '$.bt') j) x
        GROUP BY x.c, x.e, x.l, x.p, x.ap, x.b, x.t, x.s, x.o, x.bt;

        IF NOT EXISTS (SELECT 1 FROM @t) SET @msg = N'There is nothing to save.';
        ELSE IF EXISTS (SELECT 1 FROM @t WHERE c = '' OR (e = '' AND l = ''))
            SET @msg = N'A mapping is for an employee and / or a hierarchy combination of a corporate.';
        ELSE IF EXISTS (SELECT 1 FROM @t t WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT x WITH (NOLOCK) WHERE x.CLI_TENANT_ID = @TenantId AND x.CLI_ID = t.c))
            SET @msg = N'A corporate of the mapping was not found.';
        ELSE IF EXISTS (SELECT 1 FROM @r r WHERE NOT EXISTS (SELECT 1 FROM @t t WHERE t.c = r.c AND t.e = r.e AND t.l = r.l))
            SET @msg = N'A mapping row is not for one of the targets sent.';
        ELSE IF EXISTS (SELECT 1 FROM @r r WHERE NOT EXISTS (SELECT 1 FROM @p p WHERE p.p = r.p))
            SET @msg = N'A mapping row has a product this screen does not manage.';
        ELSE IF EXISTS (SELECT 1 FROM @r WHERE ap = '' OR t NOT IN ('APPROVAL', 'INTIMATION') OR s NOT BETWEEN 1 AND 9 OR bt NOT IN ('', 'EB', 'TD', 'TC') OR b = ap)
            SET @msg = N'A mapping row is not valid (approver, type, serial 1-9, book type T / D / C).';
    END

    IF @msg IS NOT NULL
    BEGIN
        SELECT 0 AS STATUS, @msg AS MESSAGE, 'VALIDATION' AS CODE, CAST(NULL AS INT) AS CREATED, CAST(NULL AS INT) AS UPDATED;
        SELECT TOP (0) CAST(NULL AS VARCHAR(50)) AS CLIENT_ID;
        RETURN;
    END

    DECLARE @Now DATETIME = GETDATE(), @By VARCHAR(100) = LEFT(ISNULL(@UserId, 'Rights & Policies'), 100), @upd INT = 0, @ins INT = 0;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @lock INT;
        EXEC @lock = sp_getapplock @Resource = N'RP_APPROVERS', @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
        IF @lock < 0
        BEGIN
            ROLLBACK TRANSACTION;
            SELECT 0 AS STATUS, N'Another approver save is running. Try again.' AS MESSAGE, 'BUSY' AS CODE, CAST(NULL AS INT) AS CREATED, CAST(NULL AS INT) AS UPDATED;
            SELECT TOP (0) CAST(NULL AS VARCHAR(50)) AS CLIENT_ID;
            RETURN;
        END

        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @By, APD_UPDATED_DATE = @Now
        FROM dbo.T_M_APPROVER_DETAILS x
        JOIN @t t ON t.c = x.APD_CLIENT_ID AND t.e = ISNULL(x.APD_EMP_CODE, '') AND t.l = ISNULL(x.APD_LEVELS, '')
        JOIN @p p ON p.p = x.APD_PRODUCT
        WHERE x.APD_TENANT_ID = @TenantId AND x.APD_STATUS = 'A'
          AND NOT EXISTS (SELECT 1 FROM @r r
                          WHERE r.c = x.APD_CLIENT_ID AND r.e = ISNULL(x.APD_EMP_CODE, '') AND r.l = ISNULL(x.APD_LEVELS, '') AND r.p = x.APD_PRODUCT
                            AND r.ap = x.APD_APPROVER AND r.b = ISNULL(x.APD_BEHALF_OF, '') AND r.t = ISNULL(x.APD_TYPE, 'APPROVAL')
                            AND r.s = ISNULL(x.APD_SERIAL, 1) AND r.o = ISNULL(x.APD_POLICIES, '') AND r.bt = ISNULL(x.APD_BOOKING_TYPE, ''));
        SET @upd = @@ROWCOUNT;

        INSERT INTO dbo.T_M_APPROVER_DETAILS
            (APD_EMP_CODE, APD_LEVELS, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS,
             APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
        SELECT r.e, NULLIF(r.l, ''), r.c, r.p, r.ap, NULLIF(r.b, ''), r.t, r.s, NULLIF(r.o, ''), 'A', @By, @Now, NULLIF(r.bt, ''), @TenantId
        FROM @r r
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                          WHERE x.APD_TENANT_ID = @TenantId AND x.APD_STATUS = 'A' AND x.APD_CLIENT_ID = r.c AND ISNULL(x.APD_EMP_CODE, '') = r.e
                            AND ISNULL(x.APD_LEVELS, '') = r.l AND x.APD_PRODUCT = r.p AND x.APD_APPROVER = r.ap AND ISNULL(x.APD_BEHALF_OF, '') = r.b
                            AND ISNULL(x.APD_TYPE, 'APPROVAL') = r.t AND ISNULL(x.APD_SERIAL, 1) = r.s AND ISNULL(x.APD_POLICIES, '') = r.o
                            AND ISNULL(x.APD_BOOKING_TYPE, '') = r.bt)
        ORDER BY r.i;
        SET @ins = @@ROWCOUNT;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH

    SELECT 1 AS STATUS, CAST(NULL AS NVARCHAR(400)) AS MESSAGE, CAST(NULL AS VARCHAR(20)) AS CODE, @ins AS CREATED, @upd AS UPDATED;
    SELECT TOP (0) CAST(NULL AS VARCHAR(50)) AS CLIENT_ID;
END
GO

/* ---------------------------------------------------------------------------------------------------------
   Employee Creation keeps to its own products (the tenant's, T_M_TENANT_PRODUCT): P_EMP_V1_SAVE no longer sets the
   Rights & Policies mapping rows of the employee inactive, P_EMP_V1_GET no longer returns them.
   Live TENANT_APP_DEV definitions of 2026-12-18 with only those lines added.
   --------------------------------------------------------------------------------------------------------- */

/* ----------------------------------------------------------------------------------------------------- SAVE (insert / update) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_SAVE
    @TenantId         CHAR(4),
    @UserId           VARCHAR(15),            -- OTA user (scope)
    @ByName           VARCHAR(100),           -- app user written to *_CREATED_BY / *_UPDATED_BY
    @EmpRcode         BIGINT       = NULL,    -- NULL = insert, else the employee to update
    @Version          INT          = NULL,    -- update: EMP_VERSION the form was loaded with (NULL = no check)
    @ClientId         VARCHAR(15)  = NULL,    -- insert only: corporate (read-only afterwards)
    @EmployeeCode     VARCHAR(50)  = NULL,    -- insert only: employee code (read-only afterwards)
    @Title            VARCHAR(10)  = NULL,
    @FirstName        VARCHAR(100) = NULL,
    @LastName         VARCHAR(100) = NULL,
    @Email            VARCHAR(150) = NULL,
    @Phone            VARCHAR(20)  = NULL,    -- "+91 9876543210"
    @AltEmail         VARCHAR(150) = NULL,
    @OfficePhone      VARCHAR(20)  = NULL,
    @Address          VARCHAR(250) = NULL,    -- address line 1 + CHAR(10) + line 2
    @AddressLandmark  VARCHAR(150) = NULL,
    @AddressCity      VARCHAR(100) = NULL,
    @AddressState     VARCHAR(100) = NULL,
    @AddressPin       VARCHAR(20)  = NULL,
    @AddressCountry   VARCHAR(100) = NULL,    -- ISO-2
    @AddressType      VARCHAR(20)  = NULL,    -- HOME | BUSINESS
    @Gender           VARCHAR(10)  = NULL,
    @EmergencyName    VARCHAR(100) = NULL,
    @EmergencyRelation VARCHAR(50) = NULL,
    @EmergencyPhone   VARCHAR(20)  = NULL,    -- "+91 9876543210"
    @DateOfBirth      DATE         = NULL,
    @Nationality      VARCHAR(100) = NULL,
    @Language         VARCHAR(10)  = NULL,
    @PassengerType    VARCHAR(20)  = NULL,
    @DateOfJoining    DATE         = NULL,
    @Par              VARCHAR(50)  = NULL,
    @NcDomTitle       VARCHAR(10)  = NULL,
    @NcDomFirstName   VARCHAR(100) = NULL,
    @NcDomLastName    VARCHAR(100) = NULL,    -- @NcDom* = domestic name
    @NcIntlTitle      VARCHAR(10)  = NULL,    -- international name
    @NcIntlFirstName  VARCHAR(100) = NULL,
    @NcIntlLastName   VARCHAR(100) = NULL,
    @BookType         VARCHAR(50)  = NULL,
    @IsTravelArranger BIT          = 0,
    @IsTravelApprover BIT          = 0,
    @IsApiUser        BIT          = NULL,   -- API user: INSERT NULL = 0, UPDATE NULL = keep
    @AllowLogin       BIT          = 0,
    @Meal             VARCHAR(50)  = NULL,
    @Wheelchair       BIT          = 0,
    @SeatWindow       INT          = NULL,    -- NULL not chosen, 0 chosen without priority, 1..3 priority
    @SeatMiddle       INT          = NULL,
    @SeatAisle        INT          = NULL,
    @OnBehalfEmail    VARCHAR(150) = NULL,    -- also gets the employee's confirmations and notifications
    @Hierarchy        NVARCHAR(MAX) = NULL,   -- [{"k":"<LVM_ID>","v":"<LVL_CODE>"}]
    @Documents        NVARCHAR(MAX) = NULL,   -- [{"t":"P","n":"<number>","c":"IN","e":"2031-01-31"}]: all documents; stored ones not listed are soft-deleted
    @Ffn              NVARCHAR(MAX) = NULL,   -- [{"a":"<airline>","n":"<number>"}]
    @Approvals        NVARCHAR(MAX) = NULL,   -- all approvers, one entry each, in order (i):
                                              -- [{"i":0,"p":"AIR","ap":"<email>","t":"APPROVAL","s":1,"b":"<behalf of email>","o":"OP,NC","bt":"T,D"}]
    @Result           INT          OUTPUT,    -- 0 ok, 1 not found / no access, 2 changed by someone else, 3 email taken, 4 code taken, 5 invalid hierarchy value
    @NewRcode         BIGINT       OUTPUT,
    @NewEmpId         VARCHAR(50)  OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @Result = NULL, @NewRcode = NULL, @NewEmpId = NULL;

    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NULLIF(@Email, '') IS NULL OR NULLIF(@FirstName, '') IS NULL OR NULLIF(@LastName, '') IS NULL
        THROW 50202, 'First name, last name and email are required.', 1;

    -- travel documents
    DECLARE @NoExpiry DATE = CASE WHEN COLUMNPROPERTY(OBJECT_ID('dbo.T_M_TRAVELLER_DOCUMENT'), 'PDO_EXPIRY_DATE', 'AllowsNull') = 1 THEN NULL ELSE '99991231' END;
    DECLARE @dj TABLE (t VARCHAR(10), n VARCHAR(50), c CHAR(2), e DATE);
    INSERT INTO @dj (t, n, c, e)
    SELECT NULLIF(j.t, ''), NULLIF(j.n, ''), NULLIF(j.c, ''), j.e
    FROM OPENJSON(ISNULL(@Documents, N'[]')) WITH (t VARCHAR(10) '$.t', n VARCHAR(50) '$.n', c CHAR(2) '$.c', e DATE '$.e') j;
    IF EXISTS (SELECT 1 FROM @dj WHERE t IS NULL OR t NOT IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T') OR n IS NULL OR c IS NULL OR (t IN ('P', 'V') AND e IS NULL))
        THROW 50203, 'A travel document needs a known type, its number and issuing country; a passport or visa also needs its expiry date.', 1;
    DECLARE @d TABLE (t VARCHAR(10) NOT NULL, n VARBINARY(512) NOT NULL, c CHAR(2) NOT NULL, e DATE NULL);
    INSERT INTO @d (t, n, c, e) SELECT t, CAST(n AS VARBINARY(512)), c, ISNULL(MAX(e), @NoExpiry) FROM @dj GROUP BY t, CAST(n AS VARBINARY(512)), c;

    DECLARE @Now  DATETIME     = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME);
    DECLARE @Now2 DATETIME2(7) = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME2(7));
    DECLARE @By15 VARCHAR(15)  = LEFT(@ByName, 15);

    -- an update keeps the stored corporate and code, whatever was passed
    IF @EmpRcode IS NOT NULL
    BEGIN
        SELECT @ClientId = NULL, @EmployeeCode = NULL;
        SELECT @ClientId = EMP_CLIENT_ID, @EmployeeCode = EMP_EMPLOYEE_CODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1
        WHERE EMP_RCODE = @EmpRcode AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
    END
    ELSE IF NULLIF(@EmployeeCode, '') IS NULL
        THROW 50204, 'Employee code is required.', 1;

    IF @ClientId IS NULL OR NOT EXISTS (
        SELECT 1 FROM dbo.T_M_CLIENT c
        WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = @ClientId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
    BEGIN
        SET @Result = 1; RETURN;
    END

    -- hierarchy: every chosen value must be one of the corporate's mapped values (same list the screen shows)
    CREATE TABLE #lv (CorporateId VARCHAR(15), LevelMasterId VARCHAR(20), LevelName NVARCHAR(400), DisplayOrder BIGINT, IsCostCenter BIT,
                      ValueId VARCHAR(20), ValueRcode BIGINT, ValueCode NVARCHAR(100), ValueName NVARCHAR(400));
    INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TenantId, @UserId = @UserId, @ClientId = @ClientId;

    DECLARE @h TABLE (k VARCHAR(20) NOT NULL, v VARCHAR(20) NOT NULL);
    INSERT INTO @h (k, v)
    SELECT DISTINCT j.k, j.v FROM OPENJSON(ISNULL(@Hierarchy, N'[]')) WITH (k VARCHAR(20) '$.k', v VARCHAR(20) '$.v') j
    WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL;

    IF EXISTS (SELECT 1 FROM @h h WHERE NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = h.k AND l.ValueCode = h.v))
       OR EXISTS (SELECT 1 FROM @h GROUP BY k HAVING COUNT(*) > 1)          -- one value per level heading
    BEGIN
        SET @Result = 5; RETURN;
    END

    -- every chosen level, however many the corporate has, in the corporate's display order:
    -- [{"levelMasterId":"<LVM_ID>","levelCode":"<LVL_CODE>"}, ...]; NULL when none was chosen
    DECLARE @LevelDetails NVARCHAR(4000) = (
        SELECT h.k AS levelMasterId, h.v AS levelCode
        FROM @h h JOIN (SELECT LevelMasterId, MIN(DisplayOrder) AS d FROM #lv GROUP BY LevelMasterId) m ON m.LevelMasterId = h.k
        ORDER BY m.d, h.k
        FOR JSON PATH);

    DECLARE @CostCenter VARCHAR(50), @OrgUnit VARCHAR(50), @Grade VARCHAR(50);
    WITH m AS (SELECT LevelMasterId, MIN(DisplayOrder) AS d, MAX(CAST(IsCostCenter AS INT)) AS cc FROM #lv GROUP BY LevelMasterId),
         r AS (SELECT LevelMasterId, cc, ROW_NUMBER() OVER (PARTITION BY cc ORDER BY d, LevelMasterId) AS rn FROM m)
    SELECT @CostCenter = MAX(CASE WHEN r.cc = 1 AND r.rn = 1 THEN h.v END),
           @OrgUnit    = MAX(CASE WHEN r.cc = 0 AND r.rn = 1 THEN h.v END),
           @Grade      = MAX(CASE WHEN r.cc = 0 AND r.rn = 2 THEN h.v END)
    FROM @h h JOIN r ON r.LevelMasterId = h.k;

    DECLARE @f TABLE (a VARCHAR(10) NOT NULL, n VARCHAR(50) NOT NULL);
    INSERT INTO @f (a, n)
    SELECT DISTINCT j.a, j.n FROM OPENJSON(ISNULL(@Ffn, N'[]')) WITH (a VARCHAR(10) '$.a', n VARCHAR(50) '$.n') j
    WHERE NULLIF(j.a, '') IS NOT NULL AND NULLIF(j.n, '') IS NOT NULL;

    -- approvers, in the format the Rights & Policies console and the bulk upload use: product AIR / HTL, type APPROVAL / INTIMATION,
    -- serial = level (same level = in parallel), policies ALL or codes, book types as codes
    DECLARE @a TABLE (i INT NOT NULL, p VARCHAR(20) NOT NULL, ap VARCHAR(50) NOT NULL, t VARCHAR(20) NOT NULL, s INT NOT NULL, b VARCHAR(50) NOT NULL, o VARCHAR(500) NOT NULL, bt VARCHAR(50) NOT NULL);
    INSERT INTO @a (i, p, ap, t, s, b, o, bt)
    SELECT MIN(ISNULL(j.i, 0)), j.p, j.ap, ISNULL(NULLIF(j.t, ''), 'APPROVAL'), ISNULL(j.s, 1), ISNULL(j.b, ''), ISNULL(NULLIF(j.o, ''), 'ALL'), ISNULL(j.bt, '')
    FROM OPENJSON(ISNULL(@Approvals, N'[]'))
         WITH (i INT '$.i', p VARCHAR(20) '$.p', ap VARCHAR(50) '$.ap', t VARCHAR(20) '$.t', s INT '$.s', b VARCHAR(50) '$.b', o VARCHAR(500) '$.o', bt VARCHAR(50) '$.bt') j
    WHERE NULLIF(j.p, '') IS NOT NULL AND NULLIF(j.ap, '') IS NOT NULL
    GROUP BY j.p, j.ap, ISNULL(NULLIF(j.t, ''), 'APPROVAL'), ISNULL(j.s, 1), ISNULL(j.b, ''), ISNULL(NULLIF(j.o, ''), 'ALL'), ISNULL(j.bt, '');
    IF EXISTS (SELECT 1 FROM @a WHERE t NOT IN ('APPROVAL', 'INTIMATION'))
        THROW 50205, 'Approver type must be APPROVAL or INTIMATION.', 1;

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpV1;

        -- uniqueness (no unique index exists on these columns, so it is checked here under a range lock)
        IF EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
                   WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_EMAIL = @Email
                     AND (@EmpRcode IS NULL OR EMP_RCODE <> @EmpRcode))
        BEGIN
            SET @Result = 3; GOTO Undo;
        END
        IF @EmpRcode IS NULL AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
                   WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_CLIENT_ID = @ClientId AND EMP_EMPLOYEE_CODE = @EmployeeCode)
        BEGIN
            SET @Result = 4; GOTO Undo;
        END

        IF @EmpRcode IS NOT NULL
        BEGIN
            DECLARE @Current INT;
            SELECT @Current = ISNULL(EMP_VERSION, 1) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
            WHERE EMP_RCODE = @EmpRcode AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
            IF @Current IS NULL BEGIN SET @Result = 1; GOTO Undo; END
            IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END

            UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1
            SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END,
                EMP_TITLE = @Title, EMP_FIRST_NAME = @FirstName, EMP_LAST_NAME = @LastName, EMP_EMAIL = @Email, EMP_PHONE_NO = @Phone,
                EMP_ORG_UNIT_ID = @OrgUnit, EMP_GRADE_ID = @Grade, EMP_DEFAULT_COST_CENTER_ID = @CostCenter,
                EMP_LEVEL_DETAILS = @LevelDetails,
                EMP_IS_TRAVEL_ARRANGER = @IsTravelArranger,
                EMP_LANGUAGE_ID = @Language, EMP_BOOK_TYPE = @BookType, EMP_DATE_OF_BIRTH = @DateOfBirth, EMP_NATIONALITY = @Nationality,
                EMP_ALT_EMAIL = @AltEmail, EMP_OFFICE_PHONE_NO = @OfficePhone, EMP_ADDRESS_LINE = @Address,
                EMP_ADDRESS_LANDMARK = @AddressLandmark, EMP_ADDRESS_CITY = @AddressCity, EMP_ADDRESS_STATE = @AddressState,
                EMP_ADDRESS_PIN = @AddressPin, EMP_ADDRESS_COUNTRY = @AddressCountry, EMP_ADDRESS_TYPE = @AddressType,
                EMP_GENDER = @Gender, EMP_EMERGENCY_NAME = @EmergencyName, EMP_EMERGENCY_RELATION = @EmergencyRelation, EMP_EMERGENCY_PHONE_NO = @EmergencyPhone,
                EMP_DATE_OF_JOINING = @DateOfJoining, EMP_PAR = @Par,
                EMP_DOM_TITLE = @NcDomTitle, EMP_DOM_FIRST_NAME = @NcDomFirstName, EMP_DOM_LAST_NAME = @NcDomLastName,
                EMP_INTL_TITLE = @NcIntlTitle, EMP_INTL_FIRST_NAME = @NcIntlFirstName, EMP_INTL_LAST_NAME = @NcIntlLastName,
                EMP_PASSENGER_TYPE = @PassengerType, EMP_IS_TRAVEL_APPROVER = @IsTravelApprover, EMP_IS_API_USER = ISNULL(@IsApiUser, EMP_IS_API_USER),
                EMP_MEAL_PREFERENCE = @Meal, EMP_WHEELCHAIR = CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                EMP_SEAT_WINDOW_PRIORITY = @SeatWindow, EMP_SEAT_MIDDLE_PRIORITY = @SeatMiddle, EMP_SEAT_AISLE_PRIORITY = @SeatAisle,
                EMP_ON_BEHALF_EMAIL = @OnBehalfEmail,
                EMP_UPDATED_BY = @ByName, EMP_UPDATED_DATE = @Now, EMP_VERSION = @Current + 1
            WHERE EMP_RCODE = @EmpRcode;
        END
        ELSE
        BEGIN
            DECLARE @EmpId VARCHAR(15);
            EXEC dbo.P_UPDATE_NEXT_REFERENCE_CODE @TenantCode = @TenantId, @EntityType = 'E', @Code = @EmpId OUTPUT;

            INSERT INTO dbo.T_M_EMPLOYEE_DETAILS_V1
                (EMP_TENANT_ID, EMP_ID, EMP_CLIENT_ID, EMP_USERNAME, EMP_LOGIN_STATUS, EMP_SECURITY_STAMP,
                 EMP_TITLE, EMP_FIRST_NAME, EMP_LAST_NAME, EMP_EMAIL, EMP_PHONE_NO, EMP_EMPLOYEE_CODE,
                 EMP_ORG_UNIT_ID, EMP_GRADE_ID, EMP_DEFAULT_COST_CENTER_ID, EMP_IS_TRAVEL_ARRANGER, EMP_STATUS,
                 EMP_CREATED_BY, EMP_CREATED_DATE, EMP_IS_DELETED, EMP_VERSION, EMP_LANGUAGE_ID, EMP_BOOK_TYPE,
                 EMP_DATE_OF_BIRTH, EMP_NATIONALITY, EMP_ALT_EMAIL, EMP_OFFICE_PHONE_NO, EMP_ADDRESS_LINE,
                 EMP_DATE_OF_JOINING, EMP_PAR, EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME,
                 EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER, EMP_IS_API_USER, EMP_MEAL_PREFERENCE, EMP_WHEELCHAIR,
                 EMP_SEAT_WINDOW_PRIORITY, EMP_SEAT_MIDDLE_PRIORITY, EMP_SEAT_AISLE_PRIORITY,
                 EMP_ADDRESS_LANDMARK, EMP_ADDRESS_CITY, EMP_ADDRESS_STATE, EMP_ADDRESS_PIN, EMP_ADDRESS_COUNTRY, EMP_ADDRESS_TYPE,
                 EMP_GENDER, EMP_EMERGENCY_NAME, EMP_EMERGENCY_RELATION, EMP_EMERGENCY_PHONE_NO, EMP_LEVEL_DETAILS,
                 EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME, EMP_ON_BEHALF_EMAIL)
            VALUES
                (@TenantId, @EmpId, @ClientId, @Email, CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END, CONVERT(VARCHAR(36), NEWID()),
                 @Title, @FirstName, @LastName, @Email, @Phone, @EmployeeCode,
                 @OrgUnit, @Grade, @CostCenter, @IsTravelArranger, 'A',
                 @ByName, @Now, 0, 1, @Language, @BookType,
                 @DateOfBirth, @Nationality, @AltEmail, @OfficePhone, @Address,
                 @DateOfJoining, @Par, @NcDomTitle, @NcDomFirstName, @NcDomLastName,
                 @PassengerType, @IsTravelApprover, ISNULL(@IsApiUser, 0), @Meal, CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                 @SeatWindow, @SeatMiddle, @SeatAisle,
                 @AddressLandmark, @AddressCity, @AddressState, @AddressPin, @AddressCountry, @AddressType,
                 @Gender, @EmergencyName, @EmergencyRelation, @EmergencyPhone, @LevelDetails,
                 @NcIntlTitle, @NcIntlFirstName, @NcIntlLastName, @OnBehalfEmail);

            SET @EmpRcode = CAST(SCOPE_IDENTITY() AS BIGINT);
            SET @NewEmpId = @EmpId;
        END

        DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10));    -- PDO_TRAVELLER_ID / FFN_USD_CODE

        -- travel documents, matched on type + number + country: removed (or renumbered) ones are soft-deleted,
        -- a changed expiry date is updated, new ones are inserted; unchanged rows are not touched
        UPDATE x SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND x.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
          AND NOT EXISTS (SELECT 1 FROM @d d WHERE d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID);
        UPDATE x SET PDO_EXPIRY_DATE = d.e, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x JOIN @d d ON d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND ISNULL(x.PDO_EXPIRY_DATE, '99991231') <> ISNULL(d.e, '99991231');
        INSERT INTO dbo.T_M_TRAVELLER_DOCUMENT
            (PDO_TENANT_ID, PDO_TRAVELLER_ID, PDO_DOCUMENT_TYPE, PDO_DOCUMENT_NUMBER, PDO_ISSUING_COUNTRY_ID, PDO_EXPIRY_DATE, PDO_IS_PRIMARY, PDO_CREATED_BY)
        SELECT @TenantId, @Owner, d.t, d.n, d.c, d.e, CASE WHEN d.t = 'P' THEN 1 ELSE 0 END, @By15
        FROM @d d
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_TRAVELLER_DOCUMENT x
                          WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_TRAVELLER_ID = @Owner AND x.PDO_IS_DELETED = 0
                            AND x.PDO_DOCUMENT_TYPE = d.t AND x.PDO_DOCUMENT_NUMBER = d.n AND x.PDO_ISSUING_COUNTRY_ID = d.c);

        -- frequent flyer numbers: removed ones are deactivated, returning ones reactivated, new ones inserted
        UPDATE x SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_USD_CODE = @Owner AND x.FFN_ACTIVE_STATUS = 1
          AND NOT EXISTS (SELECT 1 FROM @f f WHERE f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE AND x.FFN_COMPANY_CODE = @ClientId);
        UPDATE x SET FFN_ACTIVE_STATUS = 1, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x JOIN @f f ON f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_COMPANY_CODE = @ClientId AND x.FFN_USD_CODE = @Owner AND x.FFN_ACTIVE_STATUS = 0;
        INSERT INTO dbo.T_M_FFN (FFN_TENANT_ID, FFN_COMPANY_CODE, FFN_USD_CODE, FFN_AIRLINE_ID, FFN_CODE, FFN_CREATED_DATE, FFN_ACTIVE_STATUS, FFN_CREATED_BY)
        SELECT @TenantId, @ClientId, @Owner, f.a, f.n, @Now, 1, @ByName
        FROM @f f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_FFN x WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_COMPANY_CODE = @ClientId
                            AND x.FFN_USD_CODE = @Owner AND x.FFN_AIRLINE_ID = f.a AND x.FFN_CODE = f.n);

        -- approvers: unchanged rows are not touched, changed or removed ones are set inactive, new ones are inserted
        -- (APD_BEHALF_OF of some uploaded rows holds 'N' for "nobody": anything that is not an email counts as empty)
        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        FROM dbo.T_M_APPROVER_DETAILS x
        WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @EmployeeCode AND x.APD_STATUS = 'A'
          -- only Employee Creation's products (the tenant's): Rights & Policies mapping rows of this employee are left alone
          AND (x.APD_PRODUCT IN (SELECT tp.TPD_PRODUCT_ID FROM dbo.T_M_TENANT_PRODUCT tp WHERE tp.TPD_TENANT_ID = @TenantId) OR x.APD_PRODUCT IN (SELECT a2.p FROM @a a2))
          AND NOT EXISTS (SELECT 1 FROM @a a WHERE a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''));
        INSERT INTO dbo.T_M_APPROVER_DETAILS
            (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
        SELECT @EmployeeCode, @ClientId, a.p, a.ap, NULLIF(a.b, ''), a.t, a.s, a.o, 'A', @ByName, @Now, NULLIF(a.bt, ''), @TenantId
        FROM @a a
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                          WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @EmployeeCode AND x.APD_STATUS = 'A'
                            AND a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''))
        ORDER BY a.i;

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SELECT @Result = 0, @NewRcode = @EmpRcode;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
        THROW;
    END CATCH

Undo:   -- an expected outcome (duplicate, conflict, not found): undo only this procedure's own work
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpV1;
END
GO


/* ----------------------------------------------------------------------------------------------------- FETCH ONE (edit screen) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_GET
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @EmpRcode BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;

    DECLARE @ClientId VARCHAR(50), @Code VARCHAR(50), @Org VARCHAR(50), @Grade VARCHAR(50), @Cc VARCHAR(50), @Levels NVARCHAR(4000);
    SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_EMPLOYEE_CODE, @Org = e.EMP_ORG_UNIT_ID, @Grade = e.EMP_GRADE_ID, @Cc = e.EMP_DEFAULT_COST_CENTER_ID,
           @Levels = e.EMP_LEVEL_DETAILS
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
    IF @ClientId IS NULL SET @EmpRcode = -1;              -- not found or out of scope: every result set comes back empty

    DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10));

    -- 1. employee
    SELECT e.EMP_RCODE, e.EMP_ID, e.EMP_CLIENT_ID, e.EMP_EMPLOYEE_CODE, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_PHONE_NO, e.EMP_ALT_EMAIL, e.EMP_OFFICE_PHONE_NO, e.EMP_ADDRESS_LINE, e.EMP_DATE_OF_BIRTH, e.EMP_NATIONALITY,
           e.EMP_LANGUAGE_ID, e.EMP_PASSENGER_TYPE, e.EMP_DATE_OF_JOINING, e.EMP_PAR,
           e.EMP_DOM_TITLE, e.EMP_DOM_FIRST_NAME, e.EMP_DOM_LAST_NAME, e.EMP_INTL_TITLE, e.EMP_INTL_FIRST_NAME, e.EMP_INTL_LAST_NAME,
           e.EMP_BOOK_TYPE, e.EMP_IS_TRAVEL_ARRANGER, e.EMP_IS_TRAVEL_APPROVER, e.EMP_IS_API_USER, e.EMP_LOGIN_STATUS,
           e.EMP_MEAL_PREFERENCE, e.EMP_WHEELCHAIR, e.EMP_SEAT_WINDOW_PRIORITY, e.EMP_SEAT_MIDDLE_PRIORITY, e.EMP_SEAT_AISLE_PRIORITY,
           e.EMP_ON_BEHALF_EMAIL, ISNULL(e.EMP_VERSION, 1) AS EMP_VERSION,
           e.EMP_ADDRESS_LANDMARK, e.EMP_ADDRESS_CITY, e.EMP_ADDRESS_STATE, e.EMP_ADDRESS_PIN, e.EMP_ADDRESS_COUNTRY, e.EMP_ADDRESS_TYPE,
           e.EMP_GENDER, e.EMP_EMERGENCY_NAME, e.EMP_EMERGENCY_RELATION, e.EMP_EMERGENCY_PHONE_NO
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode;

    -- 2. hierarchy (level master, LVL_CODE): every level from EMP_LEVEL_DETAILS; rows saved before that column
    --    existed fall back to matching the three fixed columns
    SELECT j.k, j.v
    FROM OPENJSON(CASE WHEN @ClientId IS NOT NULL THEN @Levels END)
         WITH (k VARCHAR(20) '$.levelMasterId', v VARCHAR(20) '$.levelCode') j
    WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL
    UNION ALL
    SELECT DISTINCT l.LVL_LEVEL_MASTER_ID, l.LVL_CODE
    FROM dbo.T_M_LEVEL l
    WHERE @Levels IS NULL AND @ClientId IS NOT NULL AND l.LVL_TENANT_ID = @TenantId AND l.LVL_CLIENT_ID = @ClientId AND l.LVL_IS_DELETED = 0
      AND l.LVL_CODE IN (@Org, @Grade, @Cc);

    -- 3. travel documents (the primary one of a type first, else the newest)
    SELECT d.PDO_DOCUMENT_TYPE, CAST(d.PDO_DOCUMENT_NUMBER AS VARCHAR(512)) AS Number, d.PDO_ISSUING_COUNTRY_ID,
           CAST(NULLIF(d.PDO_EXPIRY_DATE, '99991231') AS DATE) AS ExpiryDate
    FROM dbo.T_M_TRAVELLER_DOCUMENT d
    WHERE d.PDO_TENANT_ID = @TenantId AND d.PDO_TRAVELLER_ID = @Owner AND d.PDO_IS_DELETED = 0
      AND d.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
    ORDER BY d.PDO_IS_PRIMARY DESC, d.PDO_RCODE DESC;

    -- 4. frequent flyer numbers
    SELECT f.FFN_AIRLINE_ID, f.FFN_CODE
    FROM dbo.T_M_FFN f
    WHERE f.FFN_TENANT_ID = @TenantId AND f.FFN_COMPANY_CODE = @ClientId AND f.FFN_USD_CODE = @Owner AND f.FFN_ACTIVE_STATUS = 1
    ORDER BY f.FFN_CREATED_DATE, f.FFN_AIRLINE_ID;

    -- 5. approvers
    SELECT a.APD_PRODUCT, ISNULL(a.APD_SERIAL, 1) AS APD_SERIAL, a.APD_APPROVER, ISNULL(a.APD_TYPE, 'APPROVAL') AS APD_TYPE,
           CASE WHEN a.APD_BEHALF_OF LIKE '%@%' THEN a.APD_BEHALF_OF END AS APD_BEHALF_OF, ISNULL(a.APD_POLICIES, 'ALL') AS APD_POLICIES, a.APD_BOOKING_TYPE
    FROM dbo.T_M_APPROVER_DETAILS a
    WHERE a.APD_TENANT_ID = @TenantId AND a.APD_CLIENT_ID = @ClientId AND a.APD_EMP_CODE = @Code AND a.APD_STATUS = 'A'
      AND a.APD_PRODUCT IN (SELECT tp.TPD_PRODUCT_ID FROM dbo.T_M_TENANT_PRODUCT tp WHERE tp.TPD_TENANT_ID = @TenantId)   -- Employee Creation's products only
    ORDER BY a.APD_PRODUCT, a.APD_SERIAL, a.APD_RCODE;
END
GO
