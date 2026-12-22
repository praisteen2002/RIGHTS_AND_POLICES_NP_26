#nullable disable
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Rendering;

namespace Employee_Management.Models.EmployeeProfile
{
    /// <summary>Input + view-only data. Never model-bound on POST (the action binds <see cref="EmployeeProfileInput"/>).</summary>
    public class EmployeeProfileViewModel : EmployeeProfileInput
    {
        public EmployeeProfileViewModel()
        {
            ServerErrors = new Dictionary<string, string>();
            AllowLogin = true;
        }

        public string CorporateName { get; set; }
        public bool CorporateLocked { get; set; }          // corporate-admin login: corporate fixed
        public string PassportIssuingCountryName { get; set; }
        public string NationalityName { get; set; }
        public string AddressCountryName { get; set; }
        public bool ShowApprovals { get; set; }
        public bool ShowWelcomeMail { get; set; }
        public string DraftScopeKey { get; set; }          // opaque per-user key for the browser draft
        public IDictionary<string, string> ServerErrors { get; set; }
        /// <summary>"Assign role" choices: active roles, plus the one already given if it was switched off since. Null = roles not available here.</summary>
        public IList<SelectListItem> ScreenRoles { get; set; }

        /// <summary>Edit mode = the form was loaded for an existing employee (Update instead of Create).</summary>
        public bool IsEdit => EmployeeId.HasValue;
        /// <summary>Edit mode: id of the stored passport scan, so it can be viewed / kept.</summary>
        public long? PassportDocumentId { get; set; }

        // PascalCase on purpose: ep.js reads these keys. Razor attribute-encodes the output (XSS-safe).
        static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = null };
        static string Ser(object o) => JsonSerializer.Serialize(o, Json);

        public string ServerErrorsJson => ServerErrors.Count == 0 ? null : Ser(ServerErrors);
        /// <summary>Hierarchy values by key; ep.js applies them when the corporate's fields load (order-independent).</summary>
        public string AttributeValuesJson => Attributes.Count == 0 ? null
            : Ser(Attributes.Where(a => !string.IsNullOrEmpty(a.Key)).GroupBy(a => a.Key).ToDictionary(g => g.Key, g => g.First().Value));
        public string ProofsJson => Proofs.Count == 0 ? null : Ser(Proofs.Select(p => new { p.ProofType, p.ProofCountry, p.ProofNumber, ExpiryDate = p.ExpiryDate?.ToString("yyyy-MM-dd") }));
        public string FrequentFlyersJson => FrequentFlyers.Count == 0 ? null : Ser(FrequentFlyers.Select(f => new { f.AirlineCode, f.Number, f.Label }));
        public string HotelMembershipsJson => HotelMemberships.Count == 0 ? null : Ser(HotelMemberships.Select(f => new { f.ChainCode, f.Number, f.Label }));
        public string VisasJson => Visas.Count == 0 ? null : Ser(Visas.Select(v => new
        {
            v.Id, v.CountryCode, v.CountryName, v.VisaNumber, v.Category, v.VisaType, v.Entry,
            IssueDate = v.IssueDate?.ToString("yyyy-MM-dd"),
            ExpiryDate = v.ExpiryDate?.ToString("yyyy-MM-dd"),
            v.DurationDays, v.Address, v.ExpiryAlert, v.AlertDays, v.DocumentToken, v.DocumentName
        }));
        /// <summary>The passport as one entry of the Travel documents list (null when no passport detail is filled).</summary>
        public string PassportJson
        {
            get
            {
                bool any = PassportIssueDate.HasValue || PassportExpiryDate.HasValue
                    || new[] { PassportNumber, PassportIssuingCountry, PassportPlaceOfIssue, PassportFirstName, PassportMiddleName,
                               PassportLastName, PassportAddress, PassportDocumentToken, PassportDocumentName }.Any(s => !string.IsNullOrEmpty(s));
                if (!any) return null;
                return Ser(new
                {
                    PassportNumber, PassportIssuingCountry, PassportIssuingCountryName,
                    PassportIssueDate = PassportIssueDate?.ToString("yyyy-MM-dd"), PassportPlaceOfIssue,
                    PassportExpiryDate = PassportExpiryDate?.ToString("yyyy-MM-dd"), PassportExpiryAlert, PassportAlertDays,
                    PassportFirstName, PassportMiddleName, PassportLastName, PassportAddress,
                    PassportDocumentToken, PassportDocumentName
                });
            }
        }

        /// <summary>Copies posted values back for a server-side re-render (non-JS fallback).</summary>
        public static EmployeeProfileViewModel From(EmployeeProfileInput i)
        {
            var vm = new EmployeeProfileViewModel();
            foreach (var p in typeof(EmployeeProfileInput).GetProperties())
                if (p.CanWrite) p.SetValue(vm, p.GetValue(i));
            return vm;
        }
    }

    // Lower-case property names are kept from the MVC 5 version; JSON output is identical either way.
    public class LookupItem
    {
        public string value { get; set; }
        public string label { get; set; }
        public string sub { get; set; }
    }

    public class AttributeField
    {
        public string key { get; set; }
        public string label { get; set; }
        public bool required { get; set; }
        public int maxLength { get; set; }
        public IList<LookupItem> options { get; set; }
    }

    public class CreateEmployeeResult
    {
        public bool Success { get; set; }
        public long EmployeeId { get; set; }
        public string DuplicateField { get; set; }   // "Email" | "EmployeeCode" when a unique constraint fired
        public string RefusedField { get; set; }     // the form field a refusal belongs to (P_EMP_V1_SAVE result 1, 5, 6, 7 or 8)
        public string RefusedMessage { get; set; }   // why the employee store refused the save, for the user
    }

    public class UpdateEmployeeResult
    {
        public bool Success { get; set; }
        public bool NotFound { get; set; }            // deleted, or not in a corporate this user may manage
        public bool Conflict { get; set; }            // changed by someone else since it was loaded (row version mismatch)
        public string DuplicateField { get; set; }    // "Email" when the unique index fired
        public string RefusedField { get; set; }      // the form field a refusal belongs to (e.g. ScreenRoleId), with RefusedMessage
        public string RefusedMessage { get; set; }   // why the employee store refused the save, for the user
        public IList<string> RemovedDocumentPaths { get; set; } = new List<string>();   // replaced / removed scans to delete from disk
    }

    /// <summary>A stored employee loaded for editing. Profile.EmployeeId and Profile.RowVersion are set; the train key never is.</summary>
    public class SavedEmployeeProfile
    {
        public EmployeeProfileInput Profile { get; set; }
        public long? PassportDocumentId { get; set; }
    }

    /// <summary>
    /// Result of looking an employee up by email. Details are filled only when the signed-in user may manage
    /// the employee's corporate; otherwise only the fact that the email is taken is known.
    /// Deliberately limited to the basic profile fields (no passport, ID, VISA or login data).
    /// </summary>
    public class EmployeeEmailMatch
    {
        public long EmployeeId { get; set; }
        public string CorporateId { get; set; }
        public bool CanManage { get; set; }
        public string CorporateName { get; set; }
        public string Title { get; set; }
        public string FirstName { get; set; }
        public string MiddleName { get; set; }
        public string LastName { get; set; }
        public DateTime? DateOfBirth { get; set; }
        public string PassengerType { get; set; }
        public string Language { get; set; }
        public string MobileCountryCode { get; set; }
        public string MobileNumber { get; set; }
        public string Address { get; set; }
        public string EmployeeCode { get; set; }
    }

    public class CheckItem
    {
        public string Value { get; set; }
        public string Text { get; set; }
    }

    public class CheckListPartialModel
    {
        public string Name { get; set; }
        public string EmptyText { get; set; }
        public IList<CheckItem> Items { get; set; }
        public ISet<string> Selected { get; set; }
    }

    /// <summary>One corporate a travel co-ordinator can be given, with its group (GroupId null: no group).</summary>
    public sealed record CoordinatorScopeRow(string GroupId, string GroupName, string CorporateId, string CorporateName);

    /// <summary>"Assign corporate" for a travel co-ordinator or an API user: groups (multi-select) -> corporates of those groups (multi-select).</summary>
    public class CoordinatorScopePartialModel
    {
        public IList<CoordinatorScopeRow> Rows { get; set; }
        public string FieldName { get; set; } = "AssignedCorporates";   // posted name of the corporate boxes (API user: ApiCorporates)
        public string IdPrefix { get; set; } = "epCs";                  // element ids, unique when both pickers are on the page
    }

    public class ApprovalsPartialModel
    {
        public IList<string> Products { get; set; }
    }

    /// <summary>JSON body for the small AJAX helpers (CheckEmail, Lookup, ...).</summary>
    public class AjaxQuery
    {
        public string Value { get; set; }
        public string CorporateId { get; set; }
        public string Type { get; set; }
        public string Term { get; set; }
        public string Name { get; set; }
        public long? EmployeeId { get; set; }        // CheckEmail in Edit mode: the employee's own email is not a duplicate
    }
}
