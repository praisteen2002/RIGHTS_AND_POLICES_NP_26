#nullable disable
using System.Collections.Concurrent;
using System.Data;
using Employee_Management.Models.EmployeeProfile;
using Employee_Management.Models.Employees;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace Employee_Management.Data
{
    /// <summary>
    /// Where corporates and their hierarchy come from. When ConnectionStrings:OtaDb is set this is the
    /// OTA database (T_M_CLIENT, T_M_HIERARCHY_MASTER, T_M_LEVEL, T_M_LEVEL_MAPPING through the P_FETCH_EMP_* procedures);
    /// otherwise the in-memory repository keeps its demo corporates.
    /// </summary>
    public interface ICorporateCatalog
    {
        /// <summary>Every corporate the user may manage, by name.</summary>
        Task<IReadOnlyList<CorporateOption>> ListAsync(string userId);
        /// <summary>Corporates matching a search term (name contains / code starts with).</summary>
        Task<IList<LookupItem>> SearchAsync(string userId, string term, int top);
        /// <summary>The corporate's mapped hierarchies, one field per level master, values as options, in display order.</summary>
        Task<IList<AttributeField>> HierarchyAsync(string userId, string corporateId);
        /// <summary>Name of a corporate already seen by <see cref="ListAsync"/>; null when not cached (display only).</summary>
        string CachedName(string corporateId);
        /// <summary>Tenant code (CHAR(4)) every OTA procedure is called with.</summary>
        string TenantId { get; }
        /// <summary>The app user id as the OTA database knows it (scope of F_USER_VISIBLE_CLIENTS).</summary>
        string DbUser(string userId);
    }

    /// <summary>Settings from appsettings → "Ota".</summary>
    public sealed class OtaOptions
    {
        /// <summary>Tenant code (CHAR(4), e.g. AA04). TODO: take it from the signed-in user's claims once the real login exists.</summary>
        public string TenantId { get; set; }
        /// <summary>Development only: the OTA user id (URO_USER_ID) used for the dev sign-in, whose id ("dev.admin") is not an OTA user.</summary>
        public string DevUserId { get; set; }
    }

    // OtaCorporateCatalog (P_FETCH_EMP_* on ConnectionStrings:OtaDb) is replaced by CbtCorporateCatalog: the same procedures, run by the CBT service.
}
