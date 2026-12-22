#nullable disable
using System;
using System.Collections.Generic;

namespace Employee_Management.Models.EmployeeProfile
{
    /// <summary>
    /// Everything the Create form is allowed to post. Only this type is model-bound
    /// (prevents over-posting of view-only flags such as CorporateLocked).
    /// All validation lives in <see cref="Validation.EmployeeProfileValidator"/> so that
    /// "Save as draft" can skip mandatory checks while keeping format/security checks.
    /// </summary>
    public class EmployeeProfileInput
    {
        public EmployeeProfileInput()
        {
            Proofs = new List<ProofInput>();
            Visas = new List<VisaInput>();
            FrequentFlyers = new List<LoyaltyInput>();
            HotelMemberships = new List<LoyaltyInput>();
            Attributes = new List<AttributeInput>();
            Approvals = new List<ApprovalInput>();
            AssignedCorporates = new List<string>();
            ApiCorporates = new List<string>();
            PreferredHotels = new List<string>();
            PassengerType = "None";
        }

        // ---- form plumbing ----
        public string Mode { get; set; }              // "save" | "draft"
        public string SubmissionId { get; set; }      // one-time token (duplicate-submit guard)
        public Guid? DraftId { get; set; }
        public long? EmployeeId { get; set; }         // Edit mode only: the employee being updated (never editable in the UI)
        public string RowVersion { get; set; }        // Edit mode only: optimistic-concurrency stamp (base64) of the loaded profile

        // ---- corporate context ----
        public string CorporateId { get; set; }                        // mandatory

        // ---- personal ----
        public string Title { get; set; }                              // mandatory: Mr./Mrs./Ms.
        public string FirstName { get; set; }                          // mandatory
        public string MiddleName { get; set; }                         // mandatory only when UseMiddleNameForBooking
        public bool UseMiddleNameForBooking { get; set; }
        public string LastName { get; set; }                           // mandatory
        public DateTime? DateOfBirth { get; set; }
        public string PassengerType { get; set; }                      // mandatory: None/VIP/CIP
        public string Language { get; set; }

        // ---- contact ----
        public string Email { get; set; }                              // mandatory, unique
        public string AlternateEmail { get; set; }
        public string MobileCountryCode { get; set; }
        public string MobileNumber { get; set; }
        public string OfficeContactNumber { get; set; }
        public string Address { get; set; }                            // flat, building, street, area
        public string Gender { get; set; }                             // Male | Female | Other
        public string EmergencyName { get; set; }
        public string EmergencyRelationship { get; set; }
        public string EmergencyCountryCode { get; set; }
        public string EmergencyPhone { get; set; }
        public string AddressLandmark { get; set; }
        public string AddressCity { get; set; }
        public string AddressState { get; set; }
        public string AddressCountry { get; set; }                     // ISO-2
        public string AddressPin { get; set; }
        public string AddressType { get; set; }                        // HOME | BUSINESS

        // ---- employment ----
        public string EmployeeCode { get; set; }                       // mandatory, unique per corporate
        public DateTime? DateOfJoining { get; set; }
        public string Par { get; set; }
        public List<AttributeInput> Attributes { get; set; }           // corporate hierarchy (required flags come from DB)

        // ---- identification ----
        public List<ProofInput> Proofs { get; set; }

        // ---- name confirmation ----
        // Two names: domestic (Government ID) in Nc*, international (passport) in NcIntl*.
        public string NameConfirmationType { get; set; }               // old drafts and the EP_* store only (no column in the OTA tables); set by the validator
        public string NcTitle { get; set; }
        public string NcFirstName { get; set; }
        public string NcLastName { get; set; }
        public string NcIntlTitle { get; set; }
        public string NcIntlFirstName { get; set; }
        public string NcIntlLastName { get; set; }

        /// <summary>Brings drafts and profiles saved in an older shape up to date. Safe to call on current data.</summary>
        public void UpgradeSaved() { SplitTravelName(); UpgradeApprovals(); }

        /// <summary>One row per product with Level1 / Level2 emails becomes one row per approver.</summary>
        public void UpgradeApprovals()
        {
            var rows = new List<ApprovalInput>();
            foreach (var a in Approvals)
            {
                a.Product = ApprovalInput.ProductCode(a.Product);
                if (!string.IsNullOrEmpty(a.Approver)) { rows.Add(a); continue; }
                if (!string.IsNullOrEmpty(a.Level1)) rows.Add(new ApprovalInput { Product = a.Product, Approver = a.Level1, Serial = 1, BookTypes = BookType });
                if (!string.IsNullOrEmpty(a.Level2)) rows.Add(new ApprovalInput { Product = a.Product, Approver = a.Level2, Serial = 2, BookTypes = BookType });
            }
            Approvals = rows;
        }

        /// <summary>When there was one name plus a type: an "International" name moves to NcIntl*.</summary>
        void SplitTravelName()
        {
            if (NameConfirmationType != "International" || NcIntlTitle != null || NcIntlFirstName != null || NcIntlLastName != null) return;
            (NcIntlTitle, NcIntlFirstName, NcIntlLastName) = (NcTitle, NcFirstName, NcLastName);
            NcTitle = NcFirstName = NcLastName = null;
        }

        // ---- passport ----
        public string PassportNumber { get; set; }
        public string PassportIssuingCountry { get; set; }
        public string Nationality { get; set; }
        public DateTime? PassportIssueDate { get; set; }
        public string PassportPlaceOfIssue { get; set; }
        public DateTime? PassportExpiryDate { get; set; }
        public string PassportExpiryAlert { get; set; }                // Yes | No
        public string PassportAlertDays { get; set; }                  // mandatory when alert = Yes
        public string PassportFirstName { get; set; }
        public string PassportMiddleName { get; set; }
        public string PassportLastName { get; set; }
        public string PassportAddress { get; set; }
        public string PassportDocumentToken { get; set; }
        public string PassportDocumentName { get; set; }

        // ---- VISA ----
        public List<VisaInput> Visas { get; set; }

        // ---- travel preferences ----
        public string MealPreference { get; set; }
        public bool Wheelchair { get; set; }
        public bool SeatWindow { get; set; }
        public string SeatWindowPriority { get; set; }
        public bool SeatMiddle { get; set; }
        public string SeatMiddlePriority { get; set; }
        public bool SeatAisle { get; set; }
        public string SeatAislePriority { get; set; }
        public List<LoyaltyInput> FrequentFlyers { get; set; }
        public List<LoyaltyInput> HotelMemberships { get; set; }
        public List<string> PreferredHotels { get; set; }

        // ---- access & approvals ----
        public string BookType { get; set; }                           // mandatory
        public bool IsTravelCoordinator { get; set; }
        public bool IsTravelApprover { get; set; }                     // user type "Approver (travel)": EMP_IS_TRAVEL_APPROVER
        public bool IsApiUser { get; set; }                            // user type "API user": EMP_IS_API_USER
        public bool IsFinanceApprover { get; set; }
        public bool IsSecretary { get; set; }
        public List<string> AssignedCorporates { get; set; }                // travel co-ordinator corporates (EAC_TYPE 'TC')
        public List<string> ApiCorporates { get; set; }                     // API user corporates (EAC_TYPE 'API')
        public string ScreenRoleId { get; set; }                       // travel co-ordinator: T_M_EMP_ROLE.ERO_ID ("Assign role"); null = no role
        public List<ApprovalInput> Approvals { get; set; }
        public bool SendWelcomeMail { get; set; }
        public string OnBehalfEmail { get; set; }                      // also gets this employee's confirmations and notifications
        public bool AllowLogin { get; set; }

        public bool IsDraft { get { return string.Equals(Mode, "draft", StringComparison.OrdinalIgnoreCase); } }
    }

    public class ProofInput
    {
        public string ProofType { get; set; }
        public string ProofCountry { get; set; }      // National ID only
        public string ProofNumber { get; set; }
        public DateTime? ExpiryDate { get; set; }     // optional: PAN, Aadhar and voter cards have none
    }

    public class VisaInput
    {
        public long? Id { get; set; }
        public string CountryCode { get; set; }
        public string CountryName { get; set; }
        public string VisaNumber { get; set; }
        public string Category { get; set; }
        public string VisaType { get; set; }
        public string Entry { get; set; }             // Single | Double | Multiple
        public DateTime? IssueDate { get; set; }
        public DateTime? ExpiryDate { get; set; }
        public string DurationDays { get; set; }
        public string Address { get; set; }
        public string ExpiryAlert { get; set; }       // Yes | No
        public string AlertDays { get; set; }
        public string DocumentToken { get; set; }
        public string DocumentName { get; set; }
    }

    public class LoyaltyInput
    {
        public string AirlineCode { get; set; }       // frequent flyer
        public string ChainCode { get; set; }         // hotel membership
        public string Number { get; set; }
        public string Label { get; set; }             // display name of the airline / chain when a saved profile is loaded (not stored)
    }

    public class AttributeInput
    {
        public string Key { get; set; }
        public string Value { get; set; }
    }

    /// <summary>One approver of one product (a row of T_M_APPROVER_DETAILS).</summary>
    public class ApprovalInput
    {
        public string Product { get; set; }                   // AIR | HTL
        public string Approver { get; set; }                  // email
        public string Type { get; set; } = "APPROVAL";        // APPROVAL | INTIMATION
        public int Serial { get; set; } = 1;                  // level: approvers with the same level act in parallel
        public string BehalfOf { get; set; }                  // email
        public string Policies { get; set; } = "ALL";         // ALL, or codes: OP,NC
        public string BookTypes { get; set; }                 // codes: EB,TD

        public string Level1 { get; set; }                    // older drafts only, see UpgradeApprovals
        public string Level2 { get; set; }

        public static string ProductCode(string p) => p switch { "Air" => "AIR", "Hotel" => "HTL", _ => p };
    }
}
