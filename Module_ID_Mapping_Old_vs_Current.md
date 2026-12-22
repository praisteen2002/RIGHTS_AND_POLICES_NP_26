# Module ID mapping: old booking flow → current application

- **Old source:** `B2E/STS_COMMON_CBT_DEV(VS-22)/STS_CBT`: the admin screen `Scripts/AdminJS/RightsandPolicy.js` and the readers in `Controllers/*.cs`.
- **Current application:** Rights & Policies, from the dev database `TENANT_APP_DEV`, table `dbo.T_M_RP_MASTER_MENU` (tenant AA04), read on 2026-12-21.
  - The **current Module ID** is `RPM_CODE`.
  - The **right** is the key inside that module's `RPM_RIGHTS`.

The headers, sequence and duplicates are kept exactly as in the old flow (121 entries).

**How to read the tables**

- **Current Module ID(s):** the module that now holds the same setting.
  - The current app keeps one module per product and trip type (`DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, …) and one per policy area.
  - So one old ID can map to several current IDs.
- **Current right(s):** the setting inside that module. `;` separates the rights of different modules, in the order the modules are listed.
- **Match:**
  - **Exact:** the same function, found from what the old code saves and reads.
  - **Split:** one old module whose options are now spread over several current modules (CORPROATE_GENERAL and MODEL_AFTER_AIRLINE).
  - **Partial:** the current right covers the main function but not every old option. The section "Partial matches" below says what is not covered.
  - **Name only:** the old ID does not appear anywhere in the old source code (searched in all .cs/.cshtml/.js/.sql/.xml). It is matched by its name to the current right with the same function. Please confirm these.
  - **Missing:** there is no current Module ID with that function.

## Summary – header-wise

| Header / Page | Entries | Exact | Split | Partial | Name only | Missing |
|---|---|---|---|---|---|---|
| 1. On Click Trip Planner | 28 | 18 | 2 | 2 | 4 | 2 |
| 2. After Selecting Corporate | 28 | 18 | 2 | 2 | 4 | 2 |
| 3. After Search in Availability Page | 11 | 2 | 2 | 5 | 2 | 0 |
| 4. After Clicking Add to Trip | 9 | 1 | 2 | 4 | 1 | 1 |
| 5. After Clicking Confirm Trip | 19 | 8 | 3 | 5 | 0 | 3 |
| 6. After Submitting | 6 | 1 | 2 | 0 | 2 | 1 |
| 7. After Clicking Book | 20 | 8 | 6 | 0 | 3 | 3 |
| **Total** | **121** | **56** | **19** | **18** | **16** | **12** |

By distinct old Module ID (53): 30 Exact, 2 Split, 8 Partial, 8 Name only, 5 Missing.

## 1. On Click Trip Planner

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `SERVICEFEEGST_CONFIG` | `BRANDING_DOCUMENTS` | `hideServiceFee (Hide Service Fee and GST: one setting for every product)` | Exact |
| 2 | `HIDE_MARKUP_CONFIG` | — | — | **Missing** |
| 3 | `COMPLAINCE` | `POLICY_AIR_FARE_CONTROLS`, `POLICY_AIR_BOOKING_WINDOW` | `basedOnAmount`, `timeWindow`, `compliantFare`; `travelDatePolicies` | Exact |
| 4 | `ADD_AIRLINE_CONFIG` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airSearch (cabin type`, `airline filter`, `multicity`, `airlines)` | Exact |
| 5 | `AIRLINE_FILTER` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airDeptTimeFilter`, `airDeptTimeUserInput`, `airStopOver`, `airFareDisplayOrder` | Exact |
| 6 | `FARE_TYPE` | `DOMESTIC_FLIGHT` | `airFareTypes (Fare types)` | Exact |
| 7 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 8 | `MODEL_AFTER_AIRLINE` | `BOOKING_ACTIONS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAllowCancellation`, `airAllowReschedule`, `airAllowTicketing`, `airAcceptFareRule`, `airAssignDelegates`, `airAccessDelegates`, `airInvoiceCreditNote`, `airColleagueFamily`, `airDisplayVisaInfo`; `airAllowRebook`, `airSsrBusiness`, `airSsrPersonal`, `airGuestBooking`, `airItinerary` | Split |
| 9 | `ADD_TRAIN_CONFIG` | `DOMESTIC_TRAIN` | `trainType`, `trainQuota` | Exact |
| 10 | `ALERT_MESSAGE` | `POLICY_ALL_PRODUCTS_SEARCH`, `POLICY_AIR_PRODUCTS_SEARCH` | `chooseProduct (Alert for`, `Alert message)`, `searchProduct` | Partial |
| 11 | `PERSONAL_BOOK` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `personalBookingExcludeFares` | Exact |
| 12 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |
| 13 | `UPGRADE_CLASS` | `POLICY_AIR_FARE_CONTROLS` | `upgradeClass` | Exact |
| 14 | `CORPORATELINKGENERATE` | — | — | **Missing** |
| 15 | `AVILABILITY_RESTRICTION` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAvailabilityRestriction` | Exact |
| 16 | `LAYOVER_TIME` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airLayover` | Exact |
| 17 | `SUB_FARE_TYPE` | `DOMESTIC_FLIGHT` | `airFareTypes (Sub fare type)` | Exact |
| 18 | `STOPOVER` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airStopOver` | Exact |
| 19 | `FARE_TYPE_INT` | `INTERNATIONAL_FLIGHT` | `airFareTypes (Fare types)` | Exact |
| 20 | `SUB_FARE_TYPE_INT` | `INTERNATIONAL_FLIGHT` | `airFareTypes (Sub fare type)` | Exact |
| 21 | `XL_WITH_CO2` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `carbonEmission`, `airItinerary` | Exact |
| 22 | `ACC_HTLCITY` | `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL` | `hotelCompanyLocation` | Exact |
| 23 | `ADD_HOTEL_CONFIG` | `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL` | `hotelCorpRates`, `hotelRiyaRates` | Exact |
| 24 | `OFFLINE_CABIN_TYPE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `trfAir (Domestic / International cabin type)` | Name only |
| 25 | `OFFLINEPRODUCT` | `BOOKING_ACCESS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL`, `DOMESTIC_CAR` | `allowOfflineBooking`; `trfAir`, `trfHotel`, `trfCar` | Exact |
| 26 | `FARE_COMPARISON` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, `POLICY_AIR_FARE_CONTROLS` | `airFareComparison`; `fareComparison` | Name only |
| 27 | `AIRLINE_FARE_TYPE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airFareTypes (Airline wise fare type)` | Name only |
| 28 | `AIRLINE_SUBFARE_TYPE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airFareTypes (Airline wise`, `Sub fare type)` | Name only |

## 2. After Selecting Corporate

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 2 | `COMPLAINCE` | `POLICY_AIR_FARE_CONTROLS`, `POLICY_AIR_BOOKING_WINDOW` | `basedOnAmount`, `timeWindow`, `compliantFare`; `travelDatePolicies` | Exact |
| 3 | `ADD_AIRLINE_CONFIG` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airSearch (cabin type`, `airline filter`, `multicity`, `airlines)` | Exact |
| 4 | `AIRLINE_FILTER` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airDeptTimeFilter`, `airDeptTimeUserInput`, `airStopOver`, `airFareDisplayOrder` | Exact |
| 5 | `FARE_TYPE` | `DOMESTIC_FLIGHT` | `airFareTypes (Fare types)` | Exact |
| 6 | `MODEL_AFTER_AIRLINE` | `BOOKING_ACTIONS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAllowCancellation`, `airAllowReschedule`, `airAllowTicketing`, `airAcceptFareRule`, `airAssignDelegates`, `airAccessDelegates`, `airInvoiceCreditNote`, `airColleagueFamily`, `airDisplayVisaInfo`; `airAllowRebook`, `airSsrBusiness`, `airSsrPersonal`, `airGuestBooking`, `airItinerary` | Split |
| 7 | `ADD_TRAIN_CONFIG` | `DOMESTIC_TRAIN` | `trainType`, `trainQuota` | Exact |
| 8 | `ALERT_MESSAGE` | `POLICY_ALL_PRODUCTS_SEARCH`, `POLICY_AIR_PRODUCTS_SEARCH` | `chooseProduct (Alert for`, `Alert message)`, `searchProduct` | Partial |
| 9 | `PERSONAL_BOOK` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `personalBookingExcludeFares` | Exact |
| 10 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |
| 11 | `SERVICEFEEGST_CONFIG` | `BRANDING_DOCUMENTS` | `hideServiceFee (Hide Service Fee and GST: one setting for every product)` | Exact |
| 12 | `UPGRADE_CLASS` | `POLICY_AIR_FARE_CONTROLS` | `upgradeClass` | Exact |
| 13 | `CORPORATELINKGENERATE` | — | — | **Missing** |
| 14 | `AVILABILITY_RESTRICTION` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAvailabilityRestriction` | Exact |
| 15 | `LAYOVER_TIME` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airLayover` | Exact |
| 16 | `SUB_FARE_TYPE` | `DOMESTIC_FLIGHT` | `airFareTypes (Sub fare type)` | Exact |
| 17 | `STOPOVER` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airStopOver` | Exact |
| 18 | `FARE_TYPE_INT` | `INTERNATIONAL_FLIGHT` | `airFareTypes (Fare types)` | Exact |
| 19 | `SUB_FARE_TYPE_INT` | `INTERNATIONAL_FLIGHT` | `airFareTypes (Sub fare type)` | Exact |
| 20 | `XL_WITH_CO2` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `carbonEmission`, `airItinerary` | Exact |
| 21 | `HIDE_MARKUP_CONFIG` | — | — | **Missing** |
| 22 | `ACC_HTLCITY` | `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL` | `hotelCompanyLocation` | Exact |
| 23 | `ADD_HOTEL_CONFIG` | `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL` | `hotelCorpRates`, `hotelRiyaRates` | Exact |
| 24 | `OFFLINE_CABIN_TYPE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `trfAir (Domestic / International cabin type)` | Name only |
| 25 | `OFFLINEPRODUCT` | `BOOKING_ACCESS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL`, `DOMESTIC_CAR` | `allowOfflineBooking`; `trfAir`, `trfHotel`, `trfCar` | Exact |
| 26 | `FARE_COMPARISON` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, `POLICY_AIR_FARE_CONTROLS` | `airFareComparison`; `fareComparison` | Name only |
| 27 | `AIRLINE_FARE_TYPE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airFareTypes (Airline wise fare type)` | Name only |
| 28 | `AIRLINE_SUBFARE_TYPE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airFareTypes (Airline wise`, `Sub fare type)` | Name only |

## 3. After Search in Availability Page

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `ALERT_MESSAGE` | `POLICY_ALL_PRODUCTS_SEARCH`, `POLICY_AIR_PRODUCTS_SEARCH` | `chooseProduct (Alert for`, `Alert message)`, `searchProduct` | Partial |
| 2 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 3 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |
| 4 | `POLICYBASEDAPPROVER` | `APPROVER_OPTION` | `corpApprovalType (Policy based)` | Name only |
| 5 | `FARE_TYPE` | `DOMESTIC_FLIGHT` | `airFareTypes (Fare types)` | Exact |
| 6 | `RBD_BLOCK` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, `POLICY_AIR_FARE_CONTROLS` | `airBlockRbd`; `blockRbd` | Exact |
| 7 | `HAND_BAGGAGE` | `DOMESTIC_FLIGHT` | `airFareTypes (Hand Baggage fare type)` | Partial |
| 8 | `HAND_BAGGAGE_INT` | `INTERNATIONAL_FLIGHT` | `airFareTypes (Hand Baggage fare type)` | Partial |
| 9 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 10 | `AVAIL_TEMPLATE` | `BRANDING_DOCUMENTS` | `availabilityTheme` | Name only |
| 11 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |

## 4. After Clicking Add to Trip

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `ALERT_MESSAGE` | `POLICY_ALL_PRODUCTS_SEARCH`, `POLICY_AIR_PRODUCTS_SEARCH` | `chooseProduct (Alert for`, `Alert message)`, `searchProduct` | Partial |
| 2 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |
| 3 | `ALERT_MESSAGE` | `POLICY_ALL_PRODUCTS_SEARCH`, `POLICY_AIR_PRODUCTS_SEARCH` | `chooseProduct (Alert for`, `Alert message)`, `searchProduct` | Partial |
| 4 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 5 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |
| 6 | `POLICYBASEDAPPROVER` | `APPROVER_OPTION` | `corpApprovalType (Policy based)` | Name only |
| 7 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 8 | `SERVICEFEEGST_CONFIG` | `BRANDING_DOCUMENTS` | `hideServiceFee (Hide Service Fee and GST: one setting for every product)` | Exact |
| 9 | `HIDE_MARKUP_CONFIG` | — | — | **Missing** |

## 5. After Clicking Confirm Trip

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `POST_TRIP` | `APPROVER_OPTION` | `preApprovalWindow (Pre-Approval Issuance)` | Partial |
| 2 | `MODEL_AFTER_AIRLINE` | `BOOKING_ACTIONS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAllowCancellation`, `airAllowReschedule`, `airAllowTicketing`, `airAcceptFareRule`, `airAssignDelegates`, `airAccessDelegates`, `airInvoiceCreditNote`, `airColleagueFamily`, `airDisplayVisaInfo`; `airAllowRebook`, `airSsrBusiness`, `airSsrPersonal`, `airGuestBooking`, `airItinerary` | Split |
| 3 | `SSR_RIGHTS` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airSsrBusiness`, `airSsrPersonal` | Exact |
| 4 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 5 | `PAYMENT_MODE` | `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig` | Exact |
| 6 | `PRODUCT` | — | — | **Missing** |
| 7 | `AIRLINE_COMMUNICATION` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airCommunication` | Exact |
| 8 | `PAYMENTMODE_CONFIG` | `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig` | Exact |
| 9 | `TERMSCONDITION` | `BRANDING_DOCUMENTS` | `bookingDisclaimer` | Exact |
| 10 | `SERVICEFEEGST_CONFIG` | `BRANDING_DOCUMENTS` | `hideServiceFee (Hide Service Fee and GST: one setting for every product)` | Exact |
| 11 | `OPTIONALAPPROVER` | — | — | **Missing** |
| 12 | `ALLOWBYPASS` | `APPROVER_OPTION` | `bypassApprovalWindow` | Partial |
| 13 | `BYPASS_APPROVER` | `APPROVER_OPTION` | `bypassApprovalWindow (When departure is within)` | Partial |
| 14 | `HIDE_MARKUP_CONFIG` | — | — | **Missing** |
| 15 | `PREFERRED_HOTELS` | `POLICY_HOTEL_HOTEL_CONTROLS` | `hotelChain (List type: Preferred)` | Partial |
| 16 | `COMPLAINCE_APPROVAL` | `POLICY_ALL_FARE_CONTROLS`, `POLICY_AIR_FARE_CONTROLS`, `APPROVER_OPTION` | `basedOnAmount (Condition`, `Amount`, `Upper amount)`; `corpApprovalType` | Partial |
| 17 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 18 | `PAYMENTMODE_CONFIG` | `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig` | Exact |
| 19 | `CARDTYPE_CONFIG` | `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig (Allowed cards)` | Exact |

## 6. After Submitting

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `DIFFERENT_FLIGHT` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `bookDifferentFlight` | Name only |
| 2 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 3 | `PAYMENTMODE_CONFIG` | `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig` | Exact |
| 4 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 5 | `WAAS` | `NOTIFICATIONS_ALERTS` | `waas` | Name only |
| 6 | `BOOKING_MAIL_TEXT` | — | — | **Missing** |

## 7. After Clicking Book

| S.No | Old Module ID | Current Module ID(s) | Current right(s) in that module | Match |
|---|---|---|---|---|
| 1 | `DIFFERENT_FLIGHT` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `bookDifferentFlight` | Name only |
| 2 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 3 | `PAYMENTMODE_CONFIG` | `PAYMENT_MODE_CONFIGURATION` | `paymentModeConfig` | Exact |
| 4 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 5 | `WAAS` | `NOTIFICATIONS_ALERTS` | `waas` | Name only |
| 6 | `MODEL_AFTER_AIRLINE` | `BOOKING_ACTIONS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAllowCancellation`, `airAllowReschedule`, `airAllowTicketing`, `airAcceptFareRule`, `airAssignDelegates`, `airAccessDelegates`, `airInvoiceCreditNote`, `airColleagueFamily`, `airDisplayVisaInfo`; `airAllowRebook`, `airSsrBusiness`, `airSsrPersonal`, `airGuestBooking`, `airItinerary` | Split |
| 7 | `INVOICE_TRIGGER` | `NOTIFICATIONS_ALERTS` | `invoiceCreditNoteTrigger` | Exact |
| 8 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 9 | `APP_THEME` | `BRANDING_DOCUMENTS` | `theme` | Exact |
| 10 | `MODEL_AFTER_AIRLINE` | `BOOKING_ACTIONS`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `airAllowCancellation`, `airAllowReschedule`, `airAllowTicketing`, `airAcceptFareRule`, `airAssignDelegates`, `airAccessDelegates`, `airInvoiceCreditNote`, `airColleagueFamily`, `airDisplayVisaInfo`; `airAllowRebook`, `airSsrBusiness`, `airSsrPersonal`, `airGuestBooking`, `airItinerary` | Split |
| 11 | `WAAS` | `NOTIFICATIONS_ALERTS` | `waas` | Name only |
| 12 | `SERVICEFEEGST_CONFIG` | `BRANDING_DOCUMENTS` | `hideServiceFee (Hide Service Fee and GST: one setting for every product)` | Exact |
| 13 | `HIDE_MARKUP_CONFIG` | — | — | **Missing** |
| 14 | `CORPROATE_GENERAL` | `BOOKING_ACCESS`, `TRIP`, `BRANDING_DOCUMENTS`, `LOGIN_SECURITY`, `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT` | `allowTripOption`, `allowOfflineBooking`, `allowPersonalBooking`, `gstNonMandatory`; `allowFeedback`, `changeCostCenterRight`, `bookingRemarksMandatory`; `displayCorporateLogo`, `displayCorporateName`; `ssoLogin`; `airGuestBooking`, `carbonEmission`, `verifyPassport`, `sectorWiseGst` | Split |
| 15 | `TICKET_COPY_FORMAT` | `BRANDING_DOCUMENTS` | `ticketCopyFormat` | Exact |
| 16 | `TICKET_TEMPLATE` | `DOMESTIC_FLIGHT`, `INTERNATIONAL_FLIGHT`, `DOMESTIC_HOTEL`, `INTERNATIONAL_HOTEL` | `airlineTicketCopy`, `hotelVoucher` | Exact |
| 17 | `PRINT_TICKET` | `BRANDING_DOCUMENTS` | `printTicket` | Exact |
| 18 | `SERVICEFEEGST_CONFIG` | `BRANDING_DOCUMENTS` | `hideServiceFee (Hide Service Fee and GST: one setting for every product)` | Exact |
| 19 | `HIDE_MARKUP_CONFIG` | — | — | **Missing** |
| 20 | `BOOKING_MAIL_TEXT` | — | — | **Missing** |

## Old Module IDs missing from the current application (5)

| Old Module ID | Used at | What it did in the old source |
|---|---|---|
| `HIDE_MARKUP_CONFIG` | 1, 2, 4, 5, 7 (×2) | Hides the markup on availability and booking. The current `hideServiceFee` right (Branding & documents) hides the service fee and GST only, not the markup. |
| `CORPORATELINKGENERATE` | 1, 2 | Corporate login link generator: allowed mail ID / domain, status, with hierarchy, with approver. |
| `PRODUCT` | 5 | The list of online products a corporate may book (Airline, Accommodation, Car, Bus, Train, Insurance, Expense, Ancillary). The current app has no module for it; the products come from the tenant's products. |
| `OPTIONALAPPROVER` | 5 | Y/N: shows an optional-approver picker when the request is submitted. |
| `BOOKING_MAIL_TEXT` | 6, 7 | "Mail Confirmation Booking Remarks": product-wise remarks text in the booking confirmation mail. |

## Partial matches: what the current right does not cover

| Old Module ID | Current right | Not covered in the current app |
|---|---|---|
| `ALERT_MESSAGE` | `chooseProduct`, `searchProduct` | The alert per stage (Search / Select / Booking) and per type (Booking, Cancel, Reschedule, Travel request), the report text and the exceptional approver. |
| `COMPLAINCE_APPROVAL` | `basedOnAmount`, `corpApprovalType` | The deviation approver choice (Travel first approver, RM, Travel desk, L1–L4). In the current app that is set on the Approvers screen. |
| `HAND_BAGGAGE`, `HAND_BAGGAGE_INT` | `airFareTypes` | The old ID is a separate hand-baggage-only filter value. Now "Hand Baggage" is one of the fare types. |
| `POST_TRIP` | `preApprovalWindow` | The product list (Airline / Accommodation / Bus) and the auto-cancel, reminder and escalation timings. |
| `ALLOWBYPASS` | `bypassApprovalWindow` | The old flag allows bypassing approval at submit at any time. The current right bypasses only when departure is within N hours. |
| `BYPASS_APPROVER` | `bypassApprovalWindow` | The approver mail ID per product. Only the hours limit is covered. |
| `PREFERRED_HOTELS` | `hotelChain` (List type: Preferred) | The old ID is a list of preferred hotels shown on the booking page. The current right is a policy (preferred or blocked chains / names). |

## Current Module IDs that are not in the old flow (new)

| Current Module ID | Name | Holds |
|---|---|---|
| `DOMESTIC_BUS` | Domestic Bus | Bus travel request, bus type, alerts, ticket copy / print, hide service fee |
| `DOMESTIC_INSURANCE` | Domestic Insurance | Insurance travel request, alerts, ticket copy / print, hide service fee |
| `INTERNATIONAL_VISA` | International Visa | Visa travel request, alerts, ticket copy / print, hide service fee |
| `INTEGRATIONS_REPORTS` | Integrations & reports | Push booking feed, reverse data push (Happay), WelExpense data push, GDS profile creation, Adoc link status, RM element non-mandatory |
| `POLICY_ALL_BOOKING_WINDOW` | Policies – All products – Booking window | Booking restriction days, travel days, travel date policies (every product) |
| `POLICY_ALL_HOTEL_CONTROLS` | Policies – All products – Hotel controls | Hotel chain / name, capping limit by city tier |
| `POLICY_HOTEL_FARE_CONTROLS` | Policies – Hotel – Fare controls | Based on amount, based on lowest fare (L1) |
| `POLICY_HOTEL_BOOKING_WINDOW` | Policies – Hotel – Booking window | Booking restriction days, travel days, travel date policies |
| `POLICY_HOTEL_PRODUCTS_SEARCH` | Policies – Hotel – Products & search | Choose product, search product, document upload |
| `POLICY_BUS_BOOKING_WINDOW` | Policies – Bus – Booking window | Booking restriction days |
| `POLICY_BUS_PRODUCTS_SEARCH` | Policies – Bus – Products & search | Choose product, search product, document upload |
| `POLICY_CAR_BOOKING_WINDOW` | Policies – Car – Booking window | Booking restriction days |
| `POLICY_CAR_PRODUCTS_SEARCH` | Policies – Car – Products & search | Choose product, search product, document upload |

Not counted above:

- `BALANCE_CHECK` and `GST_BILLING` are soft-deleted in the current menu; their rights moved to `PAYMENT_MODE_CONFIGURATION` and `BOOKING_ACCESS`.
- The current modules mapped above also hold rights the old flow never read. Examples:
  - Flight: `nonRefundableAlert`, `zeroBaggageAlert`, `chooseSuggestedFlight`, `autoSelectSeat`, `autoSaveFfn`.
  - Hotel: `hotelRadiusSearch`, `hotelBlock`, `hotelAvailabilityDisplay`.
  - `APPROVER_OPTION`: `rerouteCostCenter`.
  - `TRIP`: `tripExpenses`, `closeTripIndesk`.

## Notes

- **Old IDs saved outside the old admin screen.** These are read by the old booking code, but the old admin screen never saves them, so they were matched from what the reader code does:
  - `HIDE_MARKUP_CONFIG`, `STOPOVER`, `FARE_TYPE_INT`, `SUB_FARE_TYPE_INT`, `HAND_BAGGAGE`, `HAND_BAGGAGE_INT`
  - `ACC_HTLCITY`, `CARDTYPE_CONFIG`, `OPTIONALAPPROVER`, `ALLOWBYPASS`, `INVOICE_TRIGGER`, `PREFERRED_HOTELS`, `PAYMENT_MODE`
- **`XL_WITH_CO2`** is not a module row in the old source. It is a key inside the `MODEL_AFTER_AIRLINE` value (Excel itinerary with CO2).
- **Not yet read by the booking flow.** The General Rights report found no booking-side code reading the current Module IDs; they are saved by the Rights & Policies console. This mapping says where each old setting now lives. It does not mean the current booking pages already read it at that stage.
- **Domestic and international.** Where the old flow has separate domestic and international IDs (`FARE_TYPE` / `FARE_TYPE_INT`, `HAND_BAGGAGE` / `HAND_BAGGAGE_INT`), they map to `DOMESTIC_FLIGHT` and `INTERNATIONAL_FLIGHT` respectively. Where the old ID covers both, both current IDs are listed.
