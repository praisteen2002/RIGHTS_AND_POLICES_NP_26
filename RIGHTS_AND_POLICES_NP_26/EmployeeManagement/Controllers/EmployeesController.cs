using Employee_Management.Data;
using Employee_Management.Infrastructure;
using Employee_Management.Models.Employees;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Rights_And_Polices.Models;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// Employee directory: server-side search, filters (booking type, status, with hierarchy) and paging, scoped to the
    /// corporates the user may manage; status change and Excel export.
    /// Works as plain GET links/forms; employees.js upgrades it to in-place updates (same URLs, partial HTML).
    /// </summary>
    [Authorize(Policy = EpPolicies.EmployeeAdmin)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public class EmployeesController(IEmployeeDirectory directory, IEmployeeProfileRepository profiles, ILogger<EmployeesController> log) : Controller
    {
        public const string FlashKey = "EP_Message";
        /// <summary>ViewData flag for _Results: no corporate chosen yet, so no employees were read.</summary>
        public const string NeedCorporateKey = "EP_NeedCorporate";
        const string XlsxType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
        // at most two exports read at once, whoever asks: a 7-lakh-row export must not starve the list
        static readonly SemaphoreSlim ExportSlots = new(2, 2);
        bool IsAjax => Request.Headers.XRequestedWith == "XMLHttpRequest";

        EmployeeSearch Query(CurrentUser me, string? q, string? corp, string? book, string? status, bool hier, int page) =>
            EmployeeSearch.Create(q, string.IsNullOrEmpty(me.LockedCorporate) ? corp : me.LockedCorporate, page, book, status, hier);

        [HttpGet, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Index(string? q, string? corp, string? book, string? status, bool hier = false, int page = 1)
        {
            var me = CurrentUser.From(User);
            var locked = !string.IsNullOrEmpty(me.LockedCorporate);
            var query = Query(me, q, corp, book, status, hier, page);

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
                return new EmployeePage(exact, exact.Count, query, HierarchyColumns: found.HierarchyColumns);
            }

            if (IsAjax) return PartialView("_Results", await Search());

            // independent reads run concurrently (each uses its own pooled connection)
            var results = Search();
            var corporates = locked ? Task.FromResult<IReadOnlyList<CorporateOption>>([]) : directory.GetCorporatesAsync(me.Id);
            var drafts = directory.GetDraftsAsync(me.Id);
            await Task.WhenAll(results, corporates, drafts);
            return View(new DirectoryViewModel { Results = results.Result, Corporates = corporates.Result, Drafts = drafts.Result, CorporateLocked = locked });
        }

        /// <summary>Active, Inactive or Blocked. Same scope rules as Edit: the procedure checks the corporate again. Returns to the same list (filters and page kept).</summary>
        [HttpPost]
        public async Task<IActionResult> Status(long id, string? status, string? returnUrl)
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
            return Back(returnUrl);
        }

        /// <summary>Soft delete (P_EMP_V1_DELETE flags the row; it is not removed). Same scope rules as Edit: the procedure checks the corporate again.</summary>
        [HttpPost]
        public async Task<IActionResult> Delete(long id, string? returnUrl)
        {
            var me = CurrentUser.From(User);
            if (!profiles.SupportsDelete || id <= 0) return BadRequest();
            try
            {
                var saved = await profiles.GetEmployeeAsync(id, me.Id);
                var allowed = saved != null && (string.IsNullOrEmpty(me.LockedCorporate) || saved.Profile.CorporateId == me.LockedCorporate);
                if (allowed && saved != null && await profiles.DeleteEmployeeAsync(id, me.Id))
                {
                    log.LogInformation("Employee {EmployeeId} deleted by {UserId}", id, me.Id);    // no personal data in logs
                    TempData[FlashKey] = $"Deleted {saved.Profile.FirstName} {saved.Profile.LastName}.";
                }
                else TempData[FlashKey] = "This employee no longer exists, or you do not have access to it.";
            }
            catch (ServiceException ex)
            {
                log.LogWarning("Delete of employee {EmployeeId} by {UserId} refused by the CBT service: {Status}", id, me.Id, ex.Status);
                TempData[FlashKey] = "The employee could not be deleted: " + ex.Message;
            }
            return Back(returnUrl);
        }

        /// <summary>
        /// Every employee matching the filters as .xlsx, for one corporate. Read from the CBT service in batches and written row by row
        /// into a temporary file (deleted when the download ends), so memory stays flat even for 7+ lakh employees.
        /// </summary>
        [HttpGet, EnableRateLimiting(EpPolicies.RateLimitExports)]
        public async Task<IActionResult> Export(string? q, string? corp, string? book, string? status, bool hier = false, CancellationToken ct = default)
        {
            var me = CurrentUser.From(User);
            var query = Query(me, q, corp, book, status, hier, 1);
            if (query.CorporateId == null)
            {
                TempData[FlashKey] = "Choose a corporate to export its employees.";
                return RedirectToAction(nameof(Index), query.Route());
            }
            if (!await profiles.CanManageCorporateAsync(me.Id, query.CorporateId))
                return StatusCode(StatusCodes.Status403Forbidden);
            if (!directory.SupportsExport)
            {
                TempData[FlashKey] = "Export to Excel is not available with this employee store.";
                return RedirectToAction(nameof(Index), query.Route());
            }
            if (!await ExportSlots.WaitAsync(0, ct))
            {
                TempData[FlashKey] = "Other Excel exports are running right now. Try again in a minute.";
                return RedirectToAction(nameof(Index), query.Route());
            }

            var file = new FileStream(Path.Combine(Path.GetTempPath(), $"ep-export-{Guid.NewGuid():N}.xlsx"), FileMode.CreateNew,
                FileAccess.ReadWrite, FileShare.None, 1 << 16, FileOptions.DeleteOnClose);
            try
            {
                using (var xlsx = new EmployeeXlsxExport(file))
                {
                    await directory.ExportAsync(me.Id, query, xlsx, ct);
                    xlsx.Finish();
                    log.LogInformation("Employee export by {UserId}: {Rows} rows, corporate {Corporate}, hierarchy {Hierarchy}, stopped at Excel limit {Truncated}",
                        me.Id, xlsx.Rows, query.CorporateId, query.Hierarchy, xlsx.Truncated);
                }
                file.Position = 0;
                return File(file, XlsxType, $"Employees-{query.CorporateId}-{DateTime.Now:yyyyMMdd-HHmm}.xlsx");   // disposes (deletes) the file when sent
            }
            catch (ServiceException ex)
            {
                // the CBT service refused or does not know kind EXPORT yet: say so on the list instead of an error page
                await file.DisposeAsync();
                log.LogWarning("Employee export by {UserId} failed at the CBT service: {Status} {Message}", me.Id, ex.Status, ex.Message);
                TempData[FlashKey] = "The Excel export could not be read from the CBT service. " + ex.Message;
                return RedirectToAction(nameof(Index), query.Route());
            }
            catch
            {
                await file.DisposeAsync();
                throw;
            }
            finally { ExportSlots.Release(); }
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

        /// <summary>Back to the list the action came from (filters and page kept); only a local list URL is followed.</summary>
        IActionResult Back(string? returnUrl) =>
            !string.IsNullOrEmpty(returnUrl) && Url.IsLocalUrl(returnUrl) && returnUrl.StartsWith(Url.Action(nameof(Index))!, StringComparison.OrdinalIgnoreCase)
                ? LocalRedirect(returnUrl) : RedirectToAction(nameof(Index));
    }
}
