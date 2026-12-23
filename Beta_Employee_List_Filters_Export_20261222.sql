/* =====================================================================================
   Employee list (Rights & Policies): book type / status filters, hierarchy columns, Excel export   (2026-12-22)

   Ported from Employee_Management (Sql/Employee-List-Status-Export.sql) to the Beta procedures, which the
   Rights & Policies app reaches through the CBT service (api/user/employee-profile/manage, FETCH filter.kind).

   1. dbo.P_EMP_V1_SEARCH (kind SEARCH): three new parameters, all optional; without them it answers as before.
        @BookType  EB self booking, TD travel desk, TC travel co-ordinator; NULL = all
        @Status    ACTIVE, INACTIVE or BLOCKED (the app's own statuses); NULL = all
                   ACTIVE = EMP_STATUS A or O (on leave), login not locked; BLOCKED = EMP_LOGIN_STATUS L; INACTIVE = the rest
        @Hierarchy 1: also return each employee's hierarchy values, and the level columns
      Result set 1 keeps its columns in the same places (0-12: EMP_RCODE ... Total, EMP_STATUS, EMP_LOGIN_STATUS)
      and adds column 13, Hierarchy ("<level master id>CHAR(31)<value name>" pairs joined by CHAR(30); NULL without @Hierarchy).
      New result set 2: Active, Inactive, Blocked counts (every filter but @Status).
      New result set 3: the hierarchy columns (MasterId, Name) in level order (empty without @Hierarchy).
      A caller that reads only result set 1 by position keeps working.

   2. dbo.P_EMP_V1_EXPORT (new, kind EXPORT): the same filters, in batches by EMP_RCODE so a 7-lakh-row corporate never
      travels as one answer:
        @AfterRcode 0 for the first batch, then the last EMP_RCODE received;  @BatchSize 1-5000 (default 5000)
      Result set 1: hierarchy columns (MasterId, Name), first batch only.
      Result set 2: up to @BatchSize rows, every value as display text: 16 columns (code ... updated by), then Hierarchy,
      then EMP_RCODE (the next @AfterRcode). Fewer rows than @BatchSize = the last batch.

   The CBT service must pass filter.bookType / status / hierarchy to P_EMP_V1_SEARCH, and map kind EXPORT to
   P_EMP_V1_EXPORT (filter.term / clientId / bookType / status / hierarchy / afterRcode / batchSize). Until it does,
   the page works as before and the new filters have no effect.

   Safe to run again (CREATE OR ALTER). Run with sqlcmd -I (QUOTED_IDENTIFIER ON).
   ===================================================================================== */
SET NOCOUNT ON;
GO

/* ----------------------------------------------------------------------------------------------------- SEARCH (employee list) */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_SEARCH
    @TenantId  CHAR(4),
    @UserId    VARCHAR(15),
    @Term      VARCHAR(100) = NULL,     -- starts-with on email, code, first or last name, or "first last"
    @ClientId  VARCHAR(15)  = NULL,
    @Offset    INT          = 0,
    @PageSize  INT          = 20,
    @BookType  VARCHAR(2)   = NULL,     -- EB, TD, TC
    @Status    VARCHAR(8)   = NULL,     -- ACTIVE, INACTIVE, BLOCKED
    @Hierarchy BIT          = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    SET @Offset = CASE WHEN @Offset < 0 THEN 0 ELSE ISNULL(@Offset, 0) END;
    SET @PageSize = CASE WHEN @PageSize BETWEEN 1 AND 100 THEN @PageSize ELSE 20 END;
    IF @BookType NOT IN ('EB', 'TD', 'TC') SET @BookType = NULL;
    IF @Status NOT IN ('ACTIVE', 'INACTIVE', 'BLOCKED') SET @Status = NULL;
    SET @Hierarchy = ISNULL(@Hierarchy, 0);

    DECLARE @t VARCHAR(120) = NULLIF(LTRIM(RTRIM(@Term)), '');
    DECLARE @sp INT = CHARINDEX(' ', ISNULL(@t, ''));
    DECLARE @p1 VARCHAR(120), @p2 VARCHAR(120);
    IF @sp > 0 SELECT @p1 = LEFT(@t, @sp - 1), @p2 = LTRIM(SUBSTRING(@t, @sp + 1, 120));
    -- escape LIKE wildcards so a term is always matched literally
    SET @t  = REPLACE(REPLACE(REPLACE(@t,  '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p1 = REPLACE(REPLACE(REPLACE(@p1, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p2 = REPLACE(REPLACE(REPLACE(@p2, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';

    -- 1. the page (columns 0-12 as before; 13 Hierarchy)
    SELECT e.EMP_RCODE, e.EMP_CLIENT_ID, c.CLI_LEGAL_NAME, e.EMP_TITLE, e.EMP_FIRST_NAME, e.EMP_LAST_NAME, e.EMP_EMAIL,
           e.EMP_EMPLOYEE_CODE, e.EMP_BOOK_TYPE, DATEADD(MINUTE, -330, e.EMP_CREATED_DATE) AS CreatedUtc,
           COUNT(*) OVER () AS Total, e.EMP_STATUS, e.EMP_LOGIN_STATUS,
           h.Txt AS Hierarchy
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = e.EMP_CLIENT_ID
    CROSS APPLY (SELECT CASE WHEN e.EMP_LOGIN_STATUS = 'L' THEN 'BLOCKED'
                             WHEN e.EMP_STATUS IN ('A', 'O') THEN 'ACTIVE' ELSE 'INACTIVE' END AS St) s
    OUTER APPLY (
        SELECT STRING_AGG(CAST(CONCAT(j.k, CHAR(31), ISNULL(lv.LVL_NAME, j.v)) AS NVARCHAR(MAX)), CHAR(30)) AS Txt
        FROM OPENJSON(CASE WHEN @Hierarchy = 1 AND ISJSON(e.EMP_LEVEL_DETAILS) = 1 THEN e.EMP_LEVEL_DETAILS END)
             WITH (k VARCHAR(20) '$.levelMasterId', v VARCHAR(20) '$.levelCode') j
        OUTER APPLY (SELECT TOP (1) l.LVL_NAME
                     FROM dbo.T_M_LEVEL l
                     WHERE l.LVL_TENANT_ID = @TenantId AND l.LVL_LEVEL_MASTER_ID = j.k AND l.LVL_CODE = j.v AND l.LVL_IS_DELETED = 0
                     ORDER BY CASE WHEN l.LVL_CLIENT_ID = e.EMP_CLIENT_ID THEN 0 ELSE 1 END, l.LVL_RCODE) lv
        WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL
    ) h
    WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID)
      AND (@ClientId IS NULL OR e.EMP_CLIENT_ID = @ClientId)
      AND (@BookType IS NULL OR e.EMP_BOOK_TYPE = @BookType)
      AND (@Status IS NULL OR s.St = @Status)
      AND (@t IS NULL OR e.EMP_EMAIL LIKE @t OR e.EMP_EMPLOYEE_CODE LIKE @t OR e.EMP_FIRST_NAME LIKE @t OR e.EMP_LAST_NAME LIKE @t
           OR (@p1 IS NOT NULL AND e.EMP_FIRST_NAME LIKE @p1 AND e.EMP_LAST_NAME LIKE @p2))
    ORDER BY e.EMP_CREATED_DATE DESC, e.EMP_RCODE DESC
    OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY
    OPTION (RECOMPILE);

    -- 2. counts by status: every filter but @Status
    SELECT ISNULL(SUM(CASE WHEN s.St = 'ACTIVE'   THEN 1 ELSE 0 END), 0) AS Active,
           ISNULL(SUM(CASE WHEN s.St = 'INACTIVE' THEN 1 ELSE 0 END), 0) AS Inactive,
           ISNULL(SUM(CASE WHEN s.St = 'BLOCKED'  THEN 1 ELSE 0 END), 0) AS Blocked
    FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
    CROSS APPLY (SELECT CASE WHEN e.EMP_LOGIN_STATUS = 'L' THEN 'BLOCKED'
                             WHEN e.EMP_STATUS IN ('A', 'O') THEN 'ACTIVE' ELSE 'INACTIVE' END AS St) s
    WHERE e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID)
      AND (@ClientId IS NULL OR e.EMP_CLIENT_ID = @ClientId)
      AND (@BookType IS NULL OR e.EMP_BOOK_TYPE = @BookType)
      AND (@t IS NULL OR e.EMP_EMAIL LIKE @t OR e.EMP_EMPLOYEE_CODE LIKE @t OR e.EMP_FIRST_NAME LIKE @t OR e.EMP_LAST_NAME LIKE @t
           OR (@p1 IS NOT NULL AND e.EMP_FIRST_NAME LIKE @p1 AND e.EMP_LAST_NAME LIKE @p2))
    OPTION (RECOMPILE);

    -- 3. hierarchy columns: levels with values for the chosen corporate (or its group), in level order
    SELECT hm.HIR_ID AS MasterId, MAX(hm.HIR_NAME) AS Name
    FROM dbo.T_M_LEVEL l
    JOIN dbo.T_M_HIERARCHY_MASTER hm ON hm.HIR_TENANT_ID = @TenantId AND hm.HIR_ID = l.LVL_LEVEL_MASTER_ID AND hm.HIR_IS_DELETED = 0
    WHERE @Hierarchy = 1 AND l.LVL_TENANT_ID = @TenantId AND l.LVL_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.T_M_CLIENT c
                  WHERE c.CLI_TENANT_ID = @TenantId AND (@ClientId IS NULL OR c.CLI_ID = @ClientId)
                    AND (c.CLI_ID = l.LVL_CLIENT_ID OR (c.CLI_CLIENT_GROUP_ID IS NOT NULL AND c.CLI_CLIENT_GROUP_ID = l.LVL_GROUP_ID))
                    AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
    GROUP BY hm.HIR_ID
    ORDER BY MIN(ISNULL(l.LVL_LEVEL_NO, 255)), MAX(hm.HIR_NAME);
END
GO

/* ----------------------------------------------------------------------------------------------------- EXPORT (Excel), in batches */
CREATE OR ALTER PROCEDURE dbo.P_EMP_V1_EXPORT
    @TenantId   CHAR(4),
    @UserId     VARCHAR(15),
    @Term       VARCHAR(100) = NULL,
    @ClientId   VARCHAR(15)  = NULL,
    @BookType   VARCHAR(2)   = NULL,
    @Status     VARCHAR(8)   = NULL,
    @Hierarchy  BIT          = 0,
    @AfterRcode BIGINT       = 0,       -- 0: first batch; then the last EMP_RCODE received
    @BatchSize  INT          = 5000
AS
BEGIN
    SET NOCOUNT ON;
    IF @TenantId IS NULL OR @TenantId NOT LIKE 'AA[0-9][0-9]' THROW 50201, 'Tenant must be a code like AA04.', 1;
    IF @BookType NOT IN ('EB', 'TD', 'TC') SET @BookType = NULL;
    IF @Status NOT IN ('ACTIVE', 'INACTIVE', 'BLOCKED') SET @Status = NULL;
    SET @Hierarchy = ISNULL(@Hierarchy, 0);
    SET @AfterRcode = CASE WHEN @AfterRcode > 0 THEN @AfterRcode ELSE 0 END;
    SET @BatchSize = CASE WHEN @BatchSize BETWEEN 1 AND 5000 THEN @BatchSize ELSE 5000 END;

    DECLARE @t VARCHAR(120) = NULLIF(LTRIM(RTRIM(@Term)), '');
    DECLARE @sp INT = CHARINDEX(' ', ISNULL(@t, ''));
    DECLARE @p1 VARCHAR(120), @p2 VARCHAR(120);
    IF @sp > 0 SELECT @p1 = LEFT(@t, @sp - 1), @p2 = LTRIM(SUBSTRING(@t, @sp + 1, 120));
    SET @t  = REPLACE(REPLACE(REPLACE(@t,  '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p1 = REPLACE(REPLACE(REPLACE(@p1, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';
    SET @p2 = REPLACE(REPLACE(REPLACE(@p2, '[', '[[]'), '%', '[%]'), '_', '[_]') + '%';

    -- 1. hierarchy columns, first batch only
    SELECT hm.HIR_ID AS MasterId, MAX(hm.HIR_NAME) AS Name
    FROM dbo.T_M_LEVEL l
    JOIN dbo.T_M_HIERARCHY_MASTER hm ON hm.HIR_TENANT_ID = @TenantId AND hm.HIR_ID = l.LVL_LEVEL_MASTER_ID AND hm.HIR_IS_DELETED = 0
    WHERE @Hierarchy = 1 AND @AfterRcode = 0 AND l.LVL_TENANT_ID = @TenantId AND l.LVL_IS_DELETED = 0
      AND EXISTS (SELECT 1 FROM dbo.T_M_CLIENT c
                  WHERE c.CLI_TENANT_ID = @TenantId AND (@ClientId IS NULL OR c.CLI_ID = @ClientId)
                    AND (c.CLI_ID = l.LVL_CLIENT_ID OR (c.CLI_CLIENT_GROUP_ID IS NOT NULL AND c.CLI_CLIENT_GROUP_ID = l.LVL_GROUP_ID))
                    AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = c.CLI_ID))
    GROUP BY hm.HIR_ID
    ORDER BY MIN(ISNULL(l.LVL_LEVEL_NO, 255)), MAX(hm.HIR_NAME);

    -- 2. the next batch: keys first (by EMP_RCODE, the clustered key), then only those rows in full
    WITH K AS (
        SELECT TOP (@BatchSize) e.EMP_RCODE
        FROM dbo.T_M_EMPLOYEE_DETAILS_V1 e
        CROSS APPLY (SELECT CASE WHEN e.EMP_LOGIN_STATUS = 'L' THEN 'BLOCKED'
                                 WHEN e.EMP_STATUS IN ('A', 'O') THEN 'ACTIVE' ELSE 'INACTIVE' END AS St) s
        WHERE e.EMP_RCODE > @AfterRcode AND e.EMP_TENANT_ID = @TenantId AND e.EMP_IS_DELETED = 0
          AND EXISTS (SELECT 1 FROM dbo.F_USER_VISIBLE_CLIENTS(@UserId, NULL) v WHERE v.CLI_ID = e.EMP_CLIENT_ID)
          AND (@ClientId IS NULL OR e.EMP_CLIENT_ID = @ClientId)
          AND (@BookType IS NULL OR e.EMP_BOOK_TYPE = @BookType)
          AND (@Status IS NULL OR s.St = @Status)
          AND (@t IS NULL OR e.EMP_EMAIL LIKE @t OR e.EMP_EMPLOYEE_CODE LIKE @t OR e.EMP_FIRST_NAME LIKE @t OR e.EMP_LAST_NAME LIKE @t
               OR (@p1 IS NOT NULL AND e.EMP_FIRST_NAME LIKE @p1 AND e.EMP_LAST_NAME LIKE @p2))
        ORDER BY e.EMP_RCODE
    )
    SELECT CAST(e.EMP_EMPLOYEE_CODE AS NVARCHAR(100)) AS EmployeeCode, CAST(e.EMP_TITLE AS NVARCHAR(20)) AS Title,
           CAST(e.EMP_FIRST_NAME AS NVARCHAR(200)) AS FirstName, CAST(e.EMP_LAST_NAME AS NVARCHAR(200)) AS LastName,
           CAST(e.EMP_EMAIL AS NVARCHAR(200)) AS Email, CAST(e.EMP_PHONE_NO AS NVARCHAR(50)) AS Mobile,
           CAST(e.EMP_CLIENT_ID AS NVARCHAR(20)) AS CorporateId, CAST(c.CLI_LEGAL_NAME AS NVARCHAR(1000)) AS Corporate,
           CASE e.EMP_BOOK_TYPE WHEN 'EB' THEN N'Self booking' WHEN 'TD' THEN N'Travel desk' WHEN 'TC' THEN N'Travel co-ordinator'
                ELSE CAST(e.EMP_BOOK_TYPE AS NVARCHAR(10)) END AS BookType,
           CASE WHEN e.EMP_LOGIN_STATUS = 'L' THEN N'Blocked' WHEN e.EMP_STATUS = 'A' THEN N'Active' WHEN e.EMP_STATUS = 'O' THEN N'On leave'
                ELSE N'Inactive' END AS Status,
           CASE e.EMP_LOGIN_STATUS WHEN 'A' THEN N'Allowed' WHEN 'D' THEN N'Disabled' WHEN 'L' THEN N'Locked' WHEN 'I' THEN N'Not allowed'
                ELSE CAST(e.EMP_LOGIN_STATUS AS NVARCHAR(10)) END AS LoginStatus,
           CAST(CONVERT(VARCHAR(10), e.EMP_DATE_OF_JOINING, 105) AS NVARCHAR(10)) AS DateOfJoining,
           CAST(CONVERT(VARCHAR(10), e.EMP_CREATED_DATE, 105) + ' ' + CONVERT(VARCHAR(5), e.EMP_CREATED_DATE, 108) AS NVARCHAR(20)) AS CreatedDate,
           CAST(e.EMP_CREATED_BY AS NVARCHAR(100)) AS CreatedBy,
           CAST(CONVERT(VARCHAR(10), e.EMP_UPDATED_DATE, 105) + ' ' + CONVERT(VARCHAR(5), e.EMP_UPDATED_DATE, 108) AS NVARCHAR(20)) AS UpdatedDate,
           CAST(e.EMP_UPDATED_BY AS NVARCHAR(100)) AS UpdatedBy,
           h.Txt AS Hierarchy,
           e.EMP_RCODE
    FROM K
    JOIN dbo.T_M_EMPLOYEE_DETAILS_V1 e ON e.EMP_RCODE = K.EMP_RCODE
    JOIN dbo.T_M_CLIENT c ON c.CLI_TENANT_ID = @TenantId AND c.CLI_ID = e.EMP_CLIENT_ID
    OUTER APPLY (
        SELECT STRING_AGG(CAST(CONCAT(j.k, CHAR(31), ISNULL(lv.LVL_NAME, j.v)) AS NVARCHAR(MAX)), CHAR(30)) AS Txt
        FROM OPENJSON(CASE WHEN @Hierarchy = 1 AND ISJSON(e.EMP_LEVEL_DETAILS) = 1 THEN e.EMP_LEVEL_DETAILS END)
             WITH (k VARCHAR(20) '$.levelMasterId', v VARCHAR(20) '$.levelCode') j
        OUTER APPLY (SELECT TOP (1) l.LVL_NAME
                     FROM dbo.T_M_LEVEL l
                     WHERE l.LVL_TENANT_ID = @TenantId AND l.LVL_LEVEL_MASTER_ID = j.k AND l.LVL_CODE = j.v AND l.LVL_IS_DELETED = 0
                     ORDER BY CASE WHEN l.LVL_CLIENT_ID = e.EMP_CLIENT_ID THEN 0 ELSE 1 END, l.LVL_RCODE) lv
        WHERE NULLIF(j.k, '') IS NOT NULL AND NULLIF(j.v, '') IS NOT NULL
    ) h
    ORDER BY e.EMP_RCODE
    OPTION (RECOMPILE);
END
GO
