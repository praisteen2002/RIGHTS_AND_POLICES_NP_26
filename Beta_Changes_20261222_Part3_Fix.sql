/* Remaining step of Beta_Changes_20261222.sql: P_EMP_V1_SEARCH and P_EMP_V1_SAVE.
   Run it on the same database where that file stopped at #Patch. Safe to run again. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
PRINT @@SERVERNAME + ' / ' + DB_NAME();
GO
/* P_EMP_V1_SEARCH: changes one text and keeps everything else as it is in this database. */
DECLARE @d NVARCHAR(MAX) = OBJECT_DEFINITION(OBJECT_ID(N'dbo.P_EMP_V1_SEARCH')), @p INT, @c INT,
        @Old NVARCHAR(400) = N'COUNT(*) OVER () AS Total',
        @New NVARCHAR(400) = N'COUNT(*) OVER () AS Total, e.EMP_STATUS, e.EMP_LOGIN_STATUS';
IF @d IS NULL THROW 50290, 'P_EMP_V1_SEARCH was not found.', 1;
IF CHARINDEX(@New, @d) > 0
    PRINT 'P_EMP_V1_SEARCH: already changed.';
ELSE
BEGIN
    IF (DATALENGTH(@d) - DATALENGTH(REPLACE(@d, @Old, N''))) <> DATALENGTH(@Old)
        THROW 50291, 'P_EMP_V1_SEARCH differs from the expected version; it was not changed.', 1;
    SET @d = REPLACE(@d, @Old, @New);
    SET @p = CHARINDEX(N'PROCEDURE dbo.P_EMP_V1_SEARCH', @d);
    SET @c = CASE WHEN @p > 0 THEN @p - CHARINDEX(N'ETAERC', REVERSE(LEFT(@d, @p - 1))) - 5 ELSE 0 END;   -- the CREATE before it
    IF @p = 0 OR @c < 1 OR SUBSTRING(@d, @c, 6) <> N'CREATE' OR LTRIM(SUBSTRING(@d, @c + 6, @p - @c - 6)) <> N''
        THROW 50292, 'P_EMP_V1_SEARCH: CREATE PROCEDURE was not found; it was not changed.', 1;
    SET @d = STUFF(@d, @c, @p - @c, N'ALTER ');
    EXEC sys.sp_executesql @d;
    PRINT 'P_EMP_V1_SEARCH: changed.';
END
GO

/* P_EMP_V1_SAVE: changes one text and keeps everything else as it is in this database. */
DECLARE @d NVARCHAR(MAX) = OBJECT_DEFINITION(OBJECT_ID(N'dbo.P_EMP_V1_SAVE')), @p INT, @c INT,
        @Old NVARCHAR(400) = N'SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN @AllowLogin = 1 THEN',
        @New NVARCHAR(400) = N'SET EMP_USERNAME = @Email, EMP_LOGIN_STATUS = CASE WHEN EMP_LOGIN_STATUS = ''L'' OR EMP_STATUS = ''E'' THEN EMP_LOGIN_STATUS WHEN @AllowLogin = 1 THEN';
IF @d IS NULL THROW 50290, 'P_EMP_V1_SAVE was not found.', 1;
IF CHARINDEX(@New, @d) > 0
    PRINT 'P_EMP_V1_SAVE: already changed.';
ELSE
BEGIN
    IF (DATALENGTH(@d) - DATALENGTH(REPLACE(@d, @Old, N''))) <> DATALENGTH(@Old)
        THROW 50291, 'P_EMP_V1_SAVE differs from the expected version; it was not changed.', 1;
    SET @d = REPLACE(@d, @Old, @New);
    SET @p = CHARINDEX(N'PROCEDURE dbo.P_EMP_V1_SAVE', @d);
    SET @c = CASE WHEN @p > 0 THEN @p - CHARINDEX(N'ETAERC', REVERSE(LEFT(@d, @p - 1))) - 5 ELSE 0 END;   -- the CREATE before it
    IF @p = 0 OR @c < 1 OR SUBSTRING(@d, @c, 6) <> N'CREATE' OR LTRIM(SUBSTRING(@d, @c + 6, @p - @c - 6)) <> N''
        THROW 50292, 'P_EMP_V1_SAVE: CREATE PROCEDURE was not found; it was not changed.', 1;
    SET @d = STUFF(@d, @c, @p - @c, N'ALTER ');
    EXEC sys.sp_executesql @d;
    PRINT 'P_EMP_V1_SAVE: changed.';
END
GO

/* ############################################ CHECK ############################################ */
SELECT Change = N'1. T_M_RP_POLICY.RPP_CLIENT_ID', InPlace = CASE WHEN COL_LENGTH('dbo.T_M_RP_POLICY', 'RPP_CLIENT_ID') IS NOT NULL THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'1. usp_RP_GetPolicies returns it', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.usp_RP_GetPolicies')) LIKE '%RPP[_]CLIENT[_]ID%' THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'1. usp_RP_SavePolicy saves it', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.usp_RP_SavePolicy')) LIKE '%@ClientId%' THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'2. RPP_CLIENT_ID after RPP_TENANT_ID', CASE WHEN EXISTS (SELECT 1 FROM sys.columns t JOIN sys.columns c ON c.object_id = t.object_id AND c.column_id = t.column_id + 1
                 WHERE t.object_id = OBJECT_ID('dbo.T_M_RP_POLICY') AND t.name = 'RPP_TENANT_ID' AND c.name = 'RPP_CLIENT_ID') THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'3. P_EMP_V1_STATUS', CASE WHEN OBJECT_ID('dbo.P_EMP_V1_STATUS') IS NOT NULL THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'3. P_EMP_V1_SEARCH returns the status', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.P_EMP_V1_SEARCH')) LIKE '%AS Total, e.EMP[_]STATUS%' THEN 'YES' ELSE 'NO' END
UNION ALL SELECT N'3. P_EMP_V1_SAVE keeps a block', CASE WHEN OBJECT_DEFINITION(OBJECT_ID('dbo.P_EMP_V1_SAVE')) LIKE '%EMP[_]LOGIN[_]STATUS = ''L'' OR EMP[_]STATUS = ''E''%' THEN 'YES' ELSE 'NO' END;
GO
