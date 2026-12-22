#nullable disable
using System.Data;
using System.Text;
using System.Text.Json;
using Employee_Management.Models.EmployeeProfile;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Mvc.Rendering;

namespace Employee_Management.Data
{
    public interface IEmployeeProfileRepository
    {
        Task<bool> CanManageCorporateAsync(string userId, string corporateId);
        Task<string> GetCorporateNameAsync(string userId, string corporateId);
        /// <param name="excludeEmployeeId">Edit mode: the employee's own row does not count as a duplicate.</param>
        Task<bool> IsEmailAvailableAsync(string email, long? excludeEmployeeId = null);
        Task<bool> IsEmployeeCodeAvailableAsync(string corporateId, string code);
        /// <summary>Null when no employee has this email. Details are filled only if <paramref name="userId"/> may manage the employee's corporate.</summary>
        Task<EmployeeEmailMatch> FindEmployeeByEmailAsync(string email, string userId);
        /// <summary>Full profile for editing; null unless the employee exists and <paramref name="userId"/> may manage its corporate.</summary>
        Task<SavedEmployeeProfile> GetEmployeeAsync(long employeeId, string userId);
        /// <summary>Updates m.EmployeeId. CorporateId and EmployeeCode are never changed.</summary>
        Task<UpdateEmployeeResult> UpdateEmployeeAsync(EmployeeProfileInput m, string userId, IDictionary<string, string> documentPaths);
        Task<IList<LookupItem>> LookupAsync(string userId, string type, string term);
        Task<IList<AttributeField>> GetCorporateAttributesAsync(string userId, string corporateId);
        Task<IList<SelectListItem>> GetLanguagesAsync();
        Task<IList<CheckItem>> GetCheckListAsync(string name, string userId, string corporateId);
        /// <summary>Corporates a travel co-ordinator or an API user can be given, each with its group. Stores without groups
        /// fall back to the plain corporate list, every corporate "without a group".</summary>
        async Task<IList<CoordinatorScopeRow>> GetCoordinatorScopeAsync(string userId) =>
            (await GetCheckListAsync("assignCorporate", userId, null))
                .Select(c => new CoordinatorScopeRow(null, null, c.Value, c.Text)).ToList();
        Task<IList<string>> GetApprovalProductsAsync(string corporateId);
        Task<CreateEmployeeResult> CreateEmployeeAsync(EmployeeProfileInput m, string userId, IDictionary<string, string> documentPaths);
        Task<Guid> SaveDraftAsync(Guid? draftId, string userId, EmployeeProfileInput m);
        Task<EmployeeProfileInput> GetDraftAsync(Guid draftId, string userId);
        Task DeleteDraftAsync(Guid draftId, string userId);
        Task<string> GetDocumentPathAsync(long documentId, string kind, string userId);

        /// <summary>True when the store can delete employees (the OTA tables; the EP_* procedures have no delete).</summary>
        bool SupportsDelete => false;
        /// <summary>Soft delete. False when the employee is not found, not in this user's scope, or the store cannot delete.</summary>
        Task<bool> DeleteEmployeeAsync(long employeeId, string userId) => Task.FromResult(false);
        /// <summary>ACTIVE, INACTIVE or BLOCKED. False when the employee is not found or not in this user's scope.</summary>
        Task<bool> SetStatusAsync(long employeeId, string status, string userId) => Task.FromResult(false);
        /// <summary>Rules of the store itself (column sizes, sections it cannot keep), checked with the form rules before saving.</summary>
        void CheckStorageRules(EmployeeProfileInput m, IDictionary<string, string> errors) { }
    }

    /// <summary>Encryption shared by both repositories: drafts are bound to the user.</summary>
    public sealed class EpProtection(IDataProtectionProvider dp)
    {
        public byte[] ProtectDraft(string userId, EmployeeProfileInput m) =>
            dp.CreateProtector("EP.Draft.v1", userId).Protect(JsonSerializer.SerializeToUtf8Bytes(m));
        public EmployeeProfileInput UnprotectDraft(string userId, byte[] payload)
        {
            try { return JsonSerializer.Deserialize<EmployeeProfileInput>(dp.CreateProtector("EP.Draft.v1", userId).Unprotect(payload)); }
            catch (System.Security.Cryptography.CryptographicException) { return null; }   // other user's draft or rotated keys
        }
    }

    // SqlEmployeeProfileRepository (EP_* procedures, ConnectionStrings:ProfileDb) is not part of the Rights & Policies app:
    // employees are read and written through the CBT service (CbtEmployeeRepository).
}
