using Employee_Management.Data;
using Employee_Management.Infrastructure;
using Employee_Management.Models.Employees;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// Employee directory: server-side search and paging, scoped to the corporates the user may manage.
    /// Works as plain GET links/forms; employees.js upgrades it to in-place updates (same URLs, partial HTML).
    /// </summary>
    [Authorize(Policy = EpPolicies.EmployeeAdmin)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public class EmployeesController(IEmployeeDirectory directory, IEmployeeProfileRepository profiles, ILogger<EmployeesController> log) : Controller
    {
        public const string FlashKey = "EP_Message";
        /// <summary>ViewData flag for _Results: no corporate chosen yet, so no employees were read.</summary>
        public const string NeedCorporateKey = "EP_NeedCorporate";
        bool IsAjax => Request.Headers.XRequestedWith == "XMLHttpRequest";

        [HttpGet, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Index(string? q, string? corp, int page = 1)
        {
            var me = CurrentUser.From(User);
            var locked = !string.IsNullOrEmpty(me.LockedCorporate);
            var query = EmployeeSearch.Create(q, locked ? me.LockedCorporate : corp, page);

            // The SQL procedures enforce scope themselves; this check also gives a clear 403 for a tampered filter.
            if (query.CorporateId != null && !await profiles.CanManageCorporateAsync(me.Id, query.CorporateId))
                return StatusCode(StatusCodes.Status403Forbidden);

            // Employees are listed for one corporate only (a locked login always has one). Without a corporate only a full email is searched:
            // that one employee, in any corporate this user may see (the procedure applies the user's scope).
            var byEmail = query.CorporateId == null && query.IsFullEmail;
            var needCorporate = query.CorporateId == null && !byEmail;
            ViewData[NeedCorporateKey] = needCorporate;
            async Task<EmployeePage> Search()
            {
                if (needCorporate) return new EmployeePage(Array.Empty<EmployeeSummary>(), 0, query);
                var found = await directory.SearchAsync(me.Id, query);
                if (!byEmail) return found;
                var exact = found.Items.Where(e => string.Equals(e.Email, query.Term, StringComparison.OrdinalIgnoreCase)).ToList();   // the search itself is "starts with"
                return new EmployeePage(exact, exact.Count, query);
            }

            if (IsAjax) return PartialView("_Results", await Search());

            // independent reads run concurrently (each uses its own pooled connection)
            var results = Search();
            var corporates = locked ? Task.FromResult<IReadOnlyList<CorporateOption>>([]) : directory.GetCorporatesAsync(me.Id);
            var drafts = directory.GetDraftsAsync(me.Id);
            await Task.WhenAll(results, corporates, drafts);
            return View(new DirectoryViewModel { Results = results.Result, Corporates = corporates.Result, Drafts = drafts.Result, CorporateLocked = locked });
        }

        /// <summary>Active, Inactive or Blocked. Same scope rules as Edit: the procedure checks the corporate again. Returns to the same list.</summary>
        [HttpPost]
        public async Task<IActionResult> Status(long id, string? status, string? q, string? corp, int page = 1)
        {
            var me = CurrentUser.From(User);
            if (id <= 0 || status is not ("ACTIVE" or "INACTIVE" or "BLOCKED")) return BadRequest();
            var saved = await profiles.GetEmployeeAsync(id, me.Id);
            var allowed = saved != null && (string.IsNullOrEmpty(me.LockedCorporate) || saved.Profile.CorporateId == me.LockedCorporate);
            if (allowed && saved != null && await profiles.SetStatusAsync(id, status, me.Id))
            {
                log.LogInformation("Employee {EmployeeId} set to {Status} by {UserId}", id, status, me.Id);    // no personal data in logs
                TempData[FlashKey] = $"{saved.Profile.FirstName} {saved.Profile.LastName} is now {status.ToLowerInvariant()}.";
            }
            else TempData[FlashKey] = "This employee no longer exists, or you do not have access to it.";
            return RedirectToAction(nameof(Index), new { q, corp, page = page > 1 ? page : (int?)null });
        }

        [HttpPost]
        public async Task<IActionResult> DiscardDraft(Guid id)
        {
            var me = CurrentUser.From(User);
            await profiles.DeleteDraftAsync(id, me.Id);      // owner-only in the procedure: another user's id deletes nothing
            log.LogInformation("Draft {DraftId} discarded by {UserId}", id, me.Id);
            TempData[FlashKey] = "Draft discarded.";
            return RedirectToAction(nameof(Index));
        }
    }
}
