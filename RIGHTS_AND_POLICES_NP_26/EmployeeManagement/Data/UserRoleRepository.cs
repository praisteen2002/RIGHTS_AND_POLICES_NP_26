#nullable enable
using Employee_Management.Models.UserRoles;

namespace Employee_Management.Data
{
    /// <summary>Employee Role Access: roles (T_M_EMP_ROLE) and the screens they open (T_M_EMP_ROLE_SCREEN). Sql/Employee-Role-Access-Procs.sql.
    /// The screen list itself is in code: UserRoleScreens.</summary>
    public interface IUserRoleRepository
    {
        Task<IReadOnlyList<UserRoleSummary>> ListAsync(string? term = null, bool? active = null);
        Task<UserRoleDetail?> GetAsync(string roleId);
        Task<UserRoleResult> SaveAsync(string by, UserRoleInput input);
        Task<UserRoleResult> DeleteAsync(string by, string roleId, byte[]? version);
    }

    /// <summary>
    /// SqlUserRoleRepository of Employee_Management, with every call sent to the CBT service instead (api/user/employee-roles/manage,
    /// CorporatePoliciesController), which runs the same P_EMP_ROLE_* procedures. The tenant and the user ("by") are the CBT token's own.
    /// </summary>
    public sealed class CbtUserRoleRepository : IUserRoleRepository
    {
        /// <summary>P_EMP_ROLE_LIST: ERO_ID, ERO_NAME, ERO_IS_ACTIVE, ERO_REMARKS, Screens, Employees, ChangedBy, ChangedAt, ERO_VERSION.</summary>
        public async Task<IReadOnlyList<UserRoleSummary>> ListAsync(string? term = null, bool? active = null)
        {
            var res = await CbtProcedureResult.RolesAsync("FETCH", filter: new { term, status = active switch { true => "Y", false => "N", _ => null } });
            return res.Set(0).Select(r => new UserRoleSummary(
                r.Str(0), r.Str(1), r.Str(2) == "Y", r.Str(3), r.Int(4), r.Int(5), r.Str(6), r.Date(7) ?? DateTime.MinValue, r.Str(8) ?? "")).ToList();
        }

        /// <summary>P_EMP_ROLE_GET: the role, then its screens; null when it does not exist (any more).</summary>
        public async Task<UserRoleDetail?> GetAsync(string roleId)
        {
            var res = await CbtProcedureResult.RolesAsync("FETCH", filter: new { }, id: roleId);
            var r = res.Set(0).FirstOrDefault();
            if (r == null) return null;
            var rights = new Dictionary<string, char>(StringComparer.Ordinal);
            foreach (var x in res.Set(1))
            {
                // a returned screen is On; databases that still have ERS_ACCESS also send F or V
                var screen = x.Str(0); var access = x.Str(1);
                if (!string.IsNullOrEmpty(screen)) rights[screen] = string.IsNullOrEmpty(access) ? 'F' : access[0];
            }
            return new UserRoleDetail(r.Str(0), r.Str(1), r.Str(2) == "Y", r.Str(3), r.Str(4) ?? "", rights);
        }

        /// <summary>P_EMP_ROLE_SAVE: Result 0 saved, 1 not found, 2 changed by someone else, 3 name taken, 4 unknown screen; NewRoleId.</summary>
        public async Task<UserRoleResult> SaveAsync(string by, UserRoleInput input)
        {
            var data = new
            {
                name = input.Name, isActive = input.IsActive, remarks = input.Remarks,
                rights = input.Rights.Select(x => new { screen = x.Screen, access = x.Access }).ToList()
            };
            var res = await CbtProcedureResult.RolesAsync(input.Id == null ? "INSERT" : "UPDATE", data, id: input.Id,
                version: string.IsNullOrEmpty(input.Version) ? null : input.Version);
            return new UserRoleResult((UserRoleOutcome)(res.OutputInt("Result") ?? (int)UserRoleOutcome.UnknownScreen), res.OutputStr("NewRoleId"));
        }

        /// <summary>P_EMP_ROLE_DELETE (soft): Result 0 deleted, 1 not found, 2 changed by someone else, 6 still given to employees (InUse).</summary>
        public async Task<UserRoleResult> DeleteAsync(string by, string roleId, byte[]? version)
        {
            var res = await CbtProcedureResult.RolesAsync("DELETE", id: roleId, version: version == null ? null : Convert.ToBase64String(version));
            return new UserRoleResult((UserRoleOutcome)(res.OutputInt("Result") ?? (int)UserRoleOutcome.NotFound), roleId, res.OutputInt("InUse") ?? 0);
        }
    }
}
