#nullable enable
namespace Employee_Management.Models.UserRoles
{
    /// <summary>A screen a role can switch On. Id is what T_M_EMP_ROLE_SCREEN.ERS_SCREEN_ID stores.</summary>
    public sealed record EmpScreen(string Id, string Name);

    /// <summary>
    /// The screens Employee Role Access offers, in display order. This list is the master: there is no screen table.
    /// A new screen needs a code release anyway; add it here AND to the CK_ERS_SCREEN check on T_M_EMP_ROLE_SCREEN
    /// (Sql/Employee-Role-Access-Tables.sql), or the database refuses to save it.
    /// Never reuse or rename an Id: saved roles point at it.
    /// </summary>
    public static class UserRoleScreens
    {
        public static readonly IReadOnlyList<ScreenModule> Modules =
        [
            new("EMP_MGMT", "Employee Management",
            [
                new(null,
                [
                    new("EMP_CREATE", "Employee Creation"),
                    new("EMP_VIEW", "View Employee Details"),
                    new("EMP_UPDATE_TRANSFER", "Update And Transfer"),
                    new("EMP_BULK_UPLOAD", "Employee Bulk Upload"),
                ]),
            ]),
            new("CORP_MGMT", "Corporate Management",
            [
                new(null,
                [
                    new("CORP_RIGHTS_POLICIES", "Rights and Policies"),
                    new("CORP_HIERARCHY", "Hierarchy Creation"),
                    new("CORP_ATTRIBUTE", "Attribute Creation"),
                ]),
            ]),
        ];

        /// <summary>Every screen Id, for checking what the page posts.</summary>
        public static readonly IReadOnlySet<string> Ids =
            Modules.SelectMany(m => m.Sections).SelectMany(s => s.Screens).Select(s => s.Id).ToHashSet(StringComparer.Ordinal);
    }

    /// <summary>A module card on the page: its screens, some under section headings.</summary>
    public sealed record ScreenModule(string Id, string Name, IReadOnlyList<ScreenSection> Sections)
    {
        public int ScreenCount => Sections.Sum(s => s.Screens.Count);
    }
    /// <summary>Name null = screens directly under the module.</summary>
    public sealed record ScreenSection(string? Name, IReadOnlyList<EmpScreen> Screens);

    public sealed record UserRoleSummary(string Id, string Name, bool IsActive, string? Remarks, int Screens, int Employees,
        string? ChangedBy, DateTime ChangedAt, string Version);

    public sealed record UserRoleDetail(string Id, string Name, bool IsActive, string? Remarks, string Version, IReadOnlyDictionary<string, char> Rights);

    /// <summary>Posted by ura.js: one right per screen switched On, Access always F.</summary>
    public sealed class UserRoleInput
    {
        public string? Id { get; set; }
        public string? Name { get; set; }
        public bool IsActive { get; set; } = true;
        public string? Remarks { get; set; }
        public string? Version { get; set; }
        public List<UserRoleRight> Rights { get; set; } = [];
    }
    public sealed class UserRoleRight
    {
        public string? Screen { get; set; }
        public string? Access { get; set; }
    }

    public enum UserRoleOutcome { Ok = 0, NotFound = 1, Conflict = 2, NameTaken = 3, UnknownScreen = 4, InUse = 6 }
    public sealed record UserRoleResult(UserRoleOutcome Outcome, string? Id = null, int InUse = 0);

    public sealed class UserRoleIndexViewModel
    {
        public required IReadOnlyList<UserRoleSummary> Roles { get; init; }
        public required IReadOnlyList<ScreenModule> Modules { get; init; }
        public string? Q { get; init; }
        public string? Status { get; init; }
        public int Total { get; init; }
        public bool HasFilters => !string.IsNullOrEmpty(Q) || !string.IsNullOrEmpty(Status);
    }
}
