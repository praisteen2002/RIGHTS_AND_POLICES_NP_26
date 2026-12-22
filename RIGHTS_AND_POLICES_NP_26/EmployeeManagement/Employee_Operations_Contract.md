# Employee operations migration: contract between the RP app and CBT

The four modules come from `C:\Users\STS\Downloads\ProfileCreationRBT\ProfileCreationRBT`: Employee Bulk Upload, Invite Employee, Employee Update and Employee Transfer.
- **UI** is that project's `ProfileCreationRBT` (MVC).
- **SVC** is its `ProfileCreationRBT.Service`.

They are rebuilt as follows:

- **RP app** (`D:\PRAISTEEN\RIGHTS_AND_POLICES_NP_26\RIGHTS_AND_POLICES_NP_26`) takes over the whole UI tier: Excel reading, validation, preview, sessions, payload building, pages, JS and CSS.
- **CBT AppService** (`C:\Users\STS\source\repos\CBT\src\OTA.AppService`) takes over what SVC did:
  - every database read and write;
  - the invitation mail worker;
  - the public registration endpoints.
- RP never touches SQL. Every call goes through CBT with the user's CBT token, like `EmployeeManagement/Data/CbtEmployeeRepository.cs` does.

## Decisions (agreed with the user)
1. **Invite link:** the link carries a secure one-time token, `?token=<43-char base64url>`, valid for 7 days. Only its SHA-256 hash is stored. The registration page looks up Corporate and Email from the token, prefills them and locks them.
2. **Registration page:** the invite opens a **public registration page** in RP (no sign-in). It looks and behaves like Employee Creation, and it saves through a reviewed public CBT endpoint that only works with a valid token.
3. **Bulk Upload:** full parity with the source:
   - sample workbook;
   - header check and offset correction;
   - preview with filters, search, paging and masking;
   - inline edit, undo and revalidate;
   - jump to the next error;
   - error report;
   - confirm, batch submit, retry and cancel;
   - results and the "not sent" list.
4. **Placement:** new pages in the Employee Management section next to Employees / New Employee, using the same layout (`Views/EmployeeManagementShared/_Layout.cshtml`), `ep.css` / `site.css` styling and the same strict CSP: no inline script or style.
5. **Scope:** HM (Hierarchy Master upload) stays hidden, as in the source. It is not migrated.

## Database (TENANT_APP_DEV)
These already exist (deployed by the source project):
- tables `T_EBU_BATCH`, `T_EBU_EMPLOYEE_STAGING`, `T_EBU_INVITATION`, `T_EBU_INVITATION_STAGING`;
- procedures `P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS` (v6), `P_EBU_EMPLOYEE_UPDATE_PROCESS`, `P_EBU_EMPLOYEE_TRANSFER_PROCESS`, `P_EBU_INVITATION_SUBMIT`, `P_EBU_INVITATION_CLAIM`;
- function `F_USER_VISIBLE_CLIENTS`.

**Missing:**
- `P_EBU_EMPLOYEE_STATUS_PROCESS`, and the staging columns `EMP_STATUS_VALUE` and `ALLOW_LOGIN`. Source: SVC `Database\TenantAppDev_EmployeeStatus.sql`.

New CBT procedures (`usp_RP_*`) live in `database/dev/Employee_Operations_Procedures.sql`. CBT may not use SqlBulkCopy or inline SQL, so:
- staging rows are passed as JSON and inserted with OPENJSON inside a procedure;
- every inline SQL statement in SVC `InvitationService` becomes a procedure.

## CBT endpoints
- All screens sit in `CorporatePoliciesController` and check right `ScreenRights.CorporatePolicy`.
- The envelope is `{flag, id, version, data, filter}`; FETCH puts `filter.kind`.
- Tenant and user always come from the token.
- Every corporate id is checked against `F_USER_VISIBLE_CLIENTS(user)` **and** the tenant.
- Errors: 400 `{errors:[{field,message}]}`, 403, 404, 409 (batch busy), 500.

### 1. `POST api/user/employee-operations/manage`
**FETCH**, by `filter.kind`. Response shapes are the same as SVC `api/master/*`, camelCase:

| kind | filter | returns |
|---|---|---|
| `GROUPS` | — | `[{groupId, groupName, clientCount}]` |
| `CORPORATES` | `groupId` | `[{clientId, clientName, tenantId, groupId, groupName, clientType, branchId}]` |
| `CORPORATE` | `clientId` | one row, or 404 when it is not visible to the user |
| `CODES` | `clientId` | `{orgUnits:[{code,name}], grades:[...], products:[...], levels:[{levelMasterId, levelName, displayOrder, values:[{code,name}]}], approvers:[...]}` |
| `EMPLOYEES` | `clientId` | `[{email, employeeCode, status, loginStatus}]` |
| `STATUSES` | — | `[{code, name}]` (`EMPLOYEE_STATUS` lookup) |

**INSERT** (submit one batch). `data` is the SVC `BulkUploadBatchRequest` minus `tenantId` and `createdBy`, which come from the token:

`{batchId, uploadId, batchNumber, uploadType: E|EH|H|PW|HWA|UE|UEH|UES|TE|TEH, clientCode, destinationClientCode?, hierarchyGroupWide, keys:[...], records:[...]}`

- `records` are exactly what UI `LegacyPayloadBuilder` produces (BULKINSERT objects, or APPROVER_DETAILS lists for PW/HWA).
- CBT maps them to staging rows (port of SVC `EmployeeBulkUploadService.ToEmployeeDetailsV1Table` and the related code). It calls `usp_RP_EbuSubmitBatch` (`@Json`, `@TenantId`, `@UserId`, `@ActionBy`), which inserts `T_EBU_BATCH` and the staging rows (idempotent on `BATCH_ID`) and runs the right `P_EBU_*` procedure.

Response: the SVC `BulkUploadBatchResponse`:

`{batchId, status: Completed|NotSaved, total, succeeded, failed, processingMs, dbMs, alreadyProcessed, error, results:[{seq, key, status: Success|Failed, message}]}`

- THROW 50002 (busy) gives 409.

### 2. `POST api/user/employee-invitations/manage`

**FETCH**, by `filter.kind`:

| kind | filter | returns |
|---|---|---|
| `SUMMARY` | `clientId`, `uploadId?` | `{total, pending, sent, expired, failed, uncertain, registered, revoked, mailProblem, workerEnabled}` |
| `LIST` | `clientId`, `uploadId?`, `state?`, `search?`, `page`, `pageSize` (10–250) | `{page, pageSize, total, rows:[{invitationId, email, mobileNo, bookingType, status, mailStatus, expiresAt, sentAt, mailAttempts, resendCount, lastError, createdBy, createdAt, registeredAt, canResend}]}` |

**INSERT:** `{requestId, clientId, invitations:[{email, mobileNo?}]}`
- `mobileNo` is already formatted, e.g. `"+91 9876543210"`.
- Goes through `usp_RP_InviteSubmit` (JSON → `T_EBU_INVITATION_STAGING` → `P_EBU_INVITATION_SUBMIT`).
- Returns `{total, saved, skipped, invalid, rows:[{email, status: Saved|Skipped|Duplicate|Invalid|Failed, message}]}`.

**UPDATE:**

| `data.action` | data | returns |
|---|---|---|
| `RESEND` | `{clientId, invitationIds:[guid]}` | `[{invitationId, success, message}]` |
| `REVOKE` | `{clientId, invitationId}` | — |

### 3. Mail worker (CBT background service)
A port of SVC `InvitationMailWorker` / `InvitationMail`. Per row:
1. Claim due rows with `P_EBU_INVITATION_CLAIM`.
2. Create a token and store its hash plus expiry (procedure).
3. Compose and send.
4. Record the result (procedure).

Sending:
- Sender settings come from `T_M_NOTIFICATION_CONFIG` (`IEmailSenderConfigStore`).
- The body comes from template `NTE_CODE = 'EMPLOYEE_INVITE'` (`T_M_NOTIFICATION_TEMPLATE`), with a built-in HTML fallback ported from SVC `Templates\InviteEmployee.html`.
- Email addresses are masked in logs, and the token is never logged.
- Config section `EmployeeInvite`: `WorkerEnabled`, `RegistrationUrl` (the RP public page, e.g. `http://localhost:53208/Invite/Register`), `TokenValidityHours` (168), `BatchSize`, `MaxConcurrency`, `MaxAttempts`, `RetryDelaySeconds`, `LeaseSeconds`, `PollSeconds`, `ResendCooldownMinutes`, `Subject`.

Email content:
- Link: `{RegistrationUrl}?token={urlencoded token}`.
- Button: "Complete Registration".

### 4. Public registration: `POST api/public/employee-registration/{validate|options|submit}`
- Anonymous: `[AllowAnonymous]` + `[PublicEndpoint("invite token")]`, listed in `EndpointAuditAndAuthGuardTests.ReviewedPublic`.
- Rate limited.
- Every call carries `{token}`, which is the only credential.

| Action | Input | Returns |
|---|---|---|
| `validate` | `{token}` | `{valid, reason: INVALID\|EXPIRED\|USED\|CORPORATE_INACTIVE\|ALREADY_REGISTERED, clientId, clientName, email, mobileNo, bookingType, expiresAt}` |
| `options` | `{token, kind}` | the lookup lists the registration form needs (titles, countries, genders, passenger types, the invited client's hierarchy levels/values), scoped to the invited tenant and client |
| `submit` | `{token, employee:{...}}` | `{ok, empId}` or 400 field errors |

`submit`:
- `employee` is the subset of `P_EMP_V1_SAVE` fields a self-registering employee may fill.
- Corporate and Email are **taken from the invitation, never from the body**.
- Runs `P_EMP_V1_SAVE` INSERT with author = the invitation's creator, then marks the invitation REGISTERED (`INV_EMP_RCODE`) in the same call. One use only.

## RP app pieces

| Area | Route / files |
|---|---|
| Bulk Upload page | `/EmployeeOperations/BulkUpload` |
| Update page | `/EmployeeOperations/Update` |
| Transfer page | `/EmployeeOperations/Transfer` |
| Invite page + history | `/EmployeeOperations/Invite` |
| Public registration | `/Invite/Register?token=` (anonymous). The token goes to TempData, the page redirects to strip it from the URL, and the form posts to CBT `submit` |
| Code | `EmployeeManagement/Operations/**`, `Views/EmployeeOperations/**`, `Views/InviteRegistration/**`, `wwwroot/employee-operations/**` |
| Menu | Employee Management section: Bulk Upload, Invite Employee, Update Employee, Transfer Employee |
