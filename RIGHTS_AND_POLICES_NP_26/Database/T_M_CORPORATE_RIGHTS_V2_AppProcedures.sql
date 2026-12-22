/* =====================================================================================================
   Stored procedures the Rights & Policies app uses for T_M_CORPORATE_RIGHTS_V2     (SQL Server 2016 SP1+)
   -----------------------------------------------------------------------------------------------------
   Rights are stored one row per left-menu item of the General Rights screen:
       CPR_PRODUCT_ID  COMMON, AIR, HOTEL, CAR, BUS, TRAIN, INSURANCE, VISA
       CPR_MODULE_ID   BOOKING_ACTIONS, DOMESTIC_FLIGHT, ...
       CPR_RIGHTS_VALUE {"Allow Cancellation":"Y","Accept Fare Rule":"N", "Right with settings":{"Enabled":"Y",...}}
   A group row holds what the group sets; a corporate / hierarchy / employee row holds only the rights set
   there (a right missing from it is inherited).

     dbo.usp_RP_GetRights        every row of the given products (the app reads them once at start-up)
     dbo.usp_RP_SaveRightsMenu   one menu row: update it, insert it, or (with @Value = NULL) delete it

   The same two procedures read and write the other rows the app keeps in T_M_CORPORATE_RIGHTS_V2:
       POLICY    / POLICY_<RULE>                 one row per rule of the policy assigned to a group / corporate /
                                                 hierarchy / employee: {"policyId":5,"policy":"Name","action":...,
                                                 "products":["AIR"],"params":{...},"productRules":{...}}
       APPROVER  / APPROVER_SETUP[_<PRODUCT>]    the approver set-up of a hierarchy or employee (all products, or one):
                                                 {"productWise":true,"groups":[{"products":[...],"bookType":"T",
                                                 "approvers":[{"empId":"U001923","type":"Approval","serial":false,...}]}],...}

   Two small tables of the app's own:
     dbo.T_M_RP_POLICY_V2       the policies themselves (name, colour, status, products, rules)
       dbo.usp_RP_GetPolicies / dbo.usp_RP_SavePolicy
     dbo.T_M_RP_ACTIVITY_V2     the app's "recent activity" list
       dbo.usp_RP_GetActivity / dbo.usp_RP_AddActivity

   Run once on the database (RBT_APP_BETA). Safe to run again (tables only created when missing; CREATE OR ALTER).
   ===================================================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* -----------------------------------------------------------------------------------------------------
   dbo.usp_RP_GetRights
     @Products   comma-separated product codes, e.g. 'COMMON,AIR,HOTEL'. NULL = every product.
     @TenantId   the tenant whose rows to read (CPR_TENANT_ID: RBT, Riya...); default RBT.
   EXEC dbo.usp_RP_GetRights @Products = 'COMMON,AIR,HOTEL,CAR,BUS,TRAIN,INSURANCE,VISA';
   ----------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RP_GetRights
    @Products VARCHAR(400) = NULL,
    @TenantId VARCHAR(20)  = 'RBT'
AS
BEGIN
    SET NOCOUNT ON;

    SELECT r.CPR_GROUP_ID, r.CPR_CLIENT_ID, r.CPR_LEVELS, r.CPR_EMP_ID,
           r.CPR_PRODUCT_ID, r.CPR_MODULE_ID, r.CPR_RIGHTS_VALUE
    FROM dbo.T_M_CORPORATE_RIGHTS_V2 r WITH (NOLOCK)
    WHERE r.CPR_TENANT_ID = @TenantId
      AND (@Products IS NULL
       OR r.CPR_PRODUCT_ID IN (SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Products, ',')));
END
GO

/* -----------------------------------------------------------------------------------------------------
   dbo.usp_RP_SaveRightsMenu  -  one menu row of one "who"
     Who        @GroupId; @ClientId '' = group default; @Levels (hierarchy) or @EmpId (employee) for lower rows
     What       @ProductId + @ModuleId
     @Value     the menu's JSON; NULL deletes the row (everything in that menu inherited again)
     @TenantId  the tenant the row belongs to (CPR_TENANT_ID: RBT, Riya...); default RBT
     Returns    Action = INSERT | UPDATE | DELETE | NONE

   EXEC dbo.usp_RP_SaveRightsMenu @GroupId = 'GRP001', @ClientId = '', @ProductId = 'COMMON',
        @ModuleId = 'BOOKING_ACTIONS', @Value = N'{"Allow Cancellation":"Y","Accept Fare Rule":"N"}', @User = 'admin';
   ----------------------------------------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RP_SaveRightsMenu
    @GroupId   VARCHAR(20),
    @BranchId  VARCHAR(20)    = NULL,
    @ClientId  VARCHAR(20)    = '',
    @Levels    VARCHAR(400)   = '',
    @LevelText NVARCHAR(1000) = NULL,
    @EmpId     VARCHAR(20)    = '',
    @EmpMail   NVARCHAR(256)  = NULL,
    @ProductId VARCHAR(30),
    @ModuleId  VARCHAR(100),
    @Value     NVARCHAR(MAX)  = NULL,
    @User      VARCHAR(50),
    @TenantId  VARCHAR(20)    = 'RBT'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT @TenantId = ISNULL(NULLIF(@TenantId, ''), 'RBT');
    SELECT @ClientId = ISNULL(@ClientId, ''), @Levels = ISNULL(@Levels, ''), @EmpId = ISNULL(@EmpId, '');

    IF ISNULL(@GroupId, '') = '' OR ISNULL(@ProductId, '') = '' OR ISNULL(@ModuleId, '') = ''
        THROW 50001, 'usp_RP_SaveRightsMenu: @GroupId, @ProductId and @ModuleId are required.', 1;
    IF @Value IS NOT NULL AND ISJSON(@Value) = 0
        THROW 50002, 'usp_RP_SaveRightsMenu: @Value must be a JSON object.', 1;

    DECLARE @Action VARCHAR(10) = 'NONE';

    IF @Value IS NULL
    BEGIN
        DELETE dbo.T_M_CORPORATE_RIGHTS_V2
        WHERE CPR_TENANT_ID = @TenantId AND CPR_GROUP_ID = @GroupId AND CPR_CLIENT_ID = @ClientId AND CPR_LEVELS = @Levels AND CPR_EMP_ID = @EmpId
          AND CPR_PRODUCT_ID = @ProductId AND CPR_MODULE_ID = @ModuleId;
        IF @@ROWCOUNT > 0 SET @Action = 'DELETE';
    END
    ELSE
    BEGIN
        UPDATE dbo.T_M_CORPORATE_RIGHTS_V2 WITH (UPDLOCK, SERIALIZABLE)
        SET CPR_RIGHTS_VALUE = @Value, CPR_BRANCH_ID = @BranchId, CPR_LEVEL_TEXT = @LevelText, CPR_EMP_MAILID = @EmpMail,
            CPR_UPDATED_BY = @User, CPR_UPDATED_DATE = GETDATE()
        WHERE CPR_TENANT_ID = @TenantId AND CPR_GROUP_ID = @GroupId AND CPR_CLIENT_ID = @ClientId AND CPR_LEVELS = @Levels AND CPR_EMP_ID = @EmpId
          AND CPR_PRODUCT_ID = @ProductId AND CPR_MODULE_ID = @ModuleId;

        IF @@ROWCOUNT > 0 SET @Action = 'UPDATE';
        ELSE
        BEGIN
            INSERT dbo.T_M_CORPORATE_RIGHTS_V2
                (CPR_TENANT_ID, CPR_GROUP_ID, CPR_BRANCH_ID, CPR_CLIENT_ID, CPR_LEVELS, CPR_LEVEL_TEXT, CPR_EMP_ID, CPR_EMP_MAILID,
                 CPR_PRODUCT_ID, CPR_MODULE_ID, CPR_RIGHTS_VALUE, CPR_CREATED_BY)
            VALUES (@TenantId, @GroupId, @BranchId, @ClientId, @Levels, @LevelText, @EmpId, @EmpMail,
                    @ProductId, @ModuleId, @Value, @User);
            SET @Action = 'INSERT';
        END
    END

    SELECT Action = @Action;
END
GO

/* =====================================================================================================
   dbo.T_M_RP_POLICY_V2  -  the policies (what the policy editor saves)
     POL_PRODUCTS  JSON array of products: ["Air","Hotel"]
     POL_RULES     JSON array of the rules switched on:
                   [{"Key":"basedOnAmount","Product":"All","Action":"Exceptional Approval","Params":{...}}, ...]
   Where a policy applies is not here: see the POLICY rows of T_M_CORPORATE_RIGHTS_V2 ("policyId").
   ===================================================================================================== */
IF OBJECT_ID(N'dbo.T_M_RP_POLICY_V2', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_RP_POLICY_V2
    (
        POL_ID           INT            NOT NULL,
        POL_NAME         NVARCHAR(200)  NOT NULL,
        POL_DESCRIPTION  NVARCHAR(1000) NULL,
        POL_COLOR        VARCHAR(20)    NULL,
        POL_STATUS       VARCHAR(10)    NOT NULL,
        POL_PRODUCTS     NVARCHAR(400)  NOT NULL CONSTRAINT DF_POL_V2_PRODUCTS DEFAULT (N'[]'),
        POL_RULES        NVARCHAR(MAX)  NOT NULL CONSTRAINT DF_POL_V2_RULES DEFAULT (N'[]'),
        POL_CREATED_ON   VARCHAR(40)    NULL,          -- as shown in the app (ISO 8601)
        POL_UPDATED_ON   VARCHAR(40)    NULL,
        POL_CREATED_BY   VARCHAR(50)    NOT NULL,
        POL_CREATED_DATE DATETIME       NOT NULL CONSTRAINT DF_POL_V2_CREATED DEFAULT (GETDATE()),
        POL_UPDATED_BY   VARCHAR(50)    NULL,
        POL_UPDATED_DATE DATETIME       NULL,
        CONSTRAINT PK_T_M_RP_POLICY_V2 PRIMARY KEY CLUSTERED (POL_ID),
        CONSTRAINT CK_POL_V2_STATUS   CHECK (POL_STATUS IN ('Active', 'Draft')),
        CONSTRAINT CK_POL_V2_PRODUCTS CHECK (ISJSON(POL_PRODUCTS) = 1 AND LEFT(LTRIM(POL_PRODUCTS), 1) = N'['),
        CONSTRAINT CK_POL_V2_RULES    CHECK (ISJSON(POL_RULES) = 1 AND LEFT(LTRIM(POL_RULES), 1) = N'[')
    );
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_RP_GetPolicies
AS
BEGIN
    SET NOCOUNT ON;
    SELECT POL_ID, POL_NAME, POL_DESCRIPTION, POL_COLOR, POL_STATUS, POL_PRODUCTS, POL_RULES, POL_CREATED_ON, POL_UPDATED_ON
    FROM dbo.T_M_RP_POLICY_V2 WITH (NOLOCK)
    ORDER BY POL_ID;
END
GO

/* Saves one policy; @Delete = 1 removes it. Returns Action = INSERT | UPDATE | DELETE | NONE. */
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
    @Delete      BIT            = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Action VARCHAR(10) = 'NONE';

    IF @Delete = 1
    BEGIN
        DELETE dbo.T_M_RP_POLICY_V2 WHERE POL_ID = @Id;
        IF @@ROWCOUNT > 0 SET @Action = 'DELETE';
    END
    ELSE
    BEGIN
        IF ISNULL(@Name, N'') = N''
            THROW 50011, 'usp_RP_SavePolicy: @Name is required.', 1;
        UPDATE dbo.T_M_RP_POLICY_V2 WITH (UPDLOCK, SERIALIZABLE)
        SET POL_NAME = @Name, POL_DESCRIPTION = @Description, POL_COLOR = @Color, POL_STATUS = @Status,
            POL_PRODUCTS = ISNULL(@Products, N'[]'), POL_RULES = ISNULL(@Rules, N'[]'),
            POL_CREATED_ON = @CreatedOn, POL_UPDATED_ON = @UpdatedOn, POL_UPDATED_BY = @User, POL_UPDATED_DATE = GETDATE()
        WHERE POL_ID = @Id;
        IF @@ROWCOUNT > 0 SET @Action = 'UPDATE';
        ELSE
        BEGIN
            INSERT dbo.T_M_RP_POLICY_V2 (POL_ID, POL_NAME, POL_DESCRIPTION, POL_COLOR, POL_STATUS, POL_PRODUCTS, POL_RULES,
                                         POL_CREATED_ON, POL_UPDATED_ON, POL_CREATED_BY)
            VALUES (@Id, @Name, @Description, @Color, @Status, ISNULL(@Products, N'[]'), ISNULL(@Rules, N'[]'),
                    @CreatedOn, @UpdatedOn, @User);
            SET @Action = 'INSERT';
        END
    END
    SELECT Action = @Action;
END
GO

/* =====================================================================================================
   dbo.T_M_RP_ACTIVITY_V2  -  the app's "recent activity" list (the newest 500 are kept)
   ===================================================================================================== */
IF OBJECT_ID(N'dbo.T_M_RP_ACTIVITY_V2', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.T_M_RP_ACTIVITY_V2
    (
        ACT_ID           INT IDENTITY(1, 1) NOT NULL,
        ACT_AT           VARCHAR(40)    NOT NULL,      -- when, as the app shows it (ISO 8601, UTC)
        ACT_KIND         VARCHAR(30)    NOT NULL,      -- rights, policy, assign, approvers...
        ACT_TEXT         NVARCHAR(1000) NOT NULL,
        ACT_CREATED_BY   VARCHAR(50)    NOT NULL,
        ACT_CREATED_DATE DATETIME       NOT NULL CONSTRAINT DF_ACT_V2_CREATED DEFAULT (GETDATE()),
        CONSTRAINT PK_T_M_RP_ACTIVITY_V2 PRIMARY KEY CLUSTERED (ACT_ID)
    );
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_RP_GetActivity
    @Top INT = 60
AS
BEGIN
    SET NOCOUNT ON;
    SELECT TOP (@Top) ACT_AT, ACT_KIND, ACT_TEXT
    FROM dbo.T_M_RP_ACTIVITY_V2 WITH (NOLOCK)
    ORDER BY ACT_ID DESC;
END
GO

CREATE OR ALTER PROCEDURE dbo.usp_RP_AddActivity
    @At   VARCHAR(40),
    @Kind VARCHAR(30),
    @Text NVARCHAR(1000),
    @User VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.T_M_RP_ACTIVITY_V2 (ACT_AT, ACT_KIND, ACT_TEXT, ACT_CREATED_BY) VALUES (@At, @Kind, @Text, @User);
    DELETE dbo.T_M_RP_ACTIVITY_V2 WHERE ACT_ID <= (SELECT MAX(ACT_ID) - 500 FROM dbo.T_M_RP_ACTIVITY_V2);
END
GO