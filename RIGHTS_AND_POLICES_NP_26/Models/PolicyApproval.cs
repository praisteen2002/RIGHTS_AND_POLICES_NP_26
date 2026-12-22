using System;
using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Policy Based Approver: who approves the bookings of one policy in one corporate. When approval is
    /// needed is not kept here: the policy's own rights say so (rules with the action "Exceptional Approval").
    /// </summary>
    public class PolicyApproval
    {
        public int CorporateId { get; set; }
        public int PolicyId { get; set; }
        /// <summary>HeaderName, HeaderValues, Days, Fare and Rows are no longer used: read from older set-ups, cleared when the policy is saved again.</summary>
        public string HeaderName { get; set; }
        public List<string> HeaderValues { get; set; } = new List<string>();
        public List<string> Days { get; set; } = new List<string>();
        public List<string> Fare { get; set; } = new List<string>();
        public List<PolicyDesignation> Designations { get; set; } = new List<PolicyDesignation>();
        public List<PolicyApprovalRow> Rows { get; set; } = new List<PolicyApprovalRow>();
        public string UpdatedOn { get; set; }
    }

    /// <summary>An approver role: always one e-mail (Fixed), or the person named in the traveller's profile (Profile).</summary>
    public class PolicyDesignation
    {
        public string Name { get; set; }
        public string Mode { get; set; }
        public string Email { get; set; }
        /// <summary>"Approval" or "Intimation". Empty in older set-ups, which kept it per grid row.</summary>
        public string Type { get; set; }
    }

    /// <summary>One line of the former grid (older set-ups only).</summary>
    public class PolicyApprovalRow
    {
        public string Value { get; set; }
        public string DaysOp { get; set; }
        public int? DaysFrom { get; set; }
        public int? DaysTo { get; set; }
        public string FareOp { get; set; }
        public decimal? FareFrom { get; set; }
        public decimal? FareTo { get; set; }
        /// <summary>Only for L1: "%" or "INR" above the lowest fare.</summary>
        public string FareUnit { get; set; }
        public List<PolicyApprovalRole> Roles { get; set; } = new List<PolicyApprovalRole>();
    }

    public class PolicyApprovalRole
    {
        public string Designation { get; set; }
        /// <summary>"Approval" or "Intimation".</summary>
        public string Type { get; set; }
    }

    public static class PolicyApprovalRules
    {
        public const int MaxDesignations = 12, MaxText = 100;

        static string Clean(string s) { return System.Text.RegularExpressions.Regex.Replace((s ?? "").Trim(), "\\s+", " "); }

        static bool IsMail(string s) { return s.Length <= 100 && System.Text.RegularExpressions.Regex.IsMatch(s, "^[^@\\s,;]+@[^@\\s,;]+\\.[^@\\s,;.]+$"); }

        static string Repeated(IEnumerable<string> names) { return names.GroupBy(x => x, StringComparer.OrdinalIgnoreCase).Where(g => g.Count() > 1).Select(g => g.Key).FirstOrDefault(); }

        /// <summary>Tidies the set-up and checks it. Null when it can be saved, otherwise what is wrong.</summary>
        public static string Normalize(PolicyApproval s)
        {
            s.HeaderName = null;
            s.HeaderValues = new List<string>();
            s.Days = new List<string>();
            s.Fare = new List<string>();
            s.Rows = new List<PolicyApprovalRow>();
            s.Designations = (s.Designations ?? new List<PolicyDesignation>()).Where(x => x != null).ToList();

            if (s.Designations.Count == 0) return "Add at least one designation.";
            if (s.Designations.Count > MaxDesignations) return "At most " + MaxDesignations + " designations can be added.";
            foreach (var x in s.Designations)
            {
                x.Name = Clean(x.Name);
                if (x.Name.Length == 0 || x.Name.Length > MaxText) return "A designation needs a name of at most " + MaxText + " characters.";
                if (x.Mode != "Fixed" && x.Mode != "Profile") return x.Name + ": choose Set As Fixed or Based On Profile.";
                if (x.Type != "Approval" && x.Type != "Intimation") return x.Name + ": choose Approval or Intimation.";
                x.Email = x.Mode == "Fixed" ? (x.Email ?? "").Trim() : null;
                if (x.Mode == "Fixed" && !IsMail(x.Email)) return x.Name + ": enter a valid approver e-mail.";
            }
            var twice = Repeated(s.Designations.Select(x => x.Name));
            if (twice != null) return "The designation “" + twice + "” is added twice.";

            if (!s.Designations.Any(x => x.Type == "Approval")) return "Set at least one designation to Approval.";
            return null;
        }

        // ---------------- storage: one row per corporate and policy in T_M_CORPORATE_RIGHTS (product POLICY)

        public const string ModulePrefix = "APPROVER_BY_POLICY_";

        public static string Module(int policyId) { return ModulePrefix + policyId.ToString(System.Globalization.CultureInfo.InvariantCulture); }

        /// <summary>The policy number of a row this feature wrote, or null for any other row.</summary>
        public static int? PolicyOf(string module)
        {
            int id;
            return module != null && module.StartsWith(ModulePrefix, StringComparison.OrdinalIgnoreCase)
                && int.TryParse(module.Substring(ModulePrefix.Length), System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out id) ? id : (int?)null;
        }

        public static string Write(PolicyApproval s) { return DataStore.Serializer().Serialize(s); }

        public static PolicyApproval Read(string raw, int corporateId, int policyId)
        {
            PolicyApproval s;
            try { s = DataStore.Serializer().Deserialize<PolicyApproval>(raw); }
            catch (Exception ex) when (ex is ArgumentException || ex is InvalidOperationException || ex is FormatException) { return null; }
            if (s == null) return null;
            s.CorporateId = corporateId;
            s.PolicyId = policyId;
            return s;
        }
    }
}
