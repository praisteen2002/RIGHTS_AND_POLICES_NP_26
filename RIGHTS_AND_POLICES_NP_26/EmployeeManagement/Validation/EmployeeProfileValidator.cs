#nullable disable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using Employee_Management.Models.EmployeeProfile;

namespace Employee_Management.Validation
{
    /// <summary>
    /// Authoritative server-side validation. Mirrors every client rule in ep.js and adds
    /// whitelist checks the client cannot be trusted with. Mandatory rules follow the
    /// existing Employee Creation page exactly (see docs/EmployeeProfile-FieldInventory).
    /// Draft mode skips mandatory checks only; format, length and whitelist checks always run.
    /// </summary>
    public static class EmployeeProfileValidator
    {
        static readonly Regex Name = new Regex(@"^[A-Za-z][A-Za-z .'\-]*$", RegexOptions.Compiled);
        static readonly Regex Email = new Regex(@"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$", RegexOptions.Compiled);
        static readonly Regex Digits6To12 = new Regex(@"^[0-9]{6,12}$", RegexOptions.Compiled);
        static readonly Regex Digits1To15 = new Regex(@"^[0-9]{1,15}$", RegexOptions.Compiled);
        static readonly Regex DialCode = new Regex(@"^\+[0-9]{1,4}$", RegexOptions.Compiled);
        static readonly Regex EmpCode = new Regex(@"^[A-Za-z0-9][A-Za-z0-9 ._/\-]*$", RegexOptions.Compiled);
        static readonly Regex AlphaNum = new Regex(@"^[A-Za-z0-9]+$", RegexOptions.Compiled);
        static readonly Regex VisaNo = new Regex(@"^[A-Za-z0-9\-]+$", RegexOptions.Compiled);
        static readonly Regex Days = new Regex(@"^[1-9][0-9]{0,2}$", RegexOptions.Compiled);
        static readonly Regex Duration = new Regex(@"^[0-9]{1,5}$", RegexOptions.Compiled);
        static readonly Regex Iso2 = new Regex(@"^[A-Z]{2}$", RegexOptions.Compiled);
        static readonly Regex Code = new Regex(@"^[A-Za-z0-9_\-]{1,20}$", RegexOptions.Compiled);
        static readonly Regex Aadhar = new Regex(@"^[0-9]{12}$", RegexOptions.Compiled);
        static readonly Regex Pan = new Regex(@"^[A-Za-z]{5}[0-9]{4}[A-Za-z]$", RegexOptions.Compiled);
        static readonly Regex ProofGeneric = new Regex(@"^[A-Za-z0-9]{1,15}$", RegexOptions.Compiled);
        static readonly Regex Token = new Regex(@"^[A-Za-z0-9_\-]{8,64}$", RegexOptions.Compiled);

        static readonly Regex PostCode = new Regex(@"^[A-Za-z0-9][A-Za-z0-9 \-]{1,9}$", RegexOptions.Compiled);
        static readonly HashSet<string> Genders = Set("Male", "Female", "Other");
        static readonly HashSet<string> Relations = Set("Spouse", "Parent", "Sibling", "Child", "Friend", "Other");
        static readonly HashSet<string> AddressTypes = Set("HOME", "BUSINESS");
        static readonly Regex CodeCsv = new Regex(@"^[A-Za-z0-9_]+(,[A-Za-z0-9_]+)*$", RegexOptions.Compiled);
        static readonly HashSet<string> ApprovalTypes = Set("APPROVAL", "INTIMATION");
        static readonly HashSet<string> Titles = Set("Mr.", "Mrs.", "Ms.", "Dr.");
        static readonly HashSet<string> PaxTypes = Set("None", "VIP", "CIP");
        static readonly HashSet<string> YesNo = Set("Yes", "No");
        static readonly HashSet<string> Entries = Set("Single", "Double", "Multiple");
        static readonly HashSet<string> Meals = Set("VEG", "NVEG");
        static readonly HashSet<string> Priorities = Set("P1", "P2", "P3");
        static readonly HashSet<string> BookTypes = Set("EB", "TD", "TC");  // EB self booking, TD travel desk, TC travel co-ordinator (OTA codes, CK_EMP_V1_BOOK_TYPE)
        public static readonly HashSet<string> ProofTypes = Set("National ID", "Aadhar ID", "Voter ID", "Driving License Number", "PAN Card", "KTN Number", "TSA Number");

        static HashSet<string> Set(params string[] v) { return new HashSet<string>(v, StringComparer.Ordinal); }

        public static void Validate(EmployeeProfileInput m, IDictionary<string, string> e, IEnumerable<AttributeField> corporateFields)
        {
            bool req = !m.IsDraft;
            var today = DateTime.Today;
            Normalize(m);

            // corporate
            if (req && string.IsNullOrEmpty(m.CorporateId)) Add(e, "CorporateId", "Please select corporate.");
            else if (!string.IsNullOrEmpty(m.CorporateId) && !Code.IsMatch(m.CorporateId)) Add(e, "CorporateId", "Invalid corporate.");

            // personal
            OneOf(e, "Title", m.Title, Titles, req, "Please select title.");
            Text(e, "FirstName", m.FirstName, 30, Name, req, "Please enter first name.", "Use letters only.");
            Text(e, "MiddleName", m.MiddleName, 30, Name, req && m.UseMiddleNameForBooking, "Please enter middle name.", "Use letters only.");
            if (!m.UseMiddleNameForBooking) m.MiddleName = null;   // same semantics as the existing page: only stored when used for booking
            Text(e, "LastName", m.LastName, 30, Name, req, "Please enter last name.", "Use letters only.");
            PastDate(e, "DateOfBirth", m.DateOfBirth, new DateTime(1900, 1, 1), today, "Date of birth");
            OneOf(e, "PassengerType", m.PassengerType, PaxTypes, req, "Please select passenger type.");
            Text(e, "Language", m.Language, 10, Code, false, null, "Invalid language.");

            // contact
            Text(e, "Email", m.Email, 100, Email, req, "Please enter email.", "Enter a valid email address.");
            Text(e, "AlternateEmail", m.AlternateEmail, 100, Email, false, null, "Enter a valid email address.");
            Text(e, "MobileCountryCode", m.MobileCountryCode, 5, DialCode, false, null, "Invalid country code.");
            Text(e, "MobileNumber", m.MobileNumber, 12, Digits6To12, false, null, "Enter 6–12 digits.");
            Text(e, "OfficeContactNumber", m.OfficeContactNumber, 15, Digits1To15, false, null, "Use digits only.");
            Text(e, "Address", m.Address, 250, null, false, null, null);
            OneOf(e, "Gender", m.Gender, Genders, false, null);
            Text(e, "EmergencyName", m.EmergencyName, 100, Name, false, null, "Use letters only.");
            OneOf(e, "EmergencyRelationship", m.EmergencyRelationship, Relations, false, null);
            Text(e, "EmergencyCountryCode", m.EmergencyCountryCode, 5, DialCode, false, null, "Invalid country code.");
            Text(e, "EmergencyPhone", m.EmergencyPhone, 12, Digits6To12, false, null, "Enter 6–12 digits.");
            if (string.IsNullOrEmpty(m.EmergencyPhone)) m.EmergencyCountryCode = null;
            Text(e, "AddressLandmark", m.AddressLandmark, 100, null, false, null, null);
            Text(e, "AddressCity", m.AddressCity, 60, Name, false, null, "Use letters only.");
            Text(e, "AddressState", m.AddressState, 60, Name, false, null, "Use letters only.");
            Text(e, "AddressCountry", m.AddressCountry, 2, Iso2, false, null, "Invalid country.");
            Text(e, "AddressPin", m.AddressPin, 10, PostCode, false, null, "Enter a valid PIN / postal code.");
            OneOf(e, "AddressType", m.AddressType, AddressTypes, false, null);

            // employment
            Text(e, "EmployeeCode", m.EmployeeCode, 15, EmpCode, req, "Please enter employee code.", "Use letters, numbers, space, dot, slash, hyphen or underscore.");
            PastDate(e, "DateOfJoining", m.DateOfJoining, new DateTime(1950, 1, 1), today, "Date of joining");
            Text(e, "Par", m.Par, 50, null, false, null, null);
            ValidateAttributes(m, e, corporateFields, req);

            // identification — optional, but each started row must be complete; no duplicate types
            var seen = new HashSet<string>();
            for (int i = 0; i < m.Proofs.Count; i++)
            {
                var p = m.Proofs[i]; string k = "Proofs[" + i + "].";
                bool any = !string.IsNullOrEmpty(p.ProofType) || !string.IsNullOrEmpty(p.ProofNumber);
                if (!any) continue;
                if (string.IsNullOrEmpty(p.ProofType)) { Add(e, k + "ProofType", "Please select ID type."); continue; }
                if (!ProofTypes.Contains(p.ProofType)) { Add(e, k + "ProofType", "Invalid ID type."); continue; }
                if (!seen.Add(p.ProofType)) Add(e, k + "ProofType", p.ProofType + " is already added above.");
                if (string.IsNullOrEmpty(p.ProofNumber)) { if (req) Add(e, k + "ProofNumber", "Please enter ID number."); }
                else
                {
                    var rx = p.ProofType == "Aadhar ID" ? Aadhar : p.ProofType == "PAN Card" ? Pan : ProofGeneric;
                    if (!rx.IsMatch(p.ProofNumber)) Add(e, k + "ProofNumber", p.ProofType == "Aadhar ID" ? "Aadhar ID must be exactly 12 digits." : p.ProofType == "PAN Card" ? "PAN must look like ABCDE1234F." : "Use letters and numbers only (max 15).");
                }
                if (p.ProofType == "National ID") { if (string.IsNullOrEmpty(p.ProofCountry)) { if (req) Add(e, k + "ProofCountry", "Please select issuing country."); } else if (!Iso2.IsMatch(p.ProofCountry)) Add(e, k + "ProofCountry", "Invalid country."); }
                else p.ProofCountry = null;
            }
            m.Proofs = m.Proofs.Where(p => !string.IsNullOrEmpty(p.ProofType)).ToList();

            // travel names: domestic and international, both optional

            OneOf(e, "NcTitle", m.NcTitle, Titles, false, null);
            Text(e, "NcFirstName", m.NcFirstName, 30, Name, false, null, "Use letters only.");
            Text(e, "NcLastName", m.NcLastName, 30, Name, false, null, "Use letters only.");
            OneOf(e, "NcIntlTitle", m.NcIntlTitle, Titles, false, null);
            Text(e, "NcIntlFirstName", m.NcIntlFirstName, 30, Name, false, null, "Use letters only.");
            Text(e, "NcIntlLastName", m.NcIntlLastName, 30, Name, false, null, "Use letters only.");
            m.NameConfirmationType = (m.NcTitle ?? m.NcFirstName ?? m.NcLastName) != null ? "Domestic"
                : (m.NcIntlTitle ?? m.NcIntlFirstName ?? m.NcIntlLastName) != null ? "International" : null;

            // passport (all optional; alert days mandatory when alert = Yes — as in the existing page)
            Text(e, "PassportNumber", m.PassportNumber, 30, AlphaNum, false, null, "Use letters and numbers only.");
            Text(e, "PassportIssuingCountry", m.PassportIssuingCountry, 2, Iso2, false, null, "Invalid country.");
            Text(e, "Nationality", m.Nationality, 2, Iso2, false, null, "Invalid country.");
            PastDate(e, "PassportIssueDate", m.PassportIssueDate, new DateTime(1950, 1, 1), today, "Date issued");
            Text(e, "PassportPlaceOfIssue", m.PassportPlaceOfIssue, 50, Name, false, null, "Use letters only.");
            if (m.PassportExpiryDate.HasValue && m.PassportIssueDate.HasValue && m.PassportExpiryDate <= m.PassportIssueDate)
                Add(e, "PassportExpiryDate", "Expiry date must be after the issue date.");
            OneOf(e, "PassportExpiryAlert", m.PassportExpiryAlert, YesNo, false, null);
            if (m.PassportExpiryAlert == "Yes") Text(e, "PassportAlertDays", m.PassportAlertDays, 3, Days, req, "Enter how many days before expiry to send the alert.", "Enter a number of days (1–999).");
            else m.PassportAlertDays = null;
            Text(e, "PassportFirstName", m.PassportFirstName, 30, Name, false, null, "Use letters only.");
            Text(e, "PassportMiddleName", m.PassportMiddleName, 30, Name, false, null, "Use letters only.");
            Text(e, "PassportLastName", m.PassportLastName, 30, Name, false, null, "Use letters only.");
            Text(e, "PassportAddress", m.PassportAddress, 250, null, false, null, null);
            Text(e, "PassportDocumentToken", m.PassportDocumentToken, 64, Token, false, null, "Invalid document reference.");

            // VISA: number, country and expiry are mandatory, like every document; the other details are only on older records
            if (m.Visas.Count > 20) Add(e, "", "Too many VISA records.");
            var visaKeys = new HashSet<string>();
            for (int i = 0; i < m.Visas.Count; i++)
            {
                var v = m.Visas[i]; string k = "Visas[" + i + "].";
                Text(e, k + "CountryCode", v.CountryCode, 2, Iso2, true, "VISA " + (i + 1) + ": country is required.", "Invalid country.");
                Text(e, k + "VisaNumber", v.VisaNumber, 30, VisaNo, true, "VISA " + (i + 1) + ": number is required.", "Invalid VISA number.");
                Text(e, k + "Category", v.Category, 50, null, false, null, null);
                Text(e, k + "VisaType", v.VisaType, 50, null, false, null, null);
                OneOf(e, k + "Entry", v.Entry, Entries, false, null);
                if (v.IssueDate.HasValue && v.IssueDate.Value.Date > today) Add(e, k + "IssueDate", "VISA " + (i + 1) + ": issue date cannot be in the future.");
                if (!v.ExpiryDate.HasValue) Add(e, k + "ExpiryDate", "VISA " + (i + 1) + ": expiry date is required.");
                else if (v.IssueDate.HasValue && v.ExpiryDate <= v.IssueDate) Add(e, k + "ExpiryDate", "VISA " + (i + 1) + ": expiry must be after issue date.");
                Text(e, k + "DurationDays", v.DurationDays, 5, Duration, false, null, "Invalid duration.");
                Text(e, k + "Address", v.Address, 250, null, false, null, null);
                OneOf(e, k + "ExpiryAlert", v.ExpiryAlert, YesNo, false, null);
                if (v.ExpiryAlert == "Yes") Text(e, k + "AlertDays", v.AlertDays, 3, Days, false, null, "Invalid number of days."); else v.AlertDays = null;
                Text(e, k + "DocumentToken", v.DocumentToken, 64, Token, false, null, "Invalid document reference.");
                if (!string.IsNullOrEmpty(v.CountryCode) && !string.IsNullOrEmpty(v.VisaNumber) && !visaKeys.Add(v.CountryCode + "|" + v.VisaNumber.ToUpperInvariant()))
                    Add(e, k + "VisaNumber", "VISA " + (i + 1) + " is a duplicate.");
            }

            // travel preferences
            OneOf(e, "MealPreference", m.MealPreference, Meals, false, null);
            if (m.SeatWindow) OneOf(e, "SeatWindowPriority", m.SeatWindowPriority, Priorities, false, null); else m.SeatWindowPriority = null;
            if (m.SeatMiddle) OneOf(e, "SeatMiddlePriority", m.SeatMiddlePriority, Priorities, false, null); else m.SeatMiddlePriority = null;
            if (m.SeatAisle) OneOf(e, "SeatAislePriority", m.SeatAislePriority, Priorities, false, null); else m.SeatAislePriority = null;
            Loyalty(e, "FrequentFlyers", m.FrequentFlyers, true);
            Loyalty(e, "HotelMemberships", m.HotelMemberships, false);
            m.FrequentFlyers = m.FrequentFlyers.Where(x => !string.IsNullOrEmpty(x.AirlineCode)).ToList();
            m.HotelMemberships = m.HotelMemberships.Where(x => !string.IsNullOrEmpty(x.ChainCode)).ToList();
            CodeList(e, "PreferredHotels", m.PreferredHotels, 50);

            // access
            OneOf(e, "BookType", m.BookType, BookTypes, req, "Please select book type.");
            if (!m.IsTravelCoordinator) { m.AssignedCorporates.Clear(); m.ScreenRoleId = null; }
            CodeList(e, "AssignedCorporates", m.AssignedCorporates, 500);
            if (!m.IsApiUser) m.ApiCorporates.Clear();
            CodeList(e, "ApiCorporates", m.ApiCorporates, 500);
            m.ScreenRoleId = string.IsNullOrWhiteSpace(m.ScreenRoleId) ? null : m.ScreenRoleId.Trim();
            if (m.ScreenRoleId != null && (m.ScreenRoleId.Length > 15 || !m.ScreenRoleId.All(char.IsAsciiLetterOrDigit)))
                e["ScreenRoleId"] = "Choose a role from the list.";
            Text(e, "OnBehalfEmail", m.OnBehalfEmail, 100, Email, false, null, "Enter a valid email address.");
            m.UpgradeApprovals();
            if (m.Approvals.Count > 250) Add(e, "", "Too many approval rows.");
            for (int i = 0; i < m.Approvals.Count; i++)
            {
                var a = m.Approvals[i]; string k = "Approvals[" + i + "].";
                a.BehalfOf = Clean(a.BehalfOf); a.Policies = Clean(a.Policies) ?? "ALL"; a.BookTypes = Clean(a.BookTypes);
                Text(e, k + "Product", a.Product, 20, Code, true, "Approver: product is missing.", "Approver: invalid product.");
                Text(e, k + "Approver", a.Approver, 100, Email, true, "Enter the approver.", "Enter a valid approver email address.");
                OneOf(e, k + "Type", a.Type, ApprovalTypes, true, "Approver: choose approval or intimation.");
                if (a.Serial is < 1 or > 9) Add(e, k + "Serial", "Approver: invalid level.");
                Text(e, k + "BehalfOf", a.BehalfOf, 100, Email, false, null, "Behalf of: enter a valid email address.");
                Text(e, k + "Policies", a.Policies, 500, CodeCsv, false, null, "Approver: invalid policies.");
                Text(e, k + "BookTypes", a.BookTypes, 50, CodeCsv, false, null, "Approver: invalid book types.");
            }
            // the Approvers screen's rules and stored form ("Normal approver" details of an employee)
            EmployeeApproverRules.Apply(m, e);
        }

        static void ValidateAttributes(EmployeeProfileInput m, IDictionary<string, string> e, IEnumerable<AttributeField> fields, bool req)
        {
            var defs = (fields ?? Enumerable.Empty<AttributeField>()).ToDictionary(f => f.key, StringComparer.Ordinal);
            var posted = new Dictionary<string, int>(StringComparer.Ordinal);
            for (int i = 0; i < m.Attributes.Count; i++)
            {
                var a = m.Attributes[i]; string k = "Attributes[" + i + "].Value";
                AttributeField def;
                if (a.Key == null || !defs.TryGetValue(a.Key, out def)) { Add(e, k, "Unknown hierarchy field."); continue; }
                posted[a.Key] = i;
                a.Value = Clean(a.Value);
                if (string.IsNullOrEmpty(a.Value)) continue;
                if (def.options != null && def.options.Count > 0 && !def.options.Any(o => o.value == a.Value)) Add(e, k, "Please choose a valid " + def.label + ".");
                if (a.Value.Length > (def.maxLength > 0 ? def.maxLength : 100)) Add(e, k, def.label + " is too long.");
            }
            if (!req) return;
            foreach (var d in defs.Values.Where(d => d.required))
            {
                int idx;
                if (!posted.TryGetValue(d.key, out idx)) Add(e, "Attributes", "Please enter " + d.label + ".");
                else if (string.IsNullOrEmpty(m.Attributes[idx].Value)) Add(e, "Attributes[" + idx + "].Value", "Please enter " + d.label + ".");
            }
        }

        static void Loyalty(IDictionary<string, string> e, string prefix, IList<LoyaltyInput> rows, bool airline)
        {
            if (rows.Count > 10) { Add(e, "", "Too many entries."); return; }
            for (int i = 0; i < rows.Count; i++)
            {
                var r = rows[i]; string code = airline ? r.AirlineCode : r.ChainCode; string k = prefix + "[" + i + "].";
                r.Number = Clean(r.Number);
                if (string.IsNullOrEmpty(code) && string.IsNullOrEmpty(r.Number)) continue;
                Text(e, k + (airline ? "AirlineCode" : "ChainCode"), code, 10, Code, true, airline ? "Please select airline." : "Please select hotel chain.", "Invalid code.");
                Text(e, k + "Number", r.Number, 25, AlphaNum, true, "Please enter the membership number.", "Use letters and numbers only.");
            }
        }

        static void CodeList(IDictionary<string, string> e, string key, IList<string> list, int max)
        {
            if (list.Count > max || list.Any(x => x == null || !Code.IsMatch(x))) Add(e, key, "Invalid selection.");
        }

        // ------------------------------------------------------------------ helpers
        static void Normalize(EmployeeProfileInput m)
        {
            foreach (var p in typeof(EmployeeProfileInput).GetProperties())
                if (p.PropertyType == typeof(string) && p.CanWrite)
                    p.SetValue(m, Clean((string)p.GetValue(m)));
            if (m.Email != null) m.Email = m.Email.ToLowerInvariant();
            foreach (var v in m.Visas) { v.CountryCode = Clean(v.CountryCode); v.VisaNumber = Clean(v.VisaNumber); v.Category = Clean(v.Category); v.VisaType = Clean(v.VisaType); v.DurationDays = Clean(v.DurationDays); v.Address = Clean(v.Address); v.AlertDays = Clean(v.AlertDays); }
            foreach (var p in m.Proofs) { p.ProofType = Clean(p.ProofType); p.ProofNumber = Clean(p.ProofNumber); p.ProofCountry = Clean(p.ProofCountry); }
        }

        /// <summary>Same email rule as the form (and ep.js), for the AJAX lookups.</summary>
        public static bool IsEmail(string s) => !string.IsNullOrEmpty(s) && s.Length <= 100 && Email.IsMatch(s);

        /// <summary>Trims, collapses empty to null and strips control characters.</summary>
        public static string Clean(string s)
        {
            if (s == null) return null;
            s = new string(s.Where(c => !char.IsControl(c) || c == '\n' || c == '\r').ToArray()).Trim();
            return s.Length == 0 ? null : s;
        }

        static void Add(IDictionary<string, string> e, string key, string msg) { if (!e.ContainsKey(key)) e[key] = msg; }

        static void Text(IDictionary<string, string> e, string key, string v, int max, Regex rx, bool required, string reqMsg, string fmtMsg)
        {
            if (string.IsNullOrEmpty(v)) { if (required) Add(e, key, reqMsg); return; }
            if (v.Length > max) { Add(e, key, "Maximum " + max + " characters."); return; }
            if (rx != null && !rx.IsMatch(v)) Add(e, key, fmtMsg);
        }

        static void OneOf(IDictionary<string, string> e, string key, string v, HashSet<string> allowed, bool required, string reqMsg)
        {
            if (string.IsNullOrEmpty(v)) { if (required) Add(e, key, reqMsg); return; }
            if (!allowed.Contains(v)) Add(e, key, "Invalid value.");
        }

        static void PastDate(IDictionary<string, string> e, string key, DateTime? d, DateTime min, DateTime today, string label)
        {
            if (!d.HasValue) return;
            if (d.Value.Date > today) Add(e, key, label + " cannot be in the future.");
            else if (d.Value < min) Add(e, key, "Enter a valid " + label.ToLowerInvariant() + ".");
        }
    }
}
