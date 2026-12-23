#nullable disable
using System.Collections.Concurrent;
using Employee_Management.Models.EmployeeProfile;
using Employee_Management.Models.Employees;
using Microsoft.Extensions.Caching.Memory;
using Rights_And_Polices.Models;

namespace Employee_Management.Data
{
    /// <summary>
    /// OtaCorporateCatalog of Employee_Management, read through the CBT service (api/user/employee-profile/manage, filter.kind
    /// CORPORATES / LEVELS), which runs the same P_FETCH_EMP_CORPORATES / P_FETCH_EMP_CORPORATE_LEVELS procedures
    /// (Database/EmployeeManagement/Corporate-Hierarchy-Procs.sql). Tenant and user are the signed-in user's own (CBT token).
    /// </summary>
    public sealed class CbtCorporateCatalog(IMemoryCache cache) : ICorporateCatalog
    {
        readonly ConcurrentDictionary<string, string> _names = new(StringComparer.OrdinalIgnoreCase);

        /// <summary>The user id is the CBT sign-in's own (USR_ID); the service scopes by it.</summary>
        public string DbUser(string userId) => userId;
        public string TenantId => AppConfig.TenantCode;

        public async Task<IReadOnlyList<CorporateOption>> ListAsync(string userId)
        {
            // short per-user cache: the list is read on every access check
            var key = "ota|corps|" + TenantId + "|" + userId;
            if (cache.TryGetValue(key, out IReadOnlyList<CorporateOption> hit)) return hit;
            var list = (await CbtProcedureResult.FetchAsync("CORPORATES", new { top = 500 })).Set(0)
                .Select(r => new CorporateOption(r.Str(1), r.Str(2))).ToList();
            foreach (var c in list) _names[c.Id] = c.Name;
            cache.Set(key, (IReadOnlyList<CorporateOption>)list, TimeSpan.FromMinutes(2));
            return list;
        }

        public async Task<IList<LookupItem>> SearchAsync(string userId, string term, int top) =>
            (await CbtProcedureResult.FetchAsync("CORPORATES", new { q = term, top })).Set(0)
                .Select(r => { var id = r.Str(1); return new LookupItem { value = id, label = r.Str(2), sub = id }; }).ToList();

        public async Task<IList<AttributeField>> HierarchyAsync(string userId, string corporateId)
        {
            // flat rows (one per value, ordered by level then value) grouped into one field per level master
            var rows = (await CbtProcedureResult.FetchAsync("LEVELS", new { clientId = corporateId })).Set(0).Select(r => new
            {
                MasterId = r.Str(1), Name = r.Str(2), Order = r.Int(3),
                ValueId = r.Str(5), ValueCode = r.Str(7), ValueName = r.Str(8)
            }).ToList();
            return rows.GroupBy(x => x.MasterId)
                .OrderBy(g => g.First().Order).ThenBy(g => g.Key, StringComparer.Ordinal)
                .Select(g => new AttributeField
                {
                    key = g.Key,                         // HIR_ID
                    label = g.First().Name,              // HIR_NAME
                    required = true,                     // a corporate with a hierarchy needs every level filled (drafts excepted)
                    maxLength = 15,                      // LVL_CODE is VARCHAR(15)
                    options = g.Select(v => new LookupItem { value = v.ValueCode, label = v.ValueName, sub = v.ValueCode }).ToList()   // text LVL_NAME, value LVL_CODE
                }).ToList();
        }

        public string CachedName(string corporateId) => corporateId != null && _names.TryGetValue(corporateId, out var n) ? n : null;
    }
}
