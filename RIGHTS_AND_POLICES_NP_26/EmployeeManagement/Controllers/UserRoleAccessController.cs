#nullable enable
using Employee_Management.Data;
using Employee_Management.Infrastructure;
using Employee_Management.Models.UserRoles;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// Employee Management > Employee Role Access: roles and the screens each one opens (each screen On or Off).
    /// A travel co-ordinator is given one role on the employee profile ("Assign role").
    /// Same rules as the other screens: role policy, anti-forgery on every POST (global filter), no caching.
    /// Reads and saves through the CBT service (api/user/employee-roles/manage, the P_EMP_ROLE_* procedures): CbtUserRoleRepository.
    /// </summary>
    [Authorize(Policy = EpPolicies.EmployeeAdmin)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public class UserRoleAccessController(ILogger<UserRoleAccessController> log, IUserRoleRepository repo) : Controller
    {
        public const int MaxName = 100, MaxRemarks = 500;
        const string Gone = "This role no longer exists. The list is refreshed.";
        CurrentUser Me => CurrentUser.From(User);

        [HttpGet, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Index(string? q, string? status)
        {
            q = string.IsNullOrWhiteSpace(q) ? null : q.Trim();
            if (q?.Length > MaxName) q = q[..MaxName];
            bool? active = status switch { "active" => true, "inactive" => false, _ => null };
            var roles = await repo.ListAsync(q, active);
            return View(new UserRoleIndexViewModel { Roles = roles, Modules = UserRoleScreens.Modules, Q = q, Status = active == null ? null : status, Total = roles.Count });
        }

        /// <summary>One role with its screen rights, for Edit.</summary>
        [HttpGet, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Role(string? id)
        {
            var r = IsRoleId(id) ? await repo.GetAsync(id!) : null;
            if (r == null) return Fail(StatusCodes.Status404NotFound, Gone);
            return Json(new { ok = true, id = r.Id, name = r.Name, active = r.IsActive, remarks = r.Remarks, version = r.Version,
                rights = r.Rights.Select(x => new { screen = x.Key, access = x.Value.ToString() }) });
        }

        /// <summary>Create (no id) or update, as JSON from ura.js. Every rule is checked again here and in the procedure.</summary>
        [HttpPost, RequestSizeLimit(200_000)]
        public async Task<IActionResult> Save([FromBody] UserRoleInput? input)
        {
            if (input == null) return Fail(StatusCodes.Status400BadRequest, "The role could not be read. Reload the page and try again.");
            var errors = new Dictionary<string, string>(StringComparer.Ordinal);
            input.Name = input.Name?.Trim();
            input.Remarks = string.IsNullOrWhiteSpace(input.Remarks) ? null : input.Remarks.Trim();
            if (string.IsNullOrEmpty(input.Name)) errors["Name"] = "Enter the role name.";
            else if (input.Name.Length > MaxName) errors["Name"] = $"Role name can be at most {MaxName} characters.";
            else if (input.Name.Any(char.IsControl)) errors["Name"] = "Role name cannot contain line breaks or tabs.";
            if (input.Remarks?.Length > MaxRemarks) errors["Remarks"] = $"Remarks can be at most {MaxRemarks} characters.";
            if (input.Id != null && !IsRoleId(input.Id)) return Fail(StatusCodes.Status400BadRequest, "Reload the page and try again.");
            if (!string.IsNullOrEmpty(input.Version) && !IsVersion(input.Version)) return Fail(StatusCodes.Status400BadRequest, "Reload the page and try again.");

            var known = UserRoleScreens.Ids;
            var rights = input.Rights ?? [];
            if (rights.Count > known.Count || rights.Any(r => r == null || r.Screen == null || !known.Contains(r.Screen) || r.Access != "F")
                || rights.Select(r => r.Screen).Distinct().Count() != rights.Count)
                return Fail(StatusCodes.Status400BadRequest, "The screen list changed after you opened this page. Reload the page and try again.");
            if (errors.Count > 0) return Json(new { ok = false, message = errors.Values.First(), errors });

            UserRoleResult result;
            try { result = await repo.SaveAsync(Me.Id, input); }
            catch (Rights_And_Polices.Models.ServiceException ex) when (ex.Status == 400)
            {
                // the CBT service refused the role (its own checks): the reason, for the user
                return Fail(StatusCodes.Status400BadRequest, ex.Fields.Count > 0 ? string.Join(" ", ex.Fields.Values.Distinct()) : ex.Message);
            }
            switch (result.Outcome)
            {
                case UserRoleOutcome.Ok:
                    log.LogInformation("Role {RoleId} {Action} by {UserId} ({Screens} screens)", result.Id, input.Id == null ? "created" : "updated", Me.Id, rights.Count);
                    TempData[EmployeesController.FlashKey] = $"Role {input.Name} {(input.Id == null ? "created" : "updated")}: {rights.Count} {(rights.Count == 1 ? "screen" : "screens")}.";
                    return Json(new { ok = true, id = result.Id, redirectUrl = Url.Action(nameof(Index)) });
                case UserRoleOutcome.NameTaken:
                    return Json(new { ok = false, message = "Another role already has this name.", errors = new { Name = "Another role already has this name." } });
                case UserRoleOutcome.Conflict:
                    return Fail(StatusCodes.Status409Conflict, "Someone else changed this role after you opened it. Close it and open it again to see the latest version.");
                case UserRoleOutcome.NotFound:
                    return Fail(StatusCodes.Status404NotFound, Gone);
                default:
                    return Fail(StatusCodes.Status400BadRequest, "The screen list changed after you opened this page. Reload the page and try again.");
            }
        }

        /// <summary>Soft delete (plain form post). Refused while an employee has the role.</summary>
        [HttpPost]
        public async Task<IActionResult> Delete(string? id, string? version)
        {
            if (!IsRoleId(id) || !IsVersion(version)) return BadRequest();
            var role = await repo.GetAsync(id!);
            var result = role == null ? new UserRoleResult(UserRoleOutcome.NotFound) : await repo.DeleteAsync(Me.Id, id!, Convert.FromBase64String(version!));
            if (result.Outcome == UserRoleOutcome.Ok) log.LogInformation("Role {RoleId} deleted by {UserId}", id, Me.Id);
            TempData[EmployeesController.FlashKey] = result.Outcome switch
            {
                UserRoleOutcome.Ok => $"Role {role!.Name} deleted.",
                UserRoleOutcome.InUse => $"Role {role!.Name} is given to {result.InUse} {(result.InUse == 1 ? "employee" : "employees")}. Give them another role first, then delete it.",
                UserRoleOutcome.Conflict => "This role was changed by someone else just now. The list is refreshed; please try again.",
                _ => Gone
            };
            return RedirectToAction(nameof(Index));
        }

        /// <summary>AA04ER000001: tenant (4), "ER", digits.</summary>
        static bool IsRoleId(string? id) => id is { Length: >= 7 and <= 15 } && id.All(char.IsAsciiLetterOrDigit);
        static bool IsVersion(string? v) => v is { Length: 12 } && Convert.TryFromBase64String(v, new byte[8], out var n) && n == 8;

        IActionResult Fail(int status, string message)
        {
            Response.StatusCode = status;
            return Json(new { ok = false, message });
        }
    }
}
