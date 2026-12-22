# General Rights – Module IDs in the database

Source: dev database `TENANT_APP_DEV`, read on 2026-12-21.

- **Module list:** `dbo.T_M_RP_MASTER_MENU`, the rows under General Rights (`RPM_PARENT_ID = 'AA042Z'`, tenant AA04). Each module lists its rights in `RPM_RIGHTS`.
- **Saved values:** `dbo.T_M_CORPORATE_RIGHTS`, the rows with `CPR_PRODUCT_ID = 'COM'`. The column `CPR_MODULE_CODE` holds the Module ID.

## How the modules are used today

Only the Rights & Policies console uses these modules today:

- **Reads and writes:** the console's General Rights tab, through CBT `api/user/corporate-rights/manage`. That runs the procedures in `database/dev/Rights_Policies_Procedures.sql`, which read and write `T_M_CORPORATE_RIGHTS`.
- **No booking-side code reads them.** I searched CBT `src`, the B2E projects and E2E_DEV for every Module ID and for the table name, and found no reader in the login, availability, booking, trip or e-mail code. The CBT table documentation (`docs/NP26/NP26_Module03_CBT_B2E.md`) also says nothing else refers to this table yet.
- **The old application** reads its own `T_M_CORPORATE_RIGTHS_V1` and is not linked to these Module IDs.

So in this report, "Applicable page" and "Where and how it is used" give the page each right is meant to control. That comes from the right's definition in the Rights & Policies catalogue (`Models/Catalog.cs`). It is not code that already runs on that page.

## All Module IDs (11)

| # | Module ID | Module name | In menu | Saved rows (live) | Applicable page(s) |
|---|---|---|---|---|---|
| 1 | `PAYMENT_MODE_CONFIGURATION` | Payment mode configuration | Active | 3 | Booking (payment), Availability |
| 2 | `BALANCE_CHECK` | Balance check | **Deleted** (moved into Payment mode configuration) | 1 | Booking (payment) |
| 3 | `BOOKING_ACTIONS` | Booking actions | Active | 2 (+1 deleted) | Booking, Other (My bookings) |
| 4 | `TRIP` | Trip | Active | 2 | Booking, Other (Trip, approval e-mail) |
| 5 | `APPROVER_OPTION` | Approver Option | Active | 3 | Other (approval flow) |
| 6 | `NOTIFICATIONS_ALERTS` | Notifications & alerts | Active | 2 | Other (e-mail / SMS / WhatsApp) |
| 7 | `GST_BILLING` | GST & billing | **Deleted** (rights moved to Booking access / Integrations) | 0 | Booking |
| 8 | `BRANDING_DOCUMENTS` | Branding & documents | Active | 2 | Login, Availability, Booking, Other (ticket copy) |
| 9 | `INTEGRATIONS_REPORTS` | Integrations & reports | Active | 0 | Other (APIs, reports) |
| 10 | `BOOKING_ACCESS` | Booking access | Active | 2 | Booking |
| 11 | `LOGIN_SECURITY` | Login & security | Active | 2 | Login |

"Saved rows" counts the corporates and groups that have a value saved for that module. "In menu" Deleted means the module is soft-deleted in `T_M_RP_MASTER_MENU`, so the screen no longer shows it.

---

## 1. Availability page

| Module ID | Right (key) | Right name | Where and how it is used |
|---|---|---|---|
| `BRANDING_DOCUMENTS` | `availabilityTheme` | Availability Theme | The layout and theme of the flight availability (search results) page. |
| `BRANDING_DOCUMENTS` | `displayCommission` | Display Commission | Shows the commission on availability (and in booking). |
| `PAYMENT_MODE_CONFIGURATION` | `personalBookingExcludeFares` | Personal Booking (Exclude Fares) | Which fares are hidden on availability for a personal trip. |
| `BOOKING_ACTIONS` | `airDisplayVisaInfo` | Display Visa Information | Shows visa information for the destination while searching and selecting. |

## 2. Login page

| Module ID | Right (key) | Right name | Where and how it is used |
|---|---|---|---|
| `LOGIN_SECURITY` | `ssoLogin` | SSO Login | Sign-in through SAML, OpenID Connect, ADFS or another SSO set-up. |
| `LOGIN_SECURITY` | `updateProfileFirstLogin` | Update Profile (First Login) | On the first login, the user must update their profile. |
| `LOGIN_SECURITY` | `changePasswordFirstLogin` | Change Password (First Login) | On the first login, the user must change their password. |
| `LOGIN_SECURITY` | `acceptTermsFirstLogin` | Accept Terms & Conditions (First Login) | On the first login, the user must accept the terms and conditions. |
| `BRANDING_DOCUMENTS` | `displayCorporateLogo` | Display Corporate Logo | Shows the corporate's logo on the login page. |
| `BRANDING_DOCUMENTS` | `theme` | Theme | The site theme the user sees from login onwards. |

## 3. Booking page

| Module ID | Right (key) | Right name | Where and how it is used |
|---|---|---|---|
| `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig` | Payment Mode Configuration | The payment step: allowed cards, payment authentication (OTP or not), and the payment modes per product for business and personal trips (Topup, Pass Through, Payment Gateway). |
| `PAYMENT_MODE_CONFIGURATION` | `balanceCheck` | Balance Check | The balance check before booking: Corporate Check or Group Check. |
| `PAYMENT_MODE_CONFIGURATION` | `bookingDisclaimer` | Booking Disclaimer / Terms and Conditions | The product-wise terms shown on the booking page. |
| `PAYMENT_MODE_CONFIGURATION` | `delegates` | Assign Delegates / Based On Employee | Who the travel desk can book for, by hierarchy or corporate. |
| `BALANCE_CHECK` *(deleted)* | `balanceCheck` | Balance Check | The same as above. It now sits under `PAYMENT_MODE_CONFIGURATION`; one older saved row remains (group AA04G0001). |
| `BOOKING_ACTIONS` | `airAcceptFareRule` | Accept Fare Rule | The traveller must accept the fare rules before booking. |
| `BOOKING_ACTIONS` | `airAllowTicketing` | Allow Ticketing | The booking can be ticketed. |
| `BOOKING_ACTIONS` | `airColleagueFamily` | Colleague / Family | The traveller can book for colleagues and family. |
| `BOOKING_ACTIONS` | `airAssignDelegates` | Assign Delegates | The traveller can assign delegates. |
| `BOOKING_ACTIONS` | `airAccessDelegates` | Access Delegates | Delegates can book for the traveller. |
| `BOOKING_ACTIONS` | `airAllowBypassSbt` | Allow ByPass (SBT) | Allows booking outside the self-booking tool. |
| `BOOKING_ACCESS` | `allowTripOption` | Allow Trip Option | The user can raise a trip request. |
| `BOOKING_ACCESS` | `allowOfflineBooking` | Allow Offline Booking | The offline booking request is available. |
| `BOOKING_ACCESS` | `allowPersonalBooking` | Allow Personal Booking | Personal (non-business) trips are allowed. |
| `BOOKING_ACCESS` | `allowOtherEntityBilling` | Allow Other Entity Billing | The booking can be billed to another entity. |
| `BOOKING_ACCESS` | `gstNonMandatory` | GST Non Mandatory | GST details are optional on the booking page. |
| `BOOKING_ACCESS` | `gstAutoPickup` | GST Auto Pick Up (Indesk) | GST details are filled in from the GST number (Indesk). |
| `BOOKING_ACCESS` | `blockBalanceCheck` | Block Balance Check | Skips the balance check. |
| `BOOKING_ACCESS` | `delegates` | Assign Delegates / Based On Employee | The same right as under Payment mode configuration; it is listed in both menus. |
| `GST_BILLING` *(deleted)* | `gstNonMandatory`, `gstAutoPickup`, `blockBalanceCheck`, `rmElementNonMandatory` | GST & billing | The old home of these rights. They now sit under `BOOKING_ACCESS`, and `rmElementNonMandatory` under `INTEGRATIONS_REPORTS`. No saved rows. |
| `TRIP` | `billable` | Billable / Non-Billable | Shows the Billable / Non-Billable attributes on the trip and booking page. |
| `TRIP` | `bookingRemarksMandatory` | Booking Remarks Mandatory | Booking remarks must be filled in. |
| `BRANDING_DOCUMENTS` | `bookingDisclaimer` | Booking Disclaimer / Terms and Conditions | The same right as under Payment mode configuration (terms per product). |

## 4. Other pages

| Module ID | Right (key) | Right name | Page | Where and how it is used |
|---|---|---|---|---|
| `BOOKING_ACTIONS` | `airAllowCancellation` | Allow Cancellation | My bookings / booking view | The Cancel option on a booking. |
| `BOOKING_ACTIONS` | `airAllowReschedule` | Allow Reschedule | My bookings / booking view | The Reschedule option on a booking. |
| `BOOKING_ACTIONS` | `airInvoiceCreditNote` | Invoice / Credit Note | My bookings / booking view | Download of the invoice and the credit note. |
| `BOOKING_ACTIONS` | `airPastTripAlert` | Past Trip Alert | Home / trips | Alerts the traveller about past trips. |
| `TRIP` | `closeTripIndesk` | Close Trip (Indesk) | Trip page (Indesk) | The Close trip option for Indesk users. |
| `TRIP` | `allowFeedback` | Allow Feedback | Trip page | The feedback option. |
| `TRIP` | `changeCostCenterRight` | Change Cost Center Approval | Trip page | The user can change the debit cost center. |
| `TRIP` | `tripExpenses` | Trip Expenses | Trip page | Expenses on the trip. |
| `TRIP` | `autoEmailApproval` | Auto Email Approval | Approval e-mail | The approver can approve from the e-mail. |
| `TRIP` | `emailBookOption` | E-Mail Book Option | Approval e-mail | The approver can approve and book from the e-mail. |
| `APPROVER_OPTION` | `corpApprovalType` | Approval Type | Approval flow | Default, Policy based or Cost Center approval. |
| `APPROVER_OPTION` | `approveAndBookOption` | Approve and Book | Approval page | The approver can complete the booking. |
| `APPROVER_OPTION` | `bypassApprovalWindow` | Bypass Approval Close to Departure | Approval flow | Skips approval when departure is within N hours. |
| `APPROVER_OPTION` | `preApprovalWindow` | Pre-Approval Issuance | Approval flow | Books first and approves afterwards when departure is close (optionally hides the PNR until the trip is approved). |
| `APPROVER_OPTION` | `rerouteCostCenter` | Re-route When the Cost Center Changes | Approval flow | The approval moves to the new cost center's owner. |
| `APPROVER_OPTION` | `policyBasedApprover` | Policy Based Approver | Approval flow | The approver is chosen by the policy the trip falls under. |
| `NOTIFICATIONS_ALERTS` | `smsNotification` | SMS Notification (Trip) | Notifications | Trip SMS messages. |
| `NOTIFICATIONS_ALERTS` | `emailNotification` | Email Notification (Trip) | Notifications | Trip e-mails. |
| `NOTIFICATIONS_ALERTS` | `waas` | WAAS (WhatsApp) | Notifications | WhatsApp notifications. |
| `NOTIFICATIONS_ALERTS` | `disasterAlert` | Disaster Alert | Notifications | Disaster alerts. |
| `NOTIFICATIONS_ALERTS` | `lowBalanceAlert` | Low Balance Alert | Notifications | Low balance alerts. |
| `NOTIFICATIONS_ALERTS` | `emailAlertsReminder` | Email Alerts and Reminder | Notifications | Reminder e-mails, by hours. |
| `NOTIFICATIONS_ALERTS` | `invoiceCreditNoteTrigger` | Invoice and Credit Note Trigger | Notifications | Invoice and credit note e-mails. |
| `NOTIFICATIONS_ALERTS` | `restrictAttributesEmail` | Restrict Attributes on Email | Notifications | Hides attribute details in e-mails. |
| `BRANDING_DOCUMENTS` | `displayCorporateName` | Display Corporate Name | Ticket copy | The corporate name on the ticket copy. |
| `INTEGRATIONS_REPORTS` | `pushBookingFeed` | Push Booking Feed | Integration (API) | The booking feed API. |
| `INTEGRATIONS_REPORTS` | `reverseDataPush` | Reverse Data Push (Happay) | Integration (API) | Reverse data push to Happay. |
| `INTEGRATIONS_REPORTS` | `dataPushWelExpense` | Data Push WelExpense | Integration (API) | The expense data push. |
| `INTEGRATIONS_REPORTS` | `gdsProfileCreation` | GDS Profile Creation | Integration (GDS) | Creates the traveller's GDS profile. |
| `INTEGRATIONS_REPORTS` | `adocLinkStatus` | Adoc Link Status (Reports) | Summary report | Extra columns in the summary report. |
| `INTEGRATIONS_REPORTS` | `rmElementNonMandatory` | RM Element Non-Mandatory (Billing API) | Billing API | Attributes are optional for the billing API. |

## Notes

- **Catalogue only, not in the database:** the console's catalogue also has a "Booking experience" category for General Rights. It has no row in `T_M_RP_MASTER_MENU`, so it is not one of the Module IDs above.
- **Saved values use labels:** the screen saves a right under its label, for example `"Allow Cancellation":"Y"`, not under its key. Code that reads `CPR_RIGHTS_VALUE` has to use the labels shown in the tables above.
- **Beta:** this list comes from the dev database. Beta may hold a different set; the same queries can be run there to compare.
