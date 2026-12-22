#nullable disable
using System;
using System.Collections.Generic;
using System.Linq;
using Employee_Management.Models.EmployeeProfile;
using Rights_And_Polices.Models;

namespace Employee_Management.Validation
{
    /// <summary>
    /// The approvers of Employee Creation are the employee's own approver details, the same as the Approvers screen's "Normal approver"
    /// set-up for an employee: the rows are read as approver details (ApproverRules.SetupOf), checked with the screen's rules
    /// (ApproverRules.NormalizeDetails, the employee may not approve their own trips, e-mail addresses of at most 50 characters) and written
    /// back in the screen's format (ApproverRules.RowsOf: product ALL or product codes, serial numbers, policy codes, one book type).
    /// </summary>
    public static class EmployeeApproverRules
    {
        public const string ErrorKey = "Approvals";

        /// <summary>Checks the approvers of a save and replaces the rows with their stored form. Nothing is checked for a draft.</summary>
        public static void Apply(EmployeeProfileInput m, IDictionary<string, string> e)
        {
            if (m.Approvals == null || m.Approvals.Count == 0) return;
            if (e.Keys.Any(k => k.StartsWith("Approvals", StringComparison.Ordinal))) return;   // the rows themselves are not readable

            // e-mail address <-> a number for the employee (the screen keeps approvers by employee, the table by e-mail address)
            var mails = new List<string>();
            Func<string, int?> byMail = mail =>
            {
                if (string.IsNullOrWhiteSpace(mail) || mail.IndexOf('@') < 0) return null;
                var i = mails.FindIndex(x => string.Equals(x, mail.Trim(), StringComparison.OrdinalIgnoreCase));
                if (i < 0) { mails.Add(mail.Trim()); i = mails.Count - 1; }
                return i + 1;
            };
            Func<int, string> mailOf = id => id >= 1 && id <= mails.Count ? mails[id - 1] : null;

            var rows = ApproverRules.UpgradeRows(m.Approvals.Select(a => new ApproverRules.StoredRow
            {
                Product = a.Product, Approver = a.Approver, BehalfOf = a.BehalfOf, Type = a.Type, Serial = a.Serial, Policies = a.Policies, BookingType = a.BookTypes
            }));
            var s = ApproverRules.SetupOf(rows, byMail);
            if (s.Groups.Count == 0) { if (!m.IsDraft) e[ErrorKey] = "Add at least one approver."; return; }
            if (m.IsDraft) { m.Approvals = Stored(ApproverRules.RowsOf(s, mailOf)); return; }

            var error = ApproverRules.NormalizeDetails(s);
            if (error != null) { e[ErrorKey] = error; return; }

            var people = ApproverRules.People(s).Distinct().Select(mailOf).ToList();
            var self = people.FirstOrDefault(x => x != null && !string.IsNullOrWhiteSpace(m.Email) && string.Equals(x, m.Email.Trim(), StringComparison.OrdinalIgnoreCase));
            if (self != null) { e[ErrorKey] = ((m.FirstName + " " + m.LastName).Trim() is { Length: > 0 } n ? n : self) + " can't approve their own trips."; return; }
            // T_M_APPROVER_DETAILS keeps approvers by e-mail address (at most 50 characters)
            var tooLong = people.FirstOrDefault(x => x != null && x.Length > 50);
            if (tooLong != null) { e[ErrorKey] = tooLong + " has no e-mail address of at most 50 characters, so they can't be saved in the approver details."; return; }

            m.Approvals = Stored(ApproverRules.RowsOf(s, mailOf));
        }

        static List<ApprovalInput> Stored(IEnumerable<ApproverRules.StoredRow> rows) =>
            rows.Select(r => new ApprovalInput
            {
                Product = r.Product, Approver = r.Approver, Type = r.Type, Serial = r.Serial, BehalfOf = r.BehalfOf, Policies = r.Policies, BookTypes = r.BookingType
            }).ToList();
    }
}
