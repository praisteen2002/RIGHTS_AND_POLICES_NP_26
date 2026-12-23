using System.Data;
using Employee_Management.Models.Employees;

namespace Employee_Management.Data
{
    /// <summary>Read side of employee management: directory search and the user's drafts.</summary>
    public interface IEmployeeDirectory
    {
        Task<EmployeePage> SearchAsync(string userId, EmployeeSearch query);
        Task<IReadOnlyList<CorporateOption>> GetCorporatesAsync(string userId);
        Task<IReadOnlyList<DraftSummary>> GetDraftsAsync(string userId);
        /// <summary>Whether <see cref="ExportAsync"/> can read from this store.</summary>
        bool SupportsExport { get; }
        /// <summary>Every employee matching the filters (paging ignored), handed to <paramref name="sink"/> as they are read.</summary>
        Task ExportAsync(string userId, EmployeeSearch query, IEmployeeExportSink sink, CancellationToken ct);
    }

    public static class EmployeeFormat
    {
        /// <summary>"arjun.mehta@contoso.com" → "ar•••@contoso.com". Enough to recognise a person without disclosing the address.</summary>
        public static string MaskEmail(string? email)
        {
            if (string.IsNullOrEmpty(email)) return "";
            var at = email.IndexOf('@');
            if (at <= 0) return "•••";
            return email[..Math.Min(2, at)] + "•••" + email[at..];
        }

        public static string DraftLabel(string? first, string? last)
        {
            var n = $"{first} {last}".Trim();
            return n.Length == 0 ? "Untitled profile" : n;
        }
    }

    // SqlEmployeeDirectory (EP_* procedures) is not part of the Rights & Policies app: the directory comes from the CBT service (CbtEmployeeRepository).
}
