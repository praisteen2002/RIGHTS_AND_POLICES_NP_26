/* ==========================================================================================================
   BETA FIX, 2026-12-18: "Cannot resolve the collation conflict between SQL_Latin1_General_CP1_CI_AS and
   Latin1_General_CI_AI" (Msg 468) in P_EMP_V1_SAVE line 119 = New Employee -> Save fails (CBT 500).
   Cause: Beta's database collation (Latin1_General_CI_AI) differs from its server / tempdb (SQL_Latin1_General_CP1_CI_AS);
   the procedures' temporary tables (#lv ...) took tempdb's collation and were compared with the database's columns.
   Fix: every text column of those temporary tables is now COLLATE DATABASE_DEFAULT. Nothing else in them changed.
     P_EMP_V1_SAVE, P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS, P_EBU_EMPLOYEE_UPDATE_PROCESS, P_EBU_EMPLOYEE_STATUS_PROCESS, P_EBU_EMPLOYEE_TRANSFER_PROCESS
   Run on the BETA database (SSMS, F5). Safe to run again; permissions kept (CREATE OR ALTER).
   ========================================================================================================== */
SET NOCOUNT ON;
GO
PRINT CONCAT('Database: ', DB_NAME(), ' (', CONVERT(VARCHAR(100), DATABASEPROPERTYEX(DB_NAME(), 'Collation')), '), server: ', CONVERT(VARCHAR(100), SERVERPROPERTY('Collation')));
GO
-- ---------- dbo.P_EMP_V1_SAVE
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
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
    CREATE TABLE #lv (CorporateId VARCHAR(15) COLLATE DATABASE_DEFAULT, LevelMasterId VARCHAR(20) COLLATE DATABASE_DEFAULT, LevelName NVARCHAR(400) COLLATE DATABASE_DEFAULT, DisplayOrder BIGINT, IsCostCenter BIT,
                      ValueId VARCHAR(20) COLLATE DATABASE_DEFAULT, ValueRcode BIGINT, ValueCode NVARCHAR(100) COLLATE DATABASE_DEFAULT, ValueName NVARCHAR(400) COLLATE DATABASE_DEFAULT);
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
PRINT 'fixed: dbo.P_EMP_V1_SAVE';
GO

-- ---------- dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
-- ---------------------------------------------------------------- dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS
CREATE OR ALTER PROCEDURE dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS
    @BATCH_ID  varchar(80),
    @TENANT_ID char(4),        -- tenant code (AA04); the employee tables hold the same code (Tenant-Id-To-Code.sql, 2026-12-14)
    @CLIENT_ID varchar(15),
    @ACTION_BY varchar(100),   -- app user written to *_CREATED_BY / *_UPDATED_BY
    @USER_ID   varchar(15) = NULL   -- T_M_USERS id for P_FETCH_EMP_CORPORATE_LEVELS (EH, H)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TYPE varchar(5), @UPLOAD_ID uniqueidentifier, @STATUS varchar(12);
    SELECT @TYPE = UPLOAD_TYPE, @UPLOAD_ID = UPLOAD_ID, @STATUS = STATUS FROM dbo.T_EBU_BATCH WHERE BATCH_ID = @BATCH_ID;
    IF @TYPE IS NULL THROW 50001, 'Unknown batch.', 1;
    IF @TYPE NOT IN ('E', 'EH', 'H', 'PW', 'HWA') THROW 50003, 'Unknown upload type.', 1;

    IF @STATUS = 'STAGED'
    BEGIN
        BEGIN TRY
            BEGIN TRAN;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'PROCESSING' WHERE BATCH_ID = @BATCH_ID AND STATUS = 'STAGED';
            IF @@ROWCOUNT = 1
            BEGIN
                SET @TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));
                SET @CLIENT_ID = NULLIF(LTRIM(RTRIM(@CLIENT_ID)), '');
                SET @ACTION_BY = NULLIF(LTRIM(RTRIM(@ACTION_BY)), '');
                SET @USER_ID   = NULLIF(LTRIM(RTRIM(@USER_ID)), '');
                DECLARE @NOW datetime = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS datetime);
                DECLARE @IS_EMP bit = IIF(@TYPE IN ('E', 'EH'), 1, 0),
                        @HAS_LEVELS bit = IIF(@TYPE IN ('EH', 'H'), 1, 0),
                        @HAS_APPROVERS bit = IIF(@TYPE IN ('E', 'EH', 'PW', 'HWA'), 1, 0);
                DECLARE @BATCH_ERROR nvarchar(400) =
                    CASE WHEN @TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WHERE TNT_ID = @TENANT_ID AND TNT_IS_DELETED = 0)
                              THEN N'Please choose a valid tenant.'
                         WHEN @CLIENT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @CLIENT_ID
                              AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'Please choose an active corporate of this tenant.'
                         WHEN @ACTION_BY IS NULL THEN N'The uploading user is not configured.'
                         WHEN @HAS_LEVELS = 1 AND @USER_ID IS NULL THEN N'The hierarchy user is not configured.' END;

                IF @BATCH_ERROR IS NOT NULL
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @BATCH_ERROR WHERE BATCH_ID = @BATCH_ID;
                ELSE
                BEGIN
                    /* 1. Normalise (trim; blank = NULL; email without spaces; product codes upper) */
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET
                        EMP_TITLE = NULLIF(LTRIM(RTRIM(EMP_TITLE)), N''), EMP_FIRST_NAME = NULLIF(LTRIM(RTRIM(EMP_FIRST_NAME)), N''),
                        EMP_LAST_NAME = NULLIF(LTRIM(RTRIM(EMP_LAST_NAME)), N''), EMP_EMAIL = NULLIF(REPLACE(EMP_EMAIL, N' ', N''), N''),
                        EMP_PHONE_NO = NULLIF(LTRIM(RTRIM(EMP_PHONE_NO)), N''), EMP_EMPLOYEE_CODE = NULLIF(LTRIM(RTRIM(EMP_EMPLOYEE_CODE)), N''),
                        EMP_BOOK_TYPE = NULLIF(LTRIM(RTRIM(EMP_BOOK_TYPE)), N''), EMP_GENDER = NULLIF(LTRIM(RTRIM(EMP_GENDER)), N''),
                        EMP_DATE_OF_BIRTH = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_BIRTH)), N''), EMP_DATE_OF_JOINING = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_JOINING)), N''),
                        EMP_ADDRESS_LINE = NULLIF(LTRIM(RTRIM(EMP_ADDRESS_LINE)), N''), EMP_PASSENGER_TYPE = NULLIF(LTRIM(RTRIM(EMP_PASSENGER_TYPE)), N''),
                        ORG_UNIT_CODE = NULLIF(LTRIM(RTRIM(ORG_UNIT_CODE)), N''), GRADE_CODE = NULLIF(LTRIM(RTRIM(GRADE_CODE)), N''),
                        PRODUCT_IDS = UPPER(NULLIF(REPLACE(PRODUCT_IDS, N' ', N''), N'')),
                        ROW_KEY = NULLIF(LTRIM(RTRIM(ROW_KEY)), N''),
                        LEVEL_DETAILS = NULLIF(LTRIM(RTRIM(LEVEL_DETAILS)), N''), APPROVERS = NULLIF(LTRIM(RTRIM(APPROVERS)), N''),
                        USER_TYPE = UPPER(NULLIF(REPLACE(USER_TYPE, N' ', N''), N''))
                    WHERE BATCH_ID = @BATCH_ID;

                    IF @IS_EMP = 1
                    BEGIN
                        /* 2. Field checks (V1 column sizes; dates dd/MM/yyyy) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN s.EMP_FIRST_NAME IS NULL OR s.EMP_LAST_NAME IS NULL OR s.EMP_EMAIL IS NULL THEN N'First name, last name and email are required.'
                            WHEN s.EMP_EMPLOYEE_CODE IS NULL THEN N'Employee code is required.'
                            WHEN LEN(s.EMP_EMAIL) > 150 OR s.EMP_EMAIL NOT LIKE N'%_@_%._%' THEN N'Invalid Request: Email ID'
                            WHEN LEN(s.EMP_TITLE) > 10 OR LEN(s.EMP_FIRST_NAME) > 100 OR LEN(s.EMP_LAST_NAME) > 100 OR LEN(s.EMP_PHONE_NO) > 20
                                 OR LEN(s.EMP_EMPLOYEE_CODE) > 50 OR LEN(s.EMP_BOOK_TYPE) > 50 OR LEN(s.EMP_GENDER) > 10 OR LEN(s.EMP_ADDRESS_LINE) > 250
                                 OR LEN(s.EMP_PASSENGER_TYPE) > 20 THEN N'Invalid Request: a value exceeds the allowed length'
                            WHEN s.EMP_DATE_OF_BIRTH IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103) IS NULL THEN N'Invalid Request: DOB'
                            WHEN s.EMP_DATE_OF_JOINING IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103) IS NULL THEN N'Invalid Request: DOJ'
                            WHEN EXISTS (SELECT 1 FROM STRING_SPLIT(s.USER_TYPE, N',') u WHERE u.value NOT IN (N'C', N'A', N'F', N'S'))
                                 THEN N'User Type must be C, A, F or S (comma-separated).'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                        /* 3. Duplicate email in this batch: the first occurrence wins */
                        ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMAIL ORDER BY ROW_SEQ) AS RN
                                    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                        UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);

                        /* 4. Email already in the tenant: same corporate → update that employee; another corporate → rejected */
                        UPDATE s SET IS_UPDATE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 1, 0),
                                     EMP_RCODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_RCODE, NULL),
                                     EMP_ID = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_ID, NULL),
                                     PROCESS_STATUS = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 0, 2),
                                     PROCESS_MESSAGE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, NULL, N'Already Email-ID Exists')
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_CLIENT_ID
                                     FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                     WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                     ORDER BY IIF(x.EMP_CLIENT_ID = @CLIENT_ID, 0, 1), x.EMP_RCODE) e
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                        -- Already saved by an earlier batch of this upload.
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                          AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING p JOIN dbo.T_EBU_BATCH b ON b.BATCH_ID = p.BATCH_ID
                                      WHERE p.EMP_RCODE = s.EMP_RCODE AND p.PROCESS_STATUS = 1 AND p.BATCH_ID <> @BATCH_ID AND b.UPLOAD_ID = @UPLOAD_ID) OPTION (RECOMPILE);

                        /* 5. Org unit and grade: active codes of the corporate (or the employee's current code) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        LEFT JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                        CROSS APPLY (SELECT CASE
                            WHEN s.ORG_UNIT_CODE IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT u WHERE u.OUN_TENANT_ID = @TENANT_ID AND u.OUN_CLIENT_ID = @CLIENT_ID
                                 AND u.OUN_CODE = CAST(s.ORG_UNIT_CODE AS varchar(50)) AND u.OUN_IS_DELETED = 0 AND (u.OUN_IS_ACTIVE = 'Y' OR u.OUN_CODE = cur.EMP_ORG_UNIT_ID))
                                 THEN N'Please choose an active org unit of the employee''s client.'
                            WHEN s.GRADE_CODE IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE g WHERE g.EGR_TENANT_ID = @TENANT_ID AND g.EGR_CLIENT_ID = @CLIENT_ID
                                 AND g.EGR_CODE = CAST(s.GRADE_CODE AS varchar(50)) AND g.EGR_IS_DELETED = 0 AND (g.EGR_IS_ACTIVE = 'Y' OR g.EGR_CODE = cur.EMP_GRADE_ID))
                                 THEN N'Please choose an active grade of the employee''s client.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                        /* 6. Employee code unique in the corporate (new employees; an update keeps the stored code, as P_EMP_V1_SAVE) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'This employee code is already used in this client.'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 0
                          AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                      WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_CLIENT_ID = @CLIENT_ID
                                        AND x.EMP_EMPLOYEE_CODE = CAST(s.EMP_EMPLOYEE_CODE AS varchar(50))) OPTION (RECOMPILE);
                        ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMPLOYEE_CODE ORDER BY ROW_SEQ) AS RN
                                    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0)
                        UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'This employee code is already used in this client.' WHERE RN > 1 OPTION (RECOMPILE);

                        /* 7. Products: 3-letter codes active for the tenant (saved to T_M_USER_PRODUCT after the employee rows, v5) */
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'A chosen product is not active for this tenant.'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL
                          AND EXISTS (SELECT 1 FROM STRING_SPLIT(s.PRODUCT_IDS, N',') x
                                      WHERE x.value <> N'' AND (LEN(x.value) <> 3 OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT_PRODUCT t
                                            WHERE t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_PRODUCT_ID = x.value AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0))) OPTION (RECOMPILE);
                    END
                    ELSE
                    BEGIN
                        /* 2b. H / PW: the employee of the selected corporate, by email. HWA: the corporate's Level Code. */
                        IF @TYPE IN ('H', 'PW')
                        BEGIN
                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: Email ID'
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND (EMP_EMAIL IS NULL OR LEN(EMP_EMAIL) > 150 OR EMP_EMAIL NOT LIKE N'%_@_%._%');

                            UPDATE s SET IS_UPDATE = 1, EMP_RCODE = e.EMP_RCODE, EMP_ID = e.EMP_ID, EMP_EMPLOYEE_CODE = e.EMP_EMPLOYEE_CODE
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            CROSS APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_EMPLOYEE_CODE
                                         FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                         WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_CLIENT_ID = @CLIENT_ID AND x.EMP_IS_DELETED = 0
                                           AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                         ORDER BY x.EMP_RCODE) e
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING
                            SET PROCESS_STATUS = 2, PROCESS_MESSAGE = IIF(EMP_RCODE IS NULL, N'This email is not an employee of the selected corporate.',
                                                                         N'The employee has no employee code.')
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND (EMP_RCODE IS NULL OR (@TYPE = 'PW' AND EMP_EMPLOYEE_CODE IS NULL));
                        END
                        ELSE
                        BEGIN
                            -- v4: exactly one active mapped level must match (no TOP (1)); more than one fails the row as ambiguous.
                            -- v6: the approver key is the level's code (legacy HWA: APD_EMP_CODE = APD_COST_CENTER = Level Code), not LVL_ID.
                            UPDATE s SET IS_UPDATE = IIF(l.N = 1, 1, 0), EMP_ID = IIF(l.N = 1, l.LVL_CODE, NULL),
                                         PROCESS_STATUS = IIF(l.N > 1, 2, s.PROCESS_STATUS),
                                         PROCESS_MESSAGE = IIF(l.N > 1, N'Level Code matches more than one hierarchy of the selected corporate.', s.PROCESS_MESSAGE)
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            CROSS APPLY (SELECT MIN(x.LVL_CODE) AS LVL_CODE, COUNT(DISTINCT x.LVL_ID) AS N FROM dbo.T_M_LEVEL x
                                         WHERE x.LVL_TENANT_ID = @TENANT_ID AND x.LVL_CLIENT_ID = @CLIENT_ID AND x.LVL_CODE = CAST(s.ROW_KEY AS varchar(15))
                                           AND x.LVL_IS_ACTIVE = 'Y' AND x.LVL_IS_DELETED = 0
                                           AND EXISTS (SELECT 1 FROM dbo.T_M_LEVEL_MAPPING p WHERE p.LVP_TENANT_ID = x.LVL_TENANT_ID AND p.LVP_CLIENT_ID = x.LVL_CLIENT_ID
                                                       AND p.LVP_LEVEL_ID = x.LVL_ID AND p.LVP_IS_ACTIVE = 'Y' AND p.LVP_IS_DELETED = 0)
                                           AND EXISTS (SELECT 1 FROM dbo.T_M_HIERARCHY_MASTER m WHERE m.HIR_TENANT_ID = x.LVL_TENANT_ID AND m.HIR_ID = x.LVL_LEVEL_MASTER_ID
                                                       AND m.HIR_IS_ACTIVE = 'Y' AND m.HIR_IS_DELETED = 0)) l
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(s.ROW_KEY) <= 15 OPTION (RECOMPILE);

                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Level Code is not an active hierarchy value of the selected corporate.'
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND EMP_ID IS NULL;

                            -- P_EMP_V1_GET / SAVE / DELETE read approvers by employee code: a level code that is also an employee code of this
                            -- corporate would mix the two, so that level is refused.
                            UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'This Level Code is also an employee code of the corporate; its approvers cannot be kept apart.'
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                              AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_CLIENT_ID = @CLIENT_ID
                                          AND x.EMP_IS_DELETED = 0 AND x.EMP_EMPLOYEE_CODE = s.EMP_ID);
                        END

                        -- Same employee / level twice: the first row wins, in this batch and across the batches of this upload.
                        ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_ID ORDER BY ROW_SEQ) AS RN
                                    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                        UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);
                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                          AND EXISTS (SELECT 1 FROM dbo.T_EBU_BATCH b JOIN dbo.T_EBU_EMPLOYEE_STAGING p ON p.BATCH_ID = b.BATCH_ID
                                      WHERE b.UPLOAD_ID = @UPLOAD_ID AND b.BATCH_ID <> @BATCH_ID AND p.EMP_ID = s.EMP_ID AND p.PROCESS_STATUS = 1) OPTION (RECOMPILE);
                    END

                    /* H. Hierarchy values (EH, H): the corporate's active mapped values (P_FETCH_EMP_CORPORATE_LEVELS), one per hierarchy */
                    CREATE TABLE #lv (CorporateId varchar(15) COLLATE DATABASE_DEFAULT, LevelMasterId varchar(20) COLLATE DATABASE_DEFAULT, LevelName nvarchar(400) COLLATE DATABASE_DEFAULT, DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20) COLLATE DATABASE_DEFAULT, ValueRcode bigint, ValueCode nvarchar(100) COLLATE DATABASE_DEFAULT, ValueName nvarchar(400) COLLATE DATABASE_DEFAULT);
                    CREATE TABLE #ord (K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, IS_NEW bit NOT NULL DEFAULT 0);
                    IF @HAS_LEVELS = 1
                    BEGIN
                        INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TENANT_ID, @UserId = @USER_ID, @ClientId = @CLIENT_ID;
                        INSERT INTO #ord (K, D, CC)
                        SELECT LevelMasterId, MIN(DisplayOrder), CAST(MAX(CAST(IsCostCenter AS int)) AS bit) FROM #lv GROUP BY LevelMasterId;

                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: hierarchy values'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND LEVEL_DETAILS IS NOT NULL AND ISJSON(LEVEL_DETAILS) = 0;

                        INSERT INTO #up (ROW_SEQ, K, V)
                        SELECT s.ROW_SEQ, LTRIM(RTRIM(j.k)), LTRIM(RTRIM(j.v))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') j
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.LEVEL_DETAILS IS NOT NULL
                          AND NULLIF(LTRIM(RTRIM(j.k)), '') IS NOT NULL AND NULLIF(LTRIM(RTRIM(j.v)), '') IS NOT NULL;

                        -- v7: a code that is not yet an active value of one of THIS corporate's hierarchies is a candidate to be created.
                        UPDATE u SET IS_NEW = 1 FROM #up u
                        WHERE EXISTS (SELECT 1 FROM #ord o WHERE o.K = u.K)
                          AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V);

                        CREATE TABLE #nv (K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, MSG nvarchar(400) COLLATE DATABASE_DEFAULT NULL, PRIMARY KEY (K, V));
                        INSERT INTO #nv (K, V, MSG)
                        SELECT x.K, x.V, CASE
                            WHEN LEN(x.V) > 15 OR x.V LIKE N'%[^A-Za-z0-9._-]%'
                                 THEN N'Hierarchy code ''' + x.V + N''' cannot be created: use up to 15 letters, digits, ''.'', ''_'' or ''-''.'
                            WHEN EXISTS (SELECT 1 FROM dbo.T_M_LEVEL e WHERE e.LVL_TENANT_ID = @TENANT_ID AND e.LVL_CLIENT_ID = @CLIENT_ID
                                         AND e.LVL_CODE = x.V AND e.LVL_IS_DELETED = 0)
                                 THEN N'Hierarchy code ''' + x.V + N''' already exists in this corporate, but not as an active value of that hierarchy.'
                            WHEN EXISTS (SELECT 1 FROM #up y WHERE y.IS_NEW = 1 AND y.V = x.V AND y.K <> x.K)
                                 THEN N'Hierarchy code ''' + x.V + N''' is used for more than one hierarchy in this upload.'
                            WHEN EXISTS (SELECT 1 FROM dbo.T_M_LEVEL e WHERE e.LVL_TENANT_ID = @TENANT_ID AND e.LVL_CLIENT_ID = @CLIENT_ID
                                         AND e.LVL_LEVEL_MASTER_ID = x.K AND e.LVL_NAME = x.V AND e.LVL_IS_DELETED = 0)
                                 THEN N'''' + x.V + N''' is the name of an existing value of that hierarchy: enter its code, not its name.'
                            END
                        FROM (SELECT DISTINCT K, V FROM #up WHERE IS_NEW = 1) x;

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ GROUP BY u.K HAVING COUNT(DISTINCT u.V) > 1)
                                 THEN N'Only one value per hierarchy is allowed.'
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 0
                                         AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V))
                                 THEN N'Hierarchy code ''' + (SELECT TOP (1) u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 0
                                                                AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V) ORDER BY u.K)
                                      + N''' belongs to a hierarchy that is not an active hierarchy of the selected corporate.'
                            WHEN EXISTS (SELECT 1 FROM #up u JOIN #nv n ON n.K = u.K AND n.V = u.V WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 1 AND n.MSG IS NOT NULL)
                                 THEN (SELECT TOP (1) n.MSG FROM #up u JOIN #nv n ON n.K = u.K AND n.V = u.V
                                       WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 1 AND n.MSG IS NOT NULL ORDER BY u.K)
                            WHEN @TYPE = 'H' AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ)
                                 THEN N'No hierarchy values to update.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* A. Approvers (E, EH, PW, HWA): one row per product and level; product from the approver block (PW, HWA) or the
                          employee's Products (E, EH). */
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) COLLATE DATABASE_DEFAULT NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) COLLATE DATABASE_DEFAULT NULL,
                                      BEHALF_OF nvarchar(200) COLLATE DATABASE_DEFAULT NULL, APD_TYPE nvarchar(50) COLLATE DATABASE_DEFAULT NULL, POLICIES nvarchar(1000) COLLATE DATABASE_DEFAULT NULL, BOOKING_TYPE nvarchar(100) COLLATE DATABASE_DEFAULT NULL,
                                      PRODUCT_OK bit NOT NULL DEFAULT 0, APPROVER_OK bit NOT NULL DEFAULT 0, IN_BATCH bit NOT NULL DEFAULT 0);
                    IF @HAS_APPROVERS = 1
                    BEGIN
                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: approver details'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND APPROVERS IS NOT NULL AND ISJSON(APPROVERS) = 0;

                        INSERT INTO #ap (ROW_SEQ, PRODUCT, SERIAL, APPROVER, BEHALF_OF, APD_TYPE, POLICIES, BOOKING_TYPE)
                        SELECT DISTINCT s.ROW_SEQ, UPPER(LTRIM(RTRIM(p.value))), a.LVL, NULLIF(REPLACE(a.APPROVER, N' ', N''), N''),
                               NULLIF(LTRIM(RTRIM(a.BEHALF_OF)), N''),
                               CASE UPPER(LTRIM(RTRIM(ISNULL(a.APD_TYPE, N'')))) WHEN N'' THEN N'APPROVAL' WHEN N'A' THEN N'APPROVAL'
                                    WHEN N'I' THEN N'INTIMATION' ELSE UPPER(LTRIM(RTRIM(a.APD_TYPE))) END,
                               NULLIF(LTRIM(RTRIM(a.POLICIES)), N''),
                               IIF(@IS_EMP = 1, s.EMP_BOOK_TYPE, NULLIF(LTRIM(RTRIM(a.BOOKING_TYPE)), N''))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.APPROVERS) WITH (PRODUCT nvarchar(200) '$.APD_PRODUCT', APPROVER nvarchar(200) '$.APD_APPROVER',
                                    LVL int '$.APD_LEVEL', BEHALF_OF nvarchar(200) '$.APD_BEHALF_OF', APD_TYPE nvarchar(50) '$.APD_TYPE',
                                    POLICIES nvarchar(1000) '$.APD_POLICIES', BOOKING_TYPE nvarchar(100) '$.APD_BOOKING_TYPE') a
                        CROSS APPLY STRING_SPLIT(REPLACE(IIF(@IS_EMP = 1, s.PRODUCT_IDS, a.PRODUCT), N' ', N''), N',') p
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.APPROVERS IS NOT NULL AND ISJSON(s.APPROVERS) = 1
                          AND p.value <> N'' AND NULLIF(LTRIM(RTRIM(a.APPROVER)), N'') IS NOT NULL;

                        -- Set-based lookups (one join each, not one per row): active product of the tenant; active employee of the tenant
                        -- (or, for E / EH, a valid new employee of this batch).
                        UPDATE a SET PRODUCT_OK = 1 FROM #ap a
                        WHERE LEN(a.PRODUCT) <= 20 AND EXISTS (SELECT 1 FROM dbo.T_M_PRODUCT pr JOIN dbo.T_M_TENANT_PRODUCT t ON t.TPD_PRODUCT_ID = pr.PRD_ID
                                     WHERE pr.PRD_ID = CAST(a.PRODUCT AS varchar(20)) AND pr.PRD_IS_ACTIVE = 'Y' AND pr.PRD_IS_DELETED = 0
                                       AND t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0);
                        UPDATE a SET APPROVER_OK = 1 FROM #ap a
                        WHERE LEN(a.APPROVER) <= 50
                          AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0
                                      AND x.EMP_STATUS = 'A' AND x.EMP_EMAIL = CAST(a.APPROVER AS varchar(150))) OPTION (RECOMPILE);
                        -- v3: an approver that is only a new employee of this batch is marked, and re-checked before the writes.
                        IF @IS_EMP = 1
                            UPDATE a SET APPROVER_OK = 1, IN_BATCH = 1 FROM #ap a
                            WHERE a.APPROVER_OK = 0 AND LEN(a.APPROVER) <= 50
                              AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING n WHERE n.BATCH_ID = @BATCH_ID
                                          AND n.PROCESS_STATUS = 0 AND n.EMP_EMAIL = a.APPROVER) OPTION (RECOMPILE);

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN @IS_EMP = 1 AND s.PRODUCT_IDS IS NULL AND EXISTS (SELECT 1 FROM OPENJSON(s.APPROVERS) WITH (a nvarchar(200) '$.APD_APPROVER') j
                                                                                    WHERE NULLIF(LTRIM(RTRIM(j.a)), N'') IS NOT NULL)
                                 THEN N'Products are required to save the approvers.'
                            WHEN @TYPE IN ('PW', 'HWA') AND NOT EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ)
                                 THEN N'No product approvers to save.'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (a.SERIAL IS NULL OR a.SERIAL NOT BETWEEN 1 AND 3))
                                 THEN N'Invalid Request: approver level'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%'))
                                 THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ
                                                          AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%')) + N''' is not a valid email (max 50 characters).'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                 THEN N'Product ''' + (SELECT TOP (1) a.PRODUCT FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                      + N''' is not an active product of this tenant.'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.BEHALF_OF) > 50 OR LEN(a.APD_TYPE) > 20
                                         OR LEN(a.POLICIES) > 500 OR LEN(a.BOOKING_TYPE) > 50))
                                 THEN N'Invalid Request: an approver value exceeds the allowed length'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APD_TYPE NOT IN (N'APPROVAL', N'INTIMATION'))
                                 THEN N'Approval Type must be A or I.'
                            WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                 THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                      + N''' is not an active employee of this tenant.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* 8. EMP_ID for new employees (E, EH): one atomic UPDATE reserves the range (P_UPDATE_NEXT_REFERENCE_CODE format) */
                    DECLARE @N int = (SELECT COUNT(*) FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0 AND @IS_EMP = 1);
                    IF @N > 0
                    BEGIN
                        DECLARE @NEXT int, @PREFIX varchar(10), @WIDTH tinyint, @SEQ_NOW datetime2(7) = dbo.F_GETMARKETDATE(@TENANT_ID, NULL);
                        UPDATE dbo.T_M_REFERENCE_SEQUENCE
                           SET @NEXT = RSQ_CURRENT_VALUE = RSQ_CURRENT_VALUE + @N, @PREFIX = RSQ_PREFIX, @WIDTH = RSQ_WIDTH, RSQ_UPDATED_DATE = @SEQ_NOW
                         WHERE RSQ_TENANT_ID = @TENANT_ID AND RSQ_ENTITY_TYPE = 'E';
                        IF @NEXT IS NULL OR @NEXT >= POWER(10, @WIDTH)
                        BEGIN
                            IF @NEXT IS NOT NULL UPDATE dbo.T_M_REFERENCE_SEQUENCE SET RSQ_CURRENT_VALUE = RSQ_CURRENT_VALUE - @N
                                                 WHERE RSQ_TENANT_ID = @TENANT_ID AND RSQ_ENTITY_TYPE = 'E';
                            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2,
                                PROCESS_MESSAGE = IIF(@NEXT IS NULL, N'Employee codes are not set up for this tenant yet (T_M_REFERENCE_SEQUENCE, entity E).',
                                                                     N'Reference sequence exhausted.')
                            WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0;
                        END
                        ELSE
                        BEGIN
                            WITH n AS (SELECT EMP_ID, ROW_NUMBER() OVER (ORDER BY ROW_SEQ) AS RN
                                       FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND IS_UPDATE = 0)
                            UPDATE n SET EMP_ID = @PREFIX + RIGHT(REPLICATE('0', @WIDTH) + CAST(@NEXT - @N + RN AS varchar(10)), @WIDTH) OPTION (RECOMPILE);
                        END
                    END

                    /* 9. Writes. The hierarchy JSON of a row = the stored values merged with the uploaded ones, in the corporate's order;
                          the cost center = the uploaded value of the first cost-center hierarchy, else unchanged. */
                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) COLLATE DATABASE_DEFAULT NULL, COST_CENTER varchar(50) COLLATE DATABASE_DEFAULT NULL);
                    IF @HAS_LEVELS = 1
                        INSERT INTO #lvl (ROW_SEQ, LEVELS, COST_CENTER)
                        SELECT s.ROW_SEQ,
                               (SELECT m.K AS levelMasterId, m.V AS levelCode
                                FROM (SELECT u.K, u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                      UNION ALL
                                      SELECT x.k, x.v FROM OPENJSON(cur.EMP_LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') x
                                      WHERE x.k IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.K = x.k)) m
                                LEFT JOIN #ord o ON o.K = m.K
                                ORDER BY ISNULL(o.D, 2147483647), m.K FOR JSON PATH),
                               (SELECT TOP (1) u.V FROM #up u JOIN #ord o ON o.K = u.K AND o.CC = 1 WHERE u.ROW_SEQ = s.ROW_SEQ ORDER BY o.D, u.K)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        LEFT JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE AND s.IS_UPDATE = 1
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ);

                    -- EMP_LEVEL_DETAILS is nvarchar(4000): a longer merged list fails its row instead of the whole batch.
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Too many hierarchy values for one employee (EMP_LEVEL_DETAILS holds 4000 characters).'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(l.LEVELS) > 4000;

                    -- v3: every row check is done now. A row whose approver is a new employee of this batch that failed afterwards (an
                    -- approver check above, employee codes, hierarchy length) fails too; repeated until no more rows fail (chains).
                    IF @IS_EMP = 1 AND EXISTS (SELECT 1 FROM #ap WHERE IN_BATCH = 1)
                        WHILE 1 = 1
                        BEGIN
                            UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Approver ''' + f.APPROVER + N''' is a new employee of this upload that was not saved.'
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s
                            CROSS APPLY (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.IN_BATCH = 1
                                           AND NOT EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING n WHERE n.BATCH_ID = @BATCH_ID
                                                           AND n.PROCESS_STATUS = 0 AND n.EMP_EMAIL = a.APPROVER)) f
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;
                            IF @@ROWCOUNT = 0 BREAK;
                        END

                    /* v7. New hierarchy values (EH, H), in this transaction, for the rows that are still valid. */
                    CREATE TABLE #cand (K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, PRIMARY KEY (K, V));
                    CREATE TABLE #made (K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, LVL_ID varchar(10) COLLATE DATABASE_DEFAULT NOT NULL, PRIMARY KEY (K, V));
                    CREATE TABLE #hchg (EMP_RCODE bigint NOT NULL PRIMARY KEY);
                    CREATE TABLE #apchg (EMP_CODE varchar(50) COLLATE DATABASE_DEFAULT NOT NULL);
                    IF @HAS_LEVELS = 1
                    BEGIN
                        INSERT INTO #cand (K, V)
                        SELECT DISTINCT u.K, u.V FROM #up u
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.BATCH_ID = @BATCH_ID AND s.ROW_SEQ = u.ROW_SEQ AND s.PROCESS_STATUS = 0
                        WHERE u.IS_NEW = 1;
                        IF EXISTS (SELECT 1 FROM #cand)
                        BEGIN
                            -- Concurrent uploads of one corporate take turns here (released at COMMIT / ROLLBACK).
                            DECLARE @LVLOCK nvarchar(255) = N'EBU_LEVELS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LVLOCKED int;
                            EXEC @LVLOCKED = sys.sp_getapplock @Resource = @LVLOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                            IF @LVLOCKED < 0 THROW 50005, 'Another upload is creating hierarchy values for this corporate. Resend the same batch.', 1;
                            -- Re-checked under the lock: a code taken by another upload since the row checks fails the batch, never a duplicate.
                            IF EXISTS (SELECT 1 FROM #cand c JOIN dbo.T_M_LEVEL e ON e.LVL_TENANT_ID = @TENANT_ID AND e.LVL_CLIENT_ID = @CLIENT_ID
                                                                              AND e.LVL_CODE = c.V AND e.LVL_IS_DELETED = 0)
                                THROW 50005, 'A hierarchy code of this upload was created by another upload meanwhile. Resend the same batch.', 1;

                            INSERT INTO dbo.T_M_LEVEL (LVL_TENANT_ID, LVL_ID, LVL_CLIENT_ID, LVL_LEVEL_MASTER_ID, LVL_CODE, LVL_NAME, LVL_DISPLAY_NAME, LVL_LEVEL_NO,
                                                       LVL_GROUP_ID, LVL_GROUPING_NAME, LVL_CREATED_BY)
                            OUTPUT inserted.LVL_LEVEL_MASTER_ID, inserted.LVL_CODE, inserted.LVL_ID INTO #made (K, V, LVL_ID)
                            SELECT @TENANT_ID, dbo.F_ROW_ID(@TENANT_ID, NEXT VALUE FOR dbo.SEQ_LVL OVER (ORDER BY c.K, c.V)), @CLIENT_ID, c.K, c.V, c.V,
                                   m.HIR_NAME, pos.LEVEL_NO, cl.CLI_CLIENT_GROUP_ID, m.HIR_GROUP_NAME, LEFT(@ACTION_BY, 15)
                            FROM #cand c
                            JOIN dbo.T_M_HIERARCHY_MASTER m ON m.HIR_TENANT_ID = @TENANT_ID AND m.HIR_ID = c.K
                            JOIN dbo.T_M_CLIENT cl ON cl.CLI_TENANT_ID = @TENANT_ID AND cl.CLI_ID = @CLIENT_ID
                            OUTER APPLY (SELECT MIN(e.LVL_LEVEL_NO) AS LEVEL_NO FROM dbo.T_M_LEVEL e WHERE e.LVL_TENANT_ID = @TENANT_ID
                                         AND e.LVL_CLIENT_ID = @CLIENT_ID AND e.LVL_LEVEL_MASTER_ID = c.K AND e.LVL_IS_DELETED = 0) pos;

                            -- LVP_VALUE = the new level's LVL_LEVEL_NO (the hierarchy's order number): the two are always the same
                            INSERT INTO dbo.T_M_LEVEL_MAPPING (LVP_TENANT_ID, LVP_CLIENT_ID, LVP_LEVEL_ID, LVP_LEVEL_MASTER_ID, LVP_GROUP_CODE, LVP_VALUE, LVP_IS_COST_CENTER,
                                                               LVP_IS_REPORT_FILTER, LVP_IS_ACTIVE, LVP_CREATED_BY)
                            SELECT @TENANT_ID, @CLIENT_ID, d.LVL_ID, d.K, cl.CLI_CLIENT_GROUP_ID, lv.LVL_LEVEL_NO, ISNULL(f.CC, 'N'), ISNULL(f.RF, 'N'), ISNULL(f.ACT, 'Y'), LEFT(@ACTION_BY, 15)
                            FROM #made d
                            JOIN dbo.T_M_LEVEL lv ON lv.LVL_TENANT_ID = @TENANT_ID AND lv.LVL_ID = d.LVL_ID
                            JOIN dbo.T_M_CLIENT cl ON cl.CLI_TENANT_ID = @TENANT_ID AND cl.CLI_ID = @CLIENT_ID
                            OUTER APPLY (SELECT MAX(p.LVP_IS_COST_CENTER) AS CC, MAX(p.LVP_IS_REPORT_FILTER) AS RF, MAX(p.LVP_IS_ACTIVE) AS ACT
                                         FROM dbo.T_M_LEVEL_MAPPING p WHERE p.LVP_TENANT_ID = @TENANT_ID AND p.LVP_CLIENT_ID = @CLIENT_ID
                                           AND p.LVP_LEVEL_MASTER_ID = d.K AND p.LVP_IS_DELETED = 0) f;

                            IF (SELECT COUNT(*) FROM #made) <> (SELECT COUNT(*) FROM #cand)
                               OR (SELECT COUNT(*) FROM dbo.T_M_LEVEL_MAPPING p JOIN #made d ON d.LVL_ID = p.LVP_LEVEL_ID
                                   WHERE p.LVP_TENANT_ID = @TENANT_ID AND p.LVP_CLIENT_ID = @CLIENT_ID AND p.LVP_IS_DELETED = 0) <> (SELECT COUNT(*) FROM #cand)
                                THROW 50006, 'The hierarchy values and their mapping rows could not all be created.', 1;
                        END
                    END

                    IF @IS_EMP = 1
                    BEGIN
                        CREATE TABLE #NEW (EMP_ID varchar(50) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY, EMP_RCODE bigint NOT NULL);
                        INSERT dbo.T_M_EMPLOYEE_DETAILS_V1 (EMP_TENANT_ID, EMP_ID, EMP_CLIENT_ID, EMP_USERNAME, EMP_LOGIN_STATUS, EMP_SECURITY_STAMP,
                            EMP_TITLE, EMP_FIRST_NAME, EMP_LAST_NAME, EMP_EMAIL, EMP_PHONE_NO, EMP_EMPLOYEE_CODE, EMP_ORG_UNIT_ID, EMP_GRADE_ID,
                            EMP_IS_TRAVEL_ARRANGER, EMP_STATUS, EMP_CREATED_BY, EMP_CREATED_DATE, EMP_IS_DELETED, EMP_VERSION, EMP_BOOK_TYPE,
                            EMP_GENDER, EMP_DATE_OF_BIRTH, EMP_DATE_OF_JOINING, EMP_ADDRESS_LINE, EMP_PASSENGER_TYPE, EMP_IS_TRAVEL_APPROVER,
                            EMP_WHEELCHAIR, EMP_LEVEL_DETAILS, EMP_DEFAULT_COST_CENTER_ID)
                        OUTPUT inserted.EMP_ID, inserted.EMP_RCODE INTO #NEW (EMP_ID, EMP_RCODE)
                        SELECT @TENANT_ID, s.EMP_ID, @CLIENT_ID, s.EMP_EMAIL, 'I', CONVERT(varchar(36), NEWID()),
                            s.EMP_TITLE, s.EMP_FIRST_NAME, s.EMP_LAST_NAME, s.EMP_EMAIL, s.EMP_PHONE_NO, s.EMP_EMPLOYEE_CODE, s.ORG_UNIT_CODE, s.GRADE_CODE,
                            IIF(N',' + s.USER_TYPE + N',' LIKE N'%,C,%', 1, 0), 'A', @ACTION_BY, @NOW, 0, 1, s.EMP_BOOK_TYPE,
                            s.EMP_GENDER, TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103), TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103), s.EMP_ADDRESS_LINE,
                            s.EMP_PASSENGER_TYPE, IIF(N',' + s.USER_TYPE + N',' LIKE N'%,A,%', 1, 0), 'N', l.LEVELS, l.COST_CENTER
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        LEFT JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 0
                        ORDER BY s.ROW_SEQ OPTION (RECOMPILE);

                        UPDATE s SET EMP_RCODE = n.EMP_RCODE
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #NEW n ON n.EMP_ID = s.EMP_ID
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 0;

                        -- Same-corporate update: uploaded fields only; a blank optional cell keeps the stored value. Client, code and username never change.
                        UPDATE e SET EMP_TITLE = ISNULL(s.EMP_TITLE, e.EMP_TITLE), EMP_FIRST_NAME = s.EMP_FIRST_NAME, EMP_LAST_NAME = s.EMP_LAST_NAME,
                            EMP_PHONE_NO = ISNULL(s.EMP_PHONE_NO, e.EMP_PHONE_NO), EMP_ORG_UNIT_ID = s.ORG_UNIT_CODE, EMP_GRADE_ID = s.GRADE_CODE,
                            EMP_BOOK_TYPE = ISNULL(s.EMP_BOOK_TYPE, e.EMP_BOOK_TYPE), EMP_GENDER = ISNULL(s.EMP_GENDER, e.EMP_GENDER),
                            EMP_DATE_OF_BIRTH = ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103), e.EMP_DATE_OF_BIRTH),
                            EMP_DATE_OF_JOINING = ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103), e.EMP_DATE_OF_JOINING),
                            EMP_ADDRESS_LINE = ISNULL(s.EMP_ADDRESS_LINE, e.EMP_ADDRESS_LINE),
                            EMP_PASSENGER_TYPE = ISNULL(s.EMP_PASSENGER_TYPE, e.EMP_PASSENGER_TYPE),
                            -- User Type with C or A: both flags set exactly as uploaded. Blank, or only F / S (not saved): the stored flags are kept (v3).
                            EMP_IS_TRAVEL_ARRANGER = IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,C,%', 1, 0), e.EMP_IS_TRAVEL_ARRANGER),
                            EMP_IS_TRAVEL_APPROVER = IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,A,%', 1, 0), e.EMP_IS_TRAVEL_APPROVER),
                            EMP_LEVEL_DETAILS = IIF(l.ROW_SEQ IS NULL, e.EMP_LEVEL_DETAILS, l.LEVELS),
                            EMP_DEFAULT_COST_CENTER_ID = ISNULL(l.COST_CENTER, e.EMP_DEFAULT_COST_CENTER_ID),
                            EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                        LEFT JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                          AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_IS_DELETED = 0 OPTION (RECOMPILE);

                        -- Approver key of an updated employee = the stored code (an update never changes it, as P_EMP_V1_SAVE).
                        -- v5: a different uploaded code is reported on the saved row instead of being dropped silently.
                        UPDATE s SET PROCESS_MESSAGE = IIF(ISNULL(s.EMP_EMPLOYEE_CODE, N'') <> ISNULL(e.EMP_EMPLOYEE_CODE, ''),
                                         N'Saved. The employee code stays ''' + ISNULL(e.EMP_EMPLOYEE_CODE, '') + N''' (an existing employee''s code cannot be changed by upload).',
                                         s.PROCESS_MESSAGE),
                                     EMP_EMPLOYEE_CODE = e.EMP_EMPLOYEE_CODE
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = s.EMP_RCODE
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1;

                        -- v5: Products → T_M_USER_PRODUCT (owner type 'E', owner = EMP_ID), the employee product list that
                        -- P_M_FETCH_USER_FOR_LOGIN / P_FETCH_UPDATE_EMPLOYEES read. As P_FETCH_UPDATE_EMPLOYEES: an uploaded list replaces
                        -- the saved list as a whole (only when it differs); a blank Products cell keeps it. Unique key (filtered, live rows):
                        -- UX_T_M_USER_PRODUCT_Owner_Product, so live rows are soft-deleted before the new list is inserted.
                        CREATE TABLE #upr (EMP_ID varchar(15) COLLATE DATABASE_DEFAULT NOT NULL, PRD char(3) COLLATE DATABASE_DEFAULT NOT NULL, PRIMARY KEY (EMP_ID, PRD));
                        INSERT INTO #upr (EMP_ID, PRD)
                        SELECT DISTINCT CAST(s.EMP_ID AS varchar(15)), CAST(p.value AS char(3))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s CROSS APPLY STRING_SPLIT(s.PRODUCT_IDS, N',') p
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL AND s.EMP_ID IS NOT NULL AND p.value <> N'';

                        CREATE TABLE #uprChanged (EMP_ID varchar(15) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY);
                        INSERT INTO #uprChanged (EMP_ID)
                        SELECT k.EMP_ID FROM (SELECT DISTINCT EMP_ID FROM #upr) k
                        WHERE EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID
                                        AND NOT EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                                        AND x.UPR_OWNER_ID = u.EMP_ID AND x.UPR_PRODUCT_ID = u.PRD AND x.UPR_IS_DELETED = 0))
                           OR EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                        AND x.UPR_OWNER_ID = k.EMP_ID AND x.UPR_IS_DELETED = 0
                                        AND NOT EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID AND u.PRD = x.UPR_PRODUCT_ID));

                        UPDATE x SET UPR_IS_DELETED = 1, UPR_UPDATED_BY = LEFT(@ACTION_BY, 15), UPR_UPDATED_DATE = @NOW
                        FROM dbo.T_M_USER_PRODUCT x JOIN #uprChanged c ON c.EMP_ID = x.UPR_OWNER_ID
                        WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E' AND x.UPR_IS_DELETED = 0;
                        INSERT INTO dbo.T_M_USER_PRODUCT (UPR_TENANT_ID, UPR_OWNER_TYPE, UPR_OWNER_ID, UPR_PRODUCT_ID, UPR_CREATED_BY, UPR_CREATED_DATE)
                        SELECT @TENANT_ID, 'E', u.EMP_ID, u.PRD, LEFT(@ACTION_BY, 15), @NOW
                        FROM #upr u JOIN #uprChanged c ON c.EMP_ID = u.EMP_ID;
                    END
                    ELSE IF @TYPE = 'H'
                        -- Hierarchy only: the hierarchy JSON and (when a cost-center value was uploaded) the cost center; nothing else.
                        UPDATE e SET EMP_LEVEL_DETAILS = l.LEVELS, EMP_DEFAULT_COST_CENTER_ID = ISNULL(l.COST_CENTER, e.EMP_DEFAULT_COST_CENTER_ID),
                            EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                        OUTPUT inserted.EMP_RCODE INTO #hchg (EMP_RCODE)
                        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                        JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                          AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_IS_DELETED = 0
                          -- v7: only when a stored value differs (identical = no changes)
                          AND (ISNULL(e.EMP_LEVEL_DETAILS, N'') <> ISNULL(l.LEVELS, N'')
                               OR ISNULL(e.EMP_DEFAULT_COST_CENTER_ID, '') <> ISNULL(l.COST_CENTER, ISNULL(e.EMP_DEFAULT_COST_CENTER_ID, ''))) OPTION (RECOMPILE);

                    IF EXISTS (SELECT 1 FROM #ap)
                    BEGIN
                        -- T_M_APPROVER_DETAILS has no unique key: concurrent uploads of one corporate take turns here (released at COMMIT /
                        -- ROLLBACK), so two batches can never both insert the same approver row.
                        DECLARE @LOCK nvarchar(255) = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LOCKED int;
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for this corporate. Resend the same batch.', 1;

                        -- Approver key: employee code (E, EH, PW) or level code (HWA), of the rows that are saved.
                        CREATE TABLE #k (ROW_SEQ int NOT NULL PRIMARY KEY, EMP_CODE varchar(50) COLLATE DATABASE_DEFAULT NOT NULL);
                        INSERT INTO #k (ROW_SEQ, EMP_CODE)
                        SELECT s.ROW_SEQ, IIF(@TYPE = 'HWA', s.EMP_ID, s.EMP_EMPLOYEE_CODE)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND IIF(@TYPE = 'HWA', s.EMP_ID, s.EMP_EMPLOYEE_CODE) IS NOT NULL
                          AND EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ);

                        -- Replaced: active rows of an uploaded key and product that the upload no longer lists.
                        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #apchg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN (SELECT DISTINCT k.EMP_CODE, a.PRODUCT FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ) u
                          ON x.APD_EMP_CODE = u.EMP_CODE AND x.APD_PRODUCT = CAST(u.PRODUCT AS varchar(20))
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND NOT EXISTS (SELECT 1 FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                                          WHERE k.EMP_CODE = x.APD_EMP_CODE AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER);

                        -- Kept: the uploaded details of rows that are already active.
                        UPDATE x SET APD_BEHALF_OF = a.BEHALF_OF, APD_TYPE = a.APD_TYPE, APD_POLICIES = a.POLICIES, APD_BOOKING_TYPE = a.BOOKING_TYPE,
                            APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #apchg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN #k k ON k.EMP_CODE = x.APD_EMP_CODE
                        JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND (ISNULL(x.APD_BEHALF_OF, '') <> ISNULL(a.BEHALF_OF, N'') OR ISNULL(x.APD_TYPE, '') <> ISNULL(a.APD_TYPE, N'')
                               OR ISNULL(x.APD_POLICIES, '') <> ISNULL(a.POLICIES, N'') OR ISNULL(x.APD_BOOKING_TYPE, '') <> ISNULL(a.BOOKING_TYPE, N''));

                        -- New: rows not active yet (one per key, product, level and approver).
                        INSERT INTO dbo.T_M_APPROVER_DETAILS (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL,
                            APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
                        OUTPUT inserted.APD_EMP_CODE INTO #apchg (EMP_CODE)
                        SELECT k.EMP_CODE, @CLIENT_ID, a.PRODUCT, a.APPROVER, MAX(a.BEHALF_OF), MAX(a.APD_TYPE), a.SERIAL,
                            MAX(a.POLICIES), 'A', @ACTION_BY, @NOW, MAX(a.BOOKING_TYPE), @TENANT_ID
                        FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                                          WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_EMP_CODE = k.EMP_CODE
                                            AND x.APD_STATUS = 'A' AND x.APD_PRODUCT = a.PRODUCT AND x.APD_SERIAL = a.SERIAL AND x.APD_APPROVER = a.APPROVER)
                        GROUP BY k.EMP_CODE, a.PRODUCT, a.SERIAL, a.APPROVER;

                        -- v7: PW / HWA rows whose approvers are already exactly as uploaded wrote nothing.
                        IF @TYPE IN ('PW', 'HWA')
                            UPDATE s SET PROCESS_MESSAGE = N'No changes: the approvers are already up to date.'
                            FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #k k ON k.ROW_SEQ = s.ROW_SEQ
                            WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND NOT EXISTS (SELECT 1 FROM #apchg c WHERE c.EMP_CODE = k.EMP_CODE);
                    END

                    -- v7: H rows whose hierarchy values were already stored wrote nothing; rows that created hierarchy values say so.
                    IF @TYPE = 'H'
                        UPDATE s SET PROCESS_MESSAGE = N'No changes: the hierarchy values are already assigned.'
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                          AND NOT EXISTS (SELECT 1 FROM #hchg h WHERE h.EMP_RCODE = s.EMP_RCODE);
                    IF EXISTS (SELECT 1 FROM #made)
                        UPDATE s SET PROCESS_MESSAGE = LEFT(CONCAT(ISNULL(NULLIF(s.PROCESS_MESSAGE, N'') + N' ', N''), N'New hierarchy value created: ', n.T), 1000)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT STRING_AGG(CONCAT(mm.HIR_NAME, N' ''', d.V, N''''), N', ') AS T
                                     FROM #up u JOIN #made d ON d.K = u.K AND d.V = u.V
                                     JOIN dbo.T_M_HIERARCHY_MASTER mm ON mm.HIR_TENANT_ID = @TENANT_ID AND mm.HIR_ID = d.K
                                     WHERE u.ROW_SEQ = s.ROW_SEQ AND u.IS_NEW = 1) n
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND n.T IS NOT NULL;
                END

                UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 1 WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0;
                UPDATE b SET STATUS = 'DONE', COMPLETED_AT = SYSUTCDATETIME(),
                    SUCCESS_COUNT = c.OK, FAILED_COUNT = c.KO, INSERTED_COUNT = c.INS, UPDATED_COUNT = c.UPD
                FROM dbo.T_EBU_BATCH b
                CROSS APPLY (SELECT SUM(IIF(PROCESS_STATUS = 1, 1, 0)) AS OK, SUM(IIF(PROCESS_STATUS = 2, 1, 0)) AS KO,
                                    SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 0, 1, 0)) AS INS, SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 1, 1, 0)) AS UPD
                             FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID) c
                WHERE b.BATCH_ID = @BATCH_ID;
            END
            COMMIT;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;
            DECLARE @ERR nvarchar(400) = LEFT(N'Batch rolled back, nothing was saved: ' + ERROR_MESSAGE(), 400);
            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @ERR, EMP_ID = NULL, EMP_RCODE = NULL, IS_UPDATE = 0 WHERE BATCH_ID = @BATCH_ID;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'FAILED', COMPLETED_AT = SYSUTCDATETIME(), SUCCESS_COUNT = 0, FAILED_COUNT = ROW_COUNT,
                INSERTED_COUNT = 0, UPDATED_COUNT = 0 WHERE BATCH_ID = @BATCH_ID;
        END CATCH
    END
    ELSE IF @STATUS = 'PROCESSING'
        THROW 50002, 'This batch is already being processed.', 1;

    SELECT ROW_SEQ, PROCESS_STATUS, PROCESS_MESSAGE, EMP_ID, IS_UPDATE
    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID ORDER BY ROW_SEQ;
END
GO
PRINT 'fixed: dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS';
GO

-- ---------- dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
-- ---------------------------------------------------------------- dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS
/* Live definition from TENANT_APP_DEV, changed 2026-12-14 for Tenant-Id-To-Code.sql: the employee tables' tenant columns
   are now CHAR(4) holding the code (AA04), so the numeric @TENANT_INT is gone. Original: _backup-before-tenant-code\P_EBU_EMPLOYEE_UPDATE_PROCESS.sql */
/* ===================================================================================================== EMPLOYEE UPDATE */
CREATE OR ALTER PROCEDURE dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS
    @BATCH_ID  varchar(80),
    @TENANT_ID char(4),        -- tenant code (AA04); the employee tables hold the same code (Tenant-Id-To-Code.sql, 2026-12-14)
    @CLIENT_ID varchar(15),
    @ACTION_BY varchar(100),   -- app user written to *_UPDATED_BY
    @USER_ID   varchar(15)     -- T_M_USERS id: corporate visibility and P_FETCH_EMP_CORPORATE_LEVELS
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TYPE varchar(5), @UPLOAD_ID uniqueidentifier, @STATUS varchar(12);
    SELECT @TYPE = UPLOAD_TYPE, @UPLOAD_ID = UPLOAD_ID, @STATUS = STATUS FROM dbo.T_EBU_BATCH WHERE BATCH_ID = @BATCH_ID;
    IF @TYPE IS NULL THROW 50001, 'Unknown batch.', 1;
    IF @TYPE NOT IN ('UE', 'UEH') THROW 50003, 'Unknown upload type for Employee Update.', 1;

    IF @STATUS = 'STAGED'
    BEGIN
        BEGIN TRY
            BEGIN TRAN;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'PROCESSING' WHERE BATCH_ID = @BATCH_ID AND STATUS = 'STAGED';
            IF @@ROWCOUNT = 1
            BEGIN
                SET @TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));
                SET @CLIENT_ID = NULLIF(LTRIM(RTRIM(@CLIENT_ID)), '');
                SET @ACTION_BY = NULLIF(LTRIM(RTRIM(@ACTION_BY)), '');
                SET @USER_ID   = NULLIF(LTRIM(RTRIM(@USER_ID)), '');
                DECLARE @NOW datetime = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS datetime);
                DECLARE @HAS_LEVELS bit = IIF(@TYPE = 'UEH', 1, 0);
                DECLARE @BATCH_ERROR nvarchar(400) =
                    CASE WHEN @TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WHERE TNT_ID = @TENANT_ID AND TNT_IS_DELETED = 0)
                              THEN N'Please choose a valid tenant.'
                         WHEN @CLIENT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @CLIENT_ID
                              AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'Please choose an active corporate of this tenant.'
                         WHEN @ACTION_BY IS NULL OR @USER_ID IS NULL THEN N'The uploading user is not configured.'
                         WHEN NOT EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@USER_ID, NULL) v WHERE v.CLI_ID = @CLIENT_ID)
                              THEN N'The upload user has no access to the selected corporate.' END;

                IF @BATCH_ERROR IS NOT NULL
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @BATCH_ERROR WHERE BATCH_ID = @BATCH_ID;
                ELSE
                BEGIN
                    /* 1. Normalise (trim; blank = NULL = keep the stored value) */
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET
                        EMP_TITLE = NULLIF(LTRIM(RTRIM(EMP_TITLE)), N''), EMP_FIRST_NAME = NULLIF(LTRIM(RTRIM(EMP_FIRST_NAME)), N''),
                        EMP_LAST_NAME = NULLIF(LTRIM(RTRIM(EMP_LAST_NAME)), N''), EMP_EMAIL = NULLIF(REPLACE(EMP_EMAIL, N' ', N''), N''),
                        EMP_PHONE_NO = NULLIF(LTRIM(RTRIM(EMP_PHONE_NO)), N''), EMP_EMPLOYEE_CODE = NULLIF(LTRIM(RTRIM(EMP_EMPLOYEE_CODE)), N''),
                        EMP_BOOK_TYPE = NULLIF(LTRIM(RTRIM(EMP_BOOK_TYPE)), N''), EMP_GENDER = NULLIF(LTRIM(RTRIM(EMP_GENDER)), N''),
                        EMP_DATE_OF_BIRTH = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_BIRTH)), N''), EMP_DATE_OF_JOINING = NULLIF(LTRIM(RTRIM(EMP_DATE_OF_JOINING)), N''),
                        EMP_ADDRESS_LINE = NULLIF(LTRIM(RTRIM(EMP_ADDRESS_LINE)), N''), EMP_PASSENGER_TYPE = NULLIF(LTRIM(RTRIM(EMP_PASSENGER_TYPE)), N''),
                        ORG_UNIT_CODE = NULLIF(LTRIM(RTRIM(ORG_UNIT_CODE)), N''), GRADE_CODE = NULLIF(LTRIM(RTRIM(GRADE_CODE)), N''),
                        PRODUCT_IDS = UPPER(NULLIF(REPLACE(PRODUCT_IDS, N' ', N''), N'')),
                        ROW_KEY = NULLIF(LTRIM(RTRIM(ROW_KEY)), N''),
                        LEVEL_DETAILS = NULLIF(LTRIM(RTRIM(LEVEL_DETAILS)), N''), APPROVERS = NULLIF(LTRIM(RTRIM(APPROVERS)), N''),
                        USER_TYPE = UPPER(NULLIF(REPLACE(USER_TYPE, N' ', N''), N'')),
                        IS_UPDATE = 0, EMP_RCODE = NULL, EMP_ID = NULL
                    WHERE BATCH_ID = @BATCH_ID;

                    /* 2. Field checks of the filled cells (V1 column sizes; dates dd/MM/yyyy) */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT CASE
                        WHEN s.EMP_EMAIL IS NULL THEN N'Email ID is required to find the employee.'
                        WHEN LEN(s.EMP_EMAIL) > 150 OR s.EMP_EMAIL NOT LIKE N'%_@_%._%' THEN N'Invalid Request: Email ID'
                        WHEN LEN(s.EMP_TITLE) > 10 OR LEN(s.EMP_FIRST_NAME) > 100 OR LEN(s.EMP_LAST_NAME) > 100 OR LEN(s.EMP_PHONE_NO) > 20
                             OR LEN(s.EMP_EMPLOYEE_CODE) > 50 OR LEN(s.EMP_BOOK_TYPE) > 50 OR LEN(s.EMP_GENDER) > 10 OR LEN(s.EMP_ADDRESS_LINE) > 250
                             OR LEN(s.EMP_PASSENGER_TYPE) > 20 OR LEN(s.ORG_UNIT_CODE) > 50 OR LEN(s.GRADE_CODE) > 50
                             THEN N'Invalid Request: a value exceeds the allowed length'
                        WHEN s.EMP_DATE_OF_BIRTH IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103) IS NULL THEN N'Invalid Request: DOB'
                        WHEN s.EMP_DATE_OF_JOINING IS NOT NULL AND TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103) IS NULL THEN N'Invalid Request: DOJ'
                        WHEN EXISTS (SELECT 1 FROM STRING_SPLIT(s.USER_TYPE, N',') u WHERE u.value NOT IN (N'C', N'A', N'F', N'S'))
                             THEN N'User Type must be C, A, F or S (comma-separated).'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 3. Same email twice in this batch: the first row wins */
                    ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMAIL ORDER BY ROW_SEQ) AS RN
                                FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                    UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);

                    /* 4. The existing employee (tenant, not deleted). Never inserted: unknown â†’ failed; another corporate â†’ failed. */
                    UPDATE s SET IS_UPDATE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 1, 0),
                                 EMP_RCODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_RCODE, NULL),
                                 EMP_ID = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_ID, NULL),
                                 PROCESS_STATUS = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 0, 2),
                                 PROCESS_MESSAGE = CASE WHEN e.EMP_RCODE IS NULL THEN N'No employee with this Email ID exists. Employee Update never creates employees.'
                                                        WHEN e.EMP_CLIENT_ID <> @CLIENT_ID THEN N'This employee belongs to another corporate.' END
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    OUTER APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_CLIENT_ID
                                 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                 WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                 ORDER BY IIF(x.EMP_CLIENT_ID = @CLIENT_ID, 0, 1), x.EMP_RCODE) e
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                    -- Already updated by an earlier batch of this upload.
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                      AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING p JOIN dbo.T_EBU_BATCH b ON b.BATCH_ID = p.BATCH_ID
                                  WHERE p.EMP_RCODE = s.EMP_RCODE AND p.PROCESS_STATUS = 1 AND p.BATCH_ID <> @BATCH_ID AND b.UPLOAD_ID = @UPLOAD_ID) OPTION (RECOMPILE);

                    /* 5. Employee code: identifies, never changes (P_EMP_V1_SAVE). The stored code becomes the approver key. */
                    UPDATE s SET PROCESS_STATUS = 2,
                        PROCESS_MESSAGE = N'Employee Code ''' + s.EMP_EMPLOYEE_CODE + N''' does not match this employee''s code '''
                                          + ISNULL(e.EMP_EMPLOYEE_CODE, '') + N'''. An employee code cannot be changed by upload.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = s.EMP_RCODE
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                      AND CAST(s.EMP_EMPLOYEE_CODE AS varchar(50)) <> ISNULL(e.EMP_EMPLOYEE_CODE, '');
                    UPDATE s SET EMP_EMPLOYEE_CODE = e.EMP_EMPLOYEE_CODE
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = s.EMP_RCODE
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;

                    /* 6. Filled org unit / grade: active code of the corporate, or the employee's current code */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY (SELECT CASE
                        WHEN s.ORG_UNIT_CODE IS NOT NULL AND CAST(s.ORG_UNIT_CODE AS varchar(50)) <> ISNULL(cur.EMP_ORG_UNIT_ID, '')
                             AND NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT u WHERE u.OUN_TENANT_ID = @TENANT_ID AND u.OUN_CLIENT_ID = @CLIENT_ID
                                             AND u.OUN_CODE = CAST(s.ORG_UNIT_CODE AS varchar(50)) AND u.OUN_IS_DELETED = 0 AND u.OUN_IS_ACTIVE = 'Y')
                             THEN N'Org unit ''' + s.ORG_UNIT_CODE + N''' is not an active org unit of the selected corporate.'
                        WHEN s.GRADE_CODE IS NOT NULL AND CAST(s.GRADE_CODE AS varchar(50)) <> ISNULL(cur.EMP_GRADE_ID, '')
                             AND NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE g WHERE g.EGR_TENANT_ID = @TENANT_ID AND g.EGR_CLIENT_ID = @CLIENT_ID
                                             AND g.EGR_CODE = CAST(s.GRADE_CODE AS varchar(50)) AND g.EGR_IS_DELETED = 0 AND g.EGR_IS_ACTIVE = 'Y')
                             THEN N'Grade ''' + s.GRADE_CODE + N''' is not an active grade of the selected corporate.'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 7. Filled products: 3-letter codes active for the tenant */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'A chosen product is not active for this tenant.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL
                      AND EXISTS (SELECT 1 FROM STRING_SPLIT(s.PRODUCT_IDS, N',') x
                                  WHERE x.value <> N'' AND (LEN(x.value) <> 3 OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT_PRODUCT t
                                        WHERE t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_PRODUCT_ID = x.value AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0))) OPTION (RECOMPILE);

                    /* H. Hierarchy values (UEH): the corporate's active mapped values, one per hierarchy (v6 rule) */
                    CREATE TABLE #lv (CorporateId varchar(15) COLLATE DATABASE_DEFAULT, LevelMasterId varchar(20) COLLATE DATABASE_DEFAULT, LevelName nvarchar(400) COLLATE DATABASE_DEFAULT, DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20) COLLATE DATABASE_DEFAULT, ValueRcode bigint, ValueCode nvarchar(100) COLLATE DATABASE_DEFAULT, ValueName nvarchar(400) COLLATE DATABASE_DEFAULT);
                    CREATE TABLE #ord (K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL);
                    IF @HAS_LEVELS = 1
                    BEGIN
                        INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TENANT_ID, @UserId = @USER_ID, @ClientId = @CLIENT_ID;
                        INSERT INTO #ord (K, D, CC)
                        SELECT LevelMasterId, MIN(DisplayOrder), CAST(MAX(CAST(IsCostCenter AS int)) AS bit) FROM #lv GROUP BY LevelMasterId;

                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: hierarchy values'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND LEVEL_DETAILS IS NOT NULL AND ISJSON(LEVEL_DETAILS) = 0;

                        INSERT INTO #up (ROW_SEQ, K, V)
                        SELECT s.ROW_SEQ, LTRIM(RTRIM(j.k)), LTRIM(RTRIM(j.v))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') j
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.LEVEL_DETAILS IS NOT NULL
                          AND NULLIF(LTRIM(RTRIM(j.k)), '') IS NOT NULL AND NULLIF(LTRIM(RTRIM(j.v)), '') IS NOT NULL;

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ GROUP BY u.K HAVING COUNT(DISTINCT u.V) > 1)
                                 THEN N'Only one value per hierarchy is allowed.'
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V))
                                 THEN N'Hierarchy code ''' + (SELECT TOP (1) u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                                            AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V) ORDER BY u.K)
                                      + N''' is not an active value of that hierarchy for the selected corporate.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* A. Approvers, only when filled. Products: the uploaded list, else the employee's saved products (T_M_USER_PRODUCT). */
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) COLLATE DATABASE_DEFAULT NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) COLLATE DATABASE_DEFAULT NULL,
                                      BEHALF_OF nvarchar(200) COLLATE DATABASE_DEFAULT NULL, APD_TYPE nvarchar(50) COLLATE DATABASE_DEFAULT NULL, POLICIES nvarchar(1000) COLLATE DATABASE_DEFAULT NULL, BOOKING_TYPE nvarchar(100) COLLATE DATABASE_DEFAULT NULL,
                                      PRODUCT_OK bit NOT NULL DEFAULT 0, APPROVER_OK bit NOT NULL DEFAULT 0);
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: approver details'
                    WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND APPROVERS IS NOT NULL AND ISJSON(APPROVERS) = 0;

                    INSERT INTO #ap (ROW_SEQ, PRODUCT, SERIAL, APPROVER, BEHALF_OF, APD_TYPE, POLICIES, BOOKING_TYPE)
                    SELECT DISTINCT s.ROW_SEQ, UPPER(LTRIM(RTRIM(p.value))), a.LVL, NULLIF(REPLACE(a.APPROVER, N' ', N''), N''),
                           NULLIF(LTRIM(RTRIM(a.BEHALF_OF)), N''),
                           CASE UPPER(LTRIM(RTRIM(ISNULL(a.APD_TYPE, N'')))) WHEN N'' THEN N'APPROVAL' WHEN N'A' THEN N'APPROVAL'
                                WHEN N'I' THEN N'INTIMATION' ELSE UPPER(LTRIM(RTRIM(a.APD_TYPE))) END,
                           NULLIF(LTRIM(RTRIM(a.POLICIES)), N''),
                           ISNULL(s.EMP_BOOK_TYPE, cur.EMP_BOOK_TYPE)
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY OPENJSON(s.APPROVERS) WITH (APPROVER nvarchar(200) '$.APD_APPROVER', LVL int '$.APD_LEVEL',
                                BEHALF_OF nvarchar(200) '$.APD_BEHALF_OF', APD_TYPE nvarchar(50) '$.APD_TYPE', POLICIES nvarchar(1000) '$.APD_POLICIES') a
                    CROSS APPLY (SELECT x.value FROM STRING_SPLIT(s.PRODUCT_IDS, N',') x WHERE s.PRODUCT_IDS IS NOT NULL
                                 UNION ALL
                                 SELECT CAST(u.UPR_PRODUCT_ID AS nvarchar(20)) FROM dbo.T_M_USER_PRODUCT u
                                 WHERE s.PRODUCT_IDS IS NULL AND u.UPR_TENANT_ID = @TENANT_ID AND u.UPR_OWNER_TYPE = 'E'
                                   AND u.UPR_OWNER_ID = cur.EMP_ID AND u.UPR_IS_DELETED = 0) p
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.APPROVERS IS NOT NULL AND ISJSON(s.APPROVERS) = 1
                      AND p.value <> N'' AND NULLIF(LTRIM(RTRIM(a.APPROVER)), N'') IS NOT NULL;

                    UPDATE a SET PRODUCT_OK = 1 FROM #ap a
                    WHERE LEN(a.PRODUCT) <= 20 AND EXISTS (SELECT 1 FROM dbo.T_M_PRODUCT pr JOIN dbo.T_M_TENANT_PRODUCT t ON t.TPD_PRODUCT_ID = pr.PRD_ID
                                 WHERE pr.PRD_ID = CAST(a.PRODUCT AS varchar(20)) AND pr.PRD_IS_ACTIVE = 'Y' AND pr.PRD_IS_DELETED = 0
                                   AND t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0);
                    UPDATE a SET APPROVER_OK = 1 FROM #ap a
                    WHERE LEN(a.APPROVER) <= 50
                      AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0
                                  AND x.EMP_STATUS = 'A' AND x.EMP_EMAIL = CAST(a.APPROVER AS varchar(150))) OPTION (RECOMPILE);

                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT CASE
                        WHEN NOT EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ)
                             AND EXISTS (SELECT 1 FROM OPENJSON(IIF(ISJSON(s.APPROVERS) = 1, s.APPROVERS, NULL)) WITH (a nvarchar(200) '$.APD_APPROVER') j
                                         WHERE NULLIF(LTRIM(RTRIM(j.a)), N'') IS NOT NULL)
                             THEN N'Products are required to save the approvers: fill Products, or save products for the employee first.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (a.SERIAL IS NULL OR a.SERIAL NOT BETWEEN 1 AND 3))
                             THEN N'Invalid Request: approver level'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%'))
                             THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ
                                                      AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%')) + N''' is not a valid email (max 50 characters).'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                             THEN N'Product ''' + (SELECT TOP (1) a.PRODUCT FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                  + N''' is not an active product of this tenant.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.BEHALF_OF) > 50 OR LEN(a.APD_TYPE) > 20
                                     OR LEN(a.POLICIES) > 500 OR LEN(a.BOOKING_TYPE) > 50))
                             THEN N'Invalid Request: an approver value exceeds the allowed length'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APD_TYPE NOT IN (N'APPROVAL', N'INTIMATION'))
                             THEN N'Approval Type must be A or I.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                             THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                  + N''' is not an active employee of this tenant.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ) AND s.EMP_EMPLOYEE_CODE IS NULL
                             THEN N'The employee has no employee code, so approvers cannot be saved.'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 8. Hierarchy JSON: stored values merged with the uploaded ones, in the corporate's order (v6) */
                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) COLLATE DATABASE_DEFAULT NULL, COST_CENTER varchar(50) COLLATE DATABASE_DEFAULT NULL);
                    IF @HAS_LEVELS = 1
                        INSERT INTO #lvl (ROW_SEQ, LEVELS, COST_CENTER)
                        SELECT s.ROW_SEQ,
                               (SELECT m.K AS levelMasterId, m.V AS levelCode
                                FROM (SELECT u.K, u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                      UNION ALL
                                      SELECT x.k, x.v FROM OPENJSON(IIF(ISJSON(cur.EMP_LEVEL_DETAILS) = 1, cur.EMP_LEVEL_DETAILS, NULL))
                                                         WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') x
                                      WHERE x.k IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.K = x.k)) m
                                LEFT JOIN #ord o ON o.K = m.K
                                ORDER BY ISNULL(o.D, 2147483647), m.K FOR JSON PATH),
                               (SELECT TOP (1) u.V FROM #up u JOIN #ord o ON o.K = u.K AND o.CC = 1 WHERE u.ROW_SEQ = s.ROW_SEQ ORDER BY o.D, u.K)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ);

                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Too many hierarchy values for one employee (EMP_LEVEL_DETAILS holds 4000 characters).'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(l.LEVELS) > 4000;

                    /* 9. Writes */
                    CREATE TABLE #chg (EMP_RCODE bigint NOT NULL PRIMARY KEY);
                    -- Filled cells only; a row is written only when a value really changes (no version bump for unchanged rows).
                    UPDATE e SET EMP_TITLE = n.TITLE, EMP_FIRST_NAME = n.FIRST_NAME, EMP_LAST_NAME = n.LAST_NAME, EMP_PHONE_NO = n.PHONE,
                        EMP_ORG_UNIT_ID = n.ORG_UNIT, EMP_GRADE_ID = n.GRADE, EMP_BOOK_TYPE = n.BOOK_TYPE, EMP_GENDER = n.GENDER,
                        EMP_DATE_OF_BIRTH = n.DOB, EMP_DATE_OF_JOINING = n.DOJ, EMP_ADDRESS_LINE = n.ADDRESS, EMP_PASSENGER_TYPE = n.PAX,
                        EMP_IS_TRAVEL_ARRANGER = n.ARRANGER, EMP_IS_TRAVEL_APPROVER = n.APPROVER,
                        EMP_LEVEL_DETAILS = n.LEVELS, EMP_DEFAULT_COST_CENTER_ID = n.COST_CENTER,
                        EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                    OUTPUT inserted.EMP_RCODE INTO #chg (EMP_RCODE)
                    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                    JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                    LEFT JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    CROSS APPLY (SELECT
                        CAST(ISNULL(s.EMP_TITLE, e.EMP_TITLE) AS varchar(10)) AS TITLE,
                        CAST(ISNULL(s.EMP_FIRST_NAME, e.EMP_FIRST_NAME) AS varchar(100)) AS FIRST_NAME,
                        CAST(ISNULL(s.EMP_LAST_NAME, e.EMP_LAST_NAME) AS varchar(100)) AS LAST_NAME,
                        CAST(ISNULL(s.EMP_PHONE_NO, e.EMP_PHONE_NO) AS varchar(20)) AS PHONE,
                        CAST(ISNULL(s.ORG_UNIT_CODE, e.EMP_ORG_UNIT_ID) AS varchar(50)) AS ORG_UNIT,
                        CAST(ISNULL(s.GRADE_CODE, e.EMP_GRADE_ID) AS varchar(50)) AS GRADE,
                        CAST(ISNULL(s.EMP_BOOK_TYPE, e.EMP_BOOK_TYPE) AS varchar(50)) AS BOOK_TYPE,
                        CAST(ISNULL(s.EMP_GENDER, e.EMP_GENDER) AS varchar(10)) AS GENDER,
                        ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_BIRTH, 103), e.EMP_DATE_OF_BIRTH) AS DOB,
                        ISNULL(TRY_CONVERT(date, s.EMP_DATE_OF_JOINING, 103), e.EMP_DATE_OF_JOINING) AS DOJ,
                        CAST(ISNULL(s.EMP_ADDRESS_LINE, e.EMP_ADDRESS_LINE) AS varchar(250)) AS ADDRESS,
                        CAST(ISNULL(s.EMP_PASSENGER_TYPE, e.EMP_PASSENGER_TYPE) AS varchar(20)) AS PAX,
                        -- User Type with C or A: both flags as uploaded; blank or only F / S: the stored flags (v3).
                        CAST(IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,C,%', 1, 0), e.EMP_IS_TRAVEL_ARRANGER) AS bit) AS ARRANGER,
                        CAST(IIF(N',' + s.USER_TYPE + N',' LIKE N'%,[CA],%', IIF(N',' + s.USER_TYPE + N',' LIKE N'%,A,%', 1, 0), e.EMP_IS_TRAVEL_APPROVER) AS bit) AS APPROVER,
                        CAST(IIF(l.ROW_SEQ IS NULL, e.EMP_LEVEL_DETAILS, l.LEVELS) AS nvarchar(4000)) AS LEVELS,
                        CAST(ISNULL(l.COST_CENTER, e.EMP_DEFAULT_COST_CENTER_ID) AS varchar(50)) AS COST_CENTER) n
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.IS_UPDATE = 1
                      AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_IS_DELETED = 0
                      AND EXISTS (SELECT n.TITLE, n.FIRST_NAME, n.LAST_NAME, n.PHONE, n.ORG_UNIT, n.GRADE, n.BOOK_TYPE, n.GENDER, n.DOB, n.DOJ,
                                         n.ADDRESS, n.PAX, n.ARRANGER, n.APPROVER, n.LEVELS, n.COST_CENTER
                                  EXCEPT
                                  SELECT e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_PHONE_NO, e.EMP_ORG_UNIT_ID, e.EMP_GRADE_ID, e.EMP_BOOK_TYPE,
                                         e.EMP_GENDER, e.EMP_DATE_OF_BIRTH, e.EMP_DATE_OF_JOINING, e.EMP_ADDRESS_LINE, e.EMP_PASSENGER_TYPE,
                                         e.EMP_IS_TRAVEL_ARRANGER, e.EMP_IS_TRAVEL_APPROVER, e.EMP_LEVEL_DETAILS, e.EMP_DEFAULT_COST_CENTER_ID)
                    OPTION (RECOMPILE);

                    -- Products â†’ T_M_USER_PRODUCT (owner 'E', EMP_ID): a filled list replaces the saved list when it differs (v5).
                    CREATE TABLE #upr (EMP_ID varchar(15) COLLATE DATABASE_DEFAULT NOT NULL, PRD char(3) COLLATE DATABASE_DEFAULT NOT NULL, PRIMARY KEY (EMP_ID, PRD));
                    INSERT INTO #upr (EMP_ID, PRD)
                    SELECT DISTINCT CAST(s.EMP_ID AS varchar(15)), CAST(p.value AS char(3))
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s CROSS APPLY STRING_SPLIT(s.PRODUCT_IDS, N',') p
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL AND s.EMP_ID IS NOT NULL AND p.value <> N'';

                    CREATE TABLE #uprChanged (EMP_ID varchar(15) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY);
                    INSERT INTO #uprChanged (EMP_ID)
                    SELECT k.EMP_ID FROM (SELECT DISTINCT EMP_ID FROM #upr) k
                    WHERE EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID
                                    AND NOT EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                                    AND x.UPR_OWNER_ID = u.EMP_ID AND x.UPR_PRODUCT_ID = u.PRD AND x.UPR_IS_DELETED = 0))
                       OR EXISTS (SELECT 1 FROM dbo.T_M_USER_PRODUCT x WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E'
                                    AND x.UPR_OWNER_ID = k.EMP_ID AND x.UPR_IS_DELETED = 0
                                    AND NOT EXISTS (SELECT 1 FROM #upr u WHERE u.EMP_ID = k.EMP_ID AND u.PRD = x.UPR_PRODUCT_ID));

                    UPDATE x SET UPR_IS_DELETED = 1, UPR_UPDATED_BY = LEFT(@ACTION_BY, 15), UPR_UPDATED_DATE = @NOW
                    FROM dbo.T_M_USER_PRODUCT x JOIN #uprChanged c ON c.EMP_ID = x.UPR_OWNER_ID
                    WHERE x.UPR_TENANT_ID = @TENANT_ID AND x.UPR_OWNER_TYPE = 'E' AND x.UPR_IS_DELETED = 0;
                    INSERT INTO dbo.T_M_USER_PRODUCT (UPR_TENANT_ID, UPR_OWNER_TYPE, UPR_OWNER_ID, UPR_PRODUCT_ID, UPR_CREATED_BY, UPR_CREATED_DATE)
                    SELECT @TENANT_ID, 'E', u.EMP_ID, u.PRD, LEFT(@ACTION_BY, 15), @NOW
                    FROM #upr u JOIN #uprChanged c ON c.EMP_ID = u.EMP_ID;

                    -- Approvers (v6 replacement per uploaded key and product; other products untouched).
                    CREATE TABLE #aprChg (EMP_CODE varchar(50) COLLATE DATABASE_DEFAULT NOT NULL);
                    IF EXISTS (SELECT 1 FROM #ap a JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.ROW_SEQ = a.ROW_SEQ AND s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0)
                    BEGIN
                        DECLARE @LOCK nvarchar(255) = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LOCKED int;
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for this corporate. Resend the same batch.', 1;

                        CREATE TABLE #k (ROW_SEQ int NOT NULL PRIMARY KEY, EMP_CODE varchar(50) COLLATE DATABASE_DEFAULT NOT NULL);
                        INSERT INTO #k (ROW_SEQ, EMP_CODE)
                        SELECT s.ROW_SEQ, s.EMP_EMPLOYEE_CODE FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                          AND EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ);

                        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #aprChg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN (SELECT DISTINCT k.EMP_CODE, a.PRODUCT FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ) u
                          ON x.APD_EMP_CODE = u.EMP_CODE AND x.APD_PRODUCT = CAST(u.PRODUCT AS varchar(20))
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND NOT EXISTS (SELECT 1 FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                                          WHERE k.EMP_CODE = x.APD_EMP_CODE AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER);

                        UPDATE x SET APD_BEHALF_OF = a.BEHALF_OF, APD_TYPE = a.APD_TYPE, APD_POLICIES = a.POLICIES, APD_BOOKING_TYPE = a.BOOKING_TYPE,
                            APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        OUTPUT inserted.APD_EMP_CODE INTO #aprChg (EMP_CODE)
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN #k k ON k.EMP_CODE = x.APD_EMP_CODE
                        JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ AND a.PRODUCT = x.APD_PRODUCT AND a.SERIAL = x.APD_SERIAL AND a.APPROVER = x.APD_APPROVER
                        WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                          AND (ISNULL(x.APD_BEHALF_OF, '') <> ISNULL(a.BEHALF_OF, N'') OR ISNULL(x.APD_TYPE, '') <> ISNULL(a.APD_TYPE, N'')
                               OR ISNULL(x.APD_POLICIES, '') <> ISNULL(a.POLICIES, N'') OR ISNULL(x.APD_BOOKING_TYPE, '') <> ISNULL(a.BOOKING_TYPE, N''));

                        INSERT INTO dbo.T_M_APPROVER_DETAILS (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL,
                            APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
                        OUTPUT inserted.APD_EMP_CODE INTO #aprChg (EMP_CODE)
                        SELECT k.EMP_CODE, @CLIENT_ID, a.PRODUCT, a.APPROVER, MAX(a.BEHALF_OF), MAX(a.APD_TYPE), a.SERIAL,
                            MAX(a.POLICIES), 'A', @ACTION_BY, @NOW, MAX(a.BOOKING_TYPE), @TENANT_ID
                        FROM #k k JOIN #ap a ON a.ROW_SEQ = k.ROW_SEQ
                        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                                          WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_EMP_CODE = k.EMP_CODE
                                            AND x.APD_STATUS = 'A' AND x.APD_PRODUCT = a.PRODUCT AND x.APD_SERIAL = a.SERIAL AND x.APD_APPROVER = a.APPROVER)
                        GROUP BY k.EMP_CODE, a.PRODUCT, a.SERIAL, a.APPROVER;
                    END

                    -- A saved row with nothing different is reported as such (it still counts as successful).
                    UPDATE s SET PROCESS_MESSAGE = N'No changes: the employee already has these values.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                      AND NOT EXISTS (SELECT 1 FROM #chg c WHERE c.EMP_RCODE = s.EMP_RCODE)
                      AND NOT EXISTS (SELECT 1 FROM #uprChanged c WHERE c.EMP_ID = s.EMP_ID)
                      AND NOT EXISTS (SELECT 1 FROM #aprChg c WHERE c.EMP_CODE = s.EMP_EMPLOYEE_CODE);
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET IS_UPDATE = 0
                    WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND PROCESS_MESSAGE IS NOT NULL;   -- IS_UPDATE = really changed
                END

                UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 1 WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0;
                UPDATE b SET STATUS = 'DONE', COMPLETED_AT = SYSUTCDATETIME(),
                    SUCCESS_COUNT = c.OK, FAILED_COUNT = c.KO, INSERTED_COUNT = 0, UPDATED_COUNT = c.UPD
                FROM dbo.T_EBU_BATCH b
                CROSS APPLY (SELECT SUM(IIF(PROCESS_STATUS = 1, 1, 0)) AS OK, SUM(IIF(PROCESS_STATUS = 2, 1, 0)) AS KO,
                                    SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 1, 1, 0)) AS UPD
                             FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID) c
                WHERE b.BATCH_ID = @BATCH_ID;
            END
            COMMIT;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;
            DECLARE @ERR nvarchar(400) = LEFT(N'Batch rolled back, nothing was saved: ' + ERROR_MESSAGE(), 400);
            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @ERR, EMP_ID = NULL, EMP_RCODE = NULL, IS_UPDATE = 0 WHERE BATCH_ID = @BATCH_ID;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'FAILED', COMPLETED_AT = SYSUTCDATETIME(), SUCCESS_COUNT = 0, FAILED_COUNT = ROW_COUNT,
                INSERTED_COUNT = 0, UPDATED_COUNT = 0 WHERE BATCH_ID = @BATCH_ID;
        END CATCH
    END
    ELSE IF @STATUS = 'PROCESSING'
        THROW 50002, 'This batch is already being processed.', 1;

    SELECT ROW_SEQ, PROCESS_STATUS, PROCESS_MESSAGE, EMP_ID, IS_UPDATE
    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID ORDER BY ROW_SEQ;
END
GO
PRINT 'fixed: dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS';
GO

-- ---------- dbo.P_EBU_EMPLOYEE_STATUS_PROCESS
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
/* Upload type UES (legacy FLAG S). Writes only EMP_STATUS / EMP_LOGIN_STATUS (+ updated by / date / version) of existing employees
   of the selected corporate. Allow Login N -> 'D'; Y turns a 'D' login into 'I' (invited) and never unlocks 'L'. One transaction per
   batch, idempotent per BATCH_ID like the other P_EBU_* procedures; THROW 50002 while the batch is being processed. */
CREATE OR ALTER PROCEDURE dbo.P_EBU_EMPLOYEE_STATUS_PROCESS
    @BATCH_ID  varchar(80),
    @TENANT_ID char(4),
    @CLIENT_ID varchar(15),
    @ACTION_BY varchar(100),   -- app user written to EMP_UPDATED_BY
    @USER_ID   varchar(15)     -- T_M_USERS id: corporate visibility
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TYPE varchar(5), @UPLOAD_ID uniqueidentifier, @STATUS varchar(12);
    SELECT @TYPE = UPLOAD_TYPE, @UPLOAD_ID = UPLOAD_ID, @STATUS = STATUS FROM dbo.T_EBU_BATCH WHERE BATCH_ID = @BATCH_ID;
    IF @TYPE IS NULL THROW 50001, 'Unknown batch.', 1;
    IF @TYPE <> 'UES' THROW 50003, 'Unknown upload type for Active/Inactive, Allow Login.', 1;

    IF @STATUS = 'STAGED'
    BEGIN
        BEGIN TRY
            BEGIN TRAN;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'PROCESSING' WHERE BATCH_ID = @BATCH_ID AND STATUS = 'STAGED';
            IF @@ROWCOUNT = 1
            BEGIN
                SET @TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));
                SET @CLIENT_ID = NULLIF(LTRIM(RTRIM(@CLIENT_ID)), '');
                SET @ACTION_BY = NULLIF(LTRIM(RTRIM(@ACTION_BY)), '');
                SET @USER_ID   = NULLIF(LTRIM(RTRIM(@USER_ID)), '');
                DECLARE @NOW datetime = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS datetime);
                DECLARE @BATCH_ERROR nvarchar(400) =
                    CASE WHEN @TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WHERE TNT_ID = @TENANT_ID AND TNT_IS_DELETED = 0)
                              THEN N'Please choose a valid tenant.'
                         WHEN @CLIENT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @CLIENT_ID
                              AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'Please choose an active corporate of this tenant.'
                         WHEN @ACTION_BY IS NULL OR @USER_ID IS NULL THEN N'The uploading user is not configured.'
                         WHEN NOT EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@USER_ID, NULL) v WHERE v.CLI_ID = @CLIENT_ID)
                              THEN N'The upload user has no access to the selected corporate.'
                         WHEN NOT EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES WHERE LKP_CATEGORY = 'EMPLOYEE_STATUS' AND LKP_IS_ACTIVE = 'Y' AND LKP_IS_DELETED = 0)
                              THEN N'The employee status master (EMPLOYEE_STATUS) has no active values.' END;

                IF @BATCH_ERROR IS NOT NULL
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @BATCH_ERROR WHERE BATCH_ID = @BATCH_ID;
                ELSE
                BEGIN
                    /* 1. Normalise */
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET
                        EMP_EMAIL = NULLIF(REPLACE(EMP_EMAIL, N' ', N''), N''),
                        EMP_STATUS_VALUE = NULLIF(LTRIM(RTRIM(EMP_STATUS_VALUE)), N''),
                        ALLOW_LOGIN = UPPER(NULLIF(LTRIM(RTRIM(ALLOW_LOGIN)), N'')),
                        IS_UPDATE = 0, EMP_RCODE = NULL, EMP_ID = NULL
                    WHERE BATCH_ID = @BATCH_ID;

                    /* 2. Field checks */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT CASE
                        WHEN s.EMP_EMAIL IS NULL THEN N'Email ID is required to find the employee.'
                        WHEN LEN(s.EMP_EMAIL) > 150 OR s.EMP_EMAIL NOT LIKE N'%_@_%._%' THEN N'Invalid Request: Email ID'
                        WHEN s.EMP_STATUS_VALUE IS NULL THEN N'Employee Status is required.'
                        WHEN s.ALLOW_LOGIN IS NULL THEN N'Allow Login is required (Y or N).'
                        WHEN s.ALLOW_LOGIN NOT IN (N'Y', N'N', N'YES', N'NO') THEN N'Allow Login must be Y or N.'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 3. Status: an active EMPLOYEE_STATUS lookup value, by code first, then by label */
                    CREATE TABLE #st (ROW_SEQ int NOT NULL PRIMARY KEY, STATUS_CODE char(1) COLLATE DATABASE_DEFAULT NULL, ALLOW bit NOT NULL);
                    INSERT INTO #st (ROW_SEQ, STATUS_CODE, ALLOW)
                    SELECT s.ROW_SEQ,
                           ISNULL((SELECT TOP (1) l.LKP_CODE FROM dbo.T_M_LOOKUP_CODES l
                                   WHERE l.LKP_CATEGORY = 'EMPLOYEE_STATUS' AND l.LKP_IS_ACTIVE = 'Y' AND l.LKP_IS_DELETED = 0
                                     AND RTRIM(l.LKP_CODE) = CAST(s.EMP_STATUS_VALUE AS varchar(100)) ORDER BY l.LKP_SORT_ORDER),
                                  (SELECT TOP (1) l.LKP_CODE FROM dbo.T_M_LOOKUP_CODES l
                                   WHERE l.LKP_CATEGORY = 'EMPLOYEE_STATUS' AND l.LKP_IS_ACTIVE = 'Y' AND l.LKP_IS_DELETED = 0
                                     AND LTRIM(RTRIM(l.LKP_LABEL)) = CAST(s.EMP_STATUS_VALUE AS varchar(100)) ORDER BY l.LKP_SORT_ORDER)),
                           IIF(s.ALLOW_LOGIN IN (N'Y', N'YES'), 1, 0)
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;

                    UPDATE s SET PROCESS_STATUS = 2,
                        PROCESS_MESSAGE = LEFT(N'Employee Status ''' + s.EMP_STATUS_VALUE + N''' is not an active employee status. Use: '
                            + (SELECT STRING_AGG(CAST(RTRIM(l.LKP_CODE) + N' (' + l.LKP_LABEL + N')' AS nvarchar(max)), N', ') WITHIN GROUP (ORDER BY l.LKP_SORT_ORDER)
                               FROM dbo.T_M_LOOKUP_CODES l WHERE l.LKP_CATEGORY = 'EMPLOYEE_STATUS' AND l.LKP_IS_ACTIVE = 'Y' AND l.LKP_IS_DELETED = 0) + N'.', 500)
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #st t ON t.ROW_SEQ = s.ROW_SEQ
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND t.STATUS_CODE IS NULL;

                    /* 4. Same email twice in this batch: the first row wins */
                    ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMAIL ORDER BY ROW_SEQ) AS RN
                                FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                    UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload' WHERE RN > 1 OPTION (RECOMPILE);

                    /* 5. The existing employee (tenant, not deleted) of the selected corporate. Never inserted. */
                    UPDATE s SET EMP_RCODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_RCODE, NULL),
                                 EMP_ID = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, e.EMP_ID, NULL),
                                 PROCESS_STATUS = IIF(e.EMP_CLIENT_ID = @CLIENT_ID, 0, 2),
                                 PROCESS_MESSAGE = CASE WHEN e.EMP_RCODE IS NULL THEN N'No employee with this Email ID exists. Update Employee never creates employees.'
                                                        WHEN e.EMP_CLIENT_ID <> @CLIENT_ID THEN N'This employee belongs to another corporate.' END
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    OUTER APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_CLIENT_ID
                                 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                 WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                 ORDER BY IIF(x.EMP_CLIENT_ID = @CLIENT_ID, 0, 1), x.EMP_RCODE) e
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                    -- Already processed by an earlier batch of this upload.
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate record in this upload'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                      AND EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING p JOIN dbo.T_EBU_BATCH b ON b.BATCH_ID = p.BATCH_ID
                                  WHERE p.EMP_RCODE = s.EMP_RCODE AND p.PROCESS_STATUS = 1 AND p.BATCH_ID <> @BATCH_ID AND b.UPLOAD_ID = @UPLOAD_ID) OPTION (RECOMPILE);

                    /* 6. Write: status and login status only, and only when one of them changes */
                    CREATE TABLE #chg (EMP_RCODE bigint NOT NULL PRIMARY KEY, OLD_STATUS char(1) COLLATE DATABASE_DEFAULT NULL, NEW_STATUS char(1) COLLATE DATABASE_DEFAULT NULL,
                                       OLD_LOGIN char(1) COLLATE DATABASE_DEFAULT NULL, NEW_LOGIN char(1) COLLATE DATABASE_DEFAULT NULL);
                    UPDATE e SET EMP_STATUS = n.STATUS_CODE, EMP_LOGIN_STATUS = n.LOGIN,
                        EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                    OUTPUT inserted.EMP_RCODE, deleted.EMP_STATUS, inserted.EMP_STATUS, deleted.EMP_LOGIN_STATUS, inserted.EMP_LOGIN_STATUS
                      INTO #chg (EMP_RCODE, OLD_STATUS, NEW_STATUS, OLD_LOGIN, NEW_LOGIN)
                    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                    JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                    JOIN #st t ON t.ROW_SEQ = s.ROW_SEQ
                    CROSS APPLY (SELECT t.STATUS_CODE,
                        CAST(CASE WHEN t.ALLOW = 0 THEN 'D'
                                  WHEN e.EMP_LOGIN_STATUS = 'D' THEN 'I'
                                  ELSE e.EMP_LOGIN_STATUS END AS char(1)) AS LOGIN) n
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                      AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_IS_DELETED = 0
                      AND (ISNULL(e.EMP_STATUS, '') <> n.STATUS_CODE OR ISNULL(e.EMP_LOGIN_STATUS, '') <> ISNULL(n.LOGIN, ''))
                    OPTION (RECOMPILE);

                    /* 7. Row messages */
                    UPDATE s SET IS_UPDATE = IIF(c.EMP_RCODE IS NULL, 0, 1),
                        PROCESS_MESSAGE = LEFT(
                            IIF(c.EMP_RCODE IS NULL, N'No changes: the employee already has this status and login access.',
                                N'Updated:'
                                + IIF(ISNULL(c.OLD_STATUS, '') <> ISNULL(c.NEW_STATUS, ''), N' status ' + ISNULL(c.OLD_STATUS, N'-') + N' -> ' + c.NEW_STATUS + N';', N'')
                                + IIF(ISNULL(c.OLD_LOGIN, '') <> ISNULL(c.NEW_LOGIN, ''), N' login ' + ISNULL(c.OLD_LOGIN, N'-') + N' -> ' + c.NEW_LOGIN
                                      + IIF(c.NEW_LOGIN = 'I', N' (the employee signs in again through the invitation)', N'') + N';', N''))
                            + IIF(t.ALLOW = 1 AND cur.EMP_LOGIN_STATUS = 'L', N' Login stays Locked (Allow Login never unlocks an account).', N'')
                            + IIF(a.N > 0, N' Note: the employee is still the approver in ' + CAST(a.N AS nvarchar(10)) + N' active approver row(s).', N''), 500)
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN #st t ON t.ROW_SEQ = s.ROW_SEQ
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    LEFT JOIN #chg c ON c.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY (SELECT COUNT(*) AS N FROM dbo.T_M_APPROVER_DETAILS x
                                 WHERE t.STATUS_CODE <> 'A' AND x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                                   AND (x.APD_APPROVER = cur.EMP_EMAIL OR x.APD_BEHALF_OF = cur.EMP_EMAIL)) a
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;
                END

                UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 1 WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0;
                UPDATE b SET STATUS = 'DONE', COMPLETED_AT = SYSUTCDATETIME(),
                    SUCCESS_COUNT = c.OK, FAILED_COUNT = c.KO, INSERTED_COUNT = 0, UPDATED_COUNT = c.UPD
                FROM dbo.T_EBU_BATCH b
                CROSS APPLY (SELECT SUM(IIF(PROCESS_STATUS = 1, 1, 0)) AS OK, SUM(IIF(PROCESS_STATUS = 2, 1, 0)) AS KO,
                                    SUM(IIF(PROCESS_STATUS = 1 AND IS_UPDATE = 1, 1, 0)) AS UPD
                             FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID) c
                WHERE b.BATCH_ID = @BATCH_ID;
            END
            COMMIT;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;
            DECLARE @ERR nvarchar(400) = LEFT(N'Batch rolled back, nothing was saved: ' + ERROR_MESSAGE(), 400);
            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @ERR, EMP_ID = NULL, EMP_RCODE = NULL, IS_UPDATE = 0 WHERE BATCH_ID = @BATCH_ID;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'FAILED', COMPLETED_AT = SYSUTCDATETIME(), SUCCESS_COUNT = 0, FAILED_COUNT = ROW_COUNT,
                INSERTED_COUNT = 0, UPDATED_COUNT = 0 WHERE BATCH_ID = @BATCH_ID;
        END CATCH
    END
    ELSE IF @STATUS = 'PROCESSING'
        THROW 50002, 'This batch is already being processed.', 1;

    SELECT ROW_SEQ, PROCESS_STATUS, PROCESS_MESSAGE, EMP_ID, IS_UPDATE
    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID ORDER BY ROW_SEQ;
END
GO
PRINT 'fixed: dbo.P_EBU_EMPLOYEE_STATUS_PROCESS';
GO

-- ---------- dbo.P_EBU_EMPLOYEE_TRANSFER_PROCESS
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
/* Live definition from TENANT_APP_DEV, changed 2026-12-14 for Tenant-Id-To-Code.sql: the employee tables' tenant columns
   are now CHAR(4) holding the code (AA04), so the numeric @TENANT_INT is gone. Original: _backup-before-tenant-code\P_EBU_EMPLOYEE_TRANSFER_PROCESS.sql */
/* ===================================================================================================== TRANSFER EMPLOYEE */
CREATE OR ALTER PROCEDURE dbo.P_EBU_EMPLOYEE_TRANSFER_PROCESS
    @BATCH_ID       varchar(80),
    @TENANT_ID      char(4),
    @CLIENT_ID      varchar(15),   -- source corporate (T_EBU_BATCH.CLIENT_CODE)
    @DEST_CLIENT_ID varchar(15),   -- destination corporate
    @ACTION_BY      varchar(100),
    @USER_ID        varchar(15)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @TYPE varchar(5), @UPLOAD_ID uniqueidentifier, @STATUS varchar(12), @BATCH_CLIENT nvarchar(100);
    SELECT @TYPE = UPLOAD_TYPE, @UPLOAD_ID = UPLOAD_ID, @STATUS = STATUS, @BATCH_CLIENT = CLIENT_CODE FROM dbo.T_EBU_BATCH WHERE BATCH_ID = @BATCH_ID;
    IF @TYPE IS NULL THROW 50001, 'Unknown batch.', 1;
    IF @TYPE NOT IN ('TE', 'TEH') THROW 50003, 'Unknown upload type for Transfer Employee.', 1;

    IF @STATUS = 'STAGED'
    BEGIN
        BEGIN TRY
            BEGIN TRAN;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'PROCESSING' WHERE BATCH_ID = @BATCH_ID AND STATUS = 'STAGED';
            IF @@ROWCOUNT = 1
            BEGIN
                SET @TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@TENANT_ID)), ''));
                SET @CLIENT_ID = NULLIF(LTRIM(RTRIM(@CLIENT_ID)), '');
                SET @DEST_CLIENT_ID = NULLIF(LTRIM(RTRIM(@DEST_CLIENT_ID)), '');
                SET @ACTION_BY = NULLIF(LTRIM(RTRIM(@ACTION_BY)), '');
                SET @USER_ID   = NULLIF(LTRIM(RTRIM(@USER_ID)), '');
                DECLARE @NOW datetime = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS datetime);
                DECLARE @DEST_NAME nvarchar(300) = (SELECT CLI_LEGAL_NAME FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @DEST_CLIENT_ID);
                DECLARE @BATCH_ERROR nvarchar(400) =
                    CASE WHEN @TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WHERE TNT_ID = @TENANT_ID AND TNT_IS_DELETED = 0)
                              THEN N'Please choose a valid tenant.'
                         WHEN @CLIENT_ID IS NULL OR @CLIENT_ID <> @BATCH_CLIENT
                              OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @CLIENT_ID AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'The source corporate is not an active corporate of this tenant.'
                         WHEN @DEST_CLIENT_ID IS NULL
                              OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WHERE CLI_TENANT_ID = @TENANT_ID AND CLI_ID = @DEST_CLIENT_ID AND CLI_STATUS = 'A' AND CLI_IS_DELETED = 0)
                              THEN N'The destination corporate is not an active corporate of this tenant (cross-tenant transfer is not supported).'
                         WHEN @DEST_CLIENT_ID = @CLIENT_ID THEN N'Source and destination corporate must be different.'
                         WHEN @ACTION_BY IS NULL OR @USER_ID IS NULL THEN N'The uploading user is not configured.'
                         WHEN (SELECT COUNT(DISTINCT v.CLI_ID) FROM dbo.F_USER_VISIBLE_CLIENTS(@USER_ID, NULL) v WHERE v.CLI_ID IN (@CLIENT_ID, @DEST_CLIENT_ID)) < 2
                              THEN N'The upload user has no access to both corporates.' END;

                IF @BATCH_ERROR IS NOT NULL
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @BATCH_ERROR WHERE BATCH_ID = @BATCH_ID;
                ELSE
                BEGIN
                    /* 1. Normalise */
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET
                        EMP_EMAIL = NULLIF(REPLACE(EMP_EMAIL, N' ', N''), N''),
                        ORG_UNIT_CODE = NULLIF(LTRIM(RTRIM(ORG_UNIT_CODE)), N''), GRADE_CODE = NULLIF(LTRIM(RTRIM(GRADE_CODE)), N''),
                        LEVEL_DETAILS = NULLIF(LTRIM(RTRIM(LEVEL_DETAILS)), N''), APPROVERS = NULLIF(LTRIM(RTRIM(APPROVERS)), N''),
                        IS_UPDATE = 0, EMP_RCODE = NULL, EMP_ID = NULL, EMP_EMPLOYEE_CODE = NULL
                    WHERE BATCH_ID = @BATCH_ID;

                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2,
                        PROCESS_MESSAGE = IIF(EMP_EMAIL IS NULL, N'Email ID is required.', IIF(LEN(ORG_UNIT_CODE) > 50 OR LEN(GRADE_CODE) > 50,
                                          N'Invalid Request: a value exceeds the allowed length', N'Invalid Request: Email ID'))
                    WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0
                      AND (EMP_EMAIL IS NULL OR LEN(EMP_EMAIL) > 150 OR EMP_EMAIL NOT LIKE N'%_@_%._%' OR LEN(ORG_UNIT_CODE) > 50 OR LEN(GRADE_CODE) > 50);

                    /* 2. Duplicate transfer requests: the first row wins (this batch, and earlier batches of this upload) */
                    ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMAIL ORDER BY ROW_SEQ) AS RN
                                FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0)
                    UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Duplicate transfer request in this upload' WHERE RN > 1 OPTION (RECOMPILE);

                    /* 3. The employee: active, not deleted, in the source corporate */
                    UPDATE s SET EMP_RCODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_STATUS = 'A', e.EMP_RCODE, NULL),
                                 EMP_ID = IIF(e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_STATUS = 'A', e.EMP_ID, NULL),
                                 EMP_EMPLOYEE_CODE = IIF(e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_STATUS = 'A', e.EMP_EMPLOYEE_CODE, NULL),
                                 PROCESS_STATUS = IIF(e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_STATUS = 'A', 0, 2),
                                 PROCESS_MESSAGE = CASE WHEN e.EMP_RCODE IS NULL THEN N'No employee with this Email ID exists.'
                                                        WHEN e.EMP_CLIENT_ID = @DEST_CLIENT_ID THEN N'The employee already belongs to the destination corporate.'
                                                        WHEN e.EMP_CLIENT_ID <> @CLIENT_ID THEN N'The employee does not belong to the source corporate.'
                                                        WHEN e.EMP_STATUS <> 'A' THEN N'Only active employees can be transferred (employee status ' + ISNULL(e.EMP_STATUS, '') + N').' END
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    OUTER APPLY (SELECT TOP (1) x.EMP_RCODE, x.EMP_ID, x.EMP_CLIENT_ID, x.EMP_STATUS, x.EMP_EMPLOYEE_CODE
                                 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                 WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_EMAIL = CAST(s.EMP_EMAIL AS varchar(150))
                                 ORDER BY IIF(x.EMP_CLIENT_ID = @CLIENT_ID, 0, IIF(x.EMP_CLIENT_ID = @DEST_CLIENT_ID, 1, 2)), x.EMP_RCODE) e
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 OPTION (RECOMPILE);

                    /* 4. Destination employee code conflict (employees of the destination, and twice in this batch) */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Employee code ''' + s.EMP_EMPLOYEE_CODE + N''' is already used in the destination corporate.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                      AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WITH (UPDLOCK, HOLDLOCK)
                                  WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0 AND x.EMP_CLIENT_ID = @DEST_CLIENT_ID
                                    AND x.EMP_EMPLOYEE_CODE = CAST(s.EMP_EMPLOYEE_CODE AS varchar(50))) OPTION (RECOMPILE);
                    ;WITH d AS (SELECT PROCESS_STATUS, PROCESS_MESSAGE, ROW_NUMBER() OVER (PARTITION BY EMP_EMPLOYEE_CODE ORDER BY ROW_SEQ) AS RN
                                FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND EMP_EMPLOYEE_CODE IS NOT NULL)
                    UPDATE d SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Another employee of this upload with the same employee code is transferred to the destination.'
                    WHERE RN > 1 OPTION (RECOMPILE);

                    /* 5. Still an approver / on-behalf of other employees' approver rows in the source corporate â†’ blocked (decision 2026-12-14) */
                    UPDATE s SET PROCESS_STATUS = 2,
                        PROCESS_MESSAGE = N'The employee is still the approver or on-behalf person in ' + CAST(a.N AS nvarchar(10))
                                          + N' active approver row(s) of other employees or levels in the source corporate. Reassign those approvers first.'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT COUNT(*) AS N FROM dbo.T_M_APPROVER_DETAILS x
                                 WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                                   AND (x.APD_APPROVER = CAST(s.EMP_EMAIL AS varchar(150)) OR x.APD_BEHALF_OF = CAST(s.EMP_EMAIL AS varchar(150)))
                                   AND (s.EMP_EMPLOYEE_CODE IS NULL OR x.APD_EMP_CODE <> CAST(s.EMP_EMPLOYEE_CODE AS varchar(50)))) a
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND a.N > 0 OPTION (RECOMPILE);

                    /* 6. Org unit / grade of the destination: the uploaded code (active), else the current code only when the destination has it */
                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY (SELECT
                        CAST(ISNULL(CAST(s.ORG_UNIT_CODE AS varchar(50)), cur.EMP_ORG_UNIT_ID) AS varchar(50)) AS OU,
                        CAST(ISNULL(CAST(s.GRADE_CODE AS varchar(50)), cur.EMP_GRADE_ID) AS varchar(50)) AS GR) r
                    CROSS APPLY (SELECT CASE
                        WHEN r.OU IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT u WHERE u.OUN_TENANT_ID = @TENANT_ID AND u.OUN_CLIENT_ID = @DEST_CLIENT_ID
                                                              AND u.OUN_CODE = r.OU AND u.OUN_IS_DELETED = 0 AND u.OUN_IS_ACTIVE = 'Y')
                             THEN CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT u WHERE u.OUN_TENANT_ID = @TENANT_ID AND u.OUN_CLIENT_ID = @DEST_CLIENT_ID
                                                        AND u.OUN_IS_DELETED = 0 AND u.OUN_IS_ACTIVE = 'Y')
                                       THEN N'The destination corporate has no active org units (destination master data is missing).'
                                       WHEN s.ORG_UNIT_CODE IS NOT NULL THEN N'Org unit ''' + r.OU + N''' is not an active org unit of the destination corporate.'
                                       ELSE N'The employee''s org unit ''' + r.OU + N''' does not exist in the destination corporate: enter a destination Org Unit Code.' END
                        WHEN r.GR IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE g WHERE g.EGR_TENANT_ID = @TENANT_ID AND g.EGR_CLIENT_ID = @DEST_CLIENT_ID
                                                              AND g.EGR_CODE = r.GR AND g.EGR_IS_DELETED = 0 AND g.EGR_IS_ACTIVE = 'Y')
                             THEN CASE WHEN NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE g WHERE g.EGR_TENANT_ID = @TENANT_ID AND g.EGR_CLIENT_ID = @DEST_CLIENT_ID
                                                        AND g.EGR_IS_DELETED = 0 AND g.EGR_IS_ACTIVE = 'Y')
                                       THEN N'The destination corporate has no active grades (destination master data is missing).'
                                       WHEN s.GRADE_CODE IS NOT NULL THEN N'Grade ''' + r.GR + N''' is not an active grade of the destination corporate.'
                                       ELSE N'The employee''s grade ''' + r.GR + N''' does not exist in the destination corporate: enter a destination Grade Code.' END
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    UPDATE s SET ORG_UNIT_CODE = ISNULL(s.ORG_UNIT_CODE, cur.EMP_ORG_UNIT_ID), GRADE_CODE = ISNULL(s.GRADE_CODE, cur.EMP_GRADE_ID)
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;

                    /* H. Hierarchy of the destination (P_FETCH_EMP_CORPORATE_LEVELS): uploaded values (TEH) must be its active mapped values */
                    CREATE TABLE #lv (CorporateId varchar(15) COLLATE DATABASE_DEFAULT, LevelMasterId varchar(20) COLLATE DATABASE_DEFAULT, LevelName nvarchar(400) COLLATE DATABASE_DEFAULT, DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20) COLLATE DATABASE_DEFAULT, ValueRcode bigint, ValueCode nvarchar(100) COLLATE DATABASE_DEFAULT, ValueName nvarchar(400) COLLATE DATABASE_DEFAULT);
                    CREATE TABLE #ord (K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL);
                    INSERT INTO #lv EXEC dbo.P_FETCH_EMP_CORPORATE_LEVELS @TenantId = @TENANT_ID, @UserId = @USER_ID, @ClientId = @DEST_CLIENT_ID;
                    INSERT INTO #ord (K, D, CC)
                    SELECT LevelMasterId, MIN(DisplayOrder), CAST(MAX(CAST(IsCostCenter AS int)) AS bit) FROM #lv GROUP BY LevelMasterId;

                    IF @TYPE = 'TEH'
                    BEGIN
                        UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: hierarchy values'
                        WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND LEVEL_DETAILS IS NOT NULL AND ISJSON(LEVEL_DETAILS) = 0;

                        INSERT INTO #up (ROW_SEQ, K, V)
                        SELECT s.ROW_SEQ, LTRIM(RTRIM(j.k)), LTRIM(RTRIM(j.v))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY OPENJSON(s.LEVEL_DETAILS) WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') j
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.LEVEL_DETAILS IS NOT NULL
                          AND NULLIF(LTRIM(RTRIM(j.k)), '') IS NOT NULL AND NULLIF(LTRIM(RTRIM(j.v)), '') IS NOT NULL;

                        UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        CROSS APPLY (SELECT CASE
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ GROUP BY u.K HAVING COUNT(DISTINCT u.V) > 1)
                                 THEN N'Only one value per hierarchy is allowed.'
                            WHEN EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V))
                                 THEN N'Hierarchy code ''' + (SELECT TOP (1) u.V FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ
                                                            AND NOT EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = u.K AND l.ValueCode = u.V) ORDER BY u.K)
                                      + N''' is not an active value of that hierarchy for the destination corporate.'
                            END) v(MSG)
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);
                    END

                    /* A. Destination approvers (uploaded). Products: the employee's saved products; booking type: the employee's. */
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) COLLATE DATABASE_DEFAULT NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) COLLATE DATABASE_DEFAULT NULL,
                                      BEHALF_OF nvarchar(200) COLLATE DATABASE_DEFAULT NULL, APD_TYPE nvarchar(50) COLLATE DATABASE_DEFAULT NULL, POLICIES nvarchar(1000) COLLATE DATABASE_DEFAULT NULL, BOOKING_TYPE nvarchar(100) COLLATE DATABASE_DEFAULT NULL,
                                      PRODUCT_OK bit NOT NULL DEFAULT 0, APPROVER_OK bit NOT NULL DEFAULT 0);
                    UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Invalid Request: approver details'
                    WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0 AND APPROVERS IS NOT NULL AND ISJSON(APPROVERS) = 0;

                    INSERT INTO #ap (ROW_SEQ, PRODUCT, SERIAL, APPROVER, BEHALF_OF, APD_TYPE, POLICIES, BOOKING_TYPE)
                    SELECT DISTINCT s.ROW_SEQ, CAST(u.UPR_PRODUCT_ID AS nvarchar(20)), a.LVL, NULLIF(REPLACE(a.APPROVER, N' ', N''), N''),
                           NULLIF(LTRIM(RTRIM(a.BEHALF_OF)), N''),
                           CASE UPPER(LTRIM(RTRIM(ISNULL(a.APD_TYPE, N'')))) WHEN N'' THEN N'APPROVAL' WHEN N'A' THEN N'APPROVAL'
                                WHEN N'I' THEN N'INTIMATION' ELSE UPPER(LTRIM(RTRIM(a.APD_TYPE))) END,
                           NULLIF(LTRIM(RTRIM(a.POLICIES)), N''), cur.EMP_BOOK_TYPE
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY OPENJSON(s.APPROVERS) WITH (APPROVER nvarchar(200) '$.APD_APPROVER', LVL int '$.APD_LEVEL',
                                BEHALF_OF nvarchar(200) '$.APD_BEHALF_OF', APD_TYPE nvarchar(50) '$.APD_TYPE', POLICIES nvarchar(1000) '$.APD_POLICIES') a
                    JOIN dbo.T_M_USER_PRODUCT u ON u.UPR_TENANT_ID = @TENANT_ID AND u.UPR_OWNER_TYPE = 'E' AND u.UPR_OWNER_ID = cur.EMP_ID AND u.UPR_IS_DELETED = 0
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.APPROVERS IS NOT NULL AND ISJSON(s.APPROVERS) = 1
                      AND NULLIF(LTRIM(RTRIM(a.APPROVER)), N'') IS NOT NULL;

                    UPDATE a SET PRODUCT_OK = 1 FROM #ap a
                    WHERE EXISTS (SELECT 1 FROM dbo.T_M_PRODUCT pr JOIN dbo.T_M_TENANT_PRODUCT t ON t.TPD_PRODUCT_ID = pr.PRD_ID
                                  WHERE pr.PRD_ID = CAST(a.PRODUCT AS varchar(20)) AND pr.PRD_IS_ACTIVE = 'Y' AND pr.PRD_IS_DELETED = 0
                                    AND t.TPD_TENANT_ID = @TENANT_ID AND t.TPD_IS_ACTIVE = 'Y' AND t.TPD_IS_DELETED = 0);
                    UPDATE a SET APPROVER_OK = 1 FROM #ap a
                    WHERE LEN(a.APPROVER) <= 50
                      AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 x WHERE x.EMP_TENANT_ID = @TENANT_ID AND x.EMP_IS_DELETED = 0
                                  AND x.EMP_STATUS = 'A' AND x.EMP_EMAIL = CAST(a.APPROVER AS varchar(150))) OPTION (RECOMPILE);

                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = v.MSG
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    CROSS APPLY (SELECT CASE
                        WHEN NOT EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ)
                             AND EXISTS (SELECT 1 FROM OPENJSON(IIF(ISJSON(s.APPROVERS) = 1, s.APPROVERS, NULL)) WITH (a nvarchar(200) '$.APD_APPROVER') j
                                         WHERE NULLIF(LTRIM(RTRIM(j.a)), N'') IS NOT NULL)
                             THEN N'The employee has no saved products, so destination approvers cannot be saved.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ) AND s.EMP_EMPLOYEE_CODE IS NULL
                             THEN N'The employee has no employee code, so approvers cannot be saved.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (a.SERIAL IS NULL OR a.SERIAL NOT BETWEEN 1 AND 3))
                             THEN N'Invalid Request: approver level'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%'))
                             THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ
                                                      AND (LEN(a.APPROVER) > 50 OR a.APPROVER NOT LIKE N'%_@_%._%')) + N''' is not a valid email (max 50 characters).'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                             THEN N'Saved product ''' + (SELECT TOP (1) a.PRODUCT FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.PRODUCT_OK = 0)
                                  + N''' is not an active product of this tenant.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND (LEN(a.BEHALF_OF) > 50 OR LEN(a.APD_TYPE) > 20 OR LEN(a.POLICIES) > 500))
                             THEN N'Invalid Request: an approver value exceeds the allowed length'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APD_TYPE NOT IN (N'APPROVAL', N'INTIMATION'))
                             THEN N'Approval Type must be A or I.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                             THEN N'Approver ''' + (SELECT TOP (1) a.APPROVER FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER_OK = 0)
                                  + N''' is not an active employee of this tenant.'
                        WHEN EXISTS (SELECT 1 FROM #ap a WHERE a.ROW_SEQ = s.ROW_SEQ AND a.APPROVER = s.EMP_EMAIL)
                             THEN N'The employee cannot be their own approver.'
                        END) v(MSG)
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND v.MSG IS NOT NULL OPTION (RECOMPILE);

                    /* 7. Destination hierarchy JSON: uploaded values + stored values the destination also has; the others are removed and listed */
                    CREATE TABLE #mg (ROW_SEQ int NOT NULL, K varchar(20) COLLATE DATABASE_DEFAULT NOT NULL, V varchar(20) COLLATE DATABASE_DEFAULT NOT NULL);
                    INSERT INTO #mg (ROW_SEQ, K, V)
                    SELECT u.ROW_SEQ, u.K, u.V FROM #up u
                    WHERE EXISTS (SELECT 1 FROM dbo.T_EBU_EMPLOYEE_STAGING s WHERE s.BATCH_ID = @BATCH_ID AND s.ROW_SEQ = u.ROW_SEQ AND s.PROCESS_STATUS = 0)
                    UNION ALL
                    SELECT s.ROW_SEQ, x.k, x.v
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    CROSS APPLY OPENJSON(IIF(ISJSON(cur.EMP_LEVEL_DETAILS) = 1, cur.EMP_LEVEL_DETAILS, NULL))
                                WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') x
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND x.k IS NOT NULL AND x.v IS NOT NULL
                      AND NOT EXISTS (SELECT 1 FROM #up u WHERE u.ROW_SEQ = s.ROW_SEQ AND u.K = x.k)
                      AND EXISTS (SELECT 1 FROM #lv l WHERE l.LevelMasterId = x.k AND l.ValueCode = x.v);

                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) COLLATE DATABASE_DEFAULT NULL, COST_CENTER varchar(50) COLLATE DATABASE_DEFAULT NULL, DROPPED nvarchar(2000) COLLATE DATABASE_DEFAULT NULL);
                    INSERT INTO #lvl (ROW_SEQ, LEVELS, COST_CENTER, DROPPED)
                    SELECT s.ROW_SEQ,
                           (SELECT m.K AS levelMasterId, m.V AS levelCode FROM #mg m JOIN #ord o ON o.K = m.K
                            WHERE m.ROW_SEQ = s.ROW_SEQ ORDER BY o.D, m.K FOR JSON PATH),
                           (SELECT TOP (1) m.V FROM #mg m JOIN #ord o ON o.K = m.K AND o.CC = 1 WHERE m.ROW_SEQ = s.ROW_SEQ ORDER BY o.D, m.K),
                           (SELECT STRING_AGG(CAST(x.v AS nvarchar(100)), N', ')
                            FROM OPENJSON(IIF(ISJSON(cur.EMP_LEVEL_DETAILS) = 1, cur.EMP_LEVEL_DETAILS, NULL))
                                 WITH (k varchar(20) '$.levelMasterId', v varchar(20) '$.levelCode') x
                            WHERE x.k IS NOT NULL AND x.v IS NOT NULL
                              AND NOT EXISTS (SELECT 1 FROM #mg m WHERE m.ROW_SEQ = s.ROW_SEQ AND m.K = x.k))
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s
                    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 cur ON cur.EMP_RCODE = s.EMP_RCODE
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;

                    UPDATE s SET PROCESS_STATUS = 2, PROCESS_MESSAGE = N'Too many hierarchy values for one employee (EMP_LEVEL_DETAILS holds 4000 characters).'
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND LEN(l.LEVELS) > 4000;

                    /* 8. Writes (all rows of the batch in this transaction) */
                    DECLARE @EXPECTED int = (SELECT COUNT(*) FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0);
                    IF @EXPECTED > 0
                    BEGIN
                        -- Approver rows of both corporates: concurrent uploads take turns (released at COMMIT / ROLLBACK).
                        DECLARE @LOCKED int, @LOCK1 nvarchar(255), @LOCK2 nvarchar(255);
                        SELECT @LOCK1 = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + IIF(@CLIENT_ID < @DEST_CLIENT_ID, @CLIENT_ID, @DEST_CLIENT_ID),
                               @LOCK2 = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + IIF(@CLIENT_ID < @DEST_CLIENT_ID, @DEST_CLIENT_ID, @CLIENT_ID);
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK1, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for these corporates. Resend the same batch.', 1;
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK2, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for these corporates. Resend the same batch.', 1;

                        -- a. The employee's own approver rows of the source corporate â†’ inactive.
                        CREATE TABLE #own (ROW_SEQ int NOT NULL PRIMARY KEY, N int NOT NULL);
                        INSERT INTO #own (ROW_SEQ, N)
                        SELECT s.ROW_SEQ, COUNT(*) FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        JOIN dbo.T_M_APPROVER_DETAILS x ON x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A'
                                                       AND x.APD_EMP_CODE = CAST(s.EMP_EMPLOYEE_CODE AS varchar(50))
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                        GROUP BY s.ROW_SEQ;
                        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ACTION_BY, APD_UPDATED_DATE = @NOW
                        FROM dbo.T_M_APPROVER_DETAILS x
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON x.APD_EMP_CODE = CAST(s.EMP_EMPLOYEE_CODE AS varchar(50))
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.EMP_EMPLOYEE_CODE IS NOT NULL
                          AND x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @CLIENT_ID AND x.APD_STATUS = 'A';

                        -- b. The employee row: corporate and the corporate-specific fields. Personal data, identity and login stay.
                        UPDATE e SET EMP_CLIENT_ID = @DEST_CLIENT_ID,
                            EMP_ORG_UNIT_ID = CAST(s.ORG_UNIT_CODE AS varchar(50)), EMP_GRADE_ID = CAST(s.GRADE_CODE AS varchar(50)),
                            EMP_LEVEL_DETAILS = l.LEVELS, EMP_DEFAULT_COST_CENTER_ID = l.COST_CENTER,
                            EMP_MANAGER_EMPLOYEE_ID = IIF(EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 m WHERE m.EMP_TENANT_ID = @TENANT_ID
                                                          AND m.EMP_CLIENT_ID = @DEST_CLIENT_ID AND m.EMP_ID = e.EMP_MANAGER_EMPLOYEE_ID
                                                          AND m.EMP_IS_DELETED = 0 AND m.EMP_STATUS = 'A'), e.EMP_MANAGER_EMPLOYEE_ID, NULL),
                            EMP_ON_BEHALF_EMAIL = IIF(EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 m WHERE m.EMP_TENANT_ID = @TENANT_ID
                                                      AND m.EMP_CLIENT_ID = @DEST_CLIENT_ID AND m.EMP_EMAIL = e.EMP_ON_BEHALF_EMAIL
                                                      AND m.EMP_IS_DELETED = 0 AND m.EMP_STATUS = 'A'), e.EMP_ON_BEHALF_EMAIL, NULL),
                            EMP_UPDATED_BY = @ACTION_BY, EMP_UPDATED_DATE = @NOW, EMP_VERSION = ISNULL(e.EMP_VERSION, 1) + 1
                        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.EMP_RCODE = e.EMP_RCODE
                        JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0
                          AND e.EMP_TENANT_ID = @TENANT_ID AND e.EMP_CLIENT_ID = @CLIENT_ID AND e.EMP_IS_DELETED = 0 AND e.EMP_STATUS = 'A'
                        OPTION (RECOMPILE);
                        -- Every checked row must have moved: anything else (a concurrent change) undoes the whole batch.
                        IF @@ROWCOUNT <> @EXPECTED THROW 50005, 'An employee changed while the transfer was running.', 1;

                        -- c. Frequent flyer numbers follow the employee (keyed by corporate + EMP_RCODE, read so by P_EMP_V1_GET).
                        UPDATE f SET FFN_COMPANY_CODE = @DEST_CLIENT_ID, FFN_UPDATED_BY = @ACTION_BY, FFN_UPDATED_DATE = @NOW
                        FROM dbo.T_M_FFN f
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON f.FFN_USD_CODE = CAST(s.EMP_RCODE AS varchar(50))
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND f.FFN_TENANT_ID = @TENANT_ID AND f.FFN_COMPANY_CODE = @CLIENT_ID
                          AND NOT EXISTS (SELECT 1 FROM dbo.T_M_FFN d WHERE d.FFN_TENANT_ID = f.FFN_TENANT_ID AND d.FFN_COMPANY_CODE = @DEST_CLIENT_ID
                                          AND d.FFN_USD_CODE = f.FFN_USD_CODE AND d.FFN_AIRLINE_ID = f.FFN_AIRLINE_ID AND d.FFN_CODE = f.FFN_CODE);
                        UPDATE f SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_BY = @ACTION_BY, FFN_UPDATED_DATE = @NOW   -- an identical row already in the destination
                        FROM dbo.T_M_FFN f
                        JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON f.FFN_USD_CODE = CAST(s.EMP_RCODE AS varchar(50))
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND f.FFN_TENANT_ID = @TENANT_ID AND f.FFN_COMPANY_CODE = @CLIENT_ID
                          AND f.FFN_ACTIVE_STATUS = 1;

                        -- d. Uploaded destination approvers.
                        INSERT INTO dbo.T_M_APPROVER_DETAILS (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL,
                            APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
                        SELECT CAST(s.EMP_EMPLOYEE_CODE AS varchar(50)), @DEST_CLIENT_ID, a.PRODUCT, a.APPROVER, MAX(a.BEHALF_OF), MAX(a.APD_TYPE), a.SERIAL,
                            MAX(a.POLICIES), 'A', @ACTION_BY, @NOW, MAX(a.BOOKING_TYPE), @TENANT_ID
                        FROM #ap a JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.BATCH_ID = @BATCH_ID AND s.ROW_SEQ = a.ROW_SEQ AND s.PROCESS_STATUS = 0
                        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                                          WHERE x.APD_TENANT_ID = @TENANT_ID AND x.APD_CLIENT_ID = @DEST_CLIENT_ID AND x.APD_EMP_CODE = CAST(s.EMP_EMPLOYEE_CODE AS varchar(50))
                                            AND x.APD_STATUS = 'A' AND x.APD_PRODUCT = a.PRODUCT AND x.APD_SERIAL = a.SERIAL AND x.APD_APPROVER = a.APPROVER)
                        GROUP BY s.EMP_EMPLOYEE_CODE, a.PRODUCT, a.SERIAL, a.APPROVER;

                        -- Audit note on every transferred row.
                        UPDATE s SET IS_UPDATE = 1,
                            PROCESS_MESSAGE = LEFT(N'Transferred from ' + @CLIENT_ID + N' to ' + @DEST_CLIENT_ID + N'.'
                                + IIF(o.N > 0, N' ' + CAST(o.N AS nvarchar(10)) + N' source approver row(s) set inactive.', N'')
                                + IIF(l.DROPPED IS NOT NULL, N' Hierarchy values not in the destination were removed: ' + l.DROPPED + N'.', N''), 500)
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s
                        JOIN #lvl l ON l.ROW_SEQ = s.ROW_SEQ
                        LEFT JOIN #own o ON o.ROW_SEQ = s.ROW_SEQ
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0;
                    END
                END

                UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 1 WHERE BATCH_ID = @BATCH_ID AND PROCESS_STATUS = 0;
                UPDATE b SET STATUS = 'DONE', COMPLETED_AT = SYSUTCDATETIME(),
                    SUCCESS_COUNT = c.OK, FAILED_COUNT = c.KO, INSERTED_COUNT = 0, UPDATED_COUNT = c.OK
                FROM dbo.T_EBU_BATCH b
                CROSS APPLY (SELECT SUM(IIF(PROCESS_STATUS = 1, 1, 0)) AS OK, SUM(IIF(PROCESS_STATUS = 2, 1, 0)) AS KO
                             FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID) c
                WHERE b.BATCH_ID = @BATCH_ID;
            END
            COMMIT;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK;
            DECLARE @ERR nvarchar(400) = LEFT(N'Batch rolled back, nothing was transferred: ' + ERROR_MESSAGE(), 400);
            UPDATE dbo.T_EBU_EMPLOYEE_STAGING SET PROCESS_STATUS = 2, PROCESS_MESSAGE = @ERR, EMP_ID = NULL, EMP_RCODE = NULL, IS_UPDATE = 0 WHERE BATCH_ID = @BATCH_ID;
            UPDATE dbo.T_EBU_BATCH SET STATUS = 'FAILED', COMPLETED_AT = SYSUTCDATETIME(), SUCCESS_COUNT = 0, FAILED_COUNT = ROW_COUNT,
                INSERTED_COUNT = 0, UPDATED_COUNT = 0 WHERE BATCH_ID = @BATCH_ID;
        END CATCH
    END
    ELSE IF @STATUS = 'PROCESSING'
        THROW 50002, 'This batch is already being processed.', 1;

    SELECT ROW_SEQ, PROCESS_STATUS, PROCESS_MESSAGE, EMP_ID, IS_UPDATE
    FROM dbo.T_EBU_EMPLOYEE_STAGING WHERE BATCH_ID = @BATCH_ID ORDER BY ROW_SEQ;
END
GO
PRINT 'fixed: dbo.P_EBU_EMPLOYEE_TRANSFER_PROCESS';
GO

