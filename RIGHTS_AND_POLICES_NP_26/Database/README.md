# Rights & Policies — database design

SQL Server 2016 or later. Run the scripts in order:

| Script | What it does |
|---|---|
| `01_Schema.sql` | Schema `rp`: tables, keys, indexes, the `rp.RightValueList` table type |
| `02_Procedures.sql` | `rp.usp_GetOrCreateCombo`, `rp.usp_SaveRights`, `rp.usp_GetRights` |
| `03_SeedCatalog.sql` | 9 modules, 22 categories, 165 rights and 103 settings fields (generated from `Models/Catalog.cs`) |
| `04_Policies.sql` | Policy tables and `rp.usp_SavePolicy`, `rp.usp_AssignPolicy`, `rp.usp_GetPolicy`, `rp.usp_GetEmployeePolicy` |
| `05_Approvers.sql` | Approver tables and `rp.usp_SaveApproverSetup`, `rp.usp_GetApproverSetup`, `rp.usp_GetEmployeeApprovers` |
| `06_SeedPoliciesApprovers.sql` | 17 policy rules (33 fields), actions, stages, approval flows, 31 approver product codes, policy codes, book types |

Policies and approvers are described at the end of this guide.

For the RBT Cliq table `dbo.T_M_CORPORATE_RIGHTS_V2` (codes such as `GRP001`, `RCMAA1100049`, `AIR_SEARCH`):

| Script | What it does |
|---|---|
| `T_M_CORPORATE_RIGHTS_V2.sql` | The table: one row per right per product per "who" (group, corporate, hierarchy, employee) |
| `T_M_CORPORATE_RIGHTS_V2_Procedures.sql` | `dbo.usp_SaveCorporateRights` and `dbo.usp_GetCorporateRights` (with inheritance) |
| `T_M_CORPORATE_RIGHTS_V2_SeedAll.sql` | Module catalogue `dbo.T_M_RIGHTS_MODULE_V2` (18 rights modules = one per left-menu item, e.g. `BOOKING_ACTIONS` with `{"Allow Cancellation":"Y",...}`; 17 policy rules; approver set-up); every right ON for every group; optional policies ON; approver set-ups checked and saved. Safe to run again |
| `T_M_CORPORATE_RIGHTS_V2_AppProcedures.sql` | `dbo.usp_RP_GetRights` and `dbo.usp_RP_SaveRightsMenu`: the procedures the app uses to load and save rights (one row per menu). Also creates `dbo.T_M_RP_POLICY_V2` and `dbo.T_M_RP_ACTIVITY_V2`: the app reads and writes everything in SQL Server, no App_Data file. Installed on RBT_APP_BETA |
| `T_M_CORPORATE_RIGHTS_V2_Scale.sql` | Indexes on the master tables, the paged directory procedures `usp_RP_DirGroups`, `usp_RP_DirCorporates`, `usp_RP_DirHierarchy`, `usp_RP_DirEmployees`, and `usp_RP_SaveRightsBulk` (table type `dbo.RP_RIGHTS_ROW_V2`) for one-call saves. Load-tested with 2 lakh corporates and 21 lakh employees. Run after `AppProcedures`. Installed on RBT_APP_BETA |
| `T_M_CORPORATE_RIGHTS_V2_PoliciesApprovers.sql` | Plain INSERT queries: the 17 policy rules for a group, policies for a corporate / hierarchy / employee, approver set-ups, plus UPDATE/DELETE examples and readable SELECTs |

Two more files:

| File | What it is |
|---|---|
| `Import-JsonData.ps1` | Copies the app's current data (`App_Data\rights-policies.json`) into the tables |
| `Queries.sql` | Ready-made SELECTs with readable names: all rights values, a per-module summary, policies, assignments, approvers |

### Copying the current data in

1. Create an empty database.
2. Run `01_…` to `06_…` on it, in order.
3. Run the importer:

```powershell
.\Database\Import-JsonData.ps1 -Server "YOUR-SQL-SERVER" -Database RightsPolicies
```

* **Ids** are kept, so group 3 in the app is GroupId 3 in SQL. The same goes for corporates, hierarchies, values,
  employees, combinations and policies.
* **All or nothing:** it runs in one transaction, so a failure imports nothing.
* **Safety:** it refuses a database that already has data, and only reads the JSON file.
* **Skipped items:** anything that breaks a rule of the new tables is listed at the end and skipped. Today's data
  has none.
* **Not imported:** the activity log, which has no table.
* **Group settings:** where a group has settings for a right but no ON/OFF saved, the importer stores the right's
  default switch with them. The app already treats them that way.

Checked against the running app after importing today's data:
* every employee's policy and where it comes from (4,327 of 4,327 the same);
* effective rights for 76 employees (12,540 values, all the same);
* approver coverage (143 own, 3,323 from a hierarchy, 861 none, the same).

## The idea in one picture

```mermaid
erDiagram
    Module ||--o{ Right : "has"
    RightCategory ||--o{ Right : "groups"
    Right ||--o{ RightField : "settings form"
    Right ||--o{ RightModule : "also shown on"
    ScopeType ||--o{ ConfigScope : ""
    ConfigScope ||--o{ RightValue : "values for"
    Right ||--o{ RightValue : ""
    RightValue ||--o{ RightValueLog : "history"
    Group ||--o{ Corporate : ""
    Corporate ||--o{ Hierarchy : "Location, Department..."
    Hierarchy ||--o{ HierarchyValue : "Bangalore, HR..."
    Corporate ||--o{ Employee : ""
    Employee ||--o{ EmployeeHierarchyValue : "one value per hierarchy"
    Corporate ||--o{ HierarchyCombo : "dropdown choices"
    HierarchyCombo ||--o{ HierarchyComboValue : ""
    ConfigScope }o--|| Group : "or"
    ConfigScope }o--|| Corporate : "or"
    ConfigScope }o--|| HierarchyCombo : "or"
    ConfigScope }o--|| Employee : "or"
```

* **Module → Right** is the catalogue: what can be configured. `ModuleId` is the tab (Common, Air, Hotel, Car, Bus,
  Train, Insurance, Visa, plus General for back-office rights not on the screen).
* **ConfigScope** is *who* a value is for: a group, a corporate, a hierarchy combination (Bangalore + HR) or one
  employee. Exactly one target column is filled, so every scope has a real foreign key.
* **RightValue** is the single table every configured right is stored in: `(ScopeId, RightId)` → ON/OFF plus
  `SettingsJson`. It also carries `ModuleId`, checked against the right's own module by a foreign key, so loading or
  saving one tab is a single index seek.

A missing row means **inherit**: Employee → matching hierarchy combinations (most specific first) → Corporate →
Group → the right's `DefaultOn`. This is the same order the app uses today.

## Why the settings are JSON

Rights have very different settings: a number of hours, a list of airlines, hotel star ratings per hotel type,
payment modes per product. Splitting them into one row per field would need special tables for the nested ones. So:

* `rp.RightField` describes each field (type, options, default) so the screen can be built from the database;
* `rp.RightValue.SettingsJson` holds the values, e.g. `{"hours":12,"hidePnr":true}`, checked with `ISJSON`.

`NULL` settings mean "use the field defaults".

## Saving: one INSERT for the whole screen

The frontend already sends one request per save (`POST /Data/SaveRights`). The app turns it into one table-valued
parameter and calls one procedure:

```csharp
var rows = new DataTable();
rows.Columns.Add("RightCode", typeof(string));
rows.Columns.Add("IsEnabled", typeof(bool));       // DBNull = reset (inherit again)
rows.Columns.Add("SettingsJson", typeof(string));
foreach (var kv in req.Set)   rows.Rows.Add(kv.Key, kv.Value, Json(req.Settings, kv.Key));
foreach (var key in req.Clear) rows.Rows.Add(key, DBNull.Value, DBNull.Value);

using (var cmd = new SqlCommand("rp.usp_SaveRights", conn) { CommandType = CommandType.StoredProcedure })
{
    cmd.Parameters.AddWithValue("@ScopeCode", req.Scope);       // Group | Corporate | Combo | Employee
    cmd.Parameters.AddWithValue("@TargetId", req.Id);
    cmd.Parameters.AddWithValue("@ModuleId", (object)moduleId ?? DBNull.Value);   // optional tab check
    var p = cmd.Parameters.AddWithValue("@Rights", rows);
    p.SqlDbType = SqlDbType.Structured; p.TypeName = "rp.RightValueList";
    cmd.Parameters.AddWithValue("@UserId", userId);
    cmd.ExecuteNonQuery();
}
```

Inside one transaction, `rp.usp_SaveRights`:

1. checks every row first, so nothing is saved when one is wrong. It rejects:
   * an unknown right;
   * a right that is not on that module's tab;
   * a group/corporate-only right set for a hierarchy or employee;
   * settings on a reset;
   * invalid JSON;
2. creates the scope row the first time something is set for it;
3. deletes the old values of those rights and copies them to `rp.RightValueLog` (with `OUTPUT`, no trigger);
4. writes **all** new values with **one** `INSERT … SELECT` from the parameter.

## Reading

```sql
EXEC rp.usp_GetRights @ScopeCode = 'Corporate', @TargetId = 12, @ModuleId = 2;  -- Air tab of a corporate
EXEC rp.usp_GetRights @ScopeCode = 'Employee',  @TargetId = 4711;               -- an employee's effective rights
```

Each row returns:
* `OwnIsEnabled`: what is set at this scope, or NULL;
* `InheritedIsEnabled` and `InheritedFrom`: Group, Corporate, Hierarchy or Default;
* the effective `IsEnabled` and `SettingsJson`.

The screen needs exactly these to show "Inherited from…" and the override badge.

## Hierarchy dropdowns

`rp.usp_GetOrCreateCombo @CorporateId, @ValueIds` turns the dropdown choice (e.g. Bangalore + HR; hierarchies left
at ALL are not sent) into a `ComboId`, creating it once. `HierarchyCombo.ValueKey` ("12,40") makes that a single
seek. Choosing **Specific employee** saves with `@ScopeCode = 'Employee'` instead.

## Adding things later

| To add… | Do this | Schema change? |
|---|---|---|
| a module (e.g. Forex) | `INSERT rp.Module` | none |
| a right | `INSERT rp.[Right]` (next `RightId`), plus `rp.RightField` rows if it has settings | none |
| a field to a right | `INSERT rp.RightField`; old values simply lack the key and use its default | none |
| retire a right | `UPDATE rp.[Right] SET IsActive = 0` (values and history are kept) | none |
| a hierarchy (e.g. Grade) | `INSERT rp.Hierarchy` + its values | none |

## Policies

```mermaid
erDiagram
    PolicyRuleCategory ||--o{ PolicyRuleDef : ""
    PolicyRuleDef ||--o{ PolicyRuleField : "inputs"
    PolicyRuleDef ||--o{ PolicyRuleDefModule : "products it supports"
    PolicyRuleDef ||--o{ PolicyRuleDefStage : "stages"
    Policy ||--o{ PolicyModule : "products"
    Policy ||--o{ PolicyRule : "enabled rules"
    PolicyRuleDef ||--o{ PolicyRule : ""
    PolicyAction ||--o{ PolicyRule : "when breached"
    Policy ||--o{ PolicyAssignment : ""
    ConfigScope ||--o| PolicyAssignment : "one policy per scope"
```

* **`rp.PolicyRuleDef`** and its child tables are the catalogue of rules a policy can switch on, such as Based on
  Amount. Like rights, a new rule is one row plus its fields, with no schema change.
* **`rp.PolicyRule`**: one row per enabled rule.
  * `ModuleId` NULL means "All products"; a row for one product overrides it for that product.
  * The chosen values sit in `ParamsJson`.
* **`rp.PolicyAssignment`**: its key is `ScopeId`, so each group, corporate, hierarchy combination or employee has
  at most one policy.
* **Which policy applies:** Employee, then hierarchy combinations (most specific first), then Corporate, then Group.

| Screen action | Procedure |
|---|---|
| Save in the policy editor | `rp.usp_SavePolicy @PolicyId OUTPUT, @PolicyJson` replaces products and rules (one INSERT each) |
| Assign step / Assignments page | `rp.usp_AssignPolicy @PolicyId, 'Combo', @TargetIds` assigns many targets in one INSERT; `@PolicyId = NULL` removes the policy |
| Open a policy | `rp.usp_GetPolicy` returns JSON in the editor's shape, plus where the policy is assigned |
| Which policy does this person have? | `rp.usp_GetEmployeePolicy` |

**One group per policy:** `rp.usp_AssignPolicy` refuses to put a policy on more than one group, with the same
message as the app. This is checked in the procedure, not by a constraint, because two existing policies are
already on several groups. You chose to leave those as they are.

## Approvers

```mermaid
erDiagram
    ConfigScope ||--o| ApproverSetup : "hierarchy or employee"
    ApprovalFlow ||--o{ ApproverSetup : ""
    ApproverSetup ||--o{ ApprovalGroup : "1, or several when product-wise"
    BookType ||--o{ ApprovalGroup : ""
    ApprovalGroup ||--o{ ApprovalGroupProduct : "products"
    ApproverProduct ||--o{ ApprovalGroupProduct : ""
    ApprovalGroup ||--o{ ApproverLine : "first, second... (max 6)"
    Employee ||--o{ ApproverLine : "approver / behalf of"
    ApproverLine ||--o{ ApproverLinePolicy : "OP, WP, CF..."
```

* **`rp.ApproverSetup`**: one per hierarchy combination ("All employees") or employee ("Specific employee").
* **Product-wise set-ups** have several `rp.ApprovalGroup`s, each with its own products and book type.
* **The database itself enforces the screen's rules:**
  * a product can be in one group of a set-up only (the key of `rp.ApprovalGroupProduct`);
  * a person is listed once per group;
  * no more than 6 approvers in a group;
  * nobody approves on behalf of themselves;
  * an Intimation is never serial.
* **Flows:** the flow (Normal approver / Serial approval) is worked out on save. Older flows such as Reporting
  hierarchy and Project manager are kept in `rp.ApprovalFlow` for old set-ups. Their old settings go in `LegacyJson`.

| Screen action | Procedure |
|---|---|
| Set approvers | `rp.usp_SaveApproverSetup 'Combo' or 'Employee', @TargetId, @SetupJson` checks everything, then writes each table with one INSERT; `@SetupJson = NULL` removes the set-up |
| Open a set-up | `rp.usp_GetApproverSetup` returns JSON in the screen's shape |
| Who approves for this person? | `rp.usp_GetEmployeeApprovers`: their own set-up, else the most specific matching hierarchy |

## Master Menu

`T_M_RP_MASTER_MENU.sql` creates the tables behind the app's **Master Menu** screen. The app reads its menus from them; nothing about the menus is hard-coded in the screens.

| Level | What | Example | Key columns |
|---|---|---|---|
| 1 Module | a screen of the app | General Rights, Policies, Approvers | `MM_SCREEN` = RIGHTS / POLICIES / APPROVERS, `MM_SHOW_IN_NAV` |
| 2 Tab | product tab (General Rights) or product filter (Policies) | General Rights, Air, Hotel… | `MM_PRODUCT` |
| 3 Submenu | left / category menu of a General Rights tab | Booking actions, Domestic Flight | `MM_TRIP`, `MM_RIGHTS` (JSON) |

* **`MM_RIGHTS`.** This JSON lists the rights a submenu shows, in order. Each right maps to its options with `Y` (shown) or `N` (hidden), or to plain `"Y"` when it has no options:
  `{"paymentModeConfig":{"Allowed cards":"Y","Airline":"Y","Accommodation":"Y","Car":"N"},"allowCancellation":"Y"}`.
  A right's options are its setting groups (Airline, Accommodation, Domestic, International…) or, for settings outside a group, the settings themselves. An `N` hides that part of the right in that submenu only. The saved values are not changed. The Master Menu screen switches options between Y and N.
* **Policies.** The submenus under a Policies product tab (All products, Air, Hotel…) are the rule groups of the policy editor's Rules step, such as Fare controls and Booking window. Their `MM_RIGHTS` lists policy rule keys and works the same way: each rule's options are its settings, set to `Y` or `N`. The editor's product chip (All, Air…) uses the tab with that product (`ALL` for All). A submenu can only hold rules that apply to its tab's product.
* **Old table.** Earlier versions used `dbo.T_M_RP_MASTER_MENU_RIGHT`. When the script finds it, it copies the rows into `MM_RIGHTS` and then drops the table.
* **Which rows are shown.** Only rows with `MM_ACTIVE = 'Y'` are shown, and switching a row off hides everything under it. Siblings show in `MM_ID` order (the order they were added); icons are chosen by the app (there are no icon or sort columns). `MM_SCREEN` is filled on every row with its module: `RIGHTS`, `POLICIES` or `APPROVERS`.
* **Tenant.** `MM_TENANT_ID` (the first column) is the product the menu belongs to: `RBT`, `Riya`... Each tenant has its own menu tree (`MM_CODE` is unique within a tenant). The app reads and saves only its own tenant's rows: the setting `AppSettings:TenantId` in appsettings.json (`RBT` when not set). A tenant with no rows yet shows the built-in menus, and its first Save on the Master Menu screen stores them under that tenant. Both procedures take `@TenantId` (default `RBT`).
* **Tenant of the rights.** `T_M_CORPORATE_RIGHTS_V2` has the same: `CPR_TENANT_ID` (first column, default `RBT`), leading the primary key, so each tenant keeps its own rights for the same group / corporate / employee. `T_M_CORPORATE_RIGHTS_V2_Tenant.sql` adds it to an existing table (rebuilt with every row as `RBT`); run it before the procedure files. `usp_RP_GetRights`, `usp_RP_SaveRightsMenu`, `usp_RP_GetRightsFor` and `usp_RP_SaveRightsBulk` take `@TenantId` (default `RBT`), and the app sends `AppSettings:TenantId`. The rows as they were before the change are in `Backup_T_M_CORPORATE_RIGHTS_V2_before_tenant.json`.
* **Codes.** `MM_CODE` is unique. The submenu codes match the `CPR_MODULE_ID` values in `T_M_CORPORATE_RIGHTS_V2`.
* **Saved values never move.** Rights are saved by their key, in the same `T_M_CORPORATE_RIGHTS_V2` rows as before. Moving a right to another submenu, renaming, hiding or deleting menus only changes where the right is shown.
* **Procedures.** `dbo.usp_RP_GetMasterMenu` reads the whole tree. `dbo.usp_RP_SaveMasterMenu @Json` saves it: rows are matched by code, so new codes are added, changed rows are updated and missing ones are deleted.
* **Empty or missing tables.** While the table is empty (or not created), the app shows its built-in menus. The first Save on the Master Menu screen stores them.

## Tested

All six scripts install on a fresh SQL Server 2019 database.

* **Rights:** inheritance through hierarchy, corporate and group; reset with history; every rejected save.
* **Policies:** save and update; assign and remove; employee resolution; the one-group rule; every rejected save.
* **Approvers:** product-wise and single-group set-ups; saving again replaces the groups; employee resolution;
  removal; every rejected save.
