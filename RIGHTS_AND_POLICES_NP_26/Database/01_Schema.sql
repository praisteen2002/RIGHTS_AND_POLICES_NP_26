/* =====================================================================================================
   Rights & Policies - database schema (SQL Server 2016 or later)
   -----------------------------------------------------------------------------------------------------
   Run order:  01_Schema.sql  ->  02_Procedures.sql  ->  03_SeedCatalog.sql

   Layout
     1. Modules & rights catalogue   rp.Module, rp.RightCategory, rp.[Right], rp.RightModule, rp.RightField
     2. Organisation & hierarchies   rp.[Group], rp.Corporate, rp.Hierarchy, rp.HierarchyValue,
                                     rp.Employee, rp.EmployeeHierarchyValue, rp.HierarchyCombo, rp.HierarchyComboValue
     3. Scopes                       rp.ScopeType, rp.ConfigScope   (who a setting is for)
     4. Rights values                rp.RightValue  <- the ONE table every configured right is saved in
                                     rp.RightValueLog (history, filled automatically by the save procedure)

   Adding a new module  = 1 row in rp.Module.
   Adding a new right   = 1 row in rp.[Right] (+ its rows in rp.RightField when it has settings).
   No table or column changes are ever needed for new modules or rights.
   ===================================================================================================== */

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF SCHEMA_ID(N'rp') IS NULL EXEC (N'CREATE SCHEMA rp AUTHORIZATION dbo;');
GO

/* -----------------------------------------------------------------------------------------------------
   1. MODULES & RIGHTS CATALOGUE  (master data, deployed by script; ids are fixed so they match in every
      environment)
   ----------------------------------------------------------------------------------------------------- */

-- A module = one tab of the General Rights screen (Common, Air, Hotel, Car, Bus, Train, Insurance, Visa),
-- plus "General" for back-office rights that are not shown on that screen.
CREATE TABLE rp.Module
(
    ModuleId     TINYINT       NOT NULL CONSTRAINT PK_Module PRIMARY KEY,
    ModuleCode   VARCHAR(20)   NOT NULL CONSTRAINT UQ_Module_Code UNIQUE,
    ModuleName   NVARCHAR(50)  NOT NULL,
    IsOnScreen   BIT           NOT NULL CONSTRAINT DF_Module_IsOnScreen DEFAULT (1),
    SortOrder    SMALLINT      NOT NULL CONSTRAINT DF_Module_SortOrder DEFAULT (0),
    IsActive     BIT           NOT NULL CONSTRAINT DF_Module_IsActive DEFAULT (1)
);
GO

-- The boxes / menu items rights are grouped under ("Airline search", "Hotel configuration", "Trip"...).
CREATE TABLE rp.RightCategory
(
    CategoryId    SMALLINT      NOT NULL CONSTRAINT PK_RightCategory PRIMARY KEY,
    CategoryName  NVARCHAR(100) NOT NULL CONSTRAINT UQ_RightCategory_Name UNIQUE,
    SortOrder     SMALLINT      NOT NULL CONSTRAINT DF_RightCategory_SortOrder DEFAULT (0)
);
GO

-- Every right that can be configured. RightCode is the key the frontend uses (e.g. "airSearch", "printTicket_Air").
CREATE TABLE rp.[Right]
(
    RightId           INT            NOT NULL CONSTRAINT PK_Right PRIMARY KEY,
    RightCode         VARCHAR(100)   NOT NULL CONSTRAINT UQ_Right_Code UNIQUE,
    ModuleId          TINYINT        NOT NULL CONSTRAINT FK_Right_Module REFERENCES rp.Module (ModuleId),
    CategoryId        SMALLINT       NOT NULL CONSTRAINT FK_Right_Category REFERENCES rp.RightCategory (CategoryId),
    RightName         NVARCHAR(150)  NOT NULL,
    Description       NVARCHAR(500)  NULL,
    DefaultOn         BIT            NOT NULL CONSTRAINT DF_Right_DefaultOn DEFAULT (0),
    -- 1 = can also be set per hierarchy and per employee; 0 = group / corporate only.
    AllowsExceptions  BIT            NOT NULL CONSTRAINT DF_Right_AllowsExceptions DEFAULT (1),
    HasSettings       BIT            NOT NULL CONSTRAINT DF_Right_HasSettings DEFAULT (0),
    SortOrder         SMALLINT       NOT NULL CONSTRAINT DF_Right_SortOrder DEFAULT (0),
    IsActive          BIT            NOT NULL CONSTRAINT DF_Right_IsActive DEFAULT (1),
    -- Lets rp.RightValue carry ModuleId and be checked against the right's real module.
    CONSTRAINT UQ_Right_Id_Module UNIQUE (RightId, ModuleId)
);
GO
CREATE INDEX IX_Right_Module ON rp.[Right] (ModuleId, SortOrder) INCLUDE (RightCode, CategoryId, IsActive);
GO

-- Extra tabs a right is also shown on (e.g. "Verify Passport Details" belongs to Air and is also shown on Hotel).
-- The value is still stored once, under the right's own module.
CREATE TABLE rp.RightModule
(
    RightId   INT     NOT NULL CONSTRAINT FK_RightModule_Right REFERENCES rp.[Right] (RightId),
    ModuleId  TINYINT NOT NULL CONSTRAINT FK_RightModule_Module REFERENCES rp.Module (ModuleId),
    CONSTRAINT PK_RightModule PRIMARY KEY (RightId, ModuleId)
);
GO

-- The settings a right has (e.g. Bypass approval: "hours"). Describes the form; the values live in
-- rp.RightValue.SettingsJson. Field types: number, text, textarea, time, bool, select, radio, multi, tags,
-- payModes, fareRules, hotelRates, hotelTabs.
CREATE TABLE rp.RightField
(
    FieldId      INT            NOT NULL IDENTITY(1, 1) CONSTRAINT PK_RightField PRIMARY KEY,
    RightId      INT            NOT NULL CONSTRAINT FK_RightField_Right REFERENCES rp.[Right] (RightId),
    FieldKey     VARCHAR(50)    NOT NULL,
    Label        NVARCHAR(150)  NOT NULL,
    FieldType    VARCHAR(20)    NOT NULL,
    GroupLabel   NVARCHAR(50)   NULL,     -- box the field sits in: "Domestic", "International", "Airline"...
    OptionsJson  NVARCHAR(MAX)  NULL,     -- choices, e.g. ["Include","Exclude"]
    DefaultJson  NVARCHAR(MAX)  NULL,     -- default value as JSON
    ShowIf       VARCHAR(100)   NULL,     -- "fieldKey=value": show only when another field has that value
    IsOptional   BIT            NOT NULL CONSTRAINT DF_RightField_IsOptional DEFAULT (0),
    SortOrder    SMALLINT       NOT NULL CONSTRAINT DF_RightField_SortOrder DEFAULT (0),
    CONSTRAINT UQ_RightField UNIQUE (RightId, FieldKey),
    CONSTRAINT CK_RightField_Options CHECK (OptionsJson IS NULL OR ISJSON(OptionsJson) = 1),
    -- Wrapped in [ ] because ISJSON accepts only objects / arrays before SQL Server 2022 (defaults can be 12 or "Include").
    CONSTRAINT CK_RightField_Default CHECK (DefaultJson IS NULL OR ISJSON(N'[' + DefaultJson + N']') = 1)
);
GO

/* -----------------------------------------------------------------------------------------------------
   2. ORGANISATION & HIERARCHIES
   ----------------------------------------------------------------------------------------------------- */

CREATE TABLE rp.[Group]
(
    GroupId    INT           NOT NULL IDENTITY(1, 1) CONSTRAINT PK_Group PRIMARY KEY,
    GroupCode  VARCHAR(20)   NOT NULL CONSTRAINT UQ_Group_Code UNIQUE,
    GroupName  NVARCHAR(150) NOT NULL,
    Region     NVARCHAR(50)  NULL
);
GO

CREATE TABLE rp.Corporate
(
    CorporateId    INT           NOT NULL IDENTITY(1, 1) CONSTRAINT PK_Corporate PRIMARY KEY,
    GroupId        INT           NOT NULL CONSTRAINT FK_Corporate_Group REFERENCES rp.[Group] (GroupId),
    CorporateCode  VARCHAR(20)   NOT NULL CONSTRAINT UQ_Corporate_Code UNIQUE,
    CorporateName  NVARCHAR(150) NOT NULL,
    City           NVARCHAR(80)  NULL
);
GO
CREATE INDEX IX_Corporate_Group ON rp.Corporate (GroupId);
GO

-- A corporate's hierarchies, in order: Location (1), Department (2), Job band (3), Cost center (4).
CREATE TABLE rp.Hierarchy
(
    HierarchyId    INT           NOT NULL IDENTITY(1, 1) CONSTRAINT PK_Hierarchy PRIMARY KEY,
    CorporateId    INT           NOT NULL CONSTRAINT FK_Hierarchy_Corporate REFERENCES rp.Corporate (CorporateId),
    HierarchyCode  VARCHAR(20)   NOT NULL,
    HierarchyName  NVARCHAR(80)  NOT NULL,
    SortOrder      SMALLINT      NOT NULL,
    CONSTRAINT UQ_Hierarchy UNIQUE (CorporateId, HierarchyCode)
);
GO

-- The values (levels) of a hierarchy: Bangalore, Chennai... / HR, Sales... / L1, L2...
CREATE TABLE rp.HierarchyValue
(
    ValueId      INT           NOT NULL IDENTITY(1, 1) CONSTRAINT PK_HierarchyValue PRIMARY KEY,
    HierarchyId  INT           NOT NULL CONSTRAINT FK_HierarchyValue_Hierarchy REFERENCES rp.Hierarchy (HierarchyId),
    ValueName    NVARCHAR(100) NOT NULL,
    SortOrder    SMALLINT      NOT NULL CONSTRAINT DF_HierarchyValue_SortOrder DEFAULT (0),
    CONSTRAINT UQ_HierarchyValue_Name UNIQUE (HierarchyId, ValueName),
    CONSTRAINT UQ_HierarchyValue_Id_Hierarchy UNIQUE (ValueId, HierarchyId)
);
GO

CREATE TABLE rp.Employee
(
    EmployeeId    INT           NOT NULL IDENTITY(1, 1) CONSTRAINT PK_Employee PRIMARY KEY,
    CorporateId   INT           NOT NULL CONSTRAINT FK_Employee_Corporate REFERENCES rp.Corporate (CorporateId),
    EmployeeCode  VARCHAR(30)   NOT NULL,
    EmployeeName  NVARCHAR(150) NOT NULL,
    Email         NVARCHAR(256) NULL,
    Designation   NVARCHAR(100) NULL,
    IsActive      BIT           NOT NULL CONSTRAINT DF_Employee_IsActive DEFAULT (1),
    CONSTRAINT UQ_Employee_Code UNIQUE (CorporateId, EmployeeCode)
);
GO
CREATE INDEX IX_Employee_Name ON rp.Employee (CorporateId, EmployeeName);
GO

-- One value per hierarchy for each employee (Bangalore + HR + L3 + CC-104).
CREATE TABLE rp.EmployeeHierarchyValue
(
    EmployeeId   INT NOT NULL CONSTRAINT FK_EmpValue_Employee REFERENCES rp.Employee (EmployeeId),
    HierarchyId  INT NOT NULL,
    ValueId      INT NOT NULL,
    CONSTRAINT PK_EmployeeHierarchyValue PRIMARY KEY (EmployeeId, HierarchyId),
    CONSTRAINT FK_EmpValue_Value FOREIGN KEY (ValueId, HierarchyId) REFERENCES rp.HierarchyValue (ValueId, HierarchyId)
);
GO
-- "Which employees are in Bangalore?" - drives the cascading dropdowns and the "All employees" counts.
CREATE INDEX IX_EmpValue_Value ON rp.EmployeeHierarchyValue (ValueId) INCLUDE (EmployeeId);
GO

-- A hierarchy combination chosen on the screen: e.g. Location = Bangalore + Department = HR
-- (hierarchies left at "ALL" have no row in rp.HierarchyComboValue).
CREATE TABLE rp.HierarchyCombo
(
    ComboId      INT          NOT NULL IDENTITY(1, 1) CONSTRAINT PK_HierarchyCombo PRIMARY KEY,
    CorporateId  INT          NOT NULL CONSTRAINT FK_HierarchyCombo_Corporate REFERENCES rp.Corporate (CorporateId),
    -- Sorted value ids, e.g. "12,40": finds an existing combination in one seek (get-or-create).
    ValueKey     VARCHAR(200) NOT NULL,
    ValueCount   TINYINT      NOT NULL,
    CONSTRAINT UQ_HierarchyCombo UNIQUE (CorporateId, ValueKey)
);
GO

CREATE TABLE rp.HierarchyComboValue
(
    ComboId      INT NOT NULL CONSTRAINT FK_ComboValue_Combo REFERENCES rp.HierarchyCombo (ComboId) ON DELETE CASCADE,
    HierarchyId  INT NOT NULL,
    ValueId      INT NOT NULL,
    CONSTRAINT PK_HierarchyComboValue PRIMARY KEY (ComboId, HierarchyId),
    CONSTRAINT FK_ComboValue_Value FOREIGN KEY (ValueId, HierarchyId) REFERENCES rp.HierarchyValue (ValueId, HierarchyId)
);
GO

/* -----------------------------------------------------------------------------------------------------
   3. SCOPES - who a setting is for. One row per group / corporate / hierarchy combination / employee that
      has something configured. Rights (and later policies and approvers) point at a ScopeId, so the
      "who" is modelled once, with real foreign keys.
   ----------------------------------------------------------------------------------------------------- */

CREATE TABLE rp.ScopeType
(
    ScopeTypeId  TINYINT      NOT NULL CONSTRAINT PK_ScopeType PRIMARY KEY,
    ScopeCode    VARCHAR(20)  NOT NULL CONSTRAINT UQ_ScopeType_Code UNIQUE,
    ScopeName    NVARCHAR(50) NOT NULL,
    Precedence   TINYINT      NOT NULL   -- higher wins: Employee 4 > Hierarchy 3 > Corporate 2 > Group 1
);
GO
INSERT rp.ScopeType (ScopeTypeId, ScopeCode, ScopeName, Precedence) VALUES
    (1, 'Group',     N'Group',     1),
    (2, 'Corporate', N'Corporate', 2),
    (3, 'Combo',     N'Hierarchy', 3),
    (4, 'Employee',  N'Employee',  4);
GO

CREATE TABLE rp.ConfigScope
(
    ScopeId      INT     NOT NULL IDENTITY(1, 1) CONSTRAINT PK_ConfigScope PRIMARY KEY,
    ScopeTypeId  TINYINT NOT NULL CONSTRAINT FK_ConfigScope_Type REFERENCES rp.ScopeType (ScopeTypeId),
    GroupId      INT     NULL CONSTRAINT FK_ConfigScope_Group REFERENCES rp.[Group] (GroupId),
    CorporateId  INT     NULL CONSTRAINT FK_ConfigScope_Corporate REFERENCES rp.Corporate (CorporateId),
    ComboId      INT     NULL CONSTRAINT FK_ConfigScope_Combo REFERENCES rp.HierarchyCombo (ComboId),
    EmployeeId   INT     NULL CONSTRAINT FK_ConfigScope_Employee REFERENCES rp.Employee (EmployeeId),
    TargetId     AS (COALESCE(GroupId, CorporateId, ComboId, EmployeeId)) PERSISTED,
    -- Exactly the one target column that matches the scope type is filled.
    CONSTRAINT CK_ConfigScope_Target CHECK (
           (ScopeTypeId = 1 AND GroupId IS NOT NULL AND CorporateId IS NULL AND ComboId IS NULL AND EmployeeId IS NULL)
        OR (ScopeTypeId = 2 AND CorporateId IS NOT NULL AND GroupId IS NULL AND ComboId IS NULL AND EmployeeId IS NULL)
        OR (ScopeTypeId = 3 AND ComboId IS NOT NULL AND GroupId IS NULL AND CorporateId IS NULL AND EmployeeId IS NULL)
        OR (ScopeTypeId = 4 AND EmployeeId IS NOT NULL AND GroupId IS NULL AND CorporateId IS NULL AND ComboId IS NULL)),
    CONSTRAINT UQ_ConfigScope_Target UNIQUE (ScopeTypeId, TargetId)
);
GO

/* -----------------------------------------------------------------------------------------------------
   4. RIGHTS VALUES - every configured right of every module and every scope, in ONE table.
      A row exists only where a right is set at that scope. No row = inherit from the next broader scope
      (Employee > Hierarchy > Corporate > Group > catalogue default).
   ----------------------------------------------------------------------------------------------------- */

CREATE TABLE rp.RightValue
(
    ScopeId       INT            NOT NULL CONSTRAINT FK_RightValue_Scope REFERENCES rp.ConfigScope (ScopeId),
    RightId       INT            NOT NULL,
    ModuleId      TINYINT        NOT NULL,
    IsEnabled     BIT            NOT NULL,
    SettingsJson  NVARCHAR(MAX)  NULL,      -- the right's field values, e.g. {"hours":12,"hidePnr":true}
    UpdatedBy     INT            NULL,      -- user id of whoever saved it
    UpdatedOn     DATETIME2(0)   NOT NULL CONSTRAINT DF_RightValue_UpdatedOn DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT PK_RightValue PRIMARY KEY (ScopeId, RightId),
    -- ModuleId must be the right's own module.
    CONSTRAINT FK_RightValue_Right FOREIGN KEY (RightId, ModuleId) REFERENCES rp.[Right] (RightId, ModuleId),
    CONSTRAINT CK_RightValue_Settings CHECK (SettingsJson IS NULL OR ISJSON(SettingsJson) = 1)
);
GO
-- Loading one tab of the screen: scope + module.
CREATE INDEX IX_RightValue_Scope_Module ON rp.RightValue (ScopeId, ModuleId) INCLUDE (RightId, IsEnabled);
GO
-- "Where is this right overridden?" (Overview, reports).
CREATE INDEX IX_RightValue_Right ON rp.RightValue (RightId) INCLUDE (ScopeId, IsEnabled);
GO

-- What each save replaced or removed (written by rp.usp_SaveRights through OUTPUT, no trigger needed).
CREATE TABLE rp.RightValueLog
(
    LogId            BIGINT         NOT NULL IDENTITY(1, 1) CONSTRAINT PK_RightValueLog PRIMARY KEY,
    ScopeId          INT            NOT NULL,
    RightId          INT            NOT NULL,
    ModuleId         TINYINT        NOT NULL,
    OldIsEnabled     BIT            NOT NULL,
    OldSettingsJson  NVARCHAR(MAX)  NULL,
    OldUpdatedBy     INT            NULL,
    OldUpdatedOn     DATETIME2(0)   NOT NULL,
    ChangedBy        INT            NULL,
    ChangedOn        DATETIME2(0)   NOT NULL CONSTRAINT DF_RightValueLog_ChangedOn DEFAULT (SYSUTCDATETIME())
);
GO
CREATE INDEX IX_RightValueLog_Scope ON rp.RightValueLog (ScopeId, RightId, ChangedOn);
GO

/* -----------------------------------------------------------------------------------------------------
   Table type the application passes to rp.usp_SaveRights: every right of the save in one parameter.
     IsEnabled = 1 / 0  -> set ON / OFF at this scope (SettingsJson optional)
     IsEnabled = NULL   -> reset: remove the value here, so it inherits again
   ----------------------------------------------------------------------------------------------------- */
CREATE TYPE rp.RightValueList AS TABLE
(
    RightCode     VARCHAR(100)  NOT NULL PRIMARY KEY,
    IsEnabled     BIT           NULL,
    SettingsJson  NVARCHAR(MAX) NULL
);
GO
