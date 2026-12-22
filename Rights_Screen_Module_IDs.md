# Rights screen: all Module IDs (current application)

Source: dev database `TENANT_APP_DEV`, tenant AA04, read on 2026-12-21.

**How this list was made.** The menu comes from CBT's `usp_RP_GetMasterMenu`, read from `T_M_RP_MASTER_MENU`. It was passed through the published app's own menu rules (`MasterMenu`), the same code the Rights screen runs. So the tabs, modules and rights below are what the screen shows. Names and descriptions come from the console's catalogue (`Models/Catalog.cs`).

- **Module ID:** the module's `RPM_CODE`. A saved value is stored as `CPR_MODULE_CODE` in `dbo.T_M_CORPORATE_RIGHTS`, with the tab's product as `CPR_PRODUCT_ID`.
- **Options:** the parts of a right that can be switched on and off on their own. None of them is switched off in the menu.

## All Module IDs (18 on 8 tabs, 172 rights)

| # | Tab | Product ID | Module ID | Module name | Trip type | Rights | Saved rows |
|---|---|---|---|---|---|---|---|
| 1 | General Rights | `COM` | `PAYMENT_MODE_CONFIGURATION` | Payment mode configuration | - | 2 | 2 |
| 2 | General Rights | `COM` | `BOOKING_ACTIONS` | Booking actions | - | 11 | 2 |
| 3 | General Rights | `COM` | `TRIP` | Trip | - | 8 | 2 |
| 4 | General Rights | `COM` | `APPROVER_OPTION` | Approver Option | - | 5 | 3 |
| 5 | General Rights | `COM` | `NOTIFICATIONS_ALERTS` | Notifications & alerts | - | 10 | 2 |
| 6 | General Rights | `COM` | `BRANDING_DOCUMENTS` | Branding & documents | - | 9 | 2 |
| 7 | General Rights | `COM` | `INTEGRATIONS_REPORTS` | Integrations & reports | - | 6 | 0 |
| 8 | General Rights | `COM` | `BOOKING_ACCESS` | Booking access | - | 8 | 2 |
| 9 | General Rights | `COM` | `LOGIN_SECURITY` | Login & security | - | 4 | 2 |
| 10 | Air | `AIR` | `DOMESTIC_FLIGHT` | Domestic Flight | Domestic | 31 | 2 |
| 11 | Air | `AIR` | `INTERNATIONAL_FLIGHT` | International Flight | International | 32 | 2 |
| 12 | Hotel | `HTL` | `DOMESTIC_HOTEL` | Domestic Hotel | Domestic | 16 | 2 |
| 13 | Hotel | `HTL` | `INTERNATIONAL_HOTEL` | International Hotel | International | 16 | 2 |
| 14 | Car | `CAR` | `DOMESTIC_CAR` | Domestic Car | Domestic | 3 | 2 |
| 15 | Bus | `BUS` | `DOMESTIC_BUS` | Domestic Bus | Domestic | 3 | 2 |
| 16 | Train | `TRN` | `DOMESTIC_TRAIN` | Domestic Train | Domestic | 4 | 2 |
| 17 | Insurance | `INS` | `DOMESTIC_INSURANCE` | Domestic Insurance | Domestic | 2 | 2 |
| 18 | Visa | `VIS` | `INTERNATIONAL_VISA` | International Visa | International | 2 | 2 |

"Saved rows" counts the corporates and groups that have a value saved for that module.

## General Rights tab (product `COM`)

### `PAYMENT_MODE_CONFIGURATION`: Payment mode configuration

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `paymentModeConfig` | Payment Mode Configuration | Allowed cards, Payment authentication type, Airline, Accommodation, Bus, Train, Insurance, Car | Allowed cards, payment authentication, and the payment modes of every product for business and personal trips. |
| 2 | `balanceCheck` | Balance Check | Balance check | Checks the balance of the corporate or of its group before booking. |

### `BOOKING_ACTIONS`: Booking actions

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `airAllowCancellation` | Allow Cancellation | - | Travellers can cancel a booking. |
| 2 | `airAllowReschedule` | Allow Reschedule | - | Travellers can reschedule a booking. |
| 3 | `airAllowTicketing` | Allow Ticketing | - | Bookings can be ticketed. |
| 4 | `airAcceptFareRule` | Accept Fare Rule | - | Travellers must accept the fare rules before booking. |
| 5 | `airAssignDelegates` | Assign Delegates | - | Travellers can assign delegates for their bookings. |
| 6 | `airAccessDelegates` | Access Delegates | - | Delegates can book for the traveller. |
| 7 | `airInvoiceCreditNote` | Invoice / Credit Note | - | Invoices and credit notes are available for bookings. |
| 8 | `airColleagueFamily` | Colleague / Family | - | Travellers can book for colleagues and family. |
| 9 | `airAllowBypassSbt` | Allow ByPass (SBT) | - | Allow bypassing the self-booking tool. |
| 10 | `airPastTripAlert` | Past Trip Alert | - | Alert travellers about past trips. |
| 11 | `airDisplayVisaInfo` | Display Visa Information | - | Show visa information for the destination. |

### `TRIP`: Trip

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `closeTripIndesk` | Close Trip (Indesk) | - | Enables the trip close option for indesk users. |
| 2 | `allowFeedback` | Allow Feedback | - | Enables the feedback option for users. |
| 3 | `changeCostCenterRight` | Change Cost Center Approval | - | Allows users to change the debit cost center. |
| 4 | `autoEmailApproval` | Auto Email Approval | - | Allows the approver to approve the trip from email. |
| 5 | `emailBookOption` | E-Mail Book Option | - | Allows the approver to approve and book the trip from email. |
| 6 | `bookingRemarksMandatory` | Booking Remarks Mandatory | - | Makes booking remarks mandatory. |
| 7 | `billable` | Billable / Non-Billable | - | Enables Billable / Non-Billable attributes on the trip page. |
| 8 | `tripExpenses` | Trip Expenses | - | Enables expenses for trips. |

### `APPROVER_OPTION`: Approver Option

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `corpApprovalType` | Approval Type | Approval Type | How trips are routed for approval: by default, by cost center, by profile and cost center, or by policy. |
| 2 | `approveAndBookOption` | Approve and Book | - | The approver can complete the booking for the traveller. |
| 3 | `bypassApprovalWindow` | Bypass Approval Close to Departure | When departure is within | Skip approval when the trip is about to start. |
| 4 | `preApprovalWindow` | Pre-Approval Issuance | When departure is within, Hide the PNR until the trip is approved | Book straight away when departure is close, and approve afterwards. |
| 5 | `rerouteCostCenter` | Re-route When the Cost Center Changes | - | If the traveller changes the debit cost center, the approval moves to that cost center's owner. |
| 6 | `policyBasedApprover` | Policy Based Approver | - | The approver is chosen by the policy the trip falls under. |

### `NOTIFICATIONS_ALERTS`: Notifications & alerts

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `smsNotification` | SMS Notification (Trip) | - | Sends SMS notifications. |
| 2 | `emailNotification` | Email Notification (Trip) | - | Sends email notifications. |
| 3 | `disasterAlert` | Disaster Alert | - | Enables disaster alerts. |
| 4 | `lowBalanceAlert` | Low Balance Alert | - | Enables low balance alerts. |
| 5 | `waas` | WAAS (WhatsApp) | - | Enables WhatsApp notification configuration. |
| 6 | `emailAlertsReminder` | Email Alerts and Reminder | - | Sends reminders for email alerts based on hours. |
| 7 | `invoiceCreditNoteTrigger` | Invoice and Credit Note Trigger | - | Enables invoice and credit note email notifications. |
| 8 | `restrictAttributesEmail` | Restrict Attributes on Email | - | Restricts attribute information on emails. |
| 9 | `pgBookingAlert` | PG Booking Alert | - | Enables payment gateway booking alerts. |
| 10 | `failedPendingAlert` | Failed & Pending Alert Mail | - | Enables failed & pending alert mails. |

### `BRANDING_DOCUMENTS`: Branding & documents

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `theme` | Theme | Theme | Theme configuration. |
| 2 | `availabilityTheme` | Availability Theme | Availability | Availability theme configuration. |
| 3 | `displayCorporateLogo` | Display Corporate Logo | - | Display the corporate logo on the login page. |
| 4 | `displayCorporateName` | Display Corporate Name | - | Display the corporate name on the ticket copy. |
| 5 | `displayCommission` | Display Commission | - | Display the commission in availability and booking. |
| 6 | `bookingDisclaimer` | Booking Disclaimer / Terms and Conditions | Airline, Accommodation, Bus, Train, Insurance, Expense, Ancillary Services, Domestic Insurance | Terms and conditions, product wise. |
| 7 | `ticketCopyFormat` | Ticket Copy Format | PDF, HTML | Configurable ticket copy download format. |
| 8 | `printTicket` | Print Ticket | With Logo, With Fare, Pax Wise | Configurable ticket information. |
| 9 | `hideServiceFee` | Hide Service Fee and GST | - | Hide the service fee in availability and booking. |

### `INTEGRATIONS_REPORTS`: Integrations & reports

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `pushBookingFeed` | Push Booking Feed | - | Enables the booking feed API. |
| 2 | `reverseDataPush` | Reverse Data Push (Happay) | - | Enables reverse data push. |
| 3 | `dataPushWelExpense` | Data Push WelExpense | - | Enables the expense data push API. |
| 4 | `gdsProfileCreation` | GDS Profile Creation | - | Enables GDS profile creation. |
| 5 | `adocLinkStatus` | Adoc Link Status (Reports) | - | Displays additional columns in the summary report. |
| 6 | `rmElementNonMandatory` | RM Element Non-Mandatory (Billing API) | - | Makes attributes non-mandatory for the billing API. |

### `BOOKING_ACCESS`: Booking access

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `allowTripOption` | Allow Trip Option | - | Allow users to raise a trip. |
| 2 | `allowOfflineBooking` | Allow Offline Booking | - | Enables offline booking. |
| 3 | `allowPersonalBooking` | Allow Personal Booking | - | Enables personal booking. |
| 4 | `allowOtherEntityBilling` | Allow Other Entity Billing | - | Enables billing to another entity. |
| 5 | `delegates` | Assign Delegates / Based On Employee | Assign Delegates, Level Header, Apply All, Based On Employee (Level Header) | Assign and access other logins based on hierarchy or corporate, for the travel desk. |
| 6 | `gstNonMandatory` | GST Non Mandatory | - | Makes GST non mandatory. |
| 7 | `gstAutoPickup` | GST Auto Pick Up (Indesk) | - | Auto picks GST based on the GST number. |
| 8 | `blockBalanceCheck` | Block Balance Check | - | Blocks the balance check. |

### `LOGIN_SECURITY`: Login & security

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `updateProfileFirstLogin` | Update Profile (First Login) | - | Ask users to update their profile on first login. |
| 2 | `changePasswordFirstLogin` | Change Password (First Login) | - | Ask users to change their password on first login. |
| 3 | `acceptTermsFirstLogin` | Accept Terms & Conditions (First Login) | - | Ask users to accept terms & conditions on first login. |
| 4 | `ssoLogin` | SSO Login | - | SAML, OpenID Connect, ADFS and other SSO setups. |

## Air tab (product `AIR`)

### `DOMESTIC_FLIGHT`: Domestic Flight (Domestic)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfAir` | Airline in Travel Request Form | Domestic requests, International requests, Domestic approval, International approval, Domestic cabin type, International cabin type | Travellers can request airline in the Travel Request Form. |
| 2 | `airSearch` | Airline search | Domestic, International | Cabin type, airline filter, multicity and which airlines travellers can search, for domestic and international trips. |
| 3 | `airFareTypes` | All-Fare Types | Apply to, Fare types, Sub fare type, Airline wise fare type (exclude) | The fare types and sub fare types travellers can book. Choose “Airline wise” to remove fares for specific airlines. |
| 4 | `airBlockRbd` | Block RBD | RBD blocks | Booking classes (RBD) travellers can’t book, by location, employee email, airline and airport. |
| 5 | `airFareComparison` | Fare Comparison | Fare comparison | The fare types compared with the fare a traveller picks, by location and employee email. |
| 6 | `airSsrBusiness` | Business trip SSR | Domestic, International | Special service requests (baggage, meals, seat map, other) travellers can add, and which of them are chargeable. |
| 7 | `airSsrPersonal` | Personal trip SSR | Domestic, International | Special service requests (baggage, meals, seat map, other) travellers can add, and which of them are chargeable. |
| 8 | `airDeptTimeFilter` | Departure time filter | Slot length (hours), Time slots | Departure time slots travellers can filter flights by: choose the slot length (hours), then the slots. |
| 9 | `airDeptTimeUserInput` | Departure time filter (based on user input) | Domestic, International | Show flights within ± hours of the departure time the traveller enters. |
| 10 | `airFareDisplayOrder` | Fare display order | Show first | Which fares are listed first in flight results. |
| 11 | `airAllowRebook` | Allow Rebook | Domestic, International | Travellers can rebook a flight. Set how rebooking works for domestic and international trips. |
| 12 | `airLayover` | Layover time | Domestic, International | Maximum layover time for connecting flights. |
| 13 | `airStopOver` | Stop over | Domestic, International | How many stops are allowed, and which are shown by default. |
| 14 | `airCommunication` | Airline communication | Email id, Allow edit while booking, Mobile no., Allow edit while booking 2 | The email id and mobile number passed to the airline for flight-related communications. |
| 15 | `airItinerary` | Itinerary template | Template, With CO2 | The template used for flight itineraries. |
| 16 | `airGuestBooking` | Allow guest booking | Level | Whether, and at which level, guests can be booked. |
| 17 | `airAvailabilityRestriction` | Airline availability restriction | Restriction | Limit which flights are shown in availability. |
| 18 | `zeroBaggageAlert` | Zero Baggage Alert | - | Enables the zero baggage alert. |
| 19 | `nonRefundableAlert` | Non-refundable Fare Alert | - | Enables the non-refundable fare alert. |
| 20 | `reminderAlert_Air` | Reminder Alert | - | Enables reminder alerts. |
| 21 | `sectorWiseGst` | Sector Wise GST | - | Fetches GST sector wise. |
| 22 | `airlineTicketCopy` | Airline Ticket Copy | Airline Ticket Copy | Configurable ticket template (Air). |
| 23 | `personalBookingExcludeFares` | Personal Booking (Exclude Fares) | Exclude fares | Configuration for personal booking availability fares. |
| 24 | `bookDifferentFlight` | Book Different Flight (Indesk) | - | Lets the indesk user change the flight an employee requested. |
| 25 | `verifyPassport` | Verify Passport Details | - | Ask for name verification before the trip is submitted. |
| 26 | `chooseSuggestedFlight` | Choose Suggested Flight | - | Enables suggested flights for the approver. |
| 27 | `blockSuggestedFlight` | Block Suggested Flight | - | Blocks flight suggestions. |
| 28 | `suggestedFlightsTa` | Suggested Flights (Ticketing & Accounting) | - | Enables suggested flights for ticketing & accounting. |
| 29 | `carbonEmission` | Carbon Emission | - | Displays and captures CO2 for the selected flight. |
| 30 | `autoSelectSeat` | Auto Select Seat | - | Auto selects a free seat based on profile preference. |
| 31 | `autoSaveFfn` | Auto Save FFN | - | Saves the FFN used in a booking to the profile. |

### `INTERNATIONAL_FLIGHT`: International Flight (International)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfAir` | Airline in Travel Request Form | Domestic requests, International requests, Domestic approval, International approval, Domestic cabin type, International cabin type | Travellers can request airline in the Travel Request Form. |
| 2 | `airSearch` | Airline search | Domestic, International | Cabin type, airline filter, multicity and which airlines travellers can search, for domestic and international trips. |
| 3 | `airFareTypes` | All-Fare Types | Apply to, Fare types, Sub fare type, Airline wise fare type (exclude) | The fare types and sub fare types travellers can book. Choose “Airline wise” to remove fares for specific airlines. |
| 4 | `airBlockRbd` | Block RBD | RBD blocks | Booking classes (RBD) travellers can’t book, by location, employee email, airline and airport. |
| 5 | `airFareComparison` | Fare Comparison | Fare comparison | The fare types compared with the fare a traveller picks, by location and employee email. |
| 6 | `airSsrBusiness` | Business trip SSR | Domestic, International | Special service requests (baggage, meals, seat map, other) travellers can add, and which of them are chargeable. |
| 7 | `airSsrPersonal` | Personal trip SSR | Domestic, International | Special service requests (baggage, meals, seat map, other) travellers can add, and which of them are chargeable. |
| 8 | `airDeptTimeFilter` | Departure time filter | Slot length (hours), Time slots | Departure time slots travellers can filter flights by: choose the slot length (hours), then the slots. |
| 9 | `airDeptTimeUserInput` | Departure time filter (based on user input) | Domestic, International | Show flights within ± hours of the departure time the traveller enters. |
| 10 | `airFareDisplayOrder` | Fare display order | Show first | Which fares are listed first in flight results. |
| 11 | `airAllowRebook` | Allow Rebook | Domestic, International | Travellers can rebook a flight. Set how rebooking works for domestic and international trips. |
| 12 | `airLayover` | Layover time | Domestic, International | Maximum layover time for connecting flights. |
| 13 | `airStopOver` | Stop over | Domestic, International | How many stops are allowed, and which are shown by default. |
| 14 | `airCommunication` | Airline communication | Email id, Allow edit while booking, Mobile no., Allow edit while booking 2 | The email id and mobile number passed to the airline for flight-related communications. |
| 15 | `airItinerary` | Itinerary template | Template, With CO2 | The template used for flight itineraries. |
| 16 | `airGuestBooking` | Allow guest booking | Level | Whether, and at which level, guests can be booked. |
| 17 | `airAvailabilityRestriction` | Airline availability restriction | Restriction | Limit which flights are shown in availability. |
| 18 | `zeroBaggageAlert` | Zero Baggage Alert | - | Enables the zero baggage alert. |
| 19 | `nonRefundableAlert` | Non-refundable Fare Alert | - | Enables the non-refundable fare alert. |
| 20 | `reminderAlert_Air` | Reminder Alert | - | Enables reminder alerts. |
| 21 | `sectorWiseGst` | Sector Wise GST | - | Fetches GST sector wise. |
| 22 | `singleInvoiceRoundtrip` | Single Invoice For Roundtrip LCC | - | Generates a single invoice for international round trips. |
| 23 | `airlineTicketCopy` | Airline Ticket Copy | Airline Ticket Copy | Configurable ticket template (Air). |
| 24 | `personalBookingExcludeFares` | Personal Booking (Exclude Fares) | Exclude fares | Configuration for personal booking availability fares. |
| 25 | `bookDifferentFlight` | Book Different Flight (Indesk) | - | Lets the indesk user change the flight an employee requested. |
| 26 | `verifyPassport` | Verify Passport Details | - | Ask for name verification before the trip is submitted. |
| 27 | `chooseSuggestedFlight` | Choose Suggested Flight | - | Enables suggested flights for the approver. |
| 28 | `blockSuggestedFlight` | Block Suggested Flight | - | Blocks flight suggestions. |
| 29 | `suggestedFlightsTa` | Suggested Flights (Ticketing & Accounting) | - | Enables suggested flights for ticketing & accounting. |
| 30 | `carbonEmission` | Carbon Emission | - | Displays and captures CO2 for the selected flight. |
| 31 | `autoSelectSeat` | Auto Select Seat | - | Auto selects a free seat based on profile preference. |
| 32 | `autoSaveFfn` | Auto Save FFN | - | Saves the FFN used in a booking to the profile. |

## Hotel tab (product `HTL`)

### `DOMESTIC_HOTEL`: Domestic Hotel (Domestic)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfHotel` | Accommodation in Travel Request Form | Domestic requests, International requests, Domestic approval, International approval | Travellers can request accommodation in the Travel Request Form. |
| 2 | `hotelCorpRates` | Corporate contracted rate | Domestic, International | Hotel categories and star ratings travellers can book at corporate contracted rates. |
| 3 | `hotelRiyaRates` | Riya contracted rate | Domestic, International | Hotel categories and star ratings travellers can book at Riya contracted rates. |
| 4 | `hotelRadiusSearch` | Radius search | Domestic, International, Allow display | Search hotels within a distance, for domestic and international trips. |
| 5 | `hotelEmailAlert` | Accommodation email alert | Send to | Who receives the accommodation email alert. |
| 6 | `hotelItineraryTemplate` | Hotel itinerary template | Template | The template used for hotel itineraries. |
| 7 | `hotelBlock` | Hotel block | Blocked hotels | Hotels that travellers can't book (hotel names, one per line or comma separated). |
| 8 | `hotelCompanyLocation` | Company location | Company location | The company location used for hotel search. |
| 9 | `hotelAvailabilityDisplay` | Availability display | Display, Display order, Number of tabs, Tabs | How hotel availability is shown: one list, or tabs of chosen hotel types. |
| 10 | `airHotelPanRates` | Hotel PAN Rates | - | Show PAN-based hotel rates. |
| 11 | `reminderAlert_Hotel` | Reminder Alert | - | Enables reminder alerts. |
| 12 | `hotelVoucher` | Hotel Voucher | Hotel Voucher | Configurable ticket template (Hotel). |
| 13 | `displayHotelRate` | Display Hotel Rate (Ticket Copy) | Display hotel rate for | Configurable ticket information (Hotel). |
| 14 | `inventoryGradewise` | Inventory Gradewise Mapping | - | Offline inventory restriction based on city and hotel. |
| 15 | `verifyPassport` | Verify Passport Details | - | Ask for name verification before the trip is submitted. |
| 16 | `autoSaveHotelMembership` | Auto Save Hotel Membership | - | Saves the hotel membership used in a booking to the profile. |

### `INTERNATIONAL_HOTEL`: International Hotel (International)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfHotel` | Accommodation in Travel Request Form | Domestic requests, International requests, Domestic approval, International approval | Travellers can request accommodation in the Travel Request Form. |
| 2 | `hotelCorpRates` | Corporate contracted rate | Domestic, International | Hotel categories and star ratings travellers can book at corporate contracted rates. |
| 3 | `hotelRiyaRates` | Riya contracted rate | Domestic, International | Hotel categories and star ratings travellers can book at Riya contracted rates. |
| 4 | `hotelRadiusSearch` | Radius search | Domestic, International, Allow display | Search hotels within a distance, for domestic and international trips. |
| 5 | `hotelEmailAlert` | Accommodation email alert | Send to | Who receives the accommodation email alert. |
| 6 | `hotelItineraryTemplate` | Hotel itinerary template | Template | The template used for hotel itineraries. |
| 7 | `hotelBlock` | Hotel block | Blocked hotels | Hotels that travellers can't book (hotel names, one per line or comma separated). |
| 8 | `hotelCompanyLocation` | Company location | Company location | The company location used for hotel search. |
| 9 | `hotelAvailabilityDisplay` | Availability display | Display, Display order, Number of tabs, Tabs | How hotel availability is shown: one list, or tabs of chosen hotel types. |
| 10 | `airHotelPanRates` | Hotel PAN Rates | - | Show PAN-based hotel rates. |
| 11 | `reminderAlert_Hotel` | Reminder Alert | - | Enables reminder alerts. |
| 12 | `hotelVoucher` | Hotel Voucher | Hotel Voucher | Configurable ticket template (Hotel). |
| 13 | `displayHotelRate` | Display Hotel Rate (Ticket Copy) | Display hotel rate for | Configurable ticket information (Hotel). |
| 14 | `inventoryGradewise` | Inventory Gradewise Mapping | - | Offline inventory restriction based on city and hotel. |
| 15 | `verifyPassport` | Verify Passport Details | - | Ask for name verification before the trip is submitted. |
| 16 | `autoSaveHotelMembership` | Auto Save Hotel Membership | - | Saves the hotel membership used in a booking to the profile. |

## Car tab (product `CAR`)

### `DOMESTIC_CAR`: Domestic Car (Domestic)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfCar` | Car in Travel Request Form | Domestic approval | Travellers can request car in the Travel Request Form. Domestic requests only. |
| 2 | `carEmailAlert` | Car email alert | Send to | Who receives the car email alert. |
| 3 | `reminderAlert_Car` | Reminder Alert | - | Enables reminder alerts. |

## Bus tab (product `BUS`)

### `DOMESTIC_BUS`: Domestic Bus (Domestic)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfBus` | Bus in Travel Request Form | Domestic approval | Travellers can request bus in the Travel Request Form. Domestic requests only. |
| 2 | `busType` | Bus type | Bus type | The bus types travellers can book. |
| 3 | `reminderAlert_Bus` | Reminder Alert | - | Enables reminder alerts. |

## Train tab (product `TRN`)

### `DOMESTIC_TRAIN`: Domestic Train (Domestic)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfTrain` | Train in Travel Request Form | Domestic approval | Travellers can request train in the Travel Request Form. Domestic requests only. |
| 2 | `trainType` | Train type | Train type | The classes travellers can book. |
| 3 | `trainQuota` | Train quota | Train quota | The quotas travellers can book under. |
| 4 | `reminderAlert_Train` | Reminder Alert | - | Enables reminder alerts. |

## Insurance tab (product `INS`)

### `DOMESTIC_INSURANCE`: Domestic Insurance (Domestic)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfInsurance` | Insurance in Travel Request Form | Domestic approval | Travellers can request insurance in the Travel Request Form. Domestic requests only. |
| 2 | `reminderAlert_Insurance` | Reminder Alert | - | Enables reminder alerts. |

## Visa tab (product `VIS`)

### `INTERNATIONAL_VISA`: International Visa (International)

| # | Right (key) | Right name | Options | What it does |
|---|---|---|---|---|
| 1 | `trfVisa` | Visa in Travel Request Form | International approval | Travellers can request visa in the Travel Request Form. International requests only. |
| 2 | `reminderAlert_Visa` | Reminder Alert | - | Enables reminder alerts. |

## Where the screen differs from the stored menu

`RPM_RIGHTS` in `T_M_RP_MASTER_MENU` lists some rights the screen does not show in that module. The app moves or hides them when it reads the menu. A saved value stays under the module it was saved in.

| Module ID | Listed in the table but not shown here | Why |
|---|---|---|
| `PAYMENT_MODE_CONFIGURATION` | `delegates` | Listed in several General Rights modules: shown once, in `BOOKING_ACCESS`. |
| `PAYMENT_MODE_CONFIGURATION` | `personalBookingExcludeFares` | An Air right, not a General Rights one: shown on the Air tab only (`DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`). |
| `PAYMENT_MODE_CONFIGURATION` | `bookingDisclaimer` | Listed in several General Rights modules: shown once, in `BRANDING_DOCUMENTS`. |
| `DOMESTIC_FLIGHT` | `failedPendingAlert_Air`, `pgBookingAlert_Air` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `DOMESTIC_FLIGHT` | `ticketCopyFormat_Air`, `printTicket_Air`, `hideServiceFee_Air` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `DOMESTIC_FLIGHT` | `productWiseConfig_Air` | Product Wise Configuration was removed from the app; no tab shows it. |
| `INTERNATIONAL_FLIGHT` | `failedPendingAlert_Air`, `pgBookingAlert_Air` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `INTERNATIONAL_FLIGHT` | `ticketCopyFormat_Air`, `printTicket_Air`, `hideServiceFee_Air` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `INTERNATIONAL_FLIGHT` | `productWiseConfig_Air` | Product Wise Configuration was removed from the app; no tab shows it. |
| `DOMESTIC_HOTEL` | `failedPendingAlert_Hotel`, `pgBookingAlert_Hotel` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `DOMESTIC_HOTEL` | `ticketCopyFormat_Hotel`, `printTicket_Hotel`, `hideServiceFee_Hotel` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `DOMESTIC_HOTEL` | `productWiseConfig_Hotel` | Product Wise Configuration was removed from the app; no tab shows it. |
| `DOMESTIC_HOTEL` | `autoSaveFfn` | On the Hotel tab it is shown as Auto Save Hotel Membership (`autoSaveHotelMembership`). |
| `INTERNATIONAL_HOTEL` | `failedPendingAlert_Hotel`, `pgBookingAlert_Hotel` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `INTERNATIONAL_HOTEL` | `ticketCopyFormat_Hotel`, `printTicket_Hotel`, `hideServiceFee_Hotel` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `INTERNATIONAL_HOTEL` | `productWiseConfig_Hotel` | Product Wise Configuration was removed from the app; no tab shows it. |
| `INTERNATIONAL_HOTEL` | `autoSaveFfn` | On the Hotel tab it is shown as Auto Save Hotel Membership (`autoSaveHotelMembership`). |
| `DOMESTIC_CAR` | `failedPendingAlert_Car`, `pgBookingAlert_Car` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `DOMESTIC_CAR` | `ticketCopyFormat_Car`, `printTicket_Car`, `hideServiceFee_Car` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `DOMESTIC_CAR` | `productWiseConfig_Car` | Product Wise Configuration was removed from the app; no tab shows it. |
| `DOMESTIC_BUS` | `failedPendingAlert_Bus`, `pgBookingAlert_Bus` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `DOMESTIC_BUS` | `ticketCopyFormat_Bus`, `printTicket_Bus`, `hideServiceFee_Bus` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `DOMESTIC_BUS` | `productWiseConfig_Bus` | Product Wise Configuration was removed from the app; no tab shows it. |
| `DOMESTIC_TRAIN` | `failedPendingAlert_Train`, `pgBookingAlert_Train` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `DOMESTIC_TRAIN` | `ticketCopyFormat_Train`, `printTicket_Train`, `hideServiceFee_Train` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `DOMESTIC_TRAIN` | `productWiseConfig_Train` | Product Wise Configuration was removed from the app; no tab shows it. |
| `DOMESTIC_INSURANCE` | `failedPendingAlert_Insurance`, `pgBookingAlert_Insurance` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `DOMESTIC_INSURANCE` | `ticketCopyFormat_Insurance`, `printTicket_Insurance`, `hideServiceFee_Insurance` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `DOMESTIC_INSURANCE` | `productWiseConfig_Insurance` | Product Wise Configuration was removed from the app; no tab shows it. |
| `INTERNATIONAL_VISA` | `failedPendingAlert_Visa`, `pgBookingAlert_Visa` | One setting for every product now: shown once, under General Rights > Notifications & alerts. |
| `INTERNATIONAL_VISA` | `ticketCopyFormat_Visa`, `printTicket_Visa`, `hideServiceFee_Visa` | One setting for every product now: shown once, under General Rights > Branding & documents. |
| `INTERNATIONAL_VISA` | `productWiseConfig_Visa` | Product Wise Configuration was removed from the app; no tab shows it. |

## Not on the screen

- **Deleted modules:**
  - `BALANCE_CHECK`: its right is now in `PAYMENT_MODE_CONFIGURATION`. 1 saved row remains.
  - `GST_BILLING`: its rights are now in `BOOKING_ACCESS` and `INTEGRATIONS_REPORTS`. No saved rows.
  - Both are soft-deleted in `T_M_RP_MASTER_MENU`.
- **Saved codes with no menu row:** `T_M_CORPORATE_RIGHTS` also holds `HOTEL_CAPPING_LIMIT` (HTL, 2 rows) and `POLICY_BASED_ON_AMOUNT` (POL, 1 row). They have no row in `T_M_RP_MASTER_MENU`, so no screen shows them. They look like older test saves.
- **Policies and Approvers screens:** they have their own modules (`POLICY_*`) and are not part of the Rights screen.
