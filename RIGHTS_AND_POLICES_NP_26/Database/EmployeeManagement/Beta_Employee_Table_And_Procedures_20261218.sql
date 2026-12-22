/* ==========================================================================================================
   BETA, 2026-12-18: EMPLOYEE TABLE + EMPLOYEE PROCEDURES, latest, in one file. Run on the BETA database (SSMS, F5 once).
   Safe to run again. Back up the database first.

   PART 1  ALTER T_M_EMPLOYEE_DETAILS_V1 (no rebuild, nothing dropped):
             + EMP_DOM_TITLE / EMP_DOM_FIRST_NAME / EMP_DOM_LAST_NAME, EMP_INTL_TITLE / EMP_INTL_FIRST_NAME / EMP_INTL_LAST_NAME,
               EMP_ON_BEHALF_EMAIL, EMP_LEVEL_DETAILS (JSON), EMP_IS_API_USER (bit, default 0)
             book type T/D/C -> EB/TD/TC (data + check CK_EMP_V1_BOOK_TYPE)
           T_M_EMPLOYEE.EMP_BOOK_TYPE char(1) -> varchar(2), EB/TD/TC, default EB;  lookup EMPLOYEE_BOOK_TYPE -> EB/TD/TC
           (ALTER adds columns at the end of the table; the column ORDER differs from development, nothing else.)
   PART 2  employee-id sequence row (T_M_REFERENCE_SEQUENCE, entity E) for every tenant that has none
   PART 3  procedures, latest definitions (CREATE OR ALTER, permissions kept):
             P_EMP_V1_SAVE, P_EMP_V1_GET, P_EMP_V1_SEARCH, P_EMP_V1_DELETE, P_EMP_V1_CODE_EXISTS, P_EMP_V1_FIND_BY_EMAIL, P_EMP_V1_FIND_SIMILAR, P_FETCH_EMP_CORPORATES, P_FETCH_EMP_CORPORATE_LEVELS, P_FETCH_EMP_LEVEL_VALUES, P_FETCH_UPDATE_EMPLOYEES, P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS, P_EBU_EMPLOYEE_UPDATE_PROCESS, P_EBU_EMPLOYEE_STATUS_PROCESS, P_EBU_EMPLOYEE_TRANSFER_PROCESS
   Needs: T_M_EMPLOYEE_DETAILS_V1 must exist (if not: run Beta_Deploy_20261218.sql, which creates it).
   ========================================================================================================== */

-- ##### PART 1: tables
SET NOCOUNT ON; SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'U') IS NULL
BEGIN
    RAISERROR('T_M_EMPLOYEE_DETAILS_V1 does not exist on this database: run Beta_Deploy_20261218.sql (it creates it).', 16, 1);
    SET NOEXEC ON;
END
GO

/* ---------- 1. new columns ---------- */
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_TITLE')       IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_TITLE       VARCHAR(10)  NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_FIRST_NAME')  IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_FIRST_NAME  VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_DOM_LAST_NAME')   IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_DOM_LAST_NAME   VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_TITLE')      IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_TITLE      VARCHAR(10)  NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_FIRST_NAME') IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_FIRST_NAME VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_INTL_LAST_NAME')  IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_INTL_LAST_NAME  VARCHAR(100) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_ON_BEHALF_EMAIL') IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_ON_BEHALF_EMAIL VARCHAR(150) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_LEVEL_DETAILS')   IS NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_LEVEL_DETAILS   NVARCHAR(4000) NULL;
IF COL_LENGTH(N'dbo.T_M_EMPLOYEE_DETAILS_V1', 'EMP_IS_API_USER')     IS NULL
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 ADD EMP_IS_API_USER BIT NOT NULL CONSTRAINT DF_EMP_V1_IS_API_USER DEFAULT ((0));
GO
IF OBJECT_ID(N'dbo.CK_EMP_V1_LEVEL_DETAILS_JSON', N'C') IS NULL
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT CK_EMP_V1_LEVEL_DETAILS_JSON
        CHECK (EMP_LEVEL_DETAILS IS NULL OR ISJSON(EMP_LEVEL_DETAILS) = 1);
PRINT '1. T_M_EMPLOYEE_DETAILS_V1 columns: done';
GO

/* ---------- 2. book type codes T/D/C -> EB/TD/TC ---------- */
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @map TABLE (o VARCHAR(2) PRIMARY KEY, n VARCHAR(2));
    INSERT @map VALUES ('T', 'EB'), ('D', 'TD'), ('C', 'TC');

    -- lookup
    UPDATE l SET l.LKP_CODE = m.n
    FROM dbo.T_M_LOOKUP_CODES l JOIN @map m ON RTRIM(l.LKP_CODE) = m.o
    WHERE l.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE'
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES x WHERE x.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE' AND RTRIM(x.LKP_CODE) = m.n);
    PRINT CONCAT('2. lookup EMPLOYEE_BOOK_TYPE codes changed: ', @@ROWCOUNT);

    -- T_M_EMPLOYEE_DETAILS_V1: data and check
    IF OBJECT_ID(N'dbo.CK_EMP_V1_BOOK_TYPE', N'C') IS NOT NULL ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 DROP CONSTRAINT CK_EMP_V1_BOOK_TYPE;
    UPDATE e SET e.EMP_BOOK_TYPE = m.n FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e JOIN @map m ON UPPER(LTRIM(RTRIM(e.EMP_BOOK_TYPE))) = m.o;
    PRINT CONCAT('2. T_M_EMPLOYEE_DETAILS_V1 book types changed: ', @@ROWCOUNT);
    ALTER TABLE dbo.T_M_EMPLOYEE_DETAILS_V1 WITH CHECK ADD CONSTRAINT CK_EMP_V1_BOOK_TYPE
        CHECK (EMP_BOOK_TYPE IS NULL OR EMP_BOOK_TYPE IN ('', 'EB', 'TD', 'TC'));

    -- T_M_EMPLOYEE (sign-in reads EMP_BOOK_TYPE): two letters, data, default EB
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_BOOK_TYPE') IS NOT NULL
    BEGIN
        DECLARE @df SYSNAME = (SELECT d.name FROM sys.default_constraints d JOIN sys.columns c ON c.object_id = d.parent_object_id AND c.column_id = d.parent_column_id
                               WHERE d.parent_object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND c.name = 'EMP_BOOK_TYPE');
        DECLARE @nullable BIT = (SELECT is_nullable FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND name = 'EMP_BOOK_TYPE');
        IF @df IS NOT NULL EXEC (N'ALTER TABLE dbo.T_M_EMPLOYEE DROP CONSTRAINT ' + @df);
        IF COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_BOOK_TYPE') < 2 OR TYPE_NAME((SELECT user_type_id FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE') AND name = 'EMP_BOOK_TYPE')) = 'char'
        BEGIN
            DECLARE @alter NVARCHAR(200) = N'ALTER TABLE dbo.T_M_EMPLOYEE ALTER COLUMN EMP_BOOK_TYPE VARCHAR(2) ' + CASE WHEN @nullable = 1 THEN N'NULL' ELSE N'NOT NULL' END;
            EXEC (@alter);
        END
        EXEC (N'UPDATE dbo.T_M_EMPLOYEE SET EMP_BOOK_TYPE = CASE UPPER(LTRIM(RTRIM(EMP_BOOK_TYPE))) WHEN ''T'' THEN ''EB'' WHEN ''D'' THEN ''TD'' WHEN ''C'' THEN ''TC'' END
               WHERE UPPER(LTRIM(RTRIM(EMP_BOOK_TYPE))) IN (''T'', ''D'', ''C'');');
        EXEC (N'ALTER TABLE dbo.T_M_EMPLOYEE ADD CONSTRAINT ' + N'DF_EMP_BOOK_TYPE' + N' DEFAULT (''EB'') FOR EMP_BOOK_TYPE;');
        PRINT '2. T_M_EMPLOYEE.EMP_BOOK_TYPE is varchar(2), codes EB/TD/TC, default EB';
    END

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH
GO

/* ---------- 3. result ---------- */
SELECT c.column_id, c.name, TYPE_NAME(c.user_type_id) AS type, c.max_length, c.is_nullable
FROM sys.columns c
WHERE c.object_id = OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1')
  AND c.name IN ('EMP_BOOK_TYPE', 'EMP_DOM_TITLE', 'EMP_DOM_FIRST_NAME', 'EMP_DOM_LAST_NAME', 'EMP_INTL_TITLE', 'EMP_INTL_FIRST_NAME',
                 'EMP_INTL_LAST_NAME', 'EMP_IS_TRAVEL_APPROVER', 'EMP_IS_API_USER', 'EMP_ON_BEHALF_EMAIL', 'EMP_LEVEL_DETAILS')
ORDER BY c.column_id;
SELECT ISNULL(EMP_BOOK_TYPE, '(none)') AS book_type, COUNT(*) AS employees FROM dbo.T_M_EMPLOYEE_DETAILS_V1 GROUP BY EMP_BOOK_TYPE;
GO

-- ##### PART 2: employee-id sequence

/* ==========================================================================================================
   Employee ids (P_EMP_V1_SAVE -> P_UPDATE_NEXT_REFERENCE_CODE, entity E): every tenant needs one row in
   T_M_REFERENCE_SEQUENCE, or a new employee fails with "Reference sequence not configured for this tenant/entity"
   (the app shows: We could not save the profile). Adds the missing rows: prefix <tenant>E, 6 digits, counting on
   from the tenant's highest employee id already used (T_M_EMPLOYEE_DETAILS_V1 and T_M_EMPLOYEE). Existing rows are
   not touched. Safe to run again.
   ========================================================================================================== */
SET NOCOUNT ON; SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.T_M_REFERENCE_SEQUENCE', N'U') IS NULL
    RAISERROR('T_M_REFERENCE_SEQUENCE is missing on this database: employee ids cannot be made.', 16, 1);
ELSE
BEGIN
    DECLARE @t TABLE (tenant CHAR(4) PRIMARY KEY);
    -- the tenants this database knows: those with any reference sequence, and those with corporates
    INSERT @t SELECT DISTINCT RSQ_TENANT_ID FROM dbo.T_M_REFERENCE_SEQUENCE WHERE RSQ_TENANT_ID LIKE 'AA[0-9][0-9]';
    IF OBJECT_ID(N'dbo.T_M_CLIENT', N'U') IS NOT NULL
        INSERT @t SELECT DISTINCT CLI_TENANT_ID FROM dbo.T_M_CLIENT c
        WHERE CLI_TENANT_ID LIKE 'AA[0-9][0-9]' AND NOT EXISTS (SELECT 1 FROM @t x WHERE x.tenant = c.CLI_TENANT_ID);

    DECLARE @used TABLE (tenant CHAR(4), n INT);
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE_DETAILS_V1', N'U') IS NOT NULL
        INSERT @used EXEC (N'SELECT EMP_TENANT_ID, TRY_CAST(SUBSTRING(EMP_ID, 6, 10) AS INT) FROM dbo.T_M_EMPLOYEE_DETAILS_V1 WHERE EMP_ID LIKE ''AA[0-9][0-9]E%''');
    IF OBJECT_ID(N'dbo.T_M_EMPLOYEE', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.T_M_EMPLOYEE', 'EMP_ID') IS NOT NULL
        INSERT @used EXEC (N'SELECT LEFT(EMP_ID, 4), TRY_CAST(SUBSTRING(EMP_ID, 6, 10) AS INT) FROM dbo.T_M_EMPLOYEE WHERE EMP_ID LIKE ''AA[0-9][0-9]E%''');

    INSERT INTO dbo.T_M_REFERENCE_SEQUENCE (RSQ_TENANT_ID, RSQ_ENTITY_TYPE, RSQ_PREFIX, RSQ_CURRENT_VALUE, RSQ_WIDTH, RSQ_CREATED_BY)
    SELECT t.tenant, 'E', t.tenant + 'E', ISNULL((SELECT MAX(u.n) FROM @used u WHERE u.tenant = t.tenant), 0), 6, 'deploy'
    FROM @t t
    WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_REFERENCE_SEQUENCE r WHERE r.RSQ_TENANT_ID = t.tenant AND r.RSQ_ENTITY_TYPE = 'E');
    PRINT CONCAT('S. employee id sequences added: ', @@ROWCOUNT);

    -- a row that exists but is behind the ids already used would hand out a taken id: move it forward
    UPDATE r SET RSQ_CURRENT_VALUE = m.n
    FROM dbo.T_M_REFERENCE_SEQUENCE r
    JOIN (SELECT tenant, MAX(n) n FROM @used GROUP BY tenant) m ON m.tenant = r.RSQ_TENANT_ID
    WHERE r.RSQ_ENTITY_TYPE = 'E' AND r.RSQ_CURRENT_VALUE < m.n;
    PRINT CONCAT('S. employee id sequences moved forward: ', @@ROWCOUNT);
END
GO

-- ##### PART 3: procedures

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
PRINT '3. dbo.P_EMP_V1_SAVE installed';
GO

-- ---------- dbo.P_EMP_V1_GET
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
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
PRINT '3. dbo.P_EMP_V1_GET installed';
GO

-- ---------- dbo.P_EMP_V1_SEARCH
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
PRINT '3. dbo.P_EMP_V1_SEARCH installed';
GO

-- ---------- dbo.P_EMP_V1_DELETE
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
    DECLARE @Owner VARCHAR(10) = CAST(@EmpRcode AS VARCHAR(10)), @ClientId VARCHAR(50), @Code VARCHAR(50);
    SET @Result = 1;

    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;   -- inside a caller's transaction: a savepoint
    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION EmpV1;
        SELECT @ClientId = e.EMP_CLIENT_ID, @Code = e.EMP_EMPLOYEE_CODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e WITH (UPDLOCK, HOLDLOCK)
        WHERE e.EMP_RCODE = @EmpRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID);
        IF @ClientId IS NULL GOTO Undo;

        UPDATE dbo.T_M_EMPLOYEE_DETAILS_V1
        SET EMP_IS_DELETED = 1, EMP_STATUS = 'D', EMP_LOGIN_STATUS = 'I', EMP_DELETED_BY = @ByName, EMP_DELETED_DATE = @Now,
            EMP_UPDATED_BY = @ByName, EMP_UPDATED_DATE = @Now, EMP_VERSION = ISNULL(EMP_VERSION, 1) + 1
        WHERE EMP_RCODE = @EmpRcode;

        UPDATE dbo.T_M_TRAVELLER_DOCUMENT SET PDO_IS_DELETED = 1, PDO_UPDATED_BY = LEFT(@ByName, 15), PDO_UPDATED_DATE = @Now2
        WHERE PDO_TENANT_ID = @TenantId AND PDO_TRAVELLER_ID = @Owner AND PDO_IS_DELETED = 0;
        UPDATE dbo.T_M_FFN SET FFN_ACTIVE_STATUS = 0, FFN_UPDATED_BY = @ByName, FFN_UPDATED_DATE = @Now
        WHERE FFN_TENANT_ID = @TenantId AND FFN_COMPANY_CODE = @ClientId AND FFN_USD_CODE = @Owner AND FFN_ACTIVE_STATUS = 1;
        UPDATE dbo.T_M_APPROVER_DETAILS SET APD_STATUS = 'I', APD_UPDATED_BY = @ByName, APD_UPDATED_DATE = @Now
        WHERE APD_TENANT_ID = @TenantId AND APD_CLIENT_ID = @ClientId AND APD_EMP_CODE = @Code AND APD_STATUS = 'A';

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
PRINT '3. dbo.P_EMP_V1_DELETE installed';
GO

-- ---------- dbo.P_EMP_V1_CODE_EXISTS
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
PRINT '3. dbo.P_EMP_V1_CODE_EXISTS installed';
GO

-- ---------- dbo.P_EMP_V1_FIND_BY_EMAIL
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
PRINT '3. dbo.P_EMP_V1_FIND_BY_EMAIL installed';
GO

-- ---------- dbo.P_EMP_V1_FIND_SIMILAR
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
PRINT '3. dbo.P_EMP_V1_FIND_SIMILAR installed';
GO

-- ---------- dbo.P_FETCH_EMP_CORPORATES
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
PRINT '3. dbo.P_FETCH_EMP_CORPORATES installed';
GO

-- ---------- dbo.P_FETCH_EMP_CORPORATE_LEVELS
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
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
    FROM dbo.T_M_LEVEL_MAPPING p WITH (NOLOCK)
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
PRINT '3. dbo.P_FETCH_EMP_CORPORATE_LEVELS installed';
GO

-- ---------- dbo.P_FETCH_EMP_LEVEL_VALUES
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
/* ---------------------------------------------------------------- QUERY 3: one hierarchy's values (next dropdown)
   Values of @LevelMasterId mapped to the corporate, optionally filtered by @Q.
   TODO cascading: T_M_LEVEL has no parent column, so @ParentId cannot be honoured and is rejected
   instead of silently ignored. Once a parent column is confirmed (e.g. LVL_PARENT_ID), add:
       AND (@ParentId IS NULL OR l.<parent column> = @ParentId)                                    */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_EMP_LEVEL_VALUES
    @TenantId      CHAR(4),
    @UserId        VARCHAR(15),
    @ClientId      VARCHAR(15),
    @LevelMasterId VARCHAR(10),
    @ParentId      VARCHAR(10)   = NULL,
    @Q             NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @ParentId IS NOT NULL
        THROW 50010, 'Cascading level values are not supported: T_M_LEVEL has no parent column.', 1;
    SET @Q = NULLIF(LTRIM(RTRIM(@Q)), N'');
    DECLARE @p NVARCHAR(400) = REPLACE(REPLACE(REPLACE(@Q, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]');

    SELECT l.LVL_ID AS ValueId, l.LVL_RCODE AS ValueRcode, l.LVL_CODE AS ValueCode,
           l.LVL_NAME AS ValueName
    FROM dbo.T_M_LEVEL_MAPPING p WITH (NOLOCK)
    JOIN dbo.T_M_LEVEL l WITH (NOLOCK) ON l.LVL_TENANT_ID = p.LVP_TENANT_ID AND l.LVL_ID = p.LVP_LEVEL_ID
                                      AND l.LVL_IS_ACTIVE = 'Y' AND l.LVL_IS_DELETED = 0
    JOIN dbo.T_M_HIERARCHY_MASTER m WITH (NOLOCK) ON m.HIR_TENANT_ID = p.LVP_TENANT_ID AND m.HIR_ID = p.LVP_LEVEL_MASTER_ID
                                             AND m.HIR_IS_ACTIVE = 'Y' AND m.HIR_IS_DELETED = 0
    JOIN dbo.T_M_CLIENT c WITH (NOLOCK)       ON c.CLI_TENANT_ID = p.LVP_TENANT_ID AND c.CLI_ID = p.LVP_CLIENT_ID
                                             AND c.CLI_STATUS = 'A' AND c.CLI_IS_DELETED = 0
    WHERE p.LVP_TENANT_ID = @TenantId AND p.LVP_CLIENT_ID = @ClientId AND p.LVP_LEVEL_MASTER_ID = @LevelMasterId
      AND p.LVP_IS_ACTIVE = 'Y' AND p.LVP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID)
      AND (@p IS NULL OR l.LVL_NAME LIKE N'%' + @p + N'%' OR l.LVL_CODE LIKE @p + N'%')
    ORDER BY ValueName, l.LVL_ID;
END
GO
PRINT '3. dbo.P_FETCH_EMP_LEVEL_VALUES installed';
GO

-- ---------- dbo.P_FETCH_UPDATE_EMPLOYEES
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;
GO
/* ---------- SQL_STORED_PROCEDURE: [dbo].[P_FETCH_UPDATE_EMPLOYEES] ---------- */
CREATE OR ALTER PROCEDURE dbo.P_FETCH_UPDATE_EMPLOYEES
    @ACTION                         VARCHAR(20),             -- FETCH / INSERT / UPDATE / DELETE (soft) / FORM_OPTIONS
    @EMP_TENANT_ID                  CHAR(4)        = NULL,   -- the caller's tenant (token); required (FETCH without it returns nothing)
    @EMP_ID                         VARCHAR(15)    = NULL,   -- the employee code. FETCH: one employee; UPDATE / DELETE: required
    @EMP_CLIENT_ID                  VARCHAR(15)    = NULL,   -- corporate / SME client; INSERT only (never changes). FETCH list and FORM_OPTIONS: filter
    @EMP_USERNAME                   VARCHAR(100)   = NULL,   -- INSERT only (never changes); unique in the tenant across users and employees
    @EMP_MFA_OVERRIDE               CHAR(1)        = NULL,   -- lookup MFA_MODE (NULL = the tenant's rule)
    @EMP_TITLE                      NVARCHAR(10)   = NULL,
    @EMP_FIRST_NAME                 NVARCHAR(100)  = NULL,
    @EMP_MIDDLE_NAME                NVARCHAR(100)  = NULL,
    @EMP_LAST_NAME                  NVARCHAR(100)  = NULL,
    @EMP_EMAIL                      VARCHAR(150)   = NULL,   -- unique among the client's employees
    @EMP_PHONE_NO                   VARCHAR(20)    = NULL,
    @EMP_LANGUAGE_ID                CHAR(2)        = NULL,
    @EMP_EMPLOYEE_CODE              VARCHAR(30)    = NULL,   -- optional: the client's own staff number; unique within the client when given
    @EMP_ORG_UNIT_ID                VARCHAR(10)    = NULL,   -- optional: → T_M_ORG_UNIT.OUN_ID of the same client. FETCH list: filter
    @EMP_GRADE_ID                   VARCHAR(10)    = NULL,   -- optional: → T_M_EMPLOYEE_GRADE.EGR_ID of the same client
    @EMP_MANAGER_EMPLOYEE_ID        VARCHAR(15)    = NULL,   -- → T_M_EMPLOYEE.EMP_ID of the same client
    @EMP_DEFAULT_COST_CENTER_ID     VARCHAR(10)    = NULL,   -- → T_M_COST_CENTER.CCE_ID of the same client
    @EMP_IS_TRAVEL_ARRANGER         BIT            = NULL,   -- INSERT: NULL = 0; UPDATE: NULL = keep
    @EMP_IS_VIP                     BIT            = NULL,   -- INSERT: NULL = 0; UPDATE: NULL = keep
    @EMP_BOOK_TYPE                  VARCHAR(2)     = NULL,   -- lookup EMPLOYEE_BOOK_TYPE (EB self, TC coordinator, TD travel desk); INSERT: NULL = EB; UPDATE: NULL = keep
    @EMP_ALLOW_LOGIN                BIT            = NULL,   -- v140d: 0 = sign-in disabled (login status D), 1 = allowed (a disabled employee goes back to INVITED); NULL = keep (INSERT: allowed)
    @EMP_STATUS                     CHAR(1)        = NULL,   -- lookup EMPLOYEE_STATUS; INSERT: NULL = A; UPDATE: NULL = keep. FETCH list: filter
    @EMP_LOGIN_STATUS               CHAR(1)        = NULL,   -- lookup LOGIN_STATUS; FETCH list filter only (INSERT always I, UPDATE keeps it)
    @EMP_REMARKS                    VARCHAR(500)   = NULL,
    @PRODUCT_IDS                    VARCHAR(100)   = NULL,   -- v140m: the products the employee may work in: product codes joined by comma (AIR,HTL,TRN), each active for the tenant. INSERT: required (at least one). UPDATE: NULL = keep, a list = replace
    @PASSWORD_HASH                  VARCHAR(500)   = NULL,   -- v140n: INSERT / RESEND_INVITE: pbkdf2 hash of the temporary password made by the API (never the password)
    @USER_IP                        VARCHAR(50)    = NULL,   -- v140d: the caller's IP address, written into the change alert
    @EMP_VERSION                    BINARY(8)      = NULL,   -- UPDATE / DELETE: the row version read by FETCH; another change since = RESULT_CODE C (NULL = no check)
    @SEARCH                         NVARCHAR(150)  = NULL,   -- FETCH list: part of code, username, name, email or employee code
    @PAGE_NUMBER                    INT            = NULL,   -- FETCH paging: 1-based page, rows per page (NULL / 0 = all rows)
    @PAGE_SIZE                      INT            = NULL,
    @ActionBy                       VARCHAR(15)              -- the signed-in tenant user (USR_ID, the token subject); written to the *_BY columns
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    /* Corporate employees (T_M_EMPLOYEE: the travellers of a corporate / SME client), one procedure per flag like P_FETCH_UPDATE_USERS.
       Called by OTA.AppService api/user/employees/manage. v140n: INSERT stores the hash of a temporary password the API made (T_M_USER_CREDENTIAL.UCR_EMPLOYEE_ID, changed date 1900-01-01 and
       EMP_MUST_CHANGE_PASSWORD = 1, so the first sign-in goes to the new-password step); RESEND_INVITE sets a new one while the employee has not set their own. Tables: T_M_EMPLOYEE, T_M_TENANT, T_M_CLIENT, T_M_ORG_UNIT, T_M_EMPLOYEE_GRADE, T_M_COST_CENTER, T_M_USERS,
       T_M_LOOKUP_CODES, T_M_LANGUAGE_MASTER, T_M_REFERENCE_SEQUENCE (via P_UPDATE_NEXT_REFERENCE_CODE, entity E).
       FETCH → result 1: employees (one when @EMP_ID is given); result 2: paging row.
       FORM_OPTIONS → result 1: active EMPLOYEE_STATUS, LOGIN_STATUS and MFA_MODE codes; result 2: options (OPTION_TYPE CLIENT = corporate /
       SME clients not closed, LANGUAGE = active languages; with @EMP_CLIENT_ID also ORG_UNIT, GRADE, COST_CENTER (active) and MANAGER =
       that client's employees not exited).
       INSERT / UPDATE / DELETE → one row: RESULT_CODE (S, V, D, N, C), MESSAGE, FIELD, then the employee.
       Rules: employee code, org unit, grade, cost center and manager are optional; when given, of the employee's own client (a new or changed one active); manager never the
       employee or someone under them; username unique in the tenant across users and employees; email and employee code unique in the
       client; delete refused while other employees report to this one. A change of status, MFA or sign-in permission ends the employee's tokens (new stamp).
       v140d: book type (T_M_EMPLOYEE.EMP_BOOK_TYPE, lookup EMPLOYEE_BOOK_TYPE; FORM_OPTIONS lists it), sign-in permission (@EMP_ALLOW_LOGIN: 0 sets login
       status D, 1 takes a disabled employee back to I; FETCH returns ALLOW_LOGIN), and every save and delete runs in a transaction and sends the
       EMPLOYEE_SAVED change alert (P_INSERT_SCREEN_ALERT). */
    DECLARE @f VARCHAR(20) = UPPER(LTRIM(RTRIM(@ACTION)));
    DECLARE @Now DATETIME2(7);
    DECLARE @ResultCode CHAR(1) = NULL, @Message NVARCHAR(400) = NULL, @Field VARCHAR(60) = NULL, @ResultId VARCHAR(15) = NULL;
    DECLARE @AlertBefore NVARCHAR(MAX), @AlertAfter NVARCHAR(MAX);
    SET @EMP_TENANT_ID = UPPER(NULLIF(LTRIM(RTRIM(@EMP_TENANT_ID)), ''));
    SET @EMP_CLIENT_ID = NULLIF(LTRIM(RTRIM(@EMP_CLIENT_ID)), '');

    /* ======================= FORM_OPTIONS ======================= */
    IF @f = 'FORM_OPTIONS'
    BEGIN
        SELECT LKP_CATEGORY, LKP_CODE, LKP_LABEL, LKP_DESCRIPTION, LKP_SORT_ORDER
        FROM dbo.T_M_LOOKUP_CODES WITH (NOLOCK)
        WHERE LKP_CATEGORY IN ('EMPLOYEE_STATUS', 'LOGIN_STATUS', 'MFA_MODE', 'EMPLOYEE_BOOK_TYPE') AND LKP_IS_ACTIVE = 'Y' AND LKP_IS_DELETED = 0
        ORDER BY LKP_CATEGORY, LKP_SORT_ORDER, LKP_CODE;

        -- The client's own lists only when the client is in the tenant (never another tenant's rows).
        DECLARE @OptClient VARCHAR(15) = (SELECT TOP (1) CLI_ID FROM dbo.T_M_CLIENT WITH (NOLOCK)
                                          WHERE CLI_ID = @EMP_CLIENT_ID AND CLI_TENANT_ID = @EMP_TENANT_ID AND CLI_IS_DELETED = 0);
        SELECT O.OPTION_TYPE, O.OPTION_ID, O.OPTION_NAME, O.OPTION_CODE, O.PARENT_ID, O.OPTION_STATUS
        FROM (SELECT 'CLIENT' AS OPTION_TYPE, C.CLI_ID AS OPTION_ID, CAST(C.CLI_LEGAL_NAME AS NVARCHAR(250)) AS OPTION_NAME, CAST(C.CLI_CLIENT_TYPE AS VARCHAR(30)) AS OPTION_CODE,
                     C.CLI_PRIMARY_BRANCH_ID AS PARENT_ID, CAST(C.CLI_STATUS AS VARCHAR(5)) AS OPTION_STATUS
              FROM dbo.T_M_CLIENT C WITH (NOLOCK)
              WHERE C.CLI_TENANT_ID = @EMP_TENANT_ID AND C.CLI_IS_DELETED = 0 AND C.CLI_CLIENT_TYPE IN ('C', 'S') AND C.CLI_STATUS <> 'C'
              UNION ALL
              SELECT 'LANGUAGE', L.LNG_ID, CAST(L.LNG_NATIVE_NAME AS NVARCHAR(250)), CAST(L.LNG_ID AS VARCHAR(30)), NULL, CAST(L.LNG_IS_ACTIVE AS VARCHAR(5))
              FROM dbo.T_M_LANGUAGE_MASTER L WITH (NOLOCK)
              WHERE @EMP_TENANT_ID IS NOT NULL AND L.LNG_IS_DELETED = 0 AND L.LNG_IS_ACTIVE = 'Y'
              UNION ALL
              SELECT 'ORG_UNIT', U.OUN_ID, CAST(U.OUN_NAME AS NVARCHAR(250)), CAST(U.OUN_CODE AS VARCHAR(30)), CAST(U.OUN_PARENT_ORG_UNIT_ID AS VARCHAR(15)), CAST(U.OUN_IS_ACTIVE AS VARCHAR(5))
              FROM dbo.T_M_ORG_UNIT U WITH (NOLOCK)
              WHERE U.OUN_CLIENT_ID = @OptClient AND U.OUN_IS_DELETED = 0 AND U.OUN_IS_ACTIVE = 'Y'
              UNION ALL
              SELECT 'GRADE', G.EGR_ID, CAST(G.EGR_NAME AS NVARCHAR(250)), CAST(G.EGR_CODE AS VARCHAR(30)), NULL, CAST(G.EGR_IS_ACTIVE AS VARCHAR(5))
              FROM dbo.T_M_EMPLOYEE_GRADE G WITH (NOLOCK)
              WHERE G.EGR_CLIENT_ID = @OptClient AND G.EGR_IS_DELETED = 0 AND G.EGR_IS_ACTIVE = 'Y'
              UNION ALL
              SELECT 'COST_CENTER', K.CCE_ID, CAST(K.CCE_NAME AS NVARCHAR(250)), CAST(K.CCE_CODE AS VARCHAR(30)), CAST(K.CCE_ORG_UNIT_ID AS VARCHAR(15)), CAST(K.CCE_IS_ACTIVE AS VARCHAR(5))
              FROM dbo.T_M_COST_CENTER K WITH (NOLOCK)
              WHERE K.CCE_CLIENT_ID = @OptClient AND K.CCE_IS_DELETED = 0 AND K.CCE_IS_ACTIVE = 'Y'
              UNION ALL
              SELECT 'MANAGER', E.EMP_ID, CAST(E.EMP_FIRST_NAME + N' ' + E.EMP_LAST_NAME AS NVARCHAR(250)), CAST(E.EMP_EMPLOYEE_CODE AS VARCHAR(30)), CAST(E.EMP_ORG_UNIT_ID AS VARCHAR(15)), CAST(E.EMP_STATUS AS VARCHAR(5))
              FROM dbo.T_M_EMPLOYEE E WITH (NOLOCK)
              WHERE E.EMP_CLIENT_ID = @OptClient AND E.EMP_IS_DELETED = 0 AND E.EMP_STATUS <> 'E') O
        ORDER BY O.OPTION_TYPE, O.OPTION_NAME, O.OPTION_ID;
        RETURN;
    END;

    IF @f NOT IN ('FETCH', 'INSERT', 'UPDATE', 'DELETE', 'RESEND_INVITE')
    BEGIN
        SELECT 'V' AS RESULT_CODE, 'This request type is not supported.' AS MESSAGE, 'action' AS FIELD, CAST(NULL AS VARCHAR(15)) AS EMP_ID;
        RETURN;
    END;

    SET @EMP_ID = NULLIF(LTRIM(RTRIM(@EMP_ID)), '');
    SET @EMP_ORG_UNIT_ID = NULLIF(LTRIM(RTRIM(@EMP_ORG_UNIT_ID)), '');
    SET @EMP_STATUS = UPPER(NULLIF(LTRIM(RTRIM(@EMP_STATUS)), ''));
    SET @EMP_LOGIN_STATUS = UPPER(NULLIF(LTRIM(RTRIM(@EMP_LOGIN_STATUS)), ''));
    IF @f = 'FETCH' GOTO RESULT;

    /* ======================= checks shared by INSERT / UPDATE / DELETE ======================= */
    SET @EMP_USERNAME = LOWER(NULLIF(LTRIM(RTRIM(@EMP_USERNAME)), ''));
    SET @EMP_MFA_OVERRIDE = UPPER(NULLIF(LTRIM(RTRIM(@EMP_MFA_OVERRIDE)), ''));
    SET @EMP_TITLE = NULLIF(LTRIM(RTRIM(@EMP_TITLE)), N'');
    SET @EMP_FIRST_NAME = NULLIF(LTRIM(RTRIM(@EMP_FIRST_NAME)), N'');
    SET @EMP_MIDDLE_NAME = NULLIF(LTRIM(RTRIM(@EMP_MIDDLE_NAME)), N'');
    SET @EMP_LAST_NAME = NULLIF(LTRIM(RTRIM(@EMP_LAST_NAME)), N'');
    SET @EMP_EMAIL = LOWER(NULLIF(LTRIM(RTRIM(@EMP_EMAIL)), ''));
    SET @EMP_PHONE_NO = NULLIF(LTRIM(RTRIM(@EMP_PHONE_NO)), '');
    SET @EMP_LANGUAGE_ID = LOWER(NULLIF(LTRIM(RTRIM(@EMP_LANGUAGE_ID)), ''));
    SET @EMP_EMPLOYEE_CODE = NULLIF(LTRIM(RTRIM(@EMP_EMPLOYEE_CODE)), '');
    SET @EMP_GRADE_ID = NULLIF(LTRIM(RTRIM(@EMP_GRADE_ID)), '');
    SET @EMP_MANAGER_EMPLOYEE_ID = NULLIF(LTRIM(RTRIM(@EMP_MANAGER_EMPLOYEE_ID)), '');
    SET @EMP_DEFAULT_COST_CENTER_ID = NULLIF(LTRIM(RTRIM(@EMP_DEFAULT_COST_CENTER_ID)), '');
    SET @EMP_REMARKS = NULLIF(LTRIM(RTRIM(@EMP_REMARKS)), '');

    IF @EMP_TENANT_ID IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT WITH (NOLOCK) WHERE TNT_ID = @EMP_TENANT_ID AND TNT_IS_DELETED = 0)
    BEGIN SELECT @ResultCode = 'V', @Message = 'Please choose a valid tenant.', @Field = 'tenantId'; GOTO RESULT; END;
    SET @Now = dbo.F_GETMARKETDATE(@EMP_TENANT_ID, NULL);

    DECLARE @CurClient VARCHAR(15), @CurStatus CHAR(1), @CurMfa CHAR(1), @CurOrgUnit VARCHAR(10), @CurGrade VARCHAR(10), @CurCostCenter VARCHAR(10), @CurVersion BINARY(8),
            @CurLoginStatus CHAR(1);
    IF @f IN ('UPDATE', 'DELETE', 'RESEND_INVITE')
    BEGIN
        SELECT @CurClient = EMP_CLIENT_ID, @CurStatus = EMP_STATUS, @CurMfa = EMP_MFA_OVERRIDE, @CurOrgUnit = EMP_ORG_UNIT_ID, @CurGrade = EMP_GRADE_ID,
               @CurCostCenter = EMP_DEFAULT_COST_CENTER_ID, @CurVersion = CAST(EMP_VERSION AS BINARY(8)), @CurLoginStatus = EMP_LOGIN_STATUS
        FROM dbo.T_M_EMPLOYEE WITH (NOLOCK)
        WHERE EMP_ID = @EMP_ID AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_IS_DELETED = 0;
        IF @CurClient IS NULL
        BEGIN SELECT @ResultCode = 'N', @Message = 'This employee was not found. It may have been deleted.', @Field = 'id'; GOTO RESULT; END;
        IF @EMP_VERSION IS NOT NULL AND @EMP_VERSION <> @CurVersion
        BEGIN SELECT @ResultCode = 'C', @Message = 'Someone else changed this employee. Please reload and try again.', @Field = 'version'; GOTO RESULT; END;
    END;

    /* ======================= RESEND_INVITE (v140n) ======================= */
    IF @f = 'RESEND_INVITE'
    BEGIN
        DECLARE @FirstPasswordMarker DATETIME2(7) = '1900-01-01';   -- "never set by the employee"
        IF @PASSWORD_HASH IS NULL OR LEN(@PASSWORD_HASH) < 20
        BEGIN SELECT @ResultCode = 'V', @Message = 'Password hash is missing.', @Field = 'password'; GOTO RESULT; END;
        IF @CurLoginStatus <> 'I'
           OR EXISTS (SELECT 1 FROM dbo.T_M_USER_CREDENTIAL WITH (NOLOCK)
                      WHERE UCR_EMPLOYEE_ID = @EMP_ID AND UCR_TENANT_ID = @EMP_TENANT_ID AND UCR_CREDENTIAL_TYPE = 'P' AND UCR_IS_DELETED = 0
                        AND UCR_CHANGED_DATE <> @FirstPasswordMarker)
        BEGIN SELECT @ResultCode = 'V', @Message = 'This employee has already set their own password, or sign-in is not allowed. The invitation can be sent again only before the first sign-in.', @Field = 'id'; GOTO RESULT; END;
        BEGIN TRY
            BEGIN TRANSACTION;
                IF EXISTS (SELECT 1 FROM dbo.T_M_USER_CREDENTIAL WHERE UCR_EMPLOYEE_ID = @EMP_ID AND UCR_TENANT_ID = @EMP_TENANT_ID AND UCR_CREDENTIAL_TYPE = 'P' AND UCR_IS_DELETED = 0)
                    UPDATE dbo.T_M_USER_CREDENTIAL
                       SET UCR_SECRET_HASH = @PASSWORD_HASH, UCR_CHANGED_DATE = @FirstPasswordMarker, UCR_FAILED_ATTEMPT_COUNT = 0, UCR_LOCKOUT_END_DATE = NULL,
                           UCR_UPDATED_BY = @ActionBy, UCR_UPDATED_DATE = @Now
                     WHERE UCR_EMPLOYEE_ID = @EMP_ID AND UCR_TENANT_ID = @EMP_TENANT_ID AND UCR_CREDENTIAL_TYPE = 'P' AND UCR_IS_DELETED = 0;
                ELSE
                    INSERT INTO dbo.T_M_USER_CREDENTIAL (UCR_TENANT_ID, UCR_EMPLOYEE_ID, UCR_CREDENTIAL_TYPE, UCR_SECRET_HASH, UCR_FAILED_ATTEMPT_COUNT, UCR_CHANGED_DATE, UCR_CREATED_BY, UCR_CREATED_DATE)
                    VALUES (@EMP_TENANT_ID, @EMP_ID, 'P', @PASSWORD_HASH, 0, @FirstPasswordMarker, @ActionBy, @Now);
                UPDATE dbo.T_M_EMPLOYEE
                   SET EMP_MUST_CHANGE_PASSWORD = 1, EMP_SECURITY_STAMP = CONVERT(VARCHAR(64), NEWID()), EMP_UPDATED_BY = @ActionBy, EMP_UPDATED_DATE = @Now
                 WHERE EMP_ID = @EMP_ID AND EMP_TENANT_ID = @EMP_TENANT_ID;
            COMMIT TRANSACTION;
            SELECT @ResultCode = 'S', @Message = 'A new temporary password has been set.', @ResultId = @EMP_ID;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END CATCH;
        GOTO RESULT;
    END;

    /* ======================= DELETE (soft) ======================= */
    IF @f = 'DELETE'
    BEGIN
        IF EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE WITH (NOLOCK) WHERE EMP_MANAGER_EMPLOYEE_ID = @EMP_ID AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_IS_DELETED = 0)
        BEGIN SELECT @ResultCode = 'V', @Message = 'Other employees report to this employee. Change their manager first.', @Field = 'id'; GOTO RESULT; END;
        -- The record is kept: deleted flag, sign-in disabled, a new stamp ends any token.
        BEGIN TRY
            BEGIN TRANSACTION;
                SET @AlertBefore = dbo.F_EMPLOYEE_ALERT_JSON(@EMP_TENANT_ID, @EMP_ID);
                UPDATE dbo.T_M_EMPLOYEE
                   SET EMP_IS_DELETED = 1, EMP_LOGIN_STATUS = 'D', EMP_SECURITY_STAMP = CONVERT(VARCHAR(64), NEWID()),
                       EMP_UPDATED_BY = @ActionBy, EMP_UPDATED_DATE = @Now
                 WHERE EMP_ID = @EMP_ID AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_IS_DELETED = 0
                   AND (@EMP_VERSION IS NULL OR EMP_VERSION = @EMP_VERSION);
                IF @@ROWCOUNT = 0
                    SELECT @ResultCode = 'C', @Message = 'Someone else changed this employee. Please reload and try again.', @Field = 'version';
                ELSE
                BEGIN
                    EXEC dbo.P_INSERT_SCREEN_ALERT @TenantCode = @EMP_TENANT_ID, @EventCode = 'EMPLOYEE_SAVED', @Screen = 'EMPLOYEE', @Action = 'D',
                         @RecordId = @EMP_ID, @BeforeJson = @AlertBefore, @AfterJson = NULL, @UserId = @ActionBy, @UserIp = @USER_IP;
                    SELECT @ResultCode = 'S', @Message = 'The employee has been deleted.', @ResultId = @EMP_ID;
                END;
            COMMIT TRANSACTION;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END CATCH;
        GOTO RESULT;
    END;

    /* ======================= INSERT / UPDATE: field checks ======================= */
    DECLARE @Client VARCHAR(15) = IIF(@f = 'INSERT', @EMP_CLIENT_ID, @CurClient);
    IF @f = 'INSERT'
    BEGIN
        IF @Client IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.T_M_CLIENT WITH (NOLOCK)
                                          WHERE CLI_ID = @Client AND CLI_TENANT_ID = @EMP_TENANT_ID AND CLI_IS_DELETED = 0
                                            AND CLI_CLIENT_TYPE IN ('C', 'S') AND CLI_STATUS <> 'C')
        BEGIN SELECT @ResultCode = 'V', @Message = 'Please choose a corporate or SME client of this tenant that is not closed.', @Field = 'clientId'; GOTO RESULT; END;
        IF @EMP_USERNAME IS NULL
        BEGIN SELECT @ResultCode = 'V', @Message = 'Username is required.', @Field = 'username'; GOTO RESULT; END;
    END;
    IF @EMP_FIRST_NAME IS NULL OR @EMP_LAST_NAME IS NULL OR @EMP_EMAIL IS NULL
    BEGIN SELECT @ResultCode = 'V', @Message = 'First name, last name and email are required.', @Field = IIF(@EMP_FIRST_NAME IS NULL, 'firstName', IIF(@EMP_LAST_NAME IS NULL, 'lastName', 'email')); GOTO RESULT; END;

    DECLARE @Codes TABLE (FIELD VARCHAR(30), CATEGORY VARCHAR(60), CODE CHAR(1));
    SET @EMP_BOOK_TYPE = UPPER(NULLIF(LTRIM(RTRIM(@EMP_BOOK_TYPE)), ''));
    INSERT INTO @Codes (FIELD, CATEGORY, CODE) VALUES ('status', 'EMPLOYEE_STATUS', @EMP_STATUS), ('mfaOverride', 'MFA_MODE', @EMP_MFA_OVERRIDE), ('bookType', 'EMPLOYEE_BOOK_TYPE', @EMP_BOOK_TYPE);
    SELECT TOP (1) @Field = C.FIELD
    FROM @Codes C
    WHERE C.CODE IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.T_M_LOOKUP_CODES L WITH (NOLOCK)
                      WHERE L.LKP_CATEGORY = C.CATEGORY AND L.LKP_CODE = C.CODE AND L.LKP_IS_ACTIVE = 'Y' AND L.LKP_IS_DELETED = 0);
    IF @Field IS NOT NULL
    BEGIN SELECT @ResultCode = 'V', @Message = 'Please choose a valid value from the list.'; GOTO RESULT; END;

    -- The client's own org unit, grade and cost center (each optional): a new or changed one must be active.
    IF @EMP_ORG_UNIT_ID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.T_M_ORG_UNIT WITH (NOLOCK)
                                               WHERE OUN_ID = @EMP_ORG_UNIT_ID AND OUN_CLIENT_ID = @Client AND OUN_IS_DELETED = 0
                                                 AND (OUN_IS_ACTIVE = 'Y' OR @EMP_ORG_UNIT_ID = @CurOrgUnit))
    BEGIN SELECT @ResultCode = 'V', @Message = 'Please choose an active org unit of the employee''s client.', @Field = 'orgUnitId'; GOTO RESULT; END;
    IF @EMP_GRADE_ID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE_GRADE WITH (NOLOCK)
                                            WHERE EGR_ID = @EMP_GRADE_ID AND EGR_CLIENT_ID = @Client AND EGR_IS_DELETED = 0
                                              AND (EGR_IS_ACTIVE = 'Y' OR @EMP_GRADE_ID = @CurGrade))
    BEGIN SELECT @ResultCode = 'V', @Message = 'Please choose an active grade of the employee''s client.', @Field = 'gradeId'; GOTO RESULT; END;
    IF @EMP_DEFAULT_COST_CENTER_ID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.T_M_COST_CENTER WITH (NOLOCK)
                                                               WHERE CCE_ID = @EMP_DEFAULT_COST_CENTER_ID AND CCE_CLIENT_ID = @Client AND CCE_IS_DELETED = 0
                                                                 AND (CCE_IS_ACTIVE = 'Y' OR @EMP_DEFAULT_COST_CENTER_ID = @CurCostCenter))
    BEGIN SELECT @ResultCode = 'V', @Message = 'Please choose an active cost center of the employee''s client.', @Field = 'defaultCostCenterId'; GOTO RESULT; END;
    IF @EMP_LANGUAGE_ID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.T_M_LANGUAGE_MASTER WITH (NOLOCK) WHERE LNG_ID = @EMP_LANGUAGE_ID)
    BEGIN SELECT @ResultCode = 'V', @Message = 'Language not found.', @Field = 'languageId'; GOTO RESULT; END;

    IF @EMP_MANAGER_EMPLOYEE_ID IS NOT NULL
    BEGIN
        IF @EMP_MANAGER_EMPLOYEE_ID = @EMP_ID
        BEGIN SELECT @ResultCode = 'V', @Message = 'An employee cannot be their own manager.', @Field = 'managerEmployeeId'; GOTO RESULT; END;
        IF NOT EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE WITH (NOLOCK) WHERE EMP_ID = @EMP_MANAGER_EMPLOYEE_ID AND EMP_CLIENT_ID = @Client AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_IS_DELETED = 0)
        BEGIN SELECT @ResultCode = 'V', @Message = 'The manager must be an employee of the same client.', @Field = 'managerEmployeeId'; GOTO RESULT; END;
        -- No loop: the chosen manager must not report (directly or not) to this employee.
        IF @f = 'UPDATE'
        BEGIN
            DECLARE @Loop BIT = 0;
            WITH UP AS (
                SELECT EMP_ID, EMP_MANAGER_EMPLOYEE_ID, 1 AS LVL FROM dbo.T_M_EMPLOYEE WITH (NOLOCK) WHERE EMP_ID = @EMP_MANAGER_EMPLOYEE_ID AND EMP_TENANT_ID = @EMP_TENANT_ID
                UNION ALL
                SELECT P.EMP_ID, P.EMP_MANAGER_EMPLOYEE_ID, UP.LVL + 1 FROM dbo.T_M_EMPLOYEE P WITH (NOLOCK) JOIN UP ON P.EMP_ID = UP.EMP_MANAGER_EMPLOYEE_ID
                WHERE P.EMP_TENANT_ID = @EMP_TENANT_ID AND UP.LVL < 50)
            SELECT @Loop = 1 FROM UP WHERE EMP_ID = @EMP_ID;
            IF @Loop = 1
            BEGIN SELECT @ResultCode = 'V', @Message = 'This manager would make a loop: the chosen employee already reports to this employee.', @Field = 'managerEmployeeId'; GOTO RESULT; END;
        END;
    END;

    -- Duplicates (deleted rows free their username, email and code).
    IF @f = 'INSERT' AND (EXISTS (SELECT 1 FROM dbo.T_M_USERS WITH (NOLOCK) WHERE USR_TENANT_ID = @EMP_TENANT_ID AND USR_USERNAME = @EMP_USERNAME AND USR_IS_DELETED = 0)
                          OR EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE WITH (NOLOCK) WHERE EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_USERNAME = @EMP_USERNAME AND EMP_IS_DELETED = 0))
    BEGIN SELECT @ResultCode = 'D', @Message = 'This username is already used in this tenant.', @Field = 'username'; GOTO RESULT; END;
    IF EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE WITH (NOLOCK) WHERE EMP_CLIENT_ID = @Client AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_EMAIL = @EMP_EMAIL AND EMP_IS_DELETED = 0 AND (@EMP_ID IS NULL OR EMP_ID <> @EMP_ID))
    BEGIN SELECT @ResultCode = 'D', @Message = 'This email is already used by another employee of this client.', @Field = 'email'; GOTO RESULT; END;
    IF @EMP_EMPLOYEE_CODE IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.T_M_EMPLOYEE WITH (NOLOCK) WHERE EMP_CLIENT_ID = @Client AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_EMPLOYEE_CODE = @EMP_EMPLOYEE_CODE AND EMP_IS_DELETED = 0 AND (@EMP_ID IS NULL OR EMP_ID <> @EMP_ID))
    BEGIN SELECT @ResultCode = 'D', @Message = 'This employee code is already used in this client.', @Field = 'employeeCode'; GOTO RESULT; END;

    -- v140m product rights: the products the employee may work in (sign-in of employees is not built yet; the list is kept for it and read by the product hosts through the token).
    DECLARE @ProductsGiven BIT = IIF(@PRODUCT_IDS IS NOT NULL, 1, 0);
    DECLARE @NewProducts TABLE (PRODUCT_ID CHAR(3) NOT NULL PRIMARY KEY);
    IF @ProductsGiven = 1
    BEGIN
        INSERT INTO @NewProducts (PRODUCT_ID)
        SELECT DISTINCT UPPER(LTRIM(RTRIM(S.value))) FROM STRING_SPLIT(@PRODUCT_IDS, ',') S WHERE LEN(LTRIM(RTRIM(S.value))) = 3;
        IF (SELECT COUNT(*) FROM STRING_SPLIT(@PRODUCT_IDS, ',') S WHERE LTRIM(RTRIM(S.value)) <> '') <> (SELECT COUNT(*) FROM @NewProducts)
        BEGIN SELECT @ResultCode = 'V', @Message = 'The product list must hold 3-letter product codes, each once.', @Field = 'productIds'; GOTO RESULT; END;
        IF EXISTS (SELECT 1 FROM @NewProducts N WHERE NOT EXISTS (SELECT 1 FROM dbo.T_M_TENANT_PRODUCT P WITH (NOLOCK)
                       WHERE P.TPD_TENANT_ID = @EMP_TENANT_ID AND P.TPD_PRODUCT_ID = N.PRODUCT_ID AND P.TPD_IS_ACTIVE = 'Y' AND P.TPD_IS_DELETED = 0))
        BEGIN SELECT @ResultCode = 'V', @Message = 'A chosen product is not active for this tenant.', @Field = 'productIds'; GOTO RESULT; END;
    END;
    IF @f = 'INSERT' AND NOT EXISTS (SELECT 1 FROM @NewProducts)
    BEGIN SELECT @ResultCode = 'V', @Message = 'Choose at least one product for this employee.', @Field = 'productIds'; GOTO RESULT; END;

    /* ======================= INSERT ======================= */
    IF @f = 'INSERT'
    BEGIN
        DECLARE @NewId VARCHAR(15);
        BEGIN TRY
            BEGIN TRANSACTION;
                EXEC dbo.P_UPDATE_NEXT_REFERENCE_CODE @EMP_TENANT_ID, 'E', @NewId OUTPUT;   -- the reference code is the row id
                INSERT INTO dbo.T_M_EMPLOYEE (EMP_TENANT_ID, EMP_ID, EMP_CLIENT_ID, EMP_USERNAME, EMP_LOGIN_STATUS, EMP_MFA_OVERRIDE, EMP_SECURITY_STAMP,
                       EMP_MUST_CHANGE_PASSWORD, EMP_TITLE, EMP_FIRST_NAME, EMP_MIDDLE_NAME, EMP_LAST_NAME, EMP_EMAIL, EMP_PHONE_NO, EMP_LANGUAGE_ID,
                       EMP_EMPLOYEE_CODE, EMP_ORG_UNIT_ID, EMP_GRADE_ID, EMP_MANAGER_EMPLOYEE_ID, EMP_DEFAULT_COST_CENTER_ID, EMP_IS_TRAVEL_ARRANGER,
                       EMP_IS_VIP, EMP_BOOK_TYPE, EMP_STATUS, EMP_REMARKS, EMP_CREATED_BY, EMP_CREATED_DATE)
                VALUES (@EMP_TENANT_ID, @NewId, @Client, @EMP_USERNAME, IIF(@EMP_ALLOW_LOGIN = 0, 'D', 'I'), @EMP_MFA_OVERRIDE, CONVERT(VARCHAR(64), NEWID()),
                        1, @EMP_TITLE, @EMP_FIRST_NAME, @EMP_MIDDLE_NAME, @EMP_LAST_NAME, @EMP_EMAIL, @EMP_PHONE_NO, @EMP_LANGUAGE_ID,
                        @EMP_EMPLOYEE_CODE, @EMP_ORG_UNIT_ID, @EMP_GRADE_ID, @EMP_MANAGER_EMPLOYEE_ID, @EMP_DEFAULT_COST_CENTER_ID, ISNULL(@EMP_IS_TRAVEL_ARRANGER, 0),
                        ISNULL(@EMP_IS_VIP, 0), ISNULL(@EMP_BOOK_TYPE, 'EB'), ISNULL(@EMP_STATUS, 'A'), @EMP_REMARKS, @ActionBy, @Now);
                INSERT INTO dbo.T_M_USER_PRODUCT (UPR_TENANT_ID, UPR_OWNER_TYPE, UPR_OWNER_ID, UPR_PRODUCT_ID, UPR_CREATED_BY, UPR_CREATED_DATE)
                SELECT @EMP_TENANT_ID, 'E', @NewId, PRODUCT_ID, @ActionBy, @Now FROM @NewProducts;
                -- v140n: the first password (the temporary one); changed date 1900-01-01 = never set by the employee
                IF @PASSWORD_HASH IS NOT NULL AND LEN(@PASSWORD_HASH) >= 20
                    INSERT INTO dbo.T_M_USER_CREDENTIAL (UCR_TENANT_ID, UCR_EMPLOYEE_ID, UCR_CREDENTIAL_TYPE, UCR_SECRET_HASH, UCR_FAILED_ATTEMPT_COUNT, UCR_CHANGED_DATE, UCR_CREATED_BY, UCR_CREATED_DATE)
                    VALUES (@EMP_TENANT_ID, @NewId, 'P', @PASSWORD_HASH, 0, '1900-01-01', @ActionBy, @Now);
                SET @AlertAfter = dbo.F_EMPLOYEE_ALERT_JSON(@EMP_TENANT_ID, @NewId);
                EXEC dbo.P_INSERT_SCREEN_ALERT @TenantCode = @EMP_TENANT_ID, @EventCode = 'EMPLOYEE_SAVED', @Screen = 'EMPLOYEE', @Action = 'I',
                     @RecordId = @NewId, @BeforeJson = NULL, @AfterJson = @AlertAfter, @UserId = @ActionBy, @UserIp = @USER_IP;
            COMMIT TRANSACTION;
            SELECT @ResultCode = 'S', @Message = 'The employee has been created.', @ResultId = @NewId;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            IF ERROR_NUMBER() IN (2601, 2627)   -- a parallel create took the same username
                SELECT @ResultCode = 'D', @Message = 'This username is already used in this tenant.', @Field = 'username';
            ELSE IF ERROR_NUMBER() = 50001
                SELECT @ResultCode = 'V', @Message = 'Employee codes are not set up for this tenant yet (T_M_REFERENCE_SEQUENCE, entity E).', @Field = 'tenantId';
            ELSE
                THROW;
        END CATCH;
        GOTO RESULT;
    END;

    /* ======================= UPDATE: the whole editable record (tenant, client and username never change) ======================= */
    -- Sign-in permission: 0 disables (D), 1 takes a disabled employee back to INVITED, NULL keeps the login status.
    DECLARE @NewLoginStatus CHAR(1) = CASE WHEN @EMP_ALLOW_LOGIN = 0 THEN 'D' WHEN @EMP_ALLOW_LOGIN = 1 AND @CurLoginStatus = 'D' THEN 'I' ELSE @CurLoginStatus END;
    BEGIN TRY
        BEGIN TRANSACTION;
            SET @AlertBefore = dbo.F_EMPLOYEE_ALERT_JSON(@EMP_TENANT_ID, @EMP_ID);
            UPDATE dbo.T_M_EMPLOYEE
               SET EMP_MFA_OVERRIDE = @EMP_MFA_OVERRIDE, EMP_TITLE = @EMP_TITLE, EMP_FIRST_NAME = @EMP_FIRST_NAME, EMP_MIDDLE_NAME = @EMP_MIDDLE_NAME,
                   EMP_LAST_NAME = @EMP_LAST_NAME, EMP_EMAIL = @EMP_EMAIL, EMP_PHONE_NO = @EMP_PHONE_NO, EMP_LANGUAGE_ID = @EMP_LANGUAGE_ID,
                   EMP_EMPLOYEE_CODE = @EMP_EMPLOYEE_CODE, EMP_ORG_UNIT_ID = @EMP_ORG_UNIT_ID, EMP_GRADE_ID = @EMP_GRADE_ID,
                   EMP_MANAGER_EMPLOYEE_ID = @EMP_MANAGER_EMPLOYEE_ID, EMP_DEFAULT_COST_CENTER_ID = @EMP_DEFAULT_COST_CENTER_ID,
                   EMP_IS_TRAVEL_ARRANGER = ISNULL(@EMP_IS_TRAVEL_ARRANGER, EMP_IS_TRAVEL_ARRANGER), EMP_IS_VIP = ISNULL(@EMP_IS_VIP, EMP_IS_VIP),
                   EMP_BOOK_TYPE = ISNULL(@EMP_BOOK_TYPE, EMP_BOOK_TYPE), EMP_LOGIN_STATUS = @NewLoginStatus,
                   EMP_STATUS = ISNULL(@EMP_STATUS, EMP_STATUS), EMP_REMARKS = @EMP_REMARKS,
                   -- A change to anything sign-in reads ends the tokens already issued.
                   EMP_SECURITY_STAMP = IIF(ISNULL(@EMP_STATUS, @CurStatus) <> @CurStatus OR ISNULL(@EMP_MFA_OVERRIDE, '') <> ISNULL(@CurMfa, '') OR @NewLoginStatus <> @CurLoginStatus,
                                            CONVERT(VARCHAR(64), NEWID()), EMP_SECURITY_STAMP),
                   EMP_UPDATED_BY = @ActionBy, EMP_UPDATED_DATE = @Now
             WHERE EMP_ID = @EMP_ID AND EMP_TENANT_ID = @EMP_TENANT_ID AND EMP_IS_DELETED = 0
               AND (@EMP_VERSION IS NULL OR EMP_VERSION = @EMP_VERSION);
            IF @@ROWCOUNT = 0
                SELECT @ResultCode = 'C', @Message = 'Someone else changed this employee. Please reload and try again.', @Field = 'version';
            ELSE
            BEGIN
                DECLARE @ProductsNow VARCHAR(100), @ProductsNew VARCHAR(100);
                SELECT @ProductsNow = STRING_AGG(P.UPR_PRODUCT_ID, ',') WITHIN GROUP (ORDER BY P.UPR_PRODUCT_ID) FROM dbo.T_M_USER_PRODUCT P WITH (NOLOCK)
                WHERE P.UPR_TENANT_ID = @EMP_TENANT_ID AND P.UPR_OWNER_TYPE = 'E' AND P.UPR_OWNER_ID = @EMP_ID AND P.UPR_IS_DELETED = 0;
                SELECT @ProductsNew = STRING_AGG(PRODUCT_ID, ',') WITHIN GROUP (ORDER BY PRODUCT_ID) FROM @NewProducts;
                IF @ProductsGiven = 1 AND ISNULL(@ProductsNew, '') <> ISNULL(@ProductsNow, '')
                BEGIN
                    UPDATE dbo.T_M_USER_PRODUCT SET UPR_IS_DELETED = 1, UPR_UPDATED_BY = @ActionBy, UPR_UPDATED_DATE = @Now
                    WHERE UPR_TENANT_ID = @EMP_TENANT_ID AND UPR_OWNER_TYPE = 'E' AND UPR_OWNER_ID = @EMP_ID AND UPR_IS_DELETED = 0;
                    INSERT INTO dbo.T_M_USER_PRODUCT (UPR_TENANT_ID, UPR_OWNER_TYPE, UPR_OWNER_ID, UPR_PRODUCT_ID, UPR_CREATED_BY, UPR_CREATED_DATE)
                    SELECT @EMP_TENANT_ID, 'E', @EMP_ID, PRODUCT_ID, @ActionBy, @Now FROM @NewProducts;
                    UPDATE dbo.T_M_EMPLOYEE SET EMP_SECURITY_STAMP = CONVERT(VARCHAR(64), NEWID()) WHERE EMP_ID = @EMP_ID AND EMP_TENANT_ID = @EMP_TENANT_ID;
                END;
                SET @AlertAfter = dbo.F_EMPLOYEE_ALERT_JSON(@EMP_TENANT_ID, @EMP_ID);
                EXEC dbo.P_INSERT_SCREEN_ALERT @TenantCode = @EMP_TENANT_ID, @EventCode = 'EMPLOYEE_SAVED', @Screen = 'EMPLOYEE', @Action = 'U',
                     @RecordId = @EMP_ID, @BeforeJson = @AlertBefore, @AfterJson = @AlertAfter, @UserId = @ActionBy, @UserIp = @USER_IP;
                SELECT @ResultCode = 'S', @Message = 'The employee has been updated.', @ResultId = @EMP_ID;
            END;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

RESULT:
    DECLARE @SearchPattern NVARCHAR(152) = N'%' + NULLIF(LTRIM(RTRIM(@SEARCH)), N'') + N'%';
    SELECT E.EMP_ID, E.EMP_TENANT_ID, E.EMP_CLIENT_ID, C.CLI_LEGAL_NAME AS CLIENT_NAME, E.EMP_USERNAME,
           E.EMP_LOGIN_STATUS, ISNULL(LL.LKP_LABEL, E.EMP_LOGIN_STATUS) AS EMP_LOGIN_STATUS_NAME,
           E.EMP_MFA_OVERRIDE, ISNULL(LM.LKP_LABEL, E.EMP_MFA_OVERRIDE) AS EMP_MFA_OVERRIDE_NAME, E.EMP_LAST_LOGIN_DATE,
           E.EMP_TITLE, E.EMP_FIRST_NAME, E.EMP_MIDDLE_NAME, E.EMP_LAST_NAME, E.EMP_EMAIL, E.EMP_PHONE_NO, E.EMP_LANGUAGE_ID, E.EMP_EMPLOYEE_CODE,
           E.EMP_ORG_UNIT_ID, OU.OUN_NAME AS ORG_UNIT_NAME, E.EMP_GRADE_ID, GR.EGR_NAME AS GRADE_NAME,
           E.EMP_MANAGER_EMPLOYEE_ID, MG.EMP_FIRST_NAME + N' ' + MG.EMP_LAST_NAME AS MANAGER_NAME,
           E.EMP_DEFAULT_COST_CENTER_ID, CC.CCE_NAME AS COST_CENTER_NAME,
           E.EMP_IS_TRAVEL_ARRANGER, E.EMP_IS_VIP,
           E.EMP_BOOK_TYPE, ISNULL(LB.LKP_LABEL, E.EMP_BOOK_TYPE) AS EMP_BOOK_TYPE_NAME, CAST(IIF(E.EMP_LOGIN_STATUS = 'D', 0, 1) AS BIT) AS ALLOW_LOGIN,
           E.EMP_STATUS, ISNULL(LS.LKP_LABEL, E.EMP_STATUS) AS EMP_STATUS_NAME, E.EMP_REMARKS,
           (SELECT STRING_AGG(P.UPR_PRODUCT_ID, ',') WITHIN GROUP (ORDER BY P.UPR_PRODUCT_ID) FROM dbo.T_M_USER_PRODUCT P WITH (NOLOCK)
            WHERE P.UPR_TENANT_ID = E.EMP_TENANT_ID AND P.UPR_OWNER_TYPE = 'E' AND P.UPR_OWNER_ID = E.EMP_ID AND P.UPR_IS_DELETED = 0) AS PRODUCT_IDS,
           E.EMP_CREATED_BY, E.EMP_CREATED_DATE, E.EMP_UPDATED_BY, E.EMP_UPDATED_DATE,
           ISNULL((SELECT TOP (1) U.USR_USERNAME FROM dbo.T_M_USERS U WITH (NOLOCK) WHERE U.USR_ID = E.EMP_CREATED_BY), E.EMP_CREATED_BY) AS CREATED_BY_NAME,
           ISNULL((SELECT TOP (1) U.USR_USERNAME FROM dbo.T_M_USERS U WITH (NOLOCK) WHERE U.USR_ID = E.EMP_UPDATED_BY), E.EMP_UPDATED_BY) AS UPDATED_BY_NAME,
           E.EMP_IS_DELETED, CAST(E.EMP_VERSION AS BINARY(8)) AS EMP_VERSION
    INTO #ROWS
    FROM dbo.T_M_EMPLOYEE E WITH (NOLOCK)
    LEFT JOIN dbo.T_M_CLIENT C WITH (NOLOCK) ON C.CLI_ID = E.EMP_CLIENT_ID
    LEFT JOIN dbo.T_M_ORG_UNIT OU WITH (NOLOCK) ON OU.OUN_ID = E.EMP_ORG_UNIT_ID
    LEFT JOIN dbo.T_M_EMPLOYEE_GRADE GR WITH (NOLOCK) ON GR.EGR_ID = E.EMP_GRADE_ID
    LEFT JOIN dbo.T_M_EMPLOYEE MG WITH (NOLOCK) ON MG.EMP_ID = E.EMP_MANAGER_EMPLOYEE_ID
    LEFT JOIN dbo.T_M_COST_CENTER CC WITH (NOLOCK) ON CC.CCE_ID = E.EMP_DEFAULT_COST_CENTER_ID
    LEFT JOIN dbo.T_M_LOOKUP_CODES LS WITH (NOLOCK) ON LS.LKP_CATEGORY = 'EMPLOYEE_STATUS' AND LS.LKP_CODE = E.EMP_STATUS
    LEFT JOIN dbo.T_M_LOOKUP_CODES LL WITH (NOLOCK) ON LL.LKP_CATEGORY = 'LOGIN_STATUS' AND LL.LKP_CODE = E.EMP_LOGIN_STATUS
    LEFT JOIN dbo.T_M_LOOKUP_CODES LM WITH (NOLOCK) ON LM.LKP_CATEGORY = 'MFA_MODE' AND LM.LKP_CODE = E.EMP_MFA_OVERRIDE
    LEFT JOIN dbo.T_M_LOOKUP_CODES LB WITH (NOLOCK) ON LB.LKP_CATEGORY = 'EMPLOYEE_BOOK_TYPE' AND LB.LKP_CODE = E.EMP_BOOK_TYPE
    WHERE (@f <> 'FETCH' AND E.EMP_ID = @ResultId)
       OR (@f = 'FETCH' AND E.EMP_IS_DELETED = 0
           AND E.EMP_TENANT_ID = @EMP_TENANT_ID
           AND (@EMP_ID IS NULL OR E.EMP_ID = @EMP_ID)
           AND (@EMP_CLIENT_ID IS NULL OR E.EMP_CLIENT_ID = @EMP_CLIENT_ID)
           AND (@EMP_ORG_UNIT_ID IS NULL OR E.EMP_ORG_UNIT_ID = @EMP_ORG_UNIT_ID)
           AND (@EMP_STATUS IS NULL OR E.EMP_STATUS = @EMP_STATUS)
           AND (@EMP_LOGIN_STATUS IS NULL OR E.EMP_LOGIN_STATUS = @EMP_LOGIN_STATUS)
           AND (@SearchPattern IS NULL OR E.EMP_ID LIKE @SearchPattern OR E.EMP_USERNAME LIKE @SearchPattern OR E.EMP_EMAIL LIKE @SearchPattern
                OR E.EMP_FIRST_NAME LIKE @SearchPattern OR E.EMP_LAST_NAME LIKE @SearchPattern OR (E.EMP_FIRST_NAME + N' ' + E.EMP_LAST_NAME) LIKE @SearchPattern
                OR E.EMP_EMPLOYEE_CODE LIKE @SearchPattern));
    DECLARE @TotalCount INT = @@ROWCOUNT;

    IF @f = 'FETCH'
    BEGIN
        DECLARE @PageNo INT = IIF(@PAGE_SIZE >= 1 AND @PAGE_NUMBER >= 1, @PAGE_NUMBER, 1), @PageSize INT = IIF(@PAGE_SIZE >= 1, @PAGE_SIZE, IIF(@TotalCount > 0, @TotalCount, 1));
        SELECT * FROM #ROWS ORDER BY EMP_CREATED_DATE DESC, EMP_ID DESC OFFSET (@PageNo - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        SELECT @TotalCount AS TOTAL_COUNT, @PageNo AS PAGE_NUMBER, IIF(@PAGE_SIZE >= 1, @PAGE_SIZE, @TotalCount) AS PAGE_SIZE,
               CAST(CEILING(@TotalCount * 1.0 / @PageSize) AS INT) AS TOTAL_PAGES;
        RETURN;
    END;

    SELECT @ResultCode AS RESULT_CODE, @Message AS MESSAGE, @Field AS FIELD, R.*
    FROM (SELECT 1 AS ONE) X
    LEFT JOIN #ROWS R ON 1 = 1;
END;
GO
PRINT '3. dbo.P_FETCH_UPDATE_EMPLOYEES installed';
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
                    CREATE TABLE #lv (CorporateId varchar(15), LevelMasterId varchar(20), LevelName nvarchar(400), DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20), ValueRcode bigint, ValueCode nvarchar(100), ValueName nvarchar(400));
                    CREATE TABLE #ord (K varchar(20) NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) NOT NULL, V varchar(20) NOT NULL, IS_NEW bit NOT NULL DEFAULT 0);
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

                        CREATE TABLE #nv (K varchar(20) NOT NULL, V varchar(20) NOT NULL, MSG nvarchar(400) NULL, PRIMARY KEY (K, V));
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
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) NULL,
                                      BEHALF_OF nvarchar(200) NULL, APD_TYPE nvarchar(50) NULL, POLICIES nvarchar(1000) NULL, BOOKING_TYPE nvarchar(100) NULL,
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
                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) NULL, COST_CENTER varchar(50) NULL);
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
                    CREATE TABLE #cand (K varchar(20) NOT NULL, V varchar(20) NOT NULL, PRIMARY KEY (K, V));
                    CREATE TABLE #made (K varchar(20) NOT NULL, V varchar(20) NOT NULL, LVL_ID varchar(10) NOT NULL, PRIMARY KEY (K, V));
                    CREATE TABLE #hchg (EMP_RCODE bigint NOT NULL PRIMARY KEY);
                    CREATE TABLE #apchg (EMP_CODE varchar(50) NOT NULL);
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
                        CREATE TABLE #NEW (EMP_ID varchar(50) NOT NULL PRIMARY KEY, EMP_RCODE bigint NOT NULL);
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
                        CREATE TABLE #upr (EMP_ID varchar(15) NOT NULL, PRD char(3) NOT NULL, PRIMARY KEY (EMP_ID, PRD));
                        INSERT INTO #upr (EMP_ID, PRD)
                        SELECT DISTINCT CAST(s.EMP_ID AS varchar(15)), CAST(p.value AS char(3))
                        FROM dbo.T_EBU_EMPLOYEE_STAGING s CROSS APPLY STRING_SPLIT(s.PRODUCT_IDS, N',') p
                        WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL AND s.EMP_ID IS NOT NULL AND p.value <> N'';

                        CREATE TABLE #uprChanged (EMP_ID varchar(15) NOT NULL PRIMARY KEY);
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
                        CREATE TABLE #k (ROW_SEQ int NOT NULL PRIMARY KEY, EMP_CODE varchar(50) NOT NULL);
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
PRINT '3. dbo.P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS installed';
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
                    CREATE TABLE #lv (CorporateId varchar(15), LevelMasterId varchar(20), LevelName nvarchar(400), DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20), ValueRcode bigint, ValueCode nvarchar(100), ValueName nvarchar(400));
                    CREATE TABLE #ord (K varchar(20) NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) NOT NULL, V varchar(20) NOT NULL);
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
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) NULL,
                                      BEHALF_OF nvarchar(200) NULL, APD_TYPE nvarchar(50) NULL, POLICIES nvarchar(1000) NULL, BOOKING_TYPE nvarchar(100) NULL,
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
                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) NULL, COST_CENTER varchar(50) NULL);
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
                    CREATE TABLE #upr (EMP_ID varchar(15) NOT NULL, PRD char(3) NOT NULL, PRIMARY KEY (EMP_ID, PRD));
                    INSERT INTO #upr (EMP_ID, PRD)
                    SELECT DISTINCT CAST(s.EMP_ID AS varchar(15)), CAST(p.value AS char(3))
                    FROM dbo.T_EBU_EMPLOYEE_STAGING s CROSS APPLY STRING_SPLIT(s.PRODUCT_IDS, N',') p
                    WHERE s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0 AND s.PRODUCT_IDS IS NOT NULL AND s.EMP_ID IS NOT NULL AND p.value <> N'';

                    CREATE TABLE #uprChanged (EMP_ID varchar(15) NOT NULL PRIMARY KEY);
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
                    CREATE TABLE #aprChg (EMP_CODE varchar(50) NOT NULL);
                    IF EXISTS (SELECT 1 FROM #ap a JOIN dbo.T_EBU_EMPLOYEE_STAGING s ON s.ROW_SEQ = a.ROW_SEQ AND s.BATCH_ID = @BATCH_ID AND s.PROCESS_STATUS = 0)
                    BEGIN
                        DECLARE @LOCK nvarchar(255) = N'EBU_APPROVERS_' + @TENANT_ID + N'_' + @CLIENT_ID, @LOCKED int;
                        EXEC @LOCKED = sys.sp_getapplock @Resource = @LOCK, @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 60000;
                        IF @LOCKED < 0 THROW 50004, 'Another upload is saving approvers for this corporate. Resend the same batch.', 1;

                        CREATE TABLE #k (ROW_SEQ int NOT NULL PRIMARY KEY, EMP_CODE varchar(50) NOT NULL);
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
PRINT '3. dbo.P_EBU_EMPLOYEE_UPDATE_PROCESS installed';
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
                    CREATE TABLE #st (ROW_SEQ int NOT NULL PRIMARY KEY, STATUS_CODE char(1) NULL, ALLOW bit NOT NULL);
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
                    CREATE TABLE #chg (EMP_RCODE bigint NOT NULL PRIMARY KEY, OLD_STATUS char(1) NULL, NEW_STATUS char(1) NULL,
                                       OLD_LOGIN char(1) NULL, NEW_LOGIN char(1) NULL);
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
PRINT '3. dbo.P_EBU_EMPLOYEE_STATUS_PROCESS installed';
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
                    CREATE TABLE #lv (CorporateId varchar(15), LevelMasterId varchar(20), LevelName nvarchar(400), DisplayOrder bigint, IsCostCenter bit,
                                      ValueId varchar(20), ValueRcode bigint, ValueCode nvarchar(100), ValueName nvarchar(400));
                    CREATE TABLE #ord (K varchar(20) NOT NULL PRIMARY KEY, D bigint NOT NULL, CC bit NOT NULL);
                    CREATE TABLE #up (ROW_SEQ int NOT NULL, K varchar(20) NOT NULL, V varchar(20) NOT NULL);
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
                    CREATE TABLE #ap (ROW_SEQ int NOT NULL, PRODUCT nvarchar(200) NOT NULL, SERIAL int NULL, APPROVER nvarchar(200) NULL,
                                      BEHALF_OF nvarchar(200) NULL, APD_TYPE nvarchar(50) NULL, POLICIES nvarchar(1000) NULL, BOOKING_TYPE nvarchar(100) NULL,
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
                    CREATE TABLE #mg (ROW_SEQ int NOT NULL, K varchar(20) NOT NULL, V varchar(20) NOT NULL);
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

                    CREATE TABLE #lvl (ROW_SEQ int NOT NULL PRIMARY KEY, LEVELS nvarchar(max) NULL, COST_CENTER varchar(50) NULL, DROPPED nvarchar(2000) NULL);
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
PRINT '3. dbo.P_EBU_EMPLOYEE_TRANSFER_PROCESS installed';
GO

SET NOEXEC OFF;
GO
GO
SET NOEXEC OFF;
GO

-- ################################ PART C: collation fix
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

