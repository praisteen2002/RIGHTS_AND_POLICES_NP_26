using System;
using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>A configurable input on a policy rule.</summary>
    public class RuleField
    {
        public string Key { get; set; }
        public string Label { get; set; }
        /// <summary>number | text | textarea | select | multi | tags | time | bool | fareRules (airline-wise fare type exclusions)
        /// | hotelRates (hotel types with star ratings) | hotelTabs (availability display tabs)
        /// | rbdBlocks (Block RBD rows: location, email, airline, airport, booking classes)
        /// | fareCompare (Fare Comparison rows: location, email, fare types, restrict same flight fare)
        /// | levelHeader (one of the corporate's hierarchy headers, chosen on screen; stored as its name)</summary>
        public string Type { get; set; }
        /// <summary>Optional box the field is shown in on the Common Rights screen ("Domestic", "International"…).</summary>
        public string Group { get; set; }
        public List<string> Options { get; set; }
        public string Placeholder { get; set; }
        public string Suffix { get; set; }
        public object Default { get; set; }
        /// <summary>Optional "fieldKey=value" condition for showing this field.</summary>
        public string ShowIf { get; set; }
        /// <summary>A "multi" or "tags" field that may be left empty (e.g. Travel Request Form products).</summary>
        public bool Optional { get; set; }
        /// <summary>payModes only: Pass Through asks Pay at hotel / Bill to company (Accommodation).</summary>
        public bool PassThroughChoice { get; set; }
    }

    /// <summary>A rule that can be switched on inside a policy (the "Policies" sheet).</summary>
    public class RuleDefinition
    {
        public string Key { get; set; }
        public string Name { get; set; }
        public string Description { get; set; }
        public string Category { get; set; }
        public List<string> Products { get; set; }
        public List<string> Stages { get; set; }
        public string ConfigLevel { get; set; }
        public bool HasAction { get; set; }
        public List<RuleField> Fields { get; set; }
    }

    /// <summary>A common right: a plain ON/OFF switch outside any policy (the "Rights" sheet).</summary>
    public class RightDefinition
    {
        public string Key { get; set; }
        public string Name { get; set; }
        public string Description { get; set; }
        public string Product { get; set; }
        public string Category { get; set; }
        public string ConfigLevel { get; set; }
        public bool DefaultOn { get; set; }

        /// <summary>
        /// Optional settings that go with the switch (e.g. "after 24 hours"). Null for a plain ON/OFF right.
        /// Settings are stored with the value at the same scope, and inherited together with it.
        /// </summary>
        public List<RuleField> Fields { get; set; }

        /// <summary>A "Common" right in the Rights sheet (Product column = Common).</summary>
        public bool Common { get; set; }

        /// <summary>Listed in the sheet's "Rights" tab. The Common Rights screen shows these, chosen by product (Common / Air / Hotel / All).</summary>
        public bool InRightsSheet { get; set; }

        /// <summary>Set for the group and the corporate only, never per hierarchy or employee (Catalog.CorporateOnlyRightKeys).</summary>
        public bool CorporateOnly
        {
            get { return Key != null && Catalog.CorporateOnlyRightKeys.Contains(Key); }
        }

        /// <summary>
        /// True when the right can be set per hierarchy / level / employee: the sheet says "Corporate / Level / Employee",
        /// or it is a Common right (decided for the Common Rights screen: every level can set them);
        /// never for a corporate-only right.
        /// </summary>
        public bool AllowsExceptions
        {
            get { return !CorporateOnly && (Common || (ConfigLevel != null && ConfigLevel.Contains("Level"))); }
        }
    }

    public static class Catalog
    {
        public static readonly string[] Products = { "Air", "Hotel", "Bus", "Car" };
        public static readonly string[] Stages = { "Search", "Availability", "Approval", "Booking" };

        /// <summary>What happens when a rule is breached (from the policy descriptions in the sheet).</summary>
        public static readonly string[] Actions =
        {
            "Exceptional Approval", "Outside Policy", "Display Restriction", "Booking Restriction", "Travel Desk"
        };

        public static readonly string[] RuleCategories =
        {
            "Fare controls", "Booking window", "Hotel controls", "Products & search"
        };

        /// <summary>Rule keys that moved from policies to Common Rights (data version 4). Policies no longer hold them.</summary>
        public static readonly string[] MovedToRights = { "approvalEscalation", "approveAndBookOption", "bypassApprovalWindow", "preApprovalWindow", "rerouteCostCenter" };

        /// <summary>Choices for "Escalate to" in the Escalation rule.</summary>
        public const string EscalateSpecific = "Specific employee";

        public static readonly string[] RightCategories =
        {
            // Shown in this order (each product tab shows only the categories it has rights in).
            "Travel Request Form",
            "Hotel configuration", "Car configuration", "Train configuration", "Bus configuration", "Payment mode configuration", "Balance check",
            "Airline search", "Fare types", "SSR", "Departure & fare display", "Booking actions", "Layover & stop over", "Communication & itinerary",
            "Trip", "Approver Option", "Notifications & alerts", "Branding & documents", "Integrations & reports",
            "Booking access", "Login & security", "Booking experience"
        };

        /// <summary>The rights whose Product is "Common" in the Rights sheet (RBT Rights, sheet "Rights").</summary>
        public static readonly HashSet<string> CommonRightKeys = new HashSet<string>
        {
            "displayCorporateLogo", "displayCorporateName", "allowFeedback", "changeCostCenterRight", "autoEmailApproval",
            "gstNonMandatory", "bookingRemarksMandatory", "smsNotification", "emailNotification", "emailBookOption",
            "billable", "tripExpenses", "pushBookingFeed", "adocLinkStatus", "gstAutoPickup", "reverseDataPush",
            "disasterAlert", "restrictAttributesEmail", "rmElementNonMandatory", "closeTripIndesk", "dataPushWelExpense",
            "blockBalanceCheck", "lowBalanceAlert", "waas", "gdsProfileCreation", "bookingDisclaimer",
            "emailAlertsReminder", "invoiceCreditNoteTrigger",
            // Branding & documents: one setting for all products (were a copy per product tab).
            "ticketCopyFormat", "printTicket", "hideServiceFee",
            // Notifications & alerts: one setting for all products (were a copy per product tab).
            "pgBookingAlert", "failedPendingAlert",
            // From the old General Configuration screen (were in the catalogue but not shown, or missing).
            "displayCommission", "updateProfileFirstLogin", "changePasswordFirstLogin", "acceptTermsFirstLogin",
            "ssoLogin", "theme", "availabilityTheme",
            // The booking switches of the old General Configuration screen (were "All products" and so never shown).
            "allowTripOption", "allowOfflineBooking", "allowPersonalBooking", "allowOtherEntityBilling",
            // Assign Delegates / Based On Employee of the old General Configuration screen.
            "delegates"
        };

        /// <summary>
        /// Rights set corporate wise only: on the Group and Corporate tabs, never per hierarchy or employee
        /// (the Hierarchy and Employee tabs show them read-only, with the corporate's value).
        /// </summary>
        public static readonly HashSet<string> CorporateOnlyRightKeys = new HashSet<string>
        {
            // Login & security
            "ssoLogin", "acceptTermsFirstLogin", "changePasswordFirstLogin", "updateProfileFirstLogin",
            // Booking access
            "allowTripOption", "allowOfflineBooking", "allowPersonalBooking", "allowOtherEntityBilling", "delegates",
            // Billing, GST and data push
            "gstNonMandatory", "rmElementNonMandatory", "adocLinkStatus", "gdsProfileCreation", "dataPushWelExpense",
            "reverseDataPush", "pushBookingFeed",
            // Branding & documents
            "theme", "availabilityTheme", "displayCorporateLogo", "displayCorporateName", "displayCommission", "bookingDisclaimer",
            // Notifications & alerts
            "smsNotification", "emailNotification", "disasterAlert", "lowBalanceAlert", "waas", "emailAlertsReminder",
            "invoiceCreditNoteTrigger", "restrictAttributesEmail", "pgBookingAlert", "failedPendingAlert",
            // Trip, approval and booking
            "closeTripIndesk", "allowFeedback", "changeCostCenterRight", "autoEmailApproval", "emailBookOption",
            "bookingRemarksMandatory", "billable",
            // Balance Check
            "balanceCheck"
        };

        /// <summary>Fare types of the Fare Comparison right (as the old Fare Comparison screen lists them).</summary>
        public static readonly string[] FareCompareTypes = { "Normal", "Corporate", "Special", "E-Coupon", "Retail", "Flat", "SME", "SME Corporate", "SME Retail", "Adjacent Seat", "IndiGo UpFront", "Selected Fare" };

        // Airline configuration (from the old system's Airline product configuration).
        public static readonly string[] AirFareTypes = { "Normal", "Corporate", "Special", "E-Coupon", "Retail", "Flat", "SME", "SME Corporate", "SME Retail", "Adjacent Seat", "Super 6E" };
        public static readonly string[] AirSubFareTypes = { "Refundable", "Non-Refundable", "Hand Baggage (Zero Baggage)" };
        public static readonly string[] AirRuleSubFareTypes = { "Refundable", "Non-Refundable" };
        public static readonly string[] AirportTypes = { "All", "Domestic", "International" };
        public static readonly string[] AirSsr = { "Baggage", "Meals", "Seat Map", "Other SSR" };
        public static readonly string[] AirTimeSlots = { "00 - 02", "02 - 04", "04 - 06", "06 - 08", "08 - 10", "10 - 12", "12 - 14", "14 - 16", "16 - 18", "18 - 20", "20 - 22", "22 - 24" };

        /// <summary>Departure time filter: the slot lengths (hours) of the old dropdown.</summary>
        public static readonly string[] AirTimeSlotHours = { "1", "2", "4", "8", "12" };

        /// <summary>The departure time slots of one slot length, e.g. 4 → "00 - 04", "04 - 08"... "20 - 24".</summary>
        public static string[] AirTimeSlotsOf(int hours)
        {
            return Enumerable.Range(0, 24 / hours).Select(i => (i * hours).ToString("00") + " - " + ((i + 1) * hours).ToString("00")).ToArray();
        }

        /// <summary>Every slot of every slot length (the options a saved list may hold).</summary>
        public static readonly string[] AirTimeSlotsAll = AirTimeSlotHours.SelectMany(h => AirTimeSlotsOf(int.Parse(h))).Distinct().ToArray();
        public static readonly string[] AirStops = { "Non Stop", "1", "2", "2+" };
        // Allow Rebook choices, as in the old system: which app rebooks (CBT, Indesk or both), and whether the limits
        // are a percentage or an amount.
        public static readonly string[] RebookAppTypes = { "--Select--", "CBT", "Indesk", "Both" };
        public static readonly string[] RebookBasedOn = { "--Select--", "Percentage", "Amount" };
        /// <summary>The Approval Type that maps approvers per policy; chosen for a corporate, not as a group default.</summary>
        public const string PolicyApprovalType = "Policy based Approval";
        /// <summary>Approval Type of the old General Configuration screen.</summary>
        public static readonly string[] ApprovalTypes = { "Default", "Cost Center Approval", "Profile and Cost Center based Approval", PolicyApprovalType };

        // Accommodation (Hotel tab), from the old system's Accommodation product configuration (Policies_Rights.xml, HOTEL).
        /// <summary>Every hotel type: code and full name (the full names are the "Display order" choices).</summary>
        public static readonly List<Tuple<string, string>> HotelTypes = new List<Tuple<string, string>>
        {
            Tuple.Create("GCR", "GDS Corporate contracted Hotel"),
            Tuple.Create("CHO", "Corporate Contracted Hotel"),
            Tuple.Create("CGH", "Corporate Contracted Guest House"),
            Tuple.Create("CSA", "Corporate Contracted Service Apartments"),
            Tuple.Create("HRS", "HRS"),
            Tuple.Create("TRV", "TrvInxt"),
            Tuple.Create("GRR", "GDS Riya contracted Hotel"),
            Tuple.Create("GRE", "GDS Retail Rates"),
            Tuple.Create("RHO", "Riya Contracted Hotel"),
            Tuple.Create("RGH", "Riya Contracted Guest House"),
            Tuple.Create("RSA", "Riya Contracted Service Apartments")
        };
        /// <summary>Hotel types of the "Corporate contracted Rate" and "Riya contracted Rate" boxes, in the old screen's order.</summary>
        public static readonly string[] HotelCorpRateCodes = { "GCR", "CHO", "CGH", "CSA", "HRS", "TRV" };
        public static readonly string[] HotelRiyaRateCodes = { "GRR", "GRE", "RHO", "RGH", "RSA", "TRV" };
        /// <summary>Hotel types that take a corporate code next to their stars.</summary>
        public static readonly string[] HotelCodeTypes = { "GCR", "GRR" };
        /// <summary>Hotel types unticked by default (as on the old screen).</summary>
        public static readonly string[] HotelOffByDefault = { "HRS" };
        public static readonly string[] HotelEmailAlerts =
        {
            "--Select--", "To: Vendor CC: Travel Desk, SPOC and Traveler", "To: Vendor CC: Travel Desk and SPOC", "To: Vendor CC: Travel Desk",
            "To: Travel Desk CC: Traveler", "To: Travel Desk", "To: Vendor"
        };
        public static readonly string[] HotelItineraryTemplates = { "--Select--", "Default", "Template HCL", "Template Standard" };
        public static readonly string[] HotelDistanceUnits = { "Select", "Miles", "Kms" };
        public static readonly string[] HotelDisplayModes = { "Single", "Multiple" };
        public static readonly string[] HotelTabCounts = { "2", "3", "4", "5" };
        public const string HotelOfflineForm = "OFL";
        /// <summary>The hotel type whose providers are set in the "TrvInxt Provider" window.</summary>
        public const string HotelTrvInxt = "TRV";
        /// <summary>TrvInxt providers (Provider ID choices of the "TrvInxt Provider" window).</summary>
        public static readonly string[] TrvInxtProviders = { "ExpediaSAandPackage", "Hotelbeds", "DOTW", "Agoda", "Amadeus_BOMVS34H3", "Amadeus_DELVS38BN" };

        // Car / Train / Bus configuration (Policies_Rights.xml: CAR email alert, TRAIN, QUOTA, BUS).
        public static readonly string[] TrainTypes = { "Sleeper Class", "Third AC", "Second AC", "First AC", "Second Seating", "AC Chair Car", "Third AC Economy", "Anubhuti Class", "Exec. Chair Car", "First Class" };
        public static readonly string[] TrainQuotas = { "GENERAL", "TATKAL", "PREMIUM TATKAL", "LADIES", "LOWER BERTH/SR.CITIZEN", "DIVYAANG" };
        public static readonly string[] TrainQuotasOnByDefault = { "GENERAL", "TATKAL", "PREMIUM TATKAL" };
        public static readonly string[] BusTypes = { "AC", "NON-AC" };
        // Payment Mode Configuration (the old Payment Mode screen): per product, the modes for business and personal trips.
        public const string PayTopup = "Topup", PayNonUatp = "Non-UATP", PayPassThrough = "Pass Through",
            PayAdoc = "Payment collect through ADOC link", PayGateway = "Payment Gateway", PayDirect = "Direct payment", PayBtc = "Bill to Company (BTC)";
        /// <summary>Cards a Payment Gateway takes (applicable only with tokenization).</summary>
        public static readonly string[] PayGatewayCards = { "Corporate Card", "Employee Corporate Card", "Employee Personal Card" };
        /// <summary>How a Pass Through hotel booking is paid.</summary>
        public static readonly string[] PayPassThroughOptions = { "Pay at hotel", "Bill to company" };
        /// <summary>Topup and Non-UATP can't both be chosen.</summary>
        public static readonly string[][] PayExclusive = { new[] { PayTopup, PayNonUatp } };
        /// <summary>A mode that can be chosen only with one of others: { mode, the modes it can go with... }. ADOC link needs Topup or Non-UATP.</summary>
        public static readonly string[][] PayNeeds = { new[] { PayAdoc, PayTopup, PayNonUatp } };
        /// <summary>Product → { business trip modes, personal trip modes, default business modes }.</summary>
        public static readonly Dictionary<string, string[][]> PaymentModes = new Dictionary<string, string[][]>
        {
            { "Air", new[] { new[] { PayTopup, PayNonUatp, PayPassThrough, PayAdoc, PayGateway }, new[] { PayGateway }, new[] { PayTopup } } },
            { "Hotel", new[] { new[] { PayTopup, PayNonUatp, PayPassThrough, PayAdoc, PayGateway }, new[] { PayGateway }, new[] { PayTopup } } },
            { "Bus", new[] { new[] { PayTopup, PayNonUatp, PayAdoc, PayGateway }, new[] { PayGateway }, new[] { PayNonUatp } } },
            { "Train", new[] { new[] { PayTopup, PayNonUatp, PayAdoc }, new string[0], new[] { PayTopup } } },
            { "Insurance", new[] { new[] { PayTopup, PayNonUatp, PayAdoc, PayGateway }, new[] { PayGateway }, new[] { PayNonUatp } } },
            { "Car", new[] { new[] { PayTopup, PayNonUatp, PayAdoc, PayDirect, PayBtc }, new[] { PayDirect, PayBtc }, new[] { PayNonUatp } } },
        };
        public static readonly string[] PayAllowedCards = { "Corporate card", "Personal card" };
        public static readonly string[] PayAuthTypes = { "With OTP", "Without OTP" };

        /// <summary>The products of the Payment Mode Configuration, in the old screen's order: (product, box title).</summary>
        public static readonly Tuple<string, string>[] PaymentModeProducts =
        {
            Tuple.Create("Air", "Airline"), Tuple.Create("Hotel", "Accommodation"), Tuple.Create("Bus", "Bus"),
            Tuple.Create("Train", "Train"), Tuple.Create("Insurance", "Insurance"), Tuple.Create("Car", "Car")
        };

        /// <summary>A product's Business trip / Personal trip payment mode fields (keys "Air_business", "Air_personal"…), in a box named after the product.</summary>
        public static List<RuleField> PaymentModeFields(string product, string title)
        {
            var m = PaymentModes[product];
            System.Func<string, string, string, string[], string[], RuleField> field = (key, label, group, options, def) => new RuleField
            {
                Key = product + "_" + key, Label = label, Type = "payModes", Group = title, Optional = true, Options = options.ToList(),
                PassThroughChoice = product == "Hotel" && options.Contains(PayPassThrough),
                Default = new Dictionary<string, object> { { "modes", def }, { "cards", new string[0] }, { "passThrough", PayPassThroughOptions[0] } }
            };
            return new List<RuleField>
            {
                field("business", "Business trip", title, m[0], m[2]),
                field("personal", "Personal trip", title, m[1], new string[0])
            };
        }

        public static string HotelTypeName(string code) { var t = HotelTypes.FirstOrDefault(x => x.Item1 == code); return t == null ? code : t.Item2; }
        /// <summary>"Default" plus every hotel type's full name: the Display order choices.</summary>
        public static string[] HotelDisplayOrders { get { return new[] { "Default" }.Concat(HotelTypes.Select(t => t.Item2)).ToArray(); } }

        /// <summary>The products of the Common Rights screen's product tabs (also the Travel Request Form products).</summary>
        public static IEnumerable<string> ScreenProducts { get { return TrfProducts.Select(t => t.Item2); } }

        /// <summary>Key of the copy of an "All products" right for one product (e.g. printTicket_Air).</summary>
        public static string ProductCopyKey(string allProductsKey, string product) { return allProductsKey + "_" + product; }

        // Travel Request Form choices (from the product configuration of the old system).
        public static readonly string[] TrfApproval = { "With approver", "Without approver" };
        public static readonly string[] TrfDomesticCabins = { "Economy", "Premium Economy", "Business" };
        public static readonly string[] TrfInternationalCabins = { "Economy", "Premium Economy", "Business", "First" };

        /// <summary>
        /// The products of the Travel Request Form, each a right of its own shown under its product tab.
        /// (key, product tab, name in the old form, offered for domestic requests, offered for international requests)
        /// </summary>
        public static readonly List<Tuple<string, string, string, bool, bool>> TrfProducts = new List<Tuple<string, string, string, bool, bool>>
        {
            Tuple.Create("trfAir", "Air", "Airline", true, true),
            Tuple.Create("trfHotel", "Hotel", "Accommodation", true, true),
            Tuple.Create("trfCar", "Car", "Car", true, false),
            Tuple.Create("trfBus", "Bus", "Bus", true, false),
            Tuple.Create("trfTrain", "Train", "Train", true, false),
            Tuple.Create("trfInsurance", "Insurance", "Insurance", true, false),
            Tuple.Create("trfVisa", "Visa", "Visa", false, true),
        };

        /// <summary>The other rights of the sheet's "Rights" tab, with their Product column (Air, Hotel, Air · Hotel, All).</summary>
        public static readonly Dictionary<string, string> SheetProductRights = new Dictionary<string, string>
        {
            { "sectorWiseGst", "Air" }, { "blockSuggestedFlight", "Air" }, { "chooseSuggestedFlight", "Air" }, { "carbonEmission", "Air" },
            { "singleInvoiceRoundtrip", "Air" }, { "zeroBaggageAlert", "Air" }, { "nonRefundableAlert", "Air" }, { "autoSelectSeat", "Air" },
            { "suggestedFlightsTa", "Air" }, { "airlineTicketCopy", "Air" }, { "bookDifferentFlight", "Air" }, { "personalBookingExcludeFares", "Air" },
            { "verifyPassport", "Air · Hotel" }, { "autoSaveFfn", "Air" }, { "autoSaveHotelMembership", "Hotel" },
            { "hotelVoucher", "Hotel" }, { "displayHotelRate", "Hotel" }, { "inventoryGradewise", "Hotel" },
            { "reminderAlert", "All" }
        };

        /// <summary>The products of the old Booking Disclaimer / Terms and Conditions box: field key prefix and its box title.</summary>
        static readonly Tuple<string, string>[] DisclaimerProducts =
        {
            Tuple.Create("air", "Airline"), Tuple.Create("hotel", "Accommodation"), Tuple.Create("bus", "Bus"), Tuple.Create("train", "Train"),
            Tuple.Create("insurance", "Insurance"), Tuple.Create("expense", "Expense"), Tuple.Create("ancillary", "Ancillary Services"),
            Tuple.Create("domInsurance", "Domestic Insurance")
        };

        const string CLE = "Corporate / Level / Employee";
        const string C = "Corporate";

        static List<string> L(params string[] v) { return v.ToList(); }

        static RuleField Num(string key, string label, object def, string suffix = null)
        {
            return new RuleField { Key = key, Label = label, Type = "number", Default = def, Suffix = suffix };
        }
        static RuleField Sel(string key, string label, object def, params string[] options)
        {
            return new RuleField { Key = key, Label = label, Type = "select", Default = def, Options = options.ToList() };
        }
        static RuleField Multi(string key, string label, string[] def, params string[] options)
        {
            return new RuleField { Key = key, Label = label, Type = "multi", Default = def, Options = options.ToList() };
        }
        static RuleField Tags(string key, string label, string placeholder)
        {
            return new RuleField { Key = key, Label = label, Type = "tags", Placeholder = placeholder, Default = new string[0] };
        }
        static RuleField Bool(string key, string label, bool def)
        {
            return new RuleField { Key = key, Label = label, Type = "bool", Default = def };
        }

        static readonly string[] AllProducts = { "Air", "Hotel", "Bus", "Car" };

        public static readonly List<RuleDefinition> Rules = new List<RuleDefinition>
        {
            // Who approves is set in Approvers. How approval behaves (escalation, approve and book, bypass,
            // pre-approval, cost-center re-routing) is a Common Right: see "Approver Option" in BuildRights.

            // ---------- Fare controls ----------
            new RuleDefinition { Key = "basedOnAmount", Name = "Based on Amount", Category = "Fare controls",
                Description = "Approval flow based on fare amount (between, lesser, greater).",
                Products = L("Air", "Hotel"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> {
                    Sel("operator", "Condition", "Greater than", "Greater than", "Less than", "Between"),
                    Num("amount", "Amount", 10000, "INR"),
                    new RuleField { Key = "amountTo", Label = "Upper amount", Type = "number", Default = 25000, Suffix = "INR", ShowIf = "operator=Between" } } },
            new RuleDefinition { Key = "basedOnL1", Name = "Based on L1 (Lowest Fare)", Category = "Fare controls",
                Description = "Approval flow based on the lowest fare shown in availability.",
                Products = L("Air", "Hotel"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> { Num("allowed", "Allowed above lowest fare", 10), Sel("unit", "Unit", "%", "%", "INR") } },
            new RuleDefinition { Key = "fareType", Name = "Based on Fare Type", Category = "Fare controls",
                Description = "Approval flow based on fare type.",
                Products = L("Air"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> {
                    Sel("condition", "Condition", "Block selected", "Allow only selected", "Block selected"),
                    Multi("fareTypes", "Fare types", new[] { "Promo" }, "Regular", "Corporate", "SME", "Flexi", "Saver", "Promo", "Special Return") } },
            new RuleDefinition { Key = "fareDescription", Name = "Based on Fare Description", Category = "Fare controls",
                Description = "Approval flow based on keywords in the fare description.",
                Products = L("Air"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> { Tags("keywords", "Keywords", "e.g. non-refundable, basic") } },
            new RuleDefinition { Key = "timeWindow", Name = "Based on Time Window", Category = "Fare controls",
                Description = "Approval flow based on flight departure time.",
                Products = L("Air"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> {
                    new RuleField { Key = "from", Label = "Allowed from", Type = "time", Default = "06:00" },
                    new RuleField { Key = "to", Label = "Allowed until", Type = "time", Default = "22:00" } } },
            new RuleDefinition { Key = "compliantFare", Name = "Compliant / Non-Compliant", Category = "Fare controls",
                Description = "Marks fares compliant or non-compliant using hour and amount filters.",
                Products = L("Air"), Stages = L("Availability"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> { Num("hours", "Fare window around selected departure", 2, "hours"), Num("tolerance", "Amount tolerance", 1000, "INR") } },
            new RuleDefinition { Key = "fareComparison", Name = "Fare Comparison", Category = "Fare controls",
                Description = "Compares the selected fare with lower fares and shows a suggestion.",
                Products = L("Air"), Stages = L("Availability"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Num("savings", "Suggest when savings exceed", 500, "INR") } },
            new RuleDefinition { Key = "blockRbd", Name = "Block RBD", Category = "Fare controls",
                Description = "Restrict specific booking classes (RBD) for specific airlines.",
                Products = L("Air"), Stages = L("Availability"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Tags("airlines", "Airlines", "e.g. 6E, AI, UK"), Tags("rbds", "Blocked RBDs", "e.g. Y, B, M") } },
            new RuleDefinition { Key = "upgradeClass", Name = "Upgrade Class", Category = "Fare controls",
                Description = "Changes the cabin class based on journey hours.",
                Products = L("Air"), Stages = L("Availability"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Num("hours", "When journey is longer than", 6, "hours"), Sel("upgradeTo", "Upgrade to", "Business", "Premium Economy", "Business", "First") } },

            // ---------- Booking window ----------
            new RuleDefinition { Key = "bookingRestrictionDays", Name = "Booking Restriction Days", Category = "Booking window",
                Description = "Restriction based on days before travel.",
                Products = L("All"), Stages = L("Search"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Num("minDays", "Minimum days before travel", 3, "days"), Sel("mode", "When breached", "Alert only", "Alert only", "Restrict") } },
            new RuleDefinition { Key = "travelDays", Name = "Based on Travel Days", Category = "Booking window",
                Description = "Approval flow based on days to travel.",
                Products = L("Air", "Hotel"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> { Num("days", "When booked within", 7, "days of travel") } },
            new RuleDefinition { Key = "travelDatePolicies", Name = "Travel Date Policies", Category = "Booking window",
                Description = "Alert, and route to the travel desk, based on travel days.",
                Products = L("Air", "Hotel"), Stages = L("Search", "Booking"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Num("days", "Days before travel", 2, "days"), Sel("notify", "Then", "Alert traveller", "Alert traveller", "Route to travel desk", "Both") } },

            // ---------- Hotel ----------
            new RuleDefinition { Key = "hotelChain", Name = "Based on Hotel Chain / Name", Category = "Hotel controls",
                Description = "Approval flow based on hotel chain or hotel name.",
                Products = L("Hotel"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> { Sel("mode", "List type", "Preferred", "Preferred", "Blocked"), Tags("chains", "Hotel chains / names", "Type and press Enter") } },
            new RuleDefinition { Key = "cappingLimit", Name = "Capping Limit (Hotel)", Category = "Hotel controls",
                Description = "Approval flow based on the city capping limit.",
                Products = L("Hotel"), Stages = L("Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = true,
                Fields = new List<RuleField> { Num("tier1", "Tier 1 city", 6000, "INR / night"), Num("tier2", "Tier 2 city", 4500, "INR / night"), Num("tier3", "Tier 3 city", 3000, "INR / night") } },

            // ---------- Products & search ----------
            new RuleDefinition { Key = "chooseProduct", Name = "Choose Product", Category = "Products & search",
                Description = "Alert based on the product chosen.",
                Products = L("All"), Stages = L("Search"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Multi("products", "Alert for", new[] { "Car" }, AllProducts), new RuleField { Key = "message", Label = "Alert message", Type = "text", Placeholder = "Message shown to the traveller", Default = "" } } },
            new RuleDefinition { Key = "searchProduct", Name = "Search Product", Category = "Products & search",
                Description = "Alert, restriction or approval based on sector or city.",
                Products = L("All"), Stages = L("Search", "Availability", "Approval", "Booking"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Tags("sectors", "Sectors / cities", "e.g. BLR-DEL, International"), Sel("response", "Response", "Alert", "Alert", "Restrict", "Requires approval") } },
            new RuleDefinition { Key = "documentUpload", Name = "Document Upload", Category = "Products & search",
                Description = "Document upload, product wise.",
                Products = L("All"), Stages = L("Booking"), ConfigLevel = CLE, HasAction = false,
                Fields = new List<RuleField> { Multi("products", "For products", new[] { "Air" }, AllProducts), Bool("mandatory", "Upload is mandatory", false) } },
        };

        public static readonly List<RightDefinition> Rights = BuildRights();

        static List<RightDefinition> BuildRights()
        {
            var list = new List<RightDefinition>();
            System.Action<string, string, string, string, string, string, bool> add =
                (cat, key, name, desc, product, level, on) => list.Add(new RightDefinition
                {
                    Category = cat, Key = key, Name = name, Description = desc, Product = product, ConfigLevel = level, DefaultOn = on
                });

            var c = "Booking access";
            add(c, "allowTripOption", "Allow Trip Option", "Allow users to raise a trip.", "All", C, true);
            add(c, "allowOfflineBooking", "Allow Offline Booking", "Enables offline booking.", "All", C, true);
            add(c, "allowPersonalBooking", "Allow Personal Booking", "Enables personal booking.", "All", C, false);
            add(c, "allowOtherEntityBilling", "Allow Other Entity Billing", "Enables billing to another entity.", "All", C, false);
            add(c, "delegates", "Assign Delegates / Based On Employee", "Assign and access other logins based on hierarchy or corporate, for the travel desk.", "General", CLE, true);
            // As the old "Assign Delegates/Based On Employee" box: delegates corporate wise or hierarchy wise, and the
            // hierarchy (level header) employees are matched on. The level headers are the corporate's own hierarchies.
            list.Last().Fields = new List<RuleField>
            {
                new RuleField { Key = "assignBy", Label = "Assign Delegates", Type = "radio", Default = "Corporate wise", Options = new List<string> { "Corporate wise", "Hierarchy wise" } },
                // Hierarchy wise: the hierarchy (level header) delegates are assigned on, and Apply All, as the old screen had under Assign Delegates.
                new RuleField { Key = "delegateLevelHeader", Label = "Level Header", Type = "levelHeader", Default = "--Select--", ShowIf = "assignBy=Hierarchy wise" },
                new RuleField { Key = "delegateApplyAll", Label = "Apply All", Type = "bool", Default = false, ShowIf = "assignBy=Hierarchy wise" },
                new RuleField { Key = "levelHeader", Label = "Based On Employee (Level Header)", Type = "levelHeader", Default = "--Select--" }
            };
            add("Payment mode configuration", "paymentModeConfig", "Payment Mode Configuration", "Allowed cards, payment authentication, and the payment modes of every product for business and personal trips.", "Common", CLE, true);
            add(c, "personalBookingExcludeFares", "Personal Booking (Exclude Fares)", "Configuration for personal booking availability fares.", "Air", CLE, false);
            // As the old screen: rows of department, email id, airline, airport and the fare types left out of personal booking availability.
            list.Last().Fields = new List<RuleField>
            {
                new RuleField { Key = "rows", Label = "Exclude fares", Type = "excludeFares", Options = AirFareTypes.ToList(), Default = new object[0], Optional = true }
            };
            add(c, "inventoryGradewise", "Inventory Gradewise Mapping", "Offline inventory restriction based on city and hotel.", "Hotel", CLE, false);
            add(c, "bookDifferentFlight", "Book Different Flight (Indesk)", "Lets the indesk user change the flight an employee requested.", "Air", C, false);
            add(c, "closeTripIndesk", "Close Trip (Indesk)", "Enables the trip close option for indesk users.", "General", C, false);

            c = "Login & security";
            add(c, "updateProfileFirstLogin", "Update Profile (First Login)", "Ask users to update their profile on first login.", "General", C, true);
            add(c, "changePasswordFirstLogin", "Change Password (First Login)", "Ask users to change their password on first login.", "General", C, true);
            add(c, "acceptTermsFirstLogin", "Accept Terms & Conditions (First Login)", "Ask users to accept terms & conditions on first login.", "General", C, true);
            add(c, "ssoLogin", "SSO Login", "SAML, OpenID Connect, ADFS and other SSO setups.", "General", C, false);
            add(c, "twoFactor", "Two Factor Authentication", "OTP based login.", "General", C, false);
            add(c, "allowedDomains", "Allowed Domains", "Allow only specific email domains during profile creation.", "General", C, true);
            add(c, "verifyPassport", "Verify Passport Details", "Ask for name verification before the trip is submitted.", "General", C, false);

            c = "Branding & documents";
            add(c, "theme", "Theme", "Theme configuration.", "General", C, true);
            // As the old screen's Theme dropdown.
            list.Last().Fields = new List<RuleField> { Sel("theme", "Theme", "Default", "Default", "Theme 1", "Theme 2") };
            add(c, "availabilityTheme", "Availability Theme", "Availability theme configuration.", "Air", C, false);
            // As the old screen's "Availability" dropdown.
            list.Last().Fields = new List<RuleField> { Sel("template", "Availability", "Default", "Default", "Template 1") };
            add(c, "displayCorporateLogo", "Display Corporate Logo", "Display the corporate logo on the login page.", "General", C, true);
            add(c, "displayCorporateName", "Display Corporate Name", "Display the corporate name on the ticket copy.", "General", C, true);
            add(c, "displayCommission", "Display Commission", "Display the commission in availability and booking.", "General", C, false);
            add(c, "ticketCopyFormat", "Ticket Copy Format", "Configurable ticket copy download format.", "Air", C, true);
            // The formats the ticket copy can be downloaded in: PDF and/or HTML (ticked = offered).
            list.Last().Fields = new List<RuleField> { Bool("pdf", "PDF", true), Bool("html", "HTML", false) };
            add(c, "printTicket", "Print Ticket", "Configurable ticket information.", "All", C, true);
            // As the old "Print Ticket" box: what the printed ticket shows; the Master Menu offers each one as an option (Y shown / N hidden).
            list.Last().Fields = new List<RuleField>
            {
                Bool("withLogo", "With Logo", false), Bool("withFare", "With Fare", true), Bool("paxWise", "Pax Wise", false)
            };
            add(c, "airlineTicketCopy", "Airline Ticket Copy", "Configurable ticket template (Air).", "Air", C, false);
            // The old screen's dropdowns and option list.
            list.Last().Fields = new List<RuleField> { Sel("template", "Airline Ticket Copy", "Default", "Default", "Template C1", "Template C2", "Template C3", "Template C4", "Template C5", "Without Fare Breakup") };
            add(c, "hotelVoucher", "Hotel Voucher", "Configurable ticket template (Hotel).", "Hotel", C, false);
            list.Last().Fields = new List<RuleField> { Sel("template", "Hotel Voucher", "Hotel Voucher C1", "Hotel Voucher C1", "Hotel Voucher C2") };
            add(c, "displayHotelRate", "Display Hotel Rate (Ticket Copy)", "Configurable ticket information (Hotel).", "Hotel", C, false);
            list.Last().Fields = new List<RuleField> { new RuleField { Key = "paymentModes", Label = "Display hotel rate for", Type = "multi", Optional = true, Default = new string[0], Options = L("Topup", "Non-UATP", "Pass Through", "Bill To Company") } };
            add(c, "hideServiceFee", "Hide Service Fee and GST", "Hide the service fee in availability and booking.", "All", CLE, false);
            add(c, "bookingDisclaimer", "Booking Disclaimer / Terms and Conditions", "Terms and conditions, product wise.", "All", C, true);
            // As the old screen: per product, a tick to use it and its terms and conditions (text or HTML), a box each.
            list.Last().Fields = DisclaimerProducts.SelectMany(p => new[]
            {
                new RuleField { Key = p.Item1 + "On", Label = "Show terms and conditions", Type = "bool", Default = false, Group = p.Item2 },
                new RuleField { Key = p.Item1 + "Terms", Label = "Terms and conditions", Type = "textarea", Default = "", Placeholder = "Terms and conditions", Group = p.Item2 }
            }).ToList();

            // Moved here from the policy rules. They keep their settings (hours, escalate to…), stored with the switch.
            c = "Approver Option";
            System.Action<string, string, string, List<RuleField>> addWith = (key, name, desc, fields) => list.Add(new RightDefinition
            {
                Category = "Approver Option", Key = key, Name = name, Description = desc, Product = "All", ConfigLevel = CLE, DefaultOn = false,
                Fields = fields.Count > 0 ? fields : null
            });
            // Approval Type of the old General Configuration screen: how a corporate's trips are routed for approval.
            list.Add(new RightDefinition
            {
                Category = "Approver Option", Key = "corpApprovalType", Name = "Approval Type",
                Description = "How trips are routed for approval: by default, by cost center, by profile and cost center, or by policy.",
                Product = "All", ConfigLevel = C, DefaultOn = true,
                Fields = new List<RuleField> { Sel("type", "Approval Type", "Default", ApprovalTypes) }
            });
            // Escalation was removed from Approver Option at the user's request; saved Escalation values are left in the data, unused.
            addWith("approveAndBookOption", "Approve and Book", "The approver can complete the booking for the traveller.", new List<RuleField>());
            addWith("bypassApprovalWindow", "Bypass Approval Close to Departure", "Skip approval when the trip is about to start.",
                new List<RuleField> { Num("hours", "When departure is within", 12, "hours") });
            addWith("preApprovalWindow", "Pre-Approval Issuance", "Book straight away when departure is close, and approve afterwards.",
                new List<RuleField> { Num("hours", "When departure is within", 24, "hours"), Bool("hidePnr", "Hide the PNR until the trip is approved", true) });
            addWith("rerouteCostCenter", "Re-route When the Cost Center Changes", "If the traveller changes the debit cost center, the approval moves to that cost center's owner.", new List<RuleField>());

            // The Travel Request Form is set per product only (below), under each product's tab. (The Common
            // "Travel Request Form" switch was removed at the user's request; its saved values are left unused.)
            System.Func<string, string, string[], string[], RuleField> trfMulti = (key, label, options, def) =>
                new RuleField { Key = key, Label = label, Type = "multi", Options = options.ToList(), Default = def, Optional = true };

            // Travel Request Form, per product: can travellers request it (domestic / international), does the request
            // need an approver, and for Air the cabins.
            foreach (var p in TrfProducts)
            {
                var fields = new List<RuleField>();
                if (p.Item4 && p.Item5)
                {
                    fields.Add(Bool("domestic", "Domestic requests", true));
                    fields.Add(Bool("international", "International requests", true));
                }
                if (p.Item4) fields.Add(Sel("domApproval", "Domestic approval", "Without approver", TrfApproval));
                if (p.Item5) fields.Add(Sel("intlApproval", "International approval", "Without approver", TrfApproval));
                if (p.Item1 == "trfAir")
                {
                    fields.Add(trfMulti("domCabin", "Domestic cabin type", TrfDomesticCabins, TrfDomesticCabins));
                    fields.Add(trfMulti("intlCabin", "International cabin type", TrfInternationalCabins, new[] { "Economy", "Premium Economy", "Business" }));
                }
                var only = p.Item4 && !p.Item5 ? " Domestic requests only." : !p.Item4 && p.Item5 ? " International requests only." : "";
                list.Add(new RightDefinition
                {
                    Category = "Travel Request Form", Key = p.Item1, Name = p.Item3 + " in Travel Request Form",
                    Description = "Travellers can request " + p.Item3.ToLowerInvariant() + " in the Travel Request Form." + only,
                    Product = p.Item2, ConfigLevel = CLE, DefaultOn = true, InRightsSheet = true,
                    Fields = fields.Count > 0 ? fields : null
                });
            }

            // ---------- Airline configuration (Air tab), from the old system's Airline product configuration ----------
            System.Action<string, string, string, string, bool, List<RuleField>> addAir = (cat, key, name, desc, on, fields) => list.Add(new RightDefinition
            {
                Category = cat, Key = key, Name = name, Description = desc, Product = "Air", ConfigLevel = CLE, DefaultOn = on,
                InRightsSheet = true, Fields = fields != null && fields.Count > 0 ? fields : null
            });
            System.Func<RuleField, string, RuleField> inGroup = (f, g) => { f.Group = g; return f; };
            System.Func<string, string, string[], string[], string, RuleField> multi = (key, label, options, def, group) =>
                new RuleField { Key = key, Label = label, Type = "multi", Options = options.ToList(), Default = def, Optional = true, Group = group };
            System.Func<string, string, string[], string, RuleField> hoursSel = (key, label, options, group) =>
                inGroup(Sel(key, label, "--", options), group);
            var hourOptions = new[] { "--" }.Concat(Enumerable.Range(0, 25).Select(h => h.ToString("00"))).ToArray();
            var minuteOptions = new[] { "--", "00", "15", "30", "45" };
            var plusMinus = new[] { "--Select--", "1", "2", "3", "4", "6" };

            // Airline search: per Domestic / International.
            var search = new List<RuleField>();
            foreach (var g in new[] { new[] { "dom", "Domestic" }, new[] { "intl", "International" } })
            {
                // Cabin type, as in the old Airline box (Domestic: Economy, Premium Economy, Business; International adds First).
                var cabins = g[0] == "dom" ? TrfDomesticCabins : TrfInternationalCabins;
                search.Add(multi(g[0] + "Cabin", "Cabin type", cabins, new[] { "Economy", "Premium Economy", "Business" }, g[1]));
                search.Add(inGroup(Bool(g[0] + "AirlineFilter", "Allow airline filter", true), g[1]));
                search.Add(inGroup(Bool(g[0] + "Multicity", "Allow multicity", true), g[1]));
                search.Add(inGroup(Bool(g[0] + "AllAirlines", "All airlines", true), g[1]));
                search.Add(inGroup(Sel(g[0] + "AirlineMode", "Airlines", "Include", "Include", "Exclude"), g[1]));
                search.Add(new RuleField { Key = g[0] + "Airlines", Label = "Airline codes", Type = "tags", Placeholder = "e.g. 6E, SG, G8, UK, AI", Default = new string[0], Optional = true, Group = g[1] });
            }
            addAir("Airline search", "airSearch", "Airline search", "Cabin type, airline filter, multicity and which airlines travellers can search, for domestic and international trips.", true, search);

            // Fare types: for all airlines, or airline-wise exclusions.
            addAir("Fare types", "airFareTypes", "All-Fare Types", "The fare types and sub fare types travellers can book. Choose “Airline wise” to remove fares for specific airlines.", true, new List<RuleField>
            {
                Sel("mode", "Apply to", "All airlines", "All airlines", "Airline wise"),
                multi("fareTypes", "Fare types", AirFareTypes, AirFareTypes, null),
                multi("subFareTypes", "Sub fare type", AirSubFareTypes, AirSubFareTypes, null),
                new RuleField { Key = "airlineRules", Label = "Airline wise fare type (exclude)", Type = "fareRules", Options = AirFareTypes.ToList(), Default = new object[0], ShowIf = "mode=Airline wise" }
            });

            // Block RBD (old Airline product configuration): booking classes that can't be booked, row by row for a
            // location, an employee email, an airline and an airport (ALL = every location / employee / airport).
            addAir("Fare types", "airBlockRbd", "Block RBD", "Booking classes (RBD) travellers can’t book, by location, employee email, airline and airport.", false, new List<RuleField>
            {
                new RuleField { Key = "rows", Label = "RBD blocks", Type = "rbdBlocks", Default = new object[0], Optional = true }
            });

            // Fare Comparison (old Airline product configuration): the fare types compared for a location / employee email,
            // and whether fares of the same flight are left out of the comparison.
            addAir("Fare types", "airFareComparison", "Fare Comparison", "The fare types compared with the fare a traveller picks, by location and employee email.", false, new List<RuleField>
            {
                new RuleField { Key = "rows", Label = "Fare comparison", Type = "fareCompare", Options = FareCompareTypes.ToList(), Default = new object[0], Optional = true }
            });

            // SSR: business and personal trips, domestic and international, plus what is chargeable.
            foreach (var t in new[] { new[] { "airSsrBusiness", "Business trip SSR" }, new[] { "airSsrPersonal", "Personal trip SSR" } })
                addAir("SSR", t[0], t[1], "Special service requests (baggage, meals, seat map, other) travellers can add, and which of them are chargeable.", true, new List<RuleField>
                {
                    multi("domSsr", "SSR", AirSsr, AirSsr, "Domestic"), multi("domChargeable", "Chargeable SSR", AirSsr, AirSsr, "Domestic"),
                    multi("intlSsr", "SSR", AirSsr, AirSsr, "International"), multi("intlChargeable", "Chargeable SSR", AirSsr, AirSsr, "International")
                });

            // Departure time and fare display.
            // Slot length (1, 2, 4, 8 or 12 hours) and the slots of that length travellers can filter by.
            addAir("Departure & fare display", "airDeptTimeFilter", "Departure time filter", "Departure time slots travellers can filter flights by: choose the slot length (hours), then the slots.", true, new List<RuleField>
            {
                Sel("hours", "Slot length (hours)", "2", AirTimeSlotHours),
                multi("slots", "Time slots", AirTimeSlotsAll, AirTimeSlots, null)
            });
            addAir("Departure & fare display", "airDeptTimeUserInput", "Departure time filter (based on user input)", "Show flights within ± hours of the departure time the traveller enters.", false, new List<RuleField>
            {
                inGroup(Sel("domWindow", "± hours", "--Select--", plusMinus), "Domestic"),
                inGroup(Sel("intlWindow", "± hours", "--Select--", plusMinus), "International")
            });
            addAir("Departure & fare display", "airFareDisplayOrder", "Fare display order", "Which fares are listed first in flight results.", true, new List<RuleField>
            {
                Sel("order", "Show first", "Corporate", "Corporate", "Retail", "SME", "Lowest fare first")
            });

            // Booking actions: plain switches.
            c = "Booking actions";
            System.Action<string, string, string, bool> addAct = (key, name, desc, on) => addAir(c, key, name, desc, on, null);
            // Allow Rebook has settings per Domestic / International (app type, based on, traveller and approver limits).
            var rebook = new List<RuleField>();
            foreach (var g in new[] { new[] { "dom", "Domestic" }, new[] { "intl", "International" } })
            {
                rebook.Add(inGroup(Sel(g[0] + "AppType", "App type", "--Select--", RebookAppTypes), g[1]));
                rebook.Add(inGroup(Sel(g[0] + "BasedOn", "Based on", "--Select--", RebookBasedOn), g[1]));
                rebook.Add(new RuleField { Key = g[0] + "TravellerLimit", Label = "Traveller limit", Type = "number", Placeholder = "Traveller limit", Default = null, Optional = true, Group = g[1] });
                rebook.Add(new RuleField { Key = g[0] + "ApproverLimit", Label = "Approver limit", Type = "number", Placeholder = "Approver limit", Default = null, Optional = true, Group = g[1] });
            }
            addAir(c, "airAllowRebook", "Allow Rebook", "Travellers can rebook a flight. Set how rebooking works for domestic and international trips.", false, rebook);
            // These booking actions apply to every product: they sit under the Common tab (keys kept, so saved values stay).
            System.Action<string, string, string, bool, string> addActFor = (key, name, desc, on, product) =>
            {
                addAct(key, name, desc, on);
                var r = list[list.Count - 1];
                r.Product = product;
                r.Common = product == "Common";
            };
            addActFor("airAllowCancellation", "Allow Cancellation", "Travellers can cancel a booking.", true, "Common");
            addActFor("airAllowReschedule", "Allow Reschedule", "Travellers can reschedule a booking.", true, "Common");
            addActFor("airAllowTicketing", "Allow Ticketing", "Bookings can be ticketed.", true, "Common");
            addActFor("airAcceptFareRule", "Accept Fare Rule", "Travellers must accept the fare rules before booking.", false, "Common");
            addActFor("airAssignDelegates", "Assign Delegates", "Travellers can assign delegates for their bookings.", true, "Common");
            addActFor("airAccessDelegates", "Access Delegates", "Delegates can book for the traveller.", true, "Common");
            addActFor("airInvoiceCreditNote", "Invoice / Credit Note", "Invoices and credit notes are available for bookings.", true, "Common");
            addActFor("airColleagueFamily", "Colleague / Family", "Travellers can book for colleagues and family.", true, "Common");
            addActFor("airAllowBypassSbt", "Allow ByPass (SBT)", "Allow bypassing the self-booking tool.", true, "Common");
            addActFor("airPastTripAlert", "Past Trip Alert", "Alert travellers about past trips.", false, "Common");
            addActFor("airDisplayVisaInfo", "Display Visa Information", "Show visa information for the destination.", false, "Common");
            // Hotel PAN Rates belongs to Hotel.
            addActFor("airHotelPanRates", "Hotel PAN Rates", "Show PAN-based hotel rates.", true, "Hotel");

            // Layover and stop over.
            addAir("Layover & stop over", "airLayover", "Layover time", "Maximum layover time for connecting flights.", false, new List<RuleField>
            {
                hoursSel("domHours", "Hours", hourOptions, "Domestic"), hoursSel("domMinutes", "Minutes", minuteOptions, "Domestic"),
                hoursSel("intlHours", "Hours", hourOptions, "International"), hoursSel("intlMinutes", "Minutes", minuteOptions, "International")
            });
            addAir("Layover & stop over", "airStopOver", "Stop over", "How many stops are allowed, and which are shown by default.", true, new List<RuleField>
            {
                inGroup(Sel("domAllowed", "Allowed", "2+", AirStops), "Domestic"), multi("domDisplay", "Default display", AirStops, AirStops, "Domestic"),
                inGroup(Sel("intlAllowed", "Allowed", "2+", AirStops), "International"), multi("intlDisplay", "Default display", AirStops, AirStops, "International")
            });

            // Communication, itinerary and booking options.
            addAir("Communication & itinerary", "airCommunication", "Airline communication", "The email id and mobile number passed to the airline for flight-related communications.", false, new List<RuleField>
            {
                new RuleField { Key = "email", Label = "Email id", Type = "text", Placeholder = "name@company.com", Default = "" },
                Bool("emailEditable", "Allow edit while booking", false),
                new RuleField { Key = "mobile", Label = "Mobile no.", Type = "text", Placeholder = "+91 98765 43210", Default = "" },
                Bool("mobileEditable", "Allow edit while booking", false)
            });
            addAir("Communication & itinerary", "airItinerary", "Itinerary template", "The template used for flight itineraries.", true, new List<RuleField>
            {
                Sel("template", "Template", "Default", "Default", "Compact", "Detailed"),
                Bool("withCo2", "With CO2", false)
            });
            addAir("Communication & itinerary", "airGuestBooking", "Allow guest booking", "Whether, and at which level, guests can be booked.", true, new List<RuleField>
            {
                // As the old "Allow GuestBooking" dropdown: guests can be added at search or at booking.
                Sel("level", "Level", "Booking Level", "--Select--", "Search Level", "Booking Level")
            });
            addAir("Communication & itinerary", "airAvailabilityRestriction", "Airline availability restriction", "Limit which flights are shown in availability.", true, new List<RuleField>
            {
                Sel("restriction", "Restriction", "All", "All", "Domestic only", "International only")
            });

            // ---------- Accommodation (Hotel tab), from the old system's Accommodation product configuration ----------
            System.Action<string, string, string, bool, List<RuleField>> addHotel = (key, name, desc, on, fields) => list.Add(new RightDefinition
            {
                Category = "Hotel configuration", Key = key, Name = name, Description = desc, Product = "Hotel", ConfigLevel = CLE, DefaultOn = on,
                InRightsSheet = true, Fields = fields
            });
            // Rates: per Domestic / International, each hotel type ticked or not, its star ratings, and a corporate code for GDS types.
            System.Func<string, string, string[], RuleField> rates = (key, group, codes) => new RuleField
            {
                Key = key, Label = "Categories / Star rating", Type = "hotelRates", Group = group, Optional = true,
                Options = codes.ToList(),
                Default = codes.Select(cd => new Dictionary<string, object>
                {
                    { "code", cd }, { "on", !HotelOffByDefault.Contains(cd) }, { "stars", new[] { 1, 2, 3, 4, 5 } }, { "corpCode", "" }
                }).ToArray()
            };
            addHotel("hotelCorpRates", "Corporate contracted rate", "Hotel categories and star ratings travellers can book at corporate contracted rates.", true, new List<RuleField>
            {
                rates("domRates", "Domestic", HotelCorpRateCodes), rates("intlRates", "International", HotelCorpRateCodes)
            });
            addHotel("hotelRiyaRates", "Riya contracted rate", "Hotel categories and star ratings travellers can book at Riya contracted rates.", true, new List<RuleField>
            {
                rates("domRates", "Domestic", HotelRiyaRateCodes), rates("intlRates", "International", HotelRiyaRateCodes)
            });
            // Radius search: distance and unit, per Domestic / International.
            var radius = new List<RuleField>();
            foreach (var g in new[] { new[] { "dom", "Domestic" }, new[] { "intl", "International" } })
            {
                radius.Add(new RuleField { Key = g[0] + "Distance", Label = "Distance", Type = "number", Placeholder = "Distance", Default = null, Optional = true, Group = g[1] });
                radius.Add(inGroup(Sel(g[0] + "Unit", "Unit", "Select", HotelDistanceUnits), g[1]));
            }
            radius.Add(Bool("allowDisplay", "Allow display", false));
            addHotel("hotelRadiusSearch", "Radius search", "Search hotels within a distance, for domestic and international trips.", false, radius);
            addHotel("hotelEmailAlert", "Accommodation email alert", "Who receives the accommodation email alert.", false, new List<RuleField>
            {
                Sel("alert", "Send to", "--Select--", HotelEmailAlerts)
            });
            addHotel("hotelItineraryTemplate", "Hotel itinerary template", "The template used for hotel itineraries.", false, new List<RuleField>
            {
                Sel("template", "Template", "--Select--", HotelItineraryTemplates)
            });
            addHotel("hotelBlock", "Hotel block", "Hotels that travellers can't book (hotel names, one per line or comma separated).", false, new List<RuleField>
            {
                new RuleField { Key = "hotels", Label = "Blocked hotels", Type = "textarea", Placeholder = "e.g. hotel delhi darshan dx by rsl hospitality", Default = "" }
            });
            addHotel("hotelCompanyLocation", "Company location", "The company location used for hotel search.", false, new List<RuleField>
            {
                new RuleField { Key = "location", Label = "Company location", Type = "text", Placeholder = "e.g. Bengaluru office", Default = "" }
            });
            // Availability display: one list (Single) with a display order, or 2–5 tabs (Multiple) of chosen hotel types.
            addHotel("hotelAvailabilityDisplay", "Availability display", "How hotel availability is shown: one list, or tabs of chosen hotel types.", true, new List<RuleField>
            {
                new RuleField { Key = "mode", Label = "Display", Type = "radio", Default = "Single", Options = HotelDisplayModes.ToList() },
                new RuleField { Key = "order", Label = "Display order", Type = "select", Default = "Default", Options = HotelDisplayOrders.ToList(), ShowIf = "mode=Single" },
                new RuleField { Key = "tabCount", Label = "Number of tabs", Type = "select", Default = "2", Options = HotelTabCounts.ToList(), ShowIf = "mode=Multiple" },
                new RuleField { Key = "tabs", Label = "Tabs", Type = "hotelTabs", Default = new object[0], Optional = true, ShowIf = "mode=Multiple",
                    Options = HotelTypes.Select(t => t.Item1).ToList() }
            });

            // ---------- Car / Train / Bus configuration, each on its own product tab ----------
            System.Action<string, string, string, string, string, bool, List<RuleField>> addProd = (cat, product, key, name, desc, on, fields) => list.Add(new RightDefinition
            {
                Category = cat, Key = key, Name = name, Description = desc, Product = product, ConfigLevel = CLE, DefaultOn = on,
                InRightsSheet = true, Fields = fields
            });
            addProd("Car configuration", "Car", "carEmailAlert", "Car email alert", "Who receives the car email alert.", false, new List<RuleField>
            {
                Sel("alert", "Send to", "--Select--", HotelEmailAlerts)
            });
            addProd("Train configuration", "Train", "trainType", "Train type", "The classes travellers can book.", true, new List<RuleField>
            {
                Multi("types", "Train type", TrainTypes, TrainTypes)
            });
            addProd("Train configuration", "Train", "trainQuota", "Train quota", "The quotas travellers can book under.", true, new List<RuleField>
            {
                Multi("quotas", "Train quota", TrainQuotasOnByDefault, TrainQuotas)
            });
            addProd("Bus configuration", "Bus", "busType", "Bus type", "The bus types travellers can book.", true, new List<RuleField>
            {
                Multi("types", "Bus type", BusTypes, BusTypes)
            });

            c = "Trip";
            add(c, "allowFeedback", "Allow Feedback", "Enables the feedback option for users.", "General", C, true);
            add(c, "changeCostCenterRight", "Change Cost Center Approval", "Allows users to change the debit cost center.", "General", C, false);
            add(c, "autoEmailApproval", "Auto Email Approval", "Allows the approver to approve the trip from email.", "General", C, true);
            add(c, "emailBookOption", "E-Mail Book Option", "Allows the approver to approve and book the trip from email.", "General", C, false);
            add(c, "bookingRemarksMandatory", "Booking Remarks Mandatory", "Makes booking remarks mandatory.", "General", C, false);
            add(c, "billable", "Billable / Non-Billable", "Enables Billable / Non-Billable attributes on the trip page.", "General", C, false);
            add(c, "tripExpenses", "Trip Expenses", "Enables expenses for trips.", "General", C, false);

            c = "Booking experience";
            add(c, "chooseSuggestedFlight", "Choose Suggested Flight", "Enables suggested flights for the approver.", "Air", C, true);
            add(c, "blockSuggestedFlight", "Block Suggested Flight", "Blocks flight suggestions.", "Air", C, false);
            add(c, "suggestedFlightsTa", "Suggested Flights (Ticketing & Accounting)", "Enables suggested flights for ticketing & accounting.", "Air", C, false);
            add(c, "carbonEmission", "Carbon Emission", "Displays and captures CO2 for the selected flight.", "Air", C, true);
            add(c, "autoSelectSeat", "Auto Select Seat", "Auto selects a free seat based on profile preference.", "Air", C, false);
            // Were one right on both tabs ("Auto Save FFN / Hotel Membership"): now one for Air and one for Hotel.
            add(c, "autoSaveFfn", "Auto Save FFN", "Saves the FFN used in a booking to the profile.", "Air", C, true);
            add(c, "autoSaveHotelMembership", "Auto Save Hotel Membership", "Saves the hotel membership used in a booking to the profile.", "Hotel", C, true);

            c = "Notifications & alerts";
            add(c, "smsNotification", "SMS Notification (Trip)", "Sends SMS notifications.", "General", C, true);
            add(c, "emailNotification", "Email Notification (Trip)", "Sends email notifications.", "General", C, true);
            add(c, "zeroBaggageAlert", "Zero Baggage Alert", "Enables the zero baggage alert.", "Air", C, true);
            add(c, "nonRefundableAlert", "Non-refundable Fare Alert", "Enables the non-refundable fare alert.", "Air", C, true);
            add(c, "failedPendingAlert", "Failed & Pending Alert Mail", "Enables failed & pending alert mails.", "All", C, true);
            add(c, "disasterAlert", "Disaster Alert", "Enables disaster alerts.", "All", C, false);
            add(c, "pgBookingAlert", "PG Booking Alert", "Enables payment gateway booking alerts.", "General", C, false);
            add(c, "lowBalanceAlert", "Low Balance Alert", "Enables low balance alerts.", "General", C, true);
            add(c, "reminderAlert", "Reminder Alert", "Enables reminder alerts.", "All", C, true);
            add(c, "waas", "WAAS (WhatsApp)", "Enables WhatsApp notification configuration.", "General", C, false);
            add(c, "emailAlertsReminder", "Email Alerts and Reminder", "Sends reminders for email alerts based on hours.", "General", C, true);
            add(c, "invoiceCreditNoteTrigger", "Invoice and Credit Note Trigger", "Enables invoice and credit note email notifications.", "General", C, true);
            add(c, "restrictAttributesEmail", "Restrict Attributes on Email", "Restricts attribute information on emails.", "General", C, false);

            // The GST rights (the old "GST & billing" menu, removed) are in Booking access; RM Element Non-Mandatory is an integration.
            c = "Booking access";
            add(c, "gstConfiguration", "GST Configuration", "GST is fetched based on mapping and used for billing.", "All", "Group / Corporate", true);
            add(c, "sectorWiseGst", "Sector Wise GST", "Fetches GST sector wise.", "Air", C, false);
            add(c, "gstNonMandatory", "GST Non Mandatory", "Makes GST non mandatory.", "Air", C, false);
            add(c, "gstAutoPickup", "GST Auto Pick Up (Indesk)", "Auto picks GST based on the GST number.", "All", C, true);
            add(c, "singleInvoiceRoundtrip", "Single Invoice For Roundtrip LCC", "Generates a single invoice for international round trips.", "Air", C, false);
            add(c, "blockBalanceCheck", "Block Balance Check", "Blocks the balance check.", "General", C, false);

            c = "Integrations & reports";
            add(c, "rmElementNonMandatory", "RM Element Non-Mandatory (Billing API)", "Makes attributes non-mandatory for the billing API.", "General", C, false);
            add(c, "pushBookingFeed", "Push Booking Feed", "Enables the booking feed API.", "General", C, false);
            add(c, "reverseDataPush", "Reverse Data Push (Happay)", "Enables reverse data push.", "General", C, false);
            add(c, "dataPushWelExpense", "Data Push WelExpense", "Enables the expense data push API.", "General", C, false);
            add(c, "gdsProfileCreation", "GDS Profile Creation", "Enables GDS profile creation.", "General", C, false);
            add(c, "adocLinkStatus", "Adoc Link Status (Reports)", "Displays additional columns in the summary report.", "General", C, false);

            // Common rights (Product = Common in the sheet). Close Trip is an approvals / trip switch on this screen.
            foreach (var r in list.Where(x => CommonRightKeys.Contains(x.Key)))
            {
                r.Common = true;
                r.InRightsSheet = true;
                r.Product = "Common";
                if (r.Key == "closeTripIndesk") r.Category = "Trip";
            }
            // Product rights of the sheet's "Rights" tab: Product as the sheet has it.
            foreach (var r in list.Where(x => SheetProductRights.ContainsKey(x.Key)))
            {
                r.InRightsSheet = true;
                r.Product = SheetProductRights[r.Key];
            }

            // There is no "All products" tab: each "All" right is given to every product as a right of its own,
            // with the same defaults, so every product has the same set and can still be set separately.
            foreach (var r in list.Where(x => x.InRightsSheet && x.Product == "All").ToList())
            {
                r.InRightsSheet = false;   // replaced on the screen by the per-product copies
                foreach (var p in TrfProducts.Select(t => t.Item2))
                    list.Add(new RightDefinition
                    {
                        Category = r.Category, Key = ProductCopyKey(r.Key, p), Name = r.Name, Description = r.Description,
                        Product = p, ConfigLevel = r.ConfigLevel, DefaultOn = r.DefaultOn, Fields = r.Fields, InRightsSheet = true
                    });
            }
            // Payment Mode Configuration: one right on the Common tab, like the old Payment Mode screen —
            // allowed cards and authentication on top, then a box per product with its business and personal trip modes.
            var pay = list.First(x => x.Key == "paymentModeConfig");
            pay.Common = true;
            pay.InRightsSheet = true;
            pay.Fields = new List<RuleField>
            {
                new RuleField { Key = "allowedCards", Label = "Allowed cards", Type = "multi", Optional = true, Default = PayAllowedCards, Options = PayAllowedCards.ToList() },
                new RuleField { Key = "authType", Label = "Payment authentication type", Type = "radio", Default = "Without OTP", Options = PayAuthTypes.ToList() }
            };
            foreach (var p in PaymentModeProducts) pay.Fields.AddRange(PaymentModeFields(p.Item1, p.Item2));

            // Balance Check: its own menu (module BALANCE_CHECK) on the Common tab, next to Payment mode configuration; one of two checks.
            list.Add(new RightDefinition
            {
                Category = "Balance check", Key = "balanceCheck", Name = "Balance Check",
                Description = "Checks the balance of the corporate or of its group before booking.",
                Product = "Common", ConfigLevel = C, DefaultOn = false, Common = true, InRightsSheet = true,
                Fields = new List<RuleField>
                {
                    new RuleField { Key = "checkBy", Label = "Balance check", Type = "radio", Default = "Corporate Check", Options = new List<string> { "Corporate Check", "Group Check" } }
                }
            });
            return list;
        }

        public static readonly HashSet<string> RightKeys = new HashSet<string>(Rights.Select(r => r.Key));
        public static readonly HashSet<string> RuleKeys = new HashSet<string>(Rules.Select(r => r.Key));
    }
}
