# Employee: book type codes EB / TD / TC and the API user flag (2026-12-18)

Script: `Employee_BookType_ApiUser_20261218.sql` (CBT `database/dev/` and this folder). It is part of
`Beta_Deploy_20261218.sql`. Applied to Local (TENANT_APP_DEV) on 2026-12-18.

## Book type codes

| Book type | Old | New |
|---|---|---|
| Self booking | T | **EB** |
| Travel desk | D | **TD** |
| Travel co-ordinator | C | **TC** |

## Tables

| Table | Change |
|---|---|
| `T_M_EMPLOYEE_DETAILS_V1` | New column **`EMP_IS_API_USER`** (bit, NOT NULL, default 0), placed right after `EMP_IS_TRAVEL_APPROVER` (column 49). The table was built again in the new order. Every row keeps its `EMP_RCODE`, the id counter keeps its value, and all keys, indexes, checks and defaults are the same. The old table is kept as **`T_M_EMPLOYEE_DETAILS_V1_BAK_API_20261218`**. |
| `T_M_EMPLOYEE_DETAILS_V1` | `EMP_BOOK_TYPE` data T/D/C changed to EB/TD/TC. Check `CK_EMP_V1_BOOK_TYPE` now allows only '', EB, TD, TC. |
| `T_M_EMPLOYEE` | `EMP_BOOK_TYPE` went from **char(1) to varchar(2)**, data changed, and default `DF_EMP_BOOK_TYPE` is now 'EB'. Sign-in reads this column. |
| `T_M_LOOKUP_CODES` | Category `EMPLOYEE_BOOK_TYPE`: codes T, D, C became EB, TD, TC. Labels SELF, TRAVEL_DESK and COORDINATOR are unchanged. |
| `T_M_APPROVER_DETAILS` | `APD_BOOKING_TYPE` data changed, comma lists too (`T,D` became `EB,TD`). |
| `T_EBU_INVITATION` | `INV_BOOKING_TYPE` data changed. |
| `T_EBU_INVITATION_STAGING` | `BOOKING_TYPE` data changed. |
| `T_EBU_EMPLOYEE_STAGING` | `EMP_BOOK_TYPE` data changed. |

## Procedures

| Procedure | Change |
|---|---|
| `P_EMP_V1_SAVE` | New parameter **`@IsApiUser`** (bit). On insert, NULL means 0; on update, NULL keeps the saved value. |
| `P_EMP_V1_GET` | Returns `EMP_IS_API_USER`, after `EMP_IS_TRAVEL_APPROVER`. |
| `usp_RP_ManageApprovers` | The book type check accepts '', EB, TD, TC. |
| `P_FETCH_UPDATE_EMPLOYEES` | `@EMP_BOOK_TYPE` went from CHAR(1) to VARCHAR(2), and its insert default is now 'EB'. |
| `P_FETCH_BOOKING_TRAVELLER_OPTIONS` | TC and TD employees may book for others (was C, D). |
| `P_T_FETCH_PNR_DETAILS`, `P_FETCH_AIR_VIEW_PNR_DETAILS_B2E`, `P_FETCH_TICKET_COPY_B2E` | The booking label reads TC for "Coordinator booking" and TD for "Travel desk booking". |

Invitations (`P_EBU_INVITATION_SUBMIT`, `usp_RP_Invite*`) check against the lookup, so they accept the new codes without a change.

## Application (Rights & Policies)

- **Employee Creation screen:** the "User type" label is now **"User access"**. A new **API user** checkbox sits after "Approver (travel)". The book type buttons send EB, TD and TC.
- **Other screens using the new codes:** employee list, Invite employee, Invite registration, bulk upload (template, help, checks, default TD) and the R&P approver book types.

## CBT service

- `HomeEmployeeProfileScreen`: accepts `IsApiUser`.
- `HomeRules` (employees screen): book type must be EB, TD or TC.
- Comments in `UserClaims`, `UserLoginModels` and `HomeDtos` updated.

## For other teams

- **The booking site reads `BOOK_TYPE` from the sign-in token:** it now receives **EB / TD / TC** instead of T / D / C.
- **Bulk upload user type codes are unchanged:** C, A, F and S. The upload has no API user option yet.
