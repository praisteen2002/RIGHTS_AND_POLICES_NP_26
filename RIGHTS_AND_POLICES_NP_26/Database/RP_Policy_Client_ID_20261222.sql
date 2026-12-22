/* =====================================================================================================
   T_M_RP_POLICY: adds the client ID (corporate) of a policy.
     RPP_CLIENT_ID VARCHAR(15) NULL, the same type as T_M_CORPORATE_RIGHTS.CPR_CLIENT_ID. NULL = no client set.
   usp_RP_GetPolicies returns it as POL_CLIENT_ID.
   usp_RP_SavePolicy takes it as @ClientId (optional): not sent = the stored value is kept, '' = cleared.
   The current CBT service keeps working: it does not send @ClientId and ignores the extra column.
   No existing row is changed. Safe to run again.
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
PRINT 'Database: ' + DB_NAME();
IF COL_LENGTH('dbo.T_M_RP_POLICY', 'RPP_CLIENT_ID') IS NULL
    ALTER TABLE dbo.T_M_RP_POLICY ADD RPP_CLIENT_ID VARCHAR(15) NULL;
GO
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetPolicies
    @TenantId CHAR(4)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT RPP_POLICY_NO AS POL_ID, RPP_NAME AS POL_NAME, RPP_DESCRIPTION AS POL_DESCRIPTION, RPP_COLOR AS POL_COLOR, RPP_STATUS AS POL_STATUS,
           RPP_PRODUCTS AS POL_PRODUCTS, RPP_RULES AS POL_RULES, RPP_CREATED_ON AS POL_CREATED_ON, RPP_UPDATED_ON AS POL_UPDATED_ON,
           RPP_CLIENT_ID AS POL_CLIENT_ID
    FROM dbo.T_M_RP_POLICY WITH (NOLOCK)
    WHERE RPP_TENANT_ID = @TenantId AND RPP_IS_DELETED = 0
    ORDER BY RPP_POLICY_NO;
END
GO
/* Saves one policy (@Id = the policy number); @Delete = 1 soft-deletes it. Returns Action = INSERT | UPDATE | DELETE | NONE. */
CREATE OR ALTER PROCEDURE dbo.usp_RP_SavePolicy
    @Id          INT,
    @Name        NVARCHAR(200)  = NULL,
    @Description NVARCHAR(1000) = NULL,
    @Color       VARCHAR(20)    = NULL,
    @Status      VARCHAR(10)    = 'Active',
    @Products    NVARCHAR(400)  = N'[]',
    @Rules       NVARCHAR(MAX)  = N'[]',
    @CreatedOn   VARCHAR(40)    = NULL,
    @UpdatedOn   VARCHAR(40)    = NULL,
    @User        VARCHAR(50),
    @Delete      BIT            = 0,
    @TenantId    CHAR(4),
    @ClientId    VARCHAR(15)    = NULL   -- the corporate; NULL = keep the stored one, '' = clear it
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF ISNULL(@TenantId, '') = '' THROW 50014, 'usp_RP_SavePolicy: @TenantId is required.', 1;
    DECLARE @Action VARCHAR(10) = 'NONE', @By VARCHAR(15) = LEFT(@User, 15),
            @Now DATETIME2(7) = CONVERT(DATETIME2(7), SYSDATETIMEOFFSET() AT TIME ZONE 'India Standard Time');

    BEGIN TRANSACTION;
    IF @Delete = 1
    BEGIN
        UPDATE dbo.T_M_RP_POLICY SET RPP_IS_DELETED = 1, RPP_UPDATED_BY = @By, RPP_UPDATED_DATE = @Now
        WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id AND RPP_IS_DELETED = 0;
        IF @@ROWCOUNT > 0 SET @Action = 'DELETE';
    END
    ELSE
    BEGIN
        IF ISNULL(@Name, N'') = N'' THROW 50011, 'usp_RP_SavePolicy: @Name is required.', 1;
        DECLARE @WasDeleted BIT;
        SELECT @WasDeleted = RPP_IS_DELETED FROM dbo.T_M_RP_POLICY WITH (UPDLOCK, SERIALIZABLE) WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id;
        IF @WasDeleted IS NOT NULL
        BEGIN
            -- a deleted policy number that is used again is a new policy: it does not keep the old client
            UPDATE dbo.T_M_RP_POLICY
            SET RPP_NAME = @Name, RPP_DESCRIPTION = @Description, RPP_COLOR = @Color, RPP_STATUS = @Status,
                RPP_PRODUCTS = ISNULL(@Products, N'[]'), RPP_RULES = ISNULL(@Rules, N'[]'), RPP_CREATED_ON = @CreatedOn, RPP_UPDATED_ON = @UpdatedOn,
                RPP_CLIENT_ID = CASE WHEN @ClientId IS NULL AND @WasDeleted = 0 THEN RPP_CLIENT_ID ELSE NULLIF(LTRIM(RTRIM(@ClientId)), '') END,
                RPP_IS_DELETED = 0, RPP_UPDATED_BY = @By, RPP_UPDATED_DATE = @Now
            WHERE RPP_TENANT_ID = @TenantId AND RPP_POLICY_NO = @Id;
            SET @Action = CASE WHEN @WasDeleted = 1 THEN 'INSERT' ELSE 'UPDATE' END;
        END
        ELSE
        BEGIN
            INSERT dbo.T_M_RP_POLICY (RPP_TENANT_ID, RPP_ID, RPP_POLICY_NO, RPP_NAME, RPP_DESCRIPTION, RPP_COLOR, RPP_STATUS, RPP_PRODUCTS, RPP_RULES,
                                      RPP_CREATED_ON, RPP_UPDATED_ON, RPP_CREATED_BY, RPP_CREATED_DATE, RPP_CLIENT_ID)
            VALUES (@TenantId, dbo.F_ROW_ID(@TenantId, NEXT VALUE FOR dbo.SEQ_RPP), @Id, @Name, @Description, @Color, @Status,
                    ISNULL(@Products, N'[]'), ISNULL(@Rules, N'[]'), @CreatedOn, @UpdatedOn, @By, @Now, NULLIF(LTRIM(RTRIM(@ClientId)), ''));
            SET @Action = 'INSERT';
        END
    END
    COMMIT TRANSACTION;
    SELECT Action = @Action;
END
GO
SELECT TOP 10 RPP_TENANT_ID, RPP_CLIENT_ID, RPP_POLICY_NO, RPP_NAME, RPP_STATUS, RPP_IS_DELETED FROM dbo.T_M_RP_POLICY WITH (NOLOCK);
GO
