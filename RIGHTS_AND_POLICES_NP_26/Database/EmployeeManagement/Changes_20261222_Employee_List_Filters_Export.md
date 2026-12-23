# Employee list: filters, hierarchy columns and Excel export (2026-12-22)

Ported from Employee_Management to the Rights & Policies employee list (`/Employees`).
SQL: `Beta_Employee_List_Filters_Export_20261222.sql` (solution folder). Tested on TENANT_APP_DEV under temporary
names, which were dropped afterwards. **Not run on Beta yet.**

## What the page has now

- **Booking type** filter: self booking (EB), travel desk (TD), travel co-ordinator (TC).
- **Status** filter: Active, Inactive, Blocked, with a count for each above the list (one click filters).
- **With hierarchy**: one column per hierarchy level (for example Department), on screen and in Excel.
- **Export to Excel**: every employee of the chosen corporate that matches the filters, written row by row (7+ lakh rows
  stay within memory; Excel's 1,048,576-row limit is respected). A corporate must be chosen.
- The status change (Active / Inactive / Blocked dialog) now returns to the same filtered list and page.

## What the CBT service must add (api/user/employee-profile/manage, flag FETCH)

### kind `SEARCH`: pass three more filter values to `P_EMP_V1_SEARCH`

| filter | parameter | values |
|---|---|---|
| `bookType` | `@BookType` varchar(2) | EB, TD, TC; null = all |
| `status` | `@Status` varchar(8) | ACTIVE, INACTIVE, BLOCKED; null = all |
| `hierarchy` | `@Hierarchy` bit | true / false |

Return **all three result sets** in `sets` (the page already reads sets 2 and 3 when they are there):

1. The page, as before (columns 0–12 unchanged), plus column 13 `Hierarchy`.
2. `Active`, `Inactive`, `Blocked` counts.
3. Hierarchy columns: `MasterId`, `Name`.

### kind `EXPORT` (new): `P_EMP_V1_EXPORT`

| filter | parameter |
|---|---|
| `term`, `clientId`, `bookType`, `status`, `hierarchy` | as for SEARCH |
| `afterRcode` | `@AfterRcode` bigint: 0, then the last `EMP_RCODE` received |
| `batchSize` | `@BatchSize` int: the app sends 5000 (the procedure allows 1–5000) |

Answer like other FETCH calls: `sets` (set 1 hierarchy columns on the first batch, set 2 the rows: 16 display columns,
`Hierarchy`, `EMP_RCODE`). The app calls again until a batch has fewer rows than `batchSize`. Tenant and user come from
the token, as for SEARCH. Allow a longer timeout than for SEARCH (one batch of 5,000 with hierarchy).

## Until the service is changed

- The list works as before: a call without filters sends exactly the old four values. Book type, status and hierarchy
  are sent only when chosen; a service that ignores them shows the unfiltered list, with no counts or level columns.
- Export to Excel shows "The Excel export could not be read from the CBT service" with the service's message.
- Running the SQL on Beta first is safe: called without the new values, `P_EMP_V1_SEARCH` answers as before (same first
  result set; the extra sets are ignored by callers that read only the first).
