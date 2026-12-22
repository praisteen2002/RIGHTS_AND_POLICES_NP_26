/* Latest employee-screen procedures, exported from TENANT_APP_DEV on 2026-12-21 (the versions the local CBT service runs).
   Run on Beta. Each is CREATE OR ALTER, so it is safe to run again. Needs the tables/columns from the earlier Beta scripts
   (T_M_EMPLOYEE_DETAILS_V1 incl. EMP_SCREEN_ROLE_ID, T_M_EMP_ROLE, T_M_EMP_ROLE_SCREEN, T_M_APPROVER_DETAILS). */
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

/* ===================================================================== dbo.P_EMP_V1_SAVE  (DEV modified 2026-12-21 16:49) */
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
    @IsTravelApprover BIT          = NULL,    -- user type "Approver (travel)": INSERT NULL = 0, UPDATE NULL = keep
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
    @SetCoordinator   BIT          = 0,       -- 1 (Employee Management screen): write the role and assigned corporates below; 0 (bulk upload, invitations): leave them as they are
    @ScreenRoleId     VARCHAR(15)  = NULL,    -- travel co-ordinator: T_M_EMP_ROLE.ERO_ID ("Assign role"); NULL = no role
    @AssignedCorporates NVARCHAR(MAX) = NULL, -- travel co-ordinator: every corporate they book for, ["AA04C00001", ...] (EAC_TYPE 'TC')
    @ApiCorporates    NVARCHAR(MAX) = NULL,  -- API user: every corporate they may use, same form (EAC_TYPE 'API')
    @Result           INT          OUTPUT,    -- 0 ok, 1 not found / no access, 2 changed by someone else, 3 email taken, 4 code taken, 5 invalid hierarchy value,
                                              -- 6 role not available, 7 assigned corporate not available, 8 API user corporate not available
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

    -- travel co-ordinator: role (T_M_EMP_ROLE) and corporates (T_M_EMP_ASSIGNED_CORPORATE, EAC_TYPE 'TC');
    -- API user: corporates (EAC_TYPE 'API'). None of a type unless the employee is of that type.
    DECLARE @ac TABLE (t VARCHAR(3) NOT NULL, c VARCHAR(15) NOT NULL, PRIMARY KEY (t, c));
    IF @SetCoordinator = 1
    BEGIN
        SET @ScreenRoleId = CASE WHEN @IsTravelArranger = 1 THEN NULLIF(LTRIM(RTRIM(@ScreenRoleId)), '') END;
        IF @IsTravelArranger = 1
        BEGIN
            IF EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@AssignedCorporates, N'[]')) j WHERE j.type <> 1 OR LEN(j.value) > 15)
            BEGIN SET @Result = 7; RETURN; END
            INSERT @ac (t, c) SELECT DISTINCT 'TC', CAST(j.value AS VARCHAR(15)) FROM OPENJSON(ISNULL(@AssignedCorporates, N'[]')) j WHERE NULLIF(j.value, '') IS NOT NULL;
        END
        IF @IsApiUser = 1
        BEGIN
            IF EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@ApiCorporates, N'[]')) j WHERE j.type <> 1 OR LEN(j.value) > 15)
            BEGIN SET @Result = 8; RETURN; END
            INSERT @ac (t, c) SELECT DISTINCT 'API', CAST(j.value AS VARCHAR(15)) FROM OPENJSON(ISNULL(@ApiCorporates, N'[]')) j WHERE NULLIF(j.value, '') IS NOT NULL;
        END
        -- an active role of this tenant (the one already given stays allowed after it is switched off)
        IF @ScreenRoleId IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM dbo.T_M_EMP_ROLE r
            WHERE r.ERO_ID = @ScreenRoleId AND r.ERO_TENANT_ID = @TenantId AND r.ERO_IS_DELETED = 0
              AND (r.ERO_IS_ACTIVE = 'Y' OR EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_SCREEN_ROLE_ID = r.ERO_ID)))
        BEGIN SET @Result = 6; RETURN; END
        -- only active corporates this user may see (7 for a travel co-ordinator corporate, 8 for an API user one)
        SELECT TOP (1) @Result = CASE x.t WHEN 'TC' THEN 7 ELSE 8 END
        FROM @ac x WHERE NOT EXISTS (
                SELECT 1 FROM dbo.T_M_CLIENT c
                WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = x.c AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
                  AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
        ORDER BY x.t DESC;
        IF @Result IN (7, 8) RETURN;
    END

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
                EMP_IS_TRAVEL_ARRANGER = @IsTravelArranger, EMP_IS_TRAVEL_APPROVER = ISNULL(@IsTravelApprover, EMP_IS_TRAVEL_APPROVER),
                EMP_LANGUAGE_ID = @Language, EMP_BOOK_TYPE = @BookType, EMP_DATE_OF_BIRTH = @DateOfBirth, EMP_NATIONALITY = @Nationality,
                EMP_ALT_EMAIL = @AltEmail, EMP_OFFICE_PHONE_NO = @OfficePhone, EMP_ADDRESS_LINE = @Address,
                EMP_ADDRESS_LANDMARK = @AddressLandmark, EMP_ADDRESS_CITY = @AddressCity, EMP_ADDRESS_STATE = @AddressState,
                EMP_ADDRESS_PIN = @AddressPin, EMP_ADDRESS_COUNTRY = @AddressCountry, EMP_ADDRESS_TYPE = @AddressType,
                EMP_GENDER = @Gender, EMP_EMERGENCY_NAME = @EmergencyName, EMP_EMERGENCY_RELATION = @EmergencyRelation, EMP_EMERGENCY_PHONE_NO = @EmergencyPhone,
                EMP_DATE_OF_JOINING = @DateOfJoining, EMP_PAR = @Par,
                EMP_DOM_TITLE = @NcDomTitle, EMP_DOM_FIRST_NAME = @NcDomFirstName, EMP_DOM_LAST_NAME = @NcDomLastName,
                EMP_INTL_TITLE = @NcIntlTitle, EMP_INTL_FIRST_NAME = @NcIntlFirstName, EMP_INTL_LAST_NAME = @NcIntlLastName,
                EMP_PASSENGER_TYPE = @PassengerType, EMP_IS_API_USER = ISNULL(@IsApiUser, EMP_IS_API_USER),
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
                 EMP_ORG_UNIT_ID, EMP_GRADE_ID, EMP_DEFAULT_COST_CENTER_ID, EMP_IS_TRAVEL_ARRANGER, EMP_IS_TRAVEL_APPROVER, EMP_STATUS,
                 EMP_CREATED_BY, EMP_CREATED_DATE, EMP_IS_DELETED, EMP_VERSION, EMP_LANGUAGE_ID, EMP_BOOK_TYPE,
                 EMP_DATE_OF_BIRTH, EMP_NATIONALITY, EMP_ALT_EMAIL, EMP_OFFICE_PHONE_NO, EMP_ADDRESS_LINE,
                 EMP_DATE_OF_JOINING, EMP_PAR, EMP_DOM_TITLE, EMP_DOM_FIRST_NAME, EMP_DOM_LAST_NAME,
                 EMP_PASSENGER_TYPE, EMP_IS_API_USER, EMP_MEAL_PREFERENCE, EMP_WHEELCHAIR,
                 EMP_SEAT_WINDOW_PRIORITY, EMP_SEAT_MIDDLE_PRIORITY, EMP_SEAT_AISLE_PRIORITY,
                 EMP_ADDRESS_LANDMARK, EMP_ADDRESS_CITY, EMP_ADDRESS_STATE, EMP_ADDRESS_PIN, EMP_ADDRESS_COUNTRY, EMP_ADDRESS_TYPE,
                 EMP_GENDER, EMP_EMERGENCY_NAME, EMP_EMERGENCY_RELATION, EMP_EMERGENCY_PHONE_NO, EMP_LEVEL_DETAILS,
                 EMP_INTL_TITLE, EMP_INTL_FIRST_NAME, EMP_INTL_LAST_NAME, EMP_ON_BEHALF_EMAIL)
            VALUES
                (@TenantId, @EmpId, @ClientId, @Email, CASE WHEN @AllowLogin = 1 THEN 'A' ELSE 'I' END, CONVERT(VARCHAR(36), NEWID()),
                 @Title, @FirstName, @LastName, @Email, @Phone, @EmployeeCode,
                 @OrgUnit, @Grade, @CostCenter, @IsTravelArranger, ISNULL(@IsTravelApprover, 0), 'A',
                 @ByName, @Now, 0, 1, @Language, @BookType,
                 @DateOfBirth, @Nationality, @AltEmail, @OfficePhone, @Address,
                 @DateOfJoining, @Par, @NcDomTitle, @NcDomFirstName, @NcDomLastName,
                 @PassengerType, ISNULL(@IsApiUser, 0), @Meal, CASE WHEN @Wheelchair = 1 THEN 'Y' ELSE 'N' END,
                 @SeatWindow, @SeatMiddle, @SeatAisle,
                 @AddressLandmark, @AddressCity, @AddressState, @AddressPin, @AddressCountry, @AddressType,
                 @Gender, @EmergencyName, @EmergencyRelation, @EmergencyPhone, @LevelDetails,
                 @NcIntlTitle, @NcIntlFirstName, @NcIntlLastName, @OnBehalfEmail);

            SET @EmpRcode = CAST(SCOPE_IDENTITY() AS BIGINT);
            SET @NewEmpId = @EmpId;
        END

        DECLARE @Owner VARCHAR(50) = (SELECT EMP_ID FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WHERE EMP_RCODE = @EmpRcode);    -- PDO_EMP_ID / FFN_EMP_ID = EMP_ID

        -- travel documents, matched on type + number + country: removed (or renumbered) ones are soft-deleted,
        -- a changed expiry date is updated, new ones are inserted; unchanged rows are not touched
        UPDATE x SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_EMP_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND x.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
          AND NOT EXISTS (SELECT 1 FROM @d d WHERE d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID);
        UPDATE x SET PDO_EXPIRY_DATE = d.e, PDO_UPDATED_BY = @By15, PDO_UPDATED_DATE = @Now2
        FROM dbo.T_M_TRAVELLER_DOCUMENT x JOIN @d d ON d.t = x.PDO_DOCUMENT_TYPE AND d.n = x.PDO_DOCUMENT_NUMBER AND d.c = x.PDO_ISSUING_COUNTRY_ID
        WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_EMP_ID = @Owner AND x.PDO_IS_DELETED = 0
          AND ISNULL(x.PDO_EXPIRY_DATE, '99991231') <> ISNULL(d.e, '99991231');
        INSERT INTO dbo.T_M_TRAVELLER_DOCUMENT
            (PDO_TENANT_ID, PDO_EMP_ID, PDO_DOCUMENT_TYPE, PDO_DOCUMENT_NUMBER, PDO_ISSUING_COUNTRY_ID, PDO_EXPIRY_DATE, PDO_IS_PRIMARY, PDO_CREATED_BY)
        SELECT @TenantId, @Owner, d.t, d.n, d.c, d.e, CASE WHEN d.t = 'P' THEN 1 ELSE 0 END, @By15
        FROM @d d
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_TRAVELLER_DOCUMENT x
                          WHERE x.PDO_TENANT_ID = @TenantId AND x.PDO_EMP_ID = @Owner AND x.PDO_IS_DELETED = 0
                            AND x.PDO_DOCUMENT_TYPE = d.t AND x.PDO_DOCUMENT_NUMBER = d.n AND x.PDO_ISSUING_COUNTRY_ID = d.c);

        -- frequent flyer numbers: removed ones are deactivated, returning ones reactivated, new ones inserted
        UPDATE x SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_EMP_ID = @Owner AND x.FFN_ACTIVE_STATUS = 1
          AND NOT EXISTS (SELECT 1 FROM @f f WHERE f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE AND x.FFN_CLIENT_ID = @ClientId);
        UPDATE x SET FFN_ACTIVE_STATUS = 1, FFN_UPDATED_DATE = @Now, FFN_UPDATED_BY = @ByName
        FROM dbo.T_M_FFN x JOIN @f f ON f.a = x.FFN_AIRLINE_ID AND f.n = x.FFN_CODE
        WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_CLIENT_ID = @ClientId AND x.FFN_EMP_ID = @Owner AND x.FFN_ACTIVE_STATUS = 0;
        INSERT INTO dbo.T_M_FFN (FFN_TENANT_ID, FFN_CLIENT_ID, FFN_EMP_ID, FFN_AIRLINE_ID, FFN_CODE, FFN_CREATED_DATE, FFN_ACTIVE_STATUS, FFN_CREATED_BY)
        SELECT @TenantId, @ClientId, @Owner, f.a, f.n, @Now, 1, @ByName
        FROM @f f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_FFN x WHERE x.FFN_TENANT_ID = @TenantId AND x.FFN_CLIENT_ID = @ClientId
                            AND x.FFN_EMP_ID = @Owner AND x.FFN_AIRLINE_ID = f.a AND x.FFN_CODE = f.n);

        -- approvers: unchanged rows are not touched, changed or removed ones are set inactive, new ones are inserted
        -- (APD_BEHALF_OF of some uploaded rows holds 'N' for "nobody": anything that is not an email counts as empty)
        -- APD_EMP_CODE = the employee's EMP_ID (not the employee code, not EMP_RCODE)
        DECLARE @ApdKey VARCHAR(50) = (SELECT EMP_ID FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WHERE EMP_RCODE = @EmpRcode);
        UPDATE x SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        FROM dbo.T_M_APPROVER_DETAILS x
        WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @ApdKey AND x.APD_STATUS = 'A'
          -- the employee's own approver details, every product (ALL or product codes, as the Approvers screen keeps them);
          -- the copies a hierarchy mapping keeps per employee (APD_LEVELS set) are left alone
          AND ISNULL(x.APD_LEVELS, '') = ''
          AND NOT EXISTS (SELECT 1 FROM @a a WHERE a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''));
        INSERT INTO dbo.T_M_APPROVER_DETAILS
            (APD_EMP_CODE, APD_CLIENT_ID, APD_PRODUCT, APD_APPROVER, APD_BEHALF_OF, APD_TYPE, APD_SERIAL, APD_POLICIES, APD_STATUS, APD_CREATED_BY, APD_CREATED_DATE, APD_BOOKING_TYPE, APD_TENANT_ID)
        SELECT @ApdKey, @ClientId, a.p, a.ap, NULLIF(a.b, ''), a.t, a.s, a.o, 'A', @ByName, @Now, NULLIF(a.bt, ''), @TenantId
        FROM @a a
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_APPROVER_DETAILS x
                          WHERE x.APD_TENANT_ID = @TenantId AND x.APD_CLIENT_ID = @ClientId AND x.APD_EMP_CODE = @ApdKey AND x.APD_STATUS = 'A' AND ISNULL(x.APD_LEVELS, '') = ''
                            AND a.p = x.APD_PRODUCT AND a.ap = x.APD_APPROVER AND a.t = ISNULL(x.APD_TYPE, 'APPROVAL') AND a.s = ISNULL(x.APD_SERIAL, 1)
                            AND a.b = CASE WHEN x.APD_BEHALF_OF LIKE '%@%' THEN x.APD_BEHALF_OF ELSE '' END
                            AND a.o = ISNULL(x.APD_POLICIES, 'ALL') AND a.bt = ISNULL(x.APD_BOOKING_TYPE, ''))
        ORDER BY a.i;

        -- travel co-ordinator role; travel co-ordinator and API user corporates (one row per type and corporate, linked by EMP_ID)
        IF @SetCoordinator = 1
        BEGIN
            DECLARE @RowEmpId VARCHAR(50) = @Owner;

            UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1 SET EMP_SCREEN_ROLE_ID = @ScreenRoleId
            WHERE EMP_RCODE = @EmpRcode AND ISNULL(EMP_SCREEN_ROLE_ID, '') <> ISNULL(@ScreenRoleId, '');

            -- removed: soft-deleted. While the employee is still of that type, only corporates this user can see:
            -- assignments made by someone with a wider scope stay. A type the employee no longer has loses all its rows.
            UPDATE x SET EAC_IS_DELETED = 1, EAC_UPDATED_BY = @ByName, EAC_UPDATED_DATE = @Now2
            FROM dbo.T_M_EMP_ASSIGNED_CORPORATE x
            WHERE x.EAC_TENANT_ID = @TenantId AND x.EAC_EMP_ID = @RowEmpId AND x.EAC_IS_DELETED = 0
              AND NOT EXISTS (SELECT 1 FROM @ac c WHERE c.t = x.EAC_TYPE AND c.c = x.EAC_CLIENT_ID)
              AND (CASE x.EAC_TYPE WHEN 'TC' THEN ISNULL(@IsTravelArranger, 0) ELSE ISNULL(@IsApiUser, 0) END = 0
                   OR EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = x.EAC_CLIENT_ID));
            -- new: inserted with the corporate's current group
            INSERT dbo.T_M_EMP_ASSIGNED_CORPORATE (EAC_TENANT_ID, EAC_EMP_ID, EAC_TYPE, EAC_GROUP_ID, EAC_CLIENT_ID, EAC_CREATED_BY, EAC_CREATED_DATE)
            SELECT @TenantId, @RowEmpId, c.t, cl.CLI_CLIENT_GROUP_ID, c.c, @ByName, @Now2
            FROM @ac c JOIN dbo.T_M_CLIENT cl ON cl.CLI_TENANT_ID = @TenantId AND cl.CLI_ID = c.c
            WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_EMP_ASSIGNED_CORPORATE x
                              WHERE x.EAC_TENANT_ID = @TenantId AND x.EAC_EMP_ID = @RowEmpId AND x.EAC_TYPE = c.t AND x.EAC_CLIENT_ID = c.c AND x.EAC_IS_DELETED = 0);
        END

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

/* ===================================================================== dbo.P_EMP_V1_GET  (DEV modified 2026-12-21 16:49) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_GET
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @EmpRcode BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;

    DECLARE @ClientId VARCHAR(50), @Code VARCHAR(50), @Org VARCHAR(50), @Grade VARCHAR(50), @Cc VARCHAR(50), @Levels NVARCHAR(4000);
    SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_ID /* approver key APD_EMP_CODE */, @Org = e.EMP_ORG_UNIT_ID, @Grade = e.EMP_GRADE_ID, @Cc = e.EMP_DEFAULT_COST_CENTER_ID,
           @Levels = e.EMP_LEVEL_DETAILS
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
    IF @ClientId IS NULL SET @EmpRcode = -1;              -- not found or out of scope: every result set comes back empty

    DECLARE @Owner VARCHAR(50) = @Code;                   -- PDO_EMP_ID / FFN_EMP_ID = EMP_ID

    -- 1. employee
    SELECT e.EMP_RCODE, e.EMP_ID, e.EMP_CLIENT_ID, e.EMP_EMPLOYEE_CODE, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_PHONE_NO, e.EMP_ALT_EMAIL, e.EMP_OFFICE_PHONE_NO, e.EMP_ADDRESS_LINE, e.EMP_DATE_OF_BIRTH, e.EMP_NATIONALITY,
           e.EMP_LANGUAGE_ID, e.EMP_PASSENGER_TYPE, e.EMP_DATE_OF_JOINING, e.EMP_PAR,
           e.EMP_DOM_TITLE, e.EMP_DOM_FIRST_NAME, e.EMP_DOM_LAST_NAME, e.EMP_INTL_TITLE, e.EMP_INTL_FIRST_NAME, e.EMP_INTL_LAST_NAME,
           e.EMP_BOOK_TYPE, e.EMP_IS_TRAVEL_ARRANGER, e.EMP_IS_TRAVEL_APPROVER, e.EMP_IS_API_USER, e.EMP_LOGIN_STATUS,
           e.EMP_MEAL_PREFERENCE, e.EMP_WHEELCHAIR, e.EMP_SEAT_WINDOW_PRIORITY, e.EMP_SEAT_MIDDLE_PRIORITY, e.EMP_SEAT_AISLE_PRIORITY,
           e.EMP_ON_BEHALF_EMAIL, ISNULL(e.EMP_VERSION, 1) AS EMP_VERSION,
           e.EMP_ADDRESS_LANDMARK, e.EMP_ADDRESS_CITY, e.EMP_ADDRESS_STATE, e.EMP_ADDRESS_PIN, e.EMP_ADDRESS_COUNTRY, e.EMP_ADDRESS_TYPE,
           e.EMP_GENDER, e.EMP_EMERGENCY_NAME, e.EMP_EMERGENCY_RELATION, e.EMP_EMERGENCY_PHONE_NO,
           e.EMP_SCREEN_ROLE_ID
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
    WHERE d.PDO_TENANT_ID = @TenantId AND d.PDO_EMP_ID = @Owner AND d.PDO_IS_DELETED = 0
      AND d.PDO_DOCUMENT_TYPE IN ('P', 'V', 'C', 'A', 'N', 'E', 'D', 'K', 'T')
    ORDER BY d.PDO_IS_PRIMARY DESC, d.PDO_RCODE DESC;

    -- 4. frequent flyer numbers
    SELECT f.FFN_AIRLINE_ID, f.FFN_CODE
    FROM dbo.T_M_FFN f
    WHERE f.FFN_TENANT_ID = @TenantId AND f.FFN_CLIENT_ID = @ClientId AND f.FFN_EMP_ID = @Owner AND f.FFN_ACTIVE_STATUS = 1
    ORDER BY f.FFN_CREATED_DATE, f.FFN_AIRLINE_ID;

    -- 5. approvers
    SELECT a.APD_PRODUCT, ISNULL(a.APD_SERIAL, 1) AS APD_SERIAL, a.APD_APPROVER, ISNULL(a.APD_TYPE, 'APPROVAL') AS APD_TYPE,
           CASE WHEN a.APD_BEHALF_OF LIKE '%@%' THEN a.APD_BEHALF_OF END AS APD_BEHALF_OF, ISNULL(a.APD_POLICIES, 'ALL') AS APD_POLICIES, a.APD_BOOKING_TYPE
    FROM dbo.T_M_APPROVER_DETAILS a
    WHERE a.APD_TENANT_ID = @TenantId AND a.APD_CLIENT_ID = @ClientId AND a.APD_EMP_CODE = @Code AND a.APD_STATUS = 'A'
      AND ISNULL(a.APD_LEVELS, '') = ''   -- the employee's own approver details, every product (not a hierarchy mapping's copies)
    ORDER BY a.APD_PRODUCT, a.APD_SERIAL, a.APD_RCODE;

    -- 6. assigned corporates (with the group each was in when saved); EAC_TYPE 'TC' travel co-ordinator, 'API' API user
    SELECT x.EAC_CLIENT_ID, x.EAC_GROUP_ID, x.EAC_TYPE
    FROM dbo.T_M_EMP_ASSIGNED_CORPORATE x
    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_TENANT_ID = x.EAC_TENANT_ID AND e.EMP_ID = x.EAC_EMP_ID
    WHERE e.EMP_RCODE = @EmpRcode AND x.EAC_IS_DELETED = 0
    ORDER BY x.EAC_TYPE DESC, x.EAC_CLIENT_ID;
END
GO

/* ===================================================================== dbo.P_EMP_V1_SEARCH  (DEV modified 2026-12-18 15:43) */

-- ---------------------------------------------------------------- dbo.P_EMP_V1_SEARCH

/* ----------------------------------------------------------------------------------------------------- SEARCH (employee list) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_SEARCH
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @Term     VARCHAR(100) = NULL,     -- starts-with on email, code, first or last name, or "first last"
    @ClientId VARCHAR(15)  = NULL,
    @Offset   INT          = 0,
    @PageSize INT          = 20
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SET @Offset = CASE WHEN @Offset < 0 THEN 0 ELSE ISNULL(@Offset, 0) END;
    SET @PageSize = CASE WHEN @PageSize BETWEEN 1 AND 100 THEN @PageSize ELSE 20 END;

    DECLARE @t VARCHAR(120) = NULLIF(LTRIM(RTRIM(@Term)), '');
    DECLARE @sp INT = CHARINDEX(' ', ISNULL(@t, ''));
    DECLARE @p1 VARCHAR(120), @p2 VARCHAR(120);
    IF @sp > 0 SELECT @p1 = LEFT(@t, @sp - 1), @p2 = LTRIM(SUBSTRING(@t, @sp + 1, 120));
    -- escape LIKE wildcards so a term is always matched literally
    SET @t  = REPLACE(REPLACE(REPLACE(@t,  '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p1 = REPLACE(REPLACE(REPLACE(@p1, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p2 = REPLACE(REPLACE(REPLACE(@p2, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';

    SELECT e.EMP_RCODE, e.EMP_CLIENT_ID, c.CLI_LEGAL_NAME, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_EMPLOYEE_CODE, e.EMP_BOOK_TYPE, DATEADD(MINUTE, -330, e.EMP_CREATED_DATE) AS CreatedUtc,
           COUNT(*) OVER () AS Total
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = e.EMP_CLIENT_ID
    WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID)
      AND (@ClientId IS NULL OR e.EMP_CLIENT_ID = @ClientId)
      AND (@t IS NULL OR e.EMP_EMAIL LIKE @t OR e.EMP_EMPLOYEE_CODE LIKE @t OR e.EMP_FIRST_NAME LIKE @t OR e.EMP_LAST_NAME LIKE @t
           OR (@p1 IS NOT NULL AND e.EMP_FIRST_NAME LIKE @p1 AND e.EMP_LAST_NAME LIKE @p2))
    ORDER BY e.EMP_CREATED_DATE DESC, e.EMP_RCODE DESC
    OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY
    OPTION (RECOMPILE);
END
GO

/* ===================================================================== dbo.P_EMP_V1_DELETE  (DEV modified 2026-12-21 12:42) */

-- ---------------------------------------------------------------- dbo.P_EMP_V1_DELETE

/* ----------------------------------------------------------------------------------------------------- DELETE (soft) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_DELETE
    @TenantId CHAR(4),
    @UserId   VARCHAR(15),
    @ByName   VARCHAR(100),
    @EmpRcode BIGINT,
    @Result   INT OUTPUT                 -- 0 deleted, 1 not found / no access
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    DECLARE @Now  DATETIME     = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME);
    DECLARE @Now2 DATETIME2(7) = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time' AS DATETIME2(7));
    DECLARE @ClientId VARCHAR(50), @Code VARCHAR(50);    -- @Code = EMP_ID: key of approvers, documents and frequent flyers
    SET @Result = 1;

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpV1;
        SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_ID      -- approver key APD_EMP_CODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e WITH (UPDLOCK, HOLDLOCK)
        WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
        IF @ClientId IS NULL GOTO Undo;

        UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1
        SET EMP_IS_DELETED = 1, EMP_STATUS = 'D', EMP_LOGIN_STATUS = 'I', EMP_DELETED_BY = @ByName, EMP_DELETED_DATE = @Now,
            EMP_UPDATED_BY = @ByName, EMP_UPDATED_DATE = @Now, EMP_VERSION = ISNULL(EMP_VERSION, 1) + 1
        WHERE EMP_RCODE = @EmpRcode;

        UPDATE dbo.T_M_TRAVELLER_DOCUMENT SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = LEFT(@ByName, 15), PDO_UPDATED_DATE = @Now2
        WHERE PDO_TENANT_ID = @TenantId AND PDO_EMP_ID = @Code AND PDO_IS_DELETED = 0;
        UPDATE dbo.T_M_FFN SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_BY = @ByName, FFN_UPDATED_DATE = @Now
        WHERE FFN_TENANT_ID = @TenantId AND FFN_CLIENT_ID = @ClientId AND FFN_EMP_ID = @Code AND FFN_ACTIVE_STATUS = 1;
        UPDATE dbo.T_M_APPROVER_DETAILS SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        WHERE APD_TENANT_ID = @TenantId AND APD_CLIENT_ID = @ClientId AND APD_EMP_CODE = @Code AND APD_STATUS = 'A';
        UPDATE x SET EAC_IS_DELETED = 1, EAC_UPDATED_BY = @ByName, EAC_UPDATED_DATE = @Now2
        FROM dbo.T_M_EMP_ASSIGNED_CORPORATE x
        JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_TENANT_ID = x.EAC_TENANT_ID AND e.EMP_ID = x.EAC_EMP_ID
        WHERE e.EMP_RCODE = @EmpRcode AND x.EAC_IS_DELETED = 0;

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SET @Result = 0;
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

/* ===================================================================== dbo.P_EMP_V1_FIND_BY_EMAIL  (DEV modified 2026-12-18 15:43) */

-- ---------------------------------------------------------------- dbo.P_EMP_V1_FIND_BY_EMAIL

/* ----------------------------------------------------------------------------------------------------- DUPLICATE CHECKS */
-- Employee with this email (active rows). Details only when @UserId may see its corporate.
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_FIND_BY_EMAIL
    @TenantId     CHAR(4),
    @UserId       VARCHAR(15),
    @Email        VARCHAR(150),
    @ExcludeRcode BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;

    SELECT TOP (1) x.EMP_RCODE, x.EMP_CLIENT_ID, x.CanManage,
           CASE WHEN x.CanManage = 1 THEN c.CLI_LEGAL_NAME END AS CorporateName,
           CASE WHEN x.CanManage = 1 THEN x.EMP_TITLE END, CASE WHEN x.CanManage = 1 THEN x.EMP_FIRST_NAME END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_LAST_NAME END, CASE WHEN x.CanManage = 1 THEN x.EMP_DATE_OF_BIRTH END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_PASSENGER_TYPE END, CASE WHEN x.CanManage = 1 THEN x.EMP_LANGUAGE_ID END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_PHONE_NO END, CASE WHEN x.CanManage = 1 THEN x.EMP_ADDRESS_LINE END,
           CASE WHEN x.CanManage = 1 THEN x.EMP_EMPLOYEE_CODE END
    FROM (SELECT e.*, CAST(CASE WHEN EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID) THEN 1 ELSE 0 END AS BIT) AS CanManage
          FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
          WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0 AND e.EMP_EMAIL = @Email
            AND (@ExcludeRcode IS NULL OR e.EMP_RCODE <> @ExcludeRcode)) x
    LEFT JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = x.EMP_CLIENT_ID
    ORDER BY x.EMP_RCODE;
END
GO

/* ===================================================================== dbo.P_EMP_V1_FIND_SIMILAR  (DEV modified 2026-12-18 15:43) */

-- ---------------------------------------------------------------- dbo.P_EMP_V1_FIND_SIMILAR

-- Possible duplicates in a corporate: same last name and (same first name, or same date of birth and first initial).
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_FIND_SIMILAR
    @TenantId    CHAR(4),
    @UserId      VARCHAR(15),
    @ClientId    VARCHAR(15),
    @FirstName   VARCHAR(100),
    @LastName    VARCHAR(100),
    @DateOfBirth DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = @ClientId) RETURN;

    SELECT TOP (5) e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMPLOYEE_CODE, e.EMP_EMAIL, e.EMP_DATE_OF_BIRTH, e.EMP_CREATED_DATE
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0 AND e.EMP_CLIENT_ID = @ClientId AND e.EMP_LAST_NAME = @LastName
      AND (e.EMP_FIRST_NAME = @FirstName OR (@DateOfBirth IS NOT NULL AND e.EMP_DATE_OF_BIRTH = @DateOfBirth AND LEFT(e.EMP_FIRST_NAME, 1) = LEFT(@FirstName, 1)))
    ORDER BY CASE WHEN e.EMP_DATE_OF_BIRTH = @DateOfBirth THEN 0 ELSE 1 END, e.EMP_CREATED_DATE DESC;
END
GO

/* ===================================================================== dbo.P_EMP_V1_CODE_EXISTS  (DEV modified 2026-12-18 15:43) */

-- ---------------------------------------------------------------- dbo.P_EMP_V1_CODE_EXISTS

-- 1 when the employee code is already used in the corporate (active rows), else 0.
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_CODE_EXISTS
    @TenantId     CHAR(4),
    @ClientId     VARCHAR(15),
    @EmployeeCode VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_DETAILS_V1
                             WHERE EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0 AND EMP_CLIENT_ID = @ClientId AND EMP_EMPLOYEE_CODE = @EmployeeCode)
                THEN 1 ELSE 0 END;
END
GO

/* ===================================================================== dbo.P_FETCH_EMP_COORDINATOR_SCOPE  (DEV modified 2026-12-19 17:17) */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_COORDINATOR_SCOPE
    @TenantId CHAR(4),
    @UserId   VARCHAR(15)                     -- required: the list is always user-scoped
AS
BEGIN
    SET NOCOUNT ON;

    SELECT g.CGR_ID          AS GroupId,      -- NULL: corporate without a group
           g.CGR_NAME        AS GroupName,
           c.CLI_ID          AS CorporateId,
           c.CLI_LEGAL_NAME  AS CorporateName
    FROM dbo.T_M_CLIENT c WITH (NOLOCK)
    LEFT JOIN dbo.T_M_CLIENT_GROUP g WITH (NOLOCK)
           ON g.CGR_TENANT_ID = c.CLI_TENANT_ID AND g.CGR_ID = c.CLI_CLIENT_GROUP_ID
          AND g.CGR_IS_DELETED = 0 AND g.CGR_IS_ACTIVE = 'Y'
    WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID)
    ORDER BY CASE WHEN g.CGR_ID IS NULL THEN 1 ELSE 0 END, g.CGR_NAME, g.CGR_ID, c.CLI_LEGAL_NAME, c.CLI_ID
    OPTION (RECOMPILE);
END
GO

/* ===================================================================== dbo.P_FETCH_EMP_CORPORATES  (DEV modified 2026-12-18 15:43) */

-- ---------------------------------------------------------------- 5. procedures (as on TENANT_APP_DEV, 2026-12-18)
-- ---------------------------------------------------------------- dbo.P_FETCH_EMP_CORPORATES

/* ---------------------------------------------------------------- QUERY 1: corporate list
   Active, non-deleted clients of the tenant that @UserId may see (dbo.F_USER_VISIBLE_CLIENTS),
   searchable by name (contains) or code (starts with). Wildcards in @Q are escaped. */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_CORPORATES
    @TenantId   CHAR(4),
    @UserId     VARCHAR(15),                 -- required: the list is always user-scoped
    @Q          NVARCHAR(100) = NULL,
    @ClientType CHAR(1)       = NULL,        -- TODO confirm: is CLI_CLIENT_TYPE 'C' = corporate? (A, P and C exist)
    @Top        INT           = 50
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @Q = NULLIF(LTRIM(RTRIM(@Q)), N''), @Top = CASE WHEN @Top BETWEEN 1 AND 500 THEN @Top ELSE 50 END;
    DECLARE @p NVARCHAR(400) = REPLACE(REPLACE(REPLACE(@Q, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]');

    SELECT TOP (@Top)
           c.CLI_RCODE      AS CorporateRcode,
           c.CLI_ID         AS CorporateId,       -- the key everything else uses (LVP_CLIENT_ID, EMP_CLIENT_ID)
           c.CLI_LEGAL_NAME AS CorporateName
    FROM dbo.T_M_CLIENT c WITH (NOLOCK)
    WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
      AND (@ClientType IS NULL OR c.CLI_CLIENT_TYPE = @ClientType)
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID)
      AND (@p IS NULL OR c.CLI_LEGAL_NAME LIKE N'%' + @p + N'%' OR c.CLI_ID LIKE @p + N'%')
    ORDER BY c.CLI_LEGAL_NAME, c.CLI_RCODE
    OPTION (RECOMPILE);
END
GO

/* ===================================================================== dbo.P_FETCH_EMP_CORPORATE_LEVELS  (DEV modified 2026-12-19 15:48) */

-- ---------------------------------------------------------------- dbo.P_FETCH_EMP_CORPORATE_LEVELS

/* ---------------------------------------------------------------- QUERY 2: a corporate's hierarchies and their values
   @AsJson = 0: flat rows, one per value (ordered by level, then value).
   @AsJson = 1: one row, one column "Json":
     { "corporateId": "AA04C00002",
       "levels": [ { "levelMasterId": "AA04000003", "levelName": "...", "displayOrder": 1, "isCostCenter": false,
                     "values": [ { "id": "AA04000001", "code": "LV1", "name": "001" } ] } ] }
   A corporate the user may not see, or that is not live in the tenant, returns no levels. */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_CORPORATE_LEVELS
    @TenantId    CHAR(4),
    @UserId      VARCHAR(15),
    @ClientId    VARCHAR(15) = NULL,         -- CLI_ID, or
    @CorporateId INT         = NULL,         -- CLI_RCODE (same convention as usp_RP_DirHierarchy)
    @AsJson      BIT         = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@ClientId, '') = ''
        SELECT @ClientId = CLI_ID FROM dbo.T_M_CLIENT WITH (NOLOCK) WHERE CLI_RCODE = @CorporateId AND CLI_TENANT_ID = @TenantId;

    -- live client of this tenant, visible to this user; otherwise behave as "nothing mapped"
    IF NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT c WITH (NOLOCK)
                   WHERE c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = @ClientId AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
                     AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
        SET @ClientId = '?';

    DECLARE @v TABLE (MapId INT NOT NULL, MasterId VARCHAR(10) NOT NULL, LevelId VARCHAR(10) NOT NULL, LevelRcode INT NOT NULL,
                      Code VARCHAR(15) NOT NULL, Name NVARCHAR(200) NOT NULL, LevelNo INT NULL, IsCostCenter BIT NOT NULL);
    INSERT INTO @v
    SELECT p.LVP_RCODE, p.LVP_LEVEL_MASTER_ID, l.LVL_ID, l.LVL_RCODE, l.LVL_CODE,
           l.LVL_NAME, l.LVL_LEVEL_NO,                       -- value text = LVL_NAME, value code = LVL_CODE
           CASE p.LVP_IS_COST_CENTER WHEN 'Y' THEN 1 ELSE 0 END
    FROM dbo.F_RP_LEVEL_MAPPING_EFFECTIVE(@TenantId, @ClientId) p
    JOIN dbo.T_M_LEVEL l WITH (NOLOCK)        ON l.LVL_TENANT_ID = p.LVP_TENANT_ID AND l.LVL_ID = p.LVP_LEVEL_ID
                                             AND l.LVL_IS_ACTIVE = 'Y' AND l.LVL_IS_DELETED = 0
    JOIN dbo.T_M_HIERARCHY_MASTER m WITH (NOLOCK) ON m.HIR_TENANT_ID = p.LVP_TENANT_ID AND m.HIR_ID = p.LVP_LEVEL_MASTER_ID
                                             AND m.HIR_IS_ACTIVE = 'Y' AND m.HIR_IS_DELETED = 0
    WHERE p.LVP_TENANT_ID = @TenantId AND p.LVP_CLIENT_ID = @ClientId AND p.LVP_IS_ACTIVE = 'Y' AND p.LVP_IS_DELETED = 0;

    -- each hierarchy once; order = its values' LVL_LEVEL_NO when set, else the order it was first mapped (as usp_RP_DirHierarchy)
    DECLARE @m TABLE (MasterId VARCHAR(10) PRIMARY KEY, Name NVARCHAR(75) NOT NULL, DisplayOrder INT NOT NULL, IsCostCenter BIT NOT NULL);
    INSERT INTO @m
    SELECT x.MasterId, m.HIR_NAME, ISNULL(x.SetNo, ROW_NUMBER() OVER (ORDER BY x.FirstMap)), x.IsCostCenter
    FROM (SELECT MasterId, MIN(LevelNo) AS SetNo, MIN(MapId) AS FirstMap, CAST(MAX(CAST(IsCostCenter AS INT)) AS BIT) AS IsCostCenter
          FROM @v GROUP BY MasterId) x
    JOIN dbo.T_M_HIERARCHY_MASTER m WITH (NOLOCK) ON m.HIR_TENANT_ID = @TenantId AND m.HIR_ID = x.MasterId;

    IF @AsJson = 0
        SELECT @ClientId AS CorporateId, m.MasterId AS LevelMasterId, m.Name AS LevelName, m.DisplayOrder, m.IsCostCenter,
               v.LevelId AS ValueId, v.LevelRcode AS ValueRcode, v.Code AS ValueCode, v.Name AS ValueName
               -- TODO IsMandatory, ParentValueId: no such columns in T_M_LEVEL_MAPPING / T_M_LEVEL
        FROM @m m JOIN @v v ON v.MasterId = m.MasterId
        ORDER BY m.DisplayOrder, m.MasterId, v.Name, v.LevelId;
    ELSE
    BEGIN
        DECLARE @json NVARCHAR(MAX) = (
            SELECT CASE WHEN @ClientId = '?' THEN NULL ELSE @ClientId END AS corporateId,
                   JSON_QUERY(ISNULL((
                       SELECT m.MasterId AS levelMasterId, m.Name AS levelName, m.DisplayOrder AS displayOrder, m.IsCostCenter AS isCostCenter,
                              JSON_QUERY(ISNULL((SELECT v.LevelId AS id, v.Code AS code, v.Name AS name
                                                 FROM @v v WHERE v.MasterId = m.MasterId
                                                 ORDER BY v.Name, v.LevelId FOR JSON PATH), N'[]')) AS [values]
                       FROM @m m ORDER BY m.DisplayOrder, m.MasterId FOR JSON PATH), N'[]')) AS levels
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES);
        SELECT @json AS Json;   -- one value: no 2,033-character row splitting for the client to stitch together
    END
END
GO

/* ===================================================================== dbo.P_EMP_ROLE_LIST  (DEV modified 2026-12-21 11:59) */

/* ------------------------------------------------------------------ list */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_LIST
    @TenantId CHAR(4),
    @Term     NVARCHAR(100) = NULL,      -- part of the name or remarks
    @Status   CHAR(1)       = NULL       -- Y active, N inactive, NULL both
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    DECLARE @Like NVARCHAR(210) = CASE WHEN NULLIF(LTRIM(RTRIM(@Term)), N'') IS NULL THEN NULL
        ELSE N'%' + REPLACE(REPLACE(REPLACE(LTRIM(RTRIM(@Term)), N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%' END;

    SELECT r.ERO_ID, r.ERO_NAME, r.ERO_IS_ACTIVE, r.ERO_REMARKS,
           (SELECT COUNT(*) FROM dbo.T_M_EMP_ROLE_SCREEN x
            WHERE x.ERS_ROLE_ID = r.ERO_ID AND x.ERS_IS_DELETED = 0) AS Screens,
           (SELECT COUNT(*) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e WHERE e.EMP_SCREEN_ROLE_ID = r.ERO_ID AND e.EMP_TENANT_ID = r.ERO_TENANT_ID AND e.EMP_IS_DELETED = 0) AS Employees,
           ISNULL(r.ERO_UPDATED_BY, r.ERO_CREATED_BY) AS ChangedBy, ISNULL(r.ERO_UPDATED_DATE, r.ERO_CREATED_DATE) AS ChangedAt,
           r.ERO_VERSION
    FROM dbo.T_M_EMP_ROLE r
    WHERE r.ERO_TENANT_ID = @TenantId AND r.ERO_IS_DELETED = 0
      AND (@Status IS NULL OR r.ERO_IS_ACTIVE = @Status)
      AND (@Like IS NULL OR r.ERO_NAME LIKE @Like OR r.ERO_REMARKS LIKE @Like)
    ORDER BY r.ERO_NAME, r.ERO_RCODE;
END
GO

/* ===================================================================== dbo.P_EMP_ROLE_GET  (DEV modified 2026-12-21 11:59) */

/* ------------------------------------------------------------------ one role */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_GET
    @TenantId CHAR(4),
    @RoleId   VARCHAR(15)
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.T_M_EMP_ROLE WHERE ERO_ID = @RoleId AND ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0)
        SET @RoleId = NULL;                                  -- not found: both result sets come back empty

    SELECT r.ERO_ID, r.ERO_NAME, r.ERO_IS_ACTIVE, r.ERO_REMARKS, r.ERO_VERSION
    FROM dbo.T_M_EMP_ROLE r WHERE r.ERO_ID = @RoleId;

    SELECT x.ERS_SCREEN_ID, x.ERS_ACCESS
    FROM dbo.T_M_EMP_ROLE_SCREEN x
    WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_IS_DELETED = 0;
END
GO

/* ===================================================================== dbo.P_EMP_ROLE_SAVE  (DEV modified 2026-12-21 11:59) */

/* ------------------------------------------------------------------ create / update */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_SAVE
    @TenantId  CHAR(4),
    @ByName    VARCHAR(100),
    @RoleId    VARCHAR(15)   = NULL,     -- NULL = create
    @Name      NVARCHAR(100),
    @IsActive  CHAR(1)       = 'Y',
    @Remarks   NVARCHAR(500) = NULL,
    @Rights    NVARCHAR(MAX) = NULL,     -- every screen the role opens: [{"s":"EMP_CREATE","a":"F"}, ...]; the page sends F (on) only; screen IDs are checked by CK_ERS_SCREEN
    @Version   BINARY(8)     = NULL,     -- update: ERO_VERSION the form was loaded with (NULL = no check)
    @Result    INT           OUTPUT,     -- 0 saved, 1 not found, 2 changed by someone else, 3 name taken, 4 bad screen ID or access
    @NewRoleId VARCHAR(15)   OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @Result = NULL, @NewRoleId = NULL;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SET @Name = NULLIF(LTRIM(RTRIM(@Name)), N'');
    IF @Name IS NULL THROW 50210, 'Role name is required.', 1;
    IF @IsActive NOT IN ('Y', 'N') THROW 50211, 'Status must be Y or N.', 1;
    SET @Remarks = NULLIF(LTRIM(RTRIM(@Remarks)), N'');
    DECLARE @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time');

    DECLARE @r TABLE (s VARCHAR(30) PRIMARY KEY, a CHAR(1) NOT NULL);
    INSERT @r (s, a)
    SELECT j.s, MAX(j.a) FROM OPENJSON(ISNULL(@Rights, N'[]')) WITH (s VARCHAR(30) '$.s', a CHAR(1) '$.a') j
    WHERE NULLIF(j.s, '') IS NOT NULL GROUP BY j.s;
    IF EXISTS (SELECT 1 FROM @r WHERE a IS NULL OR a NOT IN ('V', 'F') OR s LIKE '%[^A-Z0-9_]%')   -- unknown IDs: CK_ERS_SCREEN refuses the insert
    BEGIN SET @Result = 4; RETURN; END

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint, never the caller's work
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpRole;
        IF EXISTS (SELECT 1 FROM dbo.T_M_EMP_ROLE WITH (UPDLOCK, HOLDLOCK)
                   WHERE ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0 AND ERO_NAME = @Name AND (@RoleId IS NULL OR ERO_ID <> @RoleId))
        BEGIN SET @Result = 3; GOTO Undo; END

        IF @RoleId IS NULL
        BEGIN
            INSERT dbo.T_M_EMP_ROLE (ERO_TENANT_ID, ERO_NAME, ERO_IS_ACTIVE, ERO_REMARKS, ERO_CREATED_BY, ERO_CREATED_DATE)
            VALUES (@TenantId, @Name, @IsActive, @Remarks, @ByName, @Now);
            SELECT @RoleId = ERO_ID FROM dbo.T_M_EMP_ROLE WHERE ERO_RCODE = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            DECLARE @Current BINARY(8);
            SELECT @Current = ERO_VERSION FROM dbo.T_M_EMP_ROLE WITH (UPDLOCK, HOLDLOCK)
            WHERE ERO_ID = @RoleId AND ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0;
            IF @Current IS NULL BEGIN SET @Result = 1; GOTO Undo; END
            IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END
            UPDATE dbo.T_M_EMP_ROLE                                  -- always touched, so the version moves when only the rights change
            SET ERO_NAME = @Name, ERO_IS_ACTIVE = @IsActive, ERO_REMARKS = @Remarks, ERO_UPDATED_BY = @ByName, ERO_UPDATED_DATE = @Now
            WHERE ERO_ID = @RoleId;
        END

        -- rights: screens switched Off soft-deleted, changed access updated, new screens inserted; unchanged rows not touched.
        UPDATE x SET ERS_IS_DELETED = 1, ERS_UPDATED_BY = @ByName, ERS_UPDATED_DATE = @Now
        FROM dbo.T_M_EMP_ROLE_SCREEN x
        WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_IS_DELETED = 0 AND NOT EXISTS (SELECT 1 FROM @r r WHERE r.s = x.ERS_SCREEN_ID);
        UPDATE x SET ERS_ACCESS = r.a, ERS_UPDATED_BY = @ByName, ERS_UPDATED_DATE = @Now
        FROM dbo.T_M_EMP_ROLE_SCREEN x JOIN @r r ON r.s = x.ERS_SCREEN_ID
        WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_IS_DELETED = 0 AND x.ERS_ACCESS <> r.a;
        INSERT dbo.T_M_EMP_ROLE_SCREEN (ERS_ROLE_ID, ERS_SCREEN_ID, ERS_ACCESS, ERS_CREATED_BY, ERS_CREATED_DATE)
        SELECT @RoleId, r.s, r.a, @ByName, @Now FROM @r r
        WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_EMP_ROLE_SCREEN x WHERE x.ERS_ROLE_ID = @RoleId AND x.ERS_SCREEN_ID = r.s AND x.ERS_IS_DELETED = 0);

        IF @OwnTran = 1 COMMIT TRANSACTION;
        SELECT @Result = 0, @NewRoleId = @RoleId;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRole;
        IF ERROR_NUMBER() = 547 AND ERROR_MESSAGE() LIKE '%CK_ERS_SCREEN%' BEGIN SET @Result = 4; RETURN; END;   -- a screen ID the database doesn't know
        THROW;
    END CATCH

Undo:   -- an expected outcome (name taken, conflict, not found): undo only this procedure's own work
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRole;
END
GO

/* ===================================================================== dbo.P_EMP_ROLE_DELETE  (DEV modified 2026-12-21 11:59) */

/* ------------------------------------------------------------------ delete (soft) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_ROLE_DELETE
    @TenantId CHAR(4),
    @ByName   VARCHAR(100),
    @RoleId   VARCHAR(15),
    @Version  BINARY(8) = NULL,
    @Result   INT OUTPUT,                -- 0 deleted, 1 not found, 2 changed by someone else, 6 still given to employees
    @InUse    INT OUTPUT                 -- result 6: how many employees have it
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @Result = 1, @InUse = 0;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    DECLARE @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time'), @Current BINARY(8);

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpRoleDel;
        SELECT @Current = ERO_VERSION FROM dbo.T_M_EMP_ROLE WITH (UPDLOCK, HOLDLOCK)
        WHERE ERO_ID = @RoleId AND ERO_TENANT_ID = @TenantId AND ERO_IS_DELETED = 0;
        IF @Current IS NULL GOTO Undo;
        IF @Version IS NOT NULL AND @Version <> @Current BEGIN SET @Result = 2; GOTO Undo; END
        SELECT @InUse = COUNT(*) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WITH (UPDLOCK, HOLDLOCK)
        WHERE EMP_SCREEN_ROLE_ID = @RoleId AND EMP_TENANT_ID = @TenantId AND EMP_IS_DELETED = 0;
        IF @InUse > 0 BEGIN SET @Result = 6; GOTO Undo; END

        UPDATE dbo.T_M_EMP_ROLE SET ERO_IS_DELETED = 1, ERO_DELETED_BY = @ByName, ERO_DELETED_DATE = @Now WHERE ERO_ID = @RoleId;
        UPDATE dbo.T_M_EMP_ROLE_SCREEN SET ERS_IS_DELETED = 1, ERS_UPDATED_BY = @ByName, ERS_UPDATED_DATE = @Now
        WHERE ERS_ROLE_ID = @RoleId AND ERS_IS_DELETED = 0;
        IF @OwnTran = 1 COMMIT TRANSACTION;
        SET @Result = 0;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRoleDel;
        THROW;
    END CATCH

Undo:
    IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    ELSE IF @OwnTran = 0 AND XACT_STATE() = 1 ROLLBACK TRANSACTION EmpRoleDel;
END
GO

/* ===================================================================== dbo.P_EBU_INVITATION_CLAIM  (DEV modified 2026-12-15 18:43) */

/* Mail worker claim. First: invitations left PROCESSING past their lease (the worker stopped while sending) become UNCERTAIN and
   are never sent again automatically. Then up to @TAKE due QUEUED invitations are leased for @LEASE_SECONDS (READPAST: two workers
   never take the same row). Returns what the e-mail needs; the corporate name comes from T_M_CLIENT. */
CREATE OR ALTER PROCEDURE dbo.P_EBU_INVITATION_CLAIM
    @TAKE int,
    @LEASE_SECONDS int
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE dbo.T_EBU_INVITATION SET INV_MAIL_STATUS = 'UNCERTAIN', INV_LOCKED_UNTIL = NULL, INV_UPDATED_BY = 'invitation-worker', INV_UPDATED_DATE = SYSUTCDATETIME(),
        INV_LAST_ERROR = N'Sending was interrupted; it is unknown whether the e-mail was sent. Check with the employee, then use Resend.'
    WHERE INV_MAIL_STATUS = 'PROCESSING' AND INV_LOCKED_UNTIL < SYSUTCDATETIME();

    DECLARE @claimed TABLE (INV_RCODE bigint PRIMARY KEY);
    ;WITH due AS (
        SELECT TOP (@TAKE) * FROM dbo.T_EBU_INVITATION WITH (ROWLOCK, UPDLOCK, READPAST)
        WHERE INV_MAIL_STATUS = 'QUEUED' AND INV_STATUS = 'PENDING' AND INV_NEXT_ATTEMPT_AT <= SYSUTCDATETIME()
        ORDER BY INV_NEXT_ATTEMPT_AT, INV_RCODE)
    UPDATE due SET INV_MAIL_STATUS = 'PROCESSING', INV_LOCKED_UNTIL = DATEADD(second, @LEASE_SECONDS, SYSUTCDATETIME()),
        INV_MAIL_ATTEMPTS = INV_MAIL_ATTEMPTS + 1
    OUTPUT inserted.INV_RCODE INTO @claimed;

    SELECT i.INV_RCODE, i.INV_ID, i.INV_TENANT_ID, i.INV_CLIENT_ID, i.INV_EMAIL, i.INV_MAIL_ATTEMPTS, c.CLI_LEGAL_NAME
    FROM @claimed k JOIN dbo.T_EBU_INVITATION i ON i.INV_RCODE = k.INV_RCODE
    LEFT JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = i.INV_TENANT_ID AND c.CLI_ID = i.INV_CLIENT_ID
    ORDER BY i.INV_RCODE;
END
GO

/* check: all 15 procedures present */
SELECT name, modify_date FROM sys.objects WHERE type = 'P' AND name IN ('P_EMP_V1_SAVE','P_EMP_V1_GET','P_EMP_V1_SEARCH','P_EMP_V1_DELETE','P_EMP_V1_FIND_BY_EMAIL','P_EMP_V1_FIND_SIMILAR','P_EMP_V1_CODE_EXISTS','P_FETCH_EMP_COORDINATOR_SCOPE','P_FETCH_EMP_CORPORATES','P_FETCH_EMP_CORPORATE_LEVELS','P_EMP_ROLE_LIST','P_EMP_ROLE_GET','P_EMP_ROLE_SAVE','P_EMP_ROLE_DELETE','P_EBU_INVITATION_CLAIM') ORDER BY name;
GO
