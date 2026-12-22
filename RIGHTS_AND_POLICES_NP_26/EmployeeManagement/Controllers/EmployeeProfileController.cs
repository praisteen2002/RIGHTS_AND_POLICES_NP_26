#nullable disable
using Employee_Management.Data;
using Employee_Management.Infrastructure;
using Employee_Management.Models.EmployeeProfile;
using Employee_Management.Validation;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// Employee Profile Studio — create and edit employee profiles (one form: Create mode and Edit mode).
    /// Every action: role policy, corporate-scope check, anti-forgery on every POST (global filter),
    /// and no caching of responses that contain personal data.
    /// </summary>
    [Authorize(Policy = EpPolicies.EmployeeAdmin)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public class EmployeeProfileController(
        IEmployeeProfileRepository repo, IEmployeeDirectory directory, DocumentStore docs, SubmissionGuard guard, IMemoryCache cache,
        Countries countries, IOptions<EmployeeProfileOptions> options, ILogger<EmployeeProfileController> log,
        IUserRoleRepository roles = null) : Controller
    {
        static readonly HashSet<string> LookupTypes = ["corporates", "airlines", "hotelchains"];
        static readonly HashSet<string> Partials = ["approvals", "assignCorporate", "apiCorporate", "preferredHotels"];

        CurrentUser Me => CurrentUser.From(User);
        bool IsAjax => Request.Headers.XRequestedWith == "XMLHttpRequest";

        // ------------------------------------------------------------------ page
        [HttpGet]
        public async Task<IActionResult> Create(Guid? draft, string? corp)
        {
            EmployeeProfileViewModel vm;
            if (draft.HasValue)
            {
                var saved = await repo.GetDraftAsync(draft.Value, Me.Id);
                if (saved == null) return NotFound();
                saved.UpgradeSaved();
                vm = EmployeeProfileViewModel.From(saved);
                vm.DraftId = draft;
            }
            else
            {
                vm = new EmployeeProfileViewModel();
                // The corporate chosen on the Employees page comes along (?corp=), so it need not be picked again; only one this user may manage.
                corp = corp?.Trim();
                if (!string.IsNullOrEmpty(corp) && corp.Length <= 20 && await repo.CanManageCorporateAsync(Me.Id, corp)) vm.CorporateId = corp;
            }
            await FillAsync(vm);
            return View(vm);
        }

        [HttpPost]
        [RequestSizeLimit(1_000_000)]                       // the form carries text only; files go through UploadDocument
        [RequestFormLimits(ValueCountLimit = 4000)]
        public async Task<IActionResult> Create([FromForm] EmployeeProfileInput input)
        {
            var user = Me;
            var errors = new Dictionary<string, string>(StringComparer.Ordinal);

            // 1. type-conversion errors from model binding (e.g. malformed dates) — never echo the raw value
            foreach (var kv in ModelState.Where(k => k.Value.Errors.Count > 0))
                errors[kv.Key] = "Enter a valid value.";

            // 1b. Create never updates: an EmployeeId / row version posted here is ignored (Update is a separate action)
            input.EmployeeId = null; input.RowVersion = null;

            // 2. a corporate-admin login may only create employees for its own corporate
            if (!string.IsNullOrEmpty(user.LockedCorporate)) input.CorporateId = user.LockedCorporate;

            // 3. corporate scope (authorisation, not just validation)
            IList<AttributeField> fields = [];
            if (!string.IsNullOrEmpty(input.CorporateId))
            {
                if (!await repo.CanManageCorporateAsync(user.Id, input.CorporateId))
                    errors["CorporateId"] = "You are not allowed to create employees for this corporate.";
                else fields = await CorporateFieldsAsync(input.CorporateId);
            }

            // 4. all field rules (mandatory rules skipped for drafts)
            EmployeeProfileValidator.Validate(input, errors, fields);

            // 5. uploaded documents must be this user's own unexpired temp uploads
            CheckUploads(input, user.Id, errors);
            if (!input.IsDraft) repo.CheckStorageRules(input, errors);   // what the employee store can keep (drafts keep everything)

            // 6. uniqueness (save only — drafts may be incomplete)
            if (!input.IsDraft && !errors.ContainsKey("Email") && !string.IsNullOrEmpty(input.Email) && !await repo.IsEmailAvailableAsync(input.Email))
                errors["Email"] = "This email is already registered to another employee.";
            if (!input.IsDraft && !errors.ContainsKey("EmployeeCode") && !errors.ContainsKey("CorporateId") && !string.IsNullOrEmpty(input.EmployeeCode)
                && !await repo.IsEmployeeCodeAvailableAsync(input.CorporateId, input.EmployeeCode))
                errors["EmployeeCode"] = "This employee code already exists in the selected corporate.";

            if (errors.Count > 0) return await Invalid(input, errors);

            // ---- save as draft (encrypted, user-bound) ----
            if (input.IsDraft)
            {
                var id = await repo.SaveDraftAsync(input.DraftId, user.Id, input);
                return IsAjax ? Json(new { ok = true, draftId = id, message = "Draft saved. You can finish this profile later." })
                              : RedirectToAction(nameof(Create), new { draft = id });
            }

            // ---- create (exactly once per issued SubmissionId) ----
            if (!guard.TryBegin(user.Id, input.SubmissionId))
                return await Invalid(input, new Dictionary<string, string> { [""] = "This profile has already been submitted. Reload the page to create another employee." });

            var folder = Guid.NewGuid().ToString("N");
            try
            {
                var docPaths = PromoteUploads(input, user.Id, folder);
                var result = await repo.CreateEmployeeAsync(input, user.Id, docPaths);
                if (!result.Success)
                {
                    docs.DeleteFolder(folder);
                    guard.Release(user.Id, input.SubmissionId);
                    if (result.RefusedMessage != null)
                        return await Invalid(input, new Dictionary<string, string> { [result.RefusedField ?? ""] = result.RefusedMessage });
                    var f = result.DuplicateField ?? "EmployeeCode";
                    return await Invalid(input, new Dictionary<string, string> { [f] = f == "Email" ? "This email was registered moments ago by another administrator." : "This employee code was registered moments ago by another administrator." });
                }

                guard.Complete(user.Id, input.SubmissionId);
                docs.DeleteTemp(input.PassportDocumentToken, user.Id);
                foreach (var v in input.Visas) docs.DeleteTemp(v.DocumentToken, user.Id);
                if (input.DraftId.HasValue) await repo.DeleteDraftAsync(input.DraftId.Value, user.Id);
                log.LogInformation("Employee {EmployeeId} created in {CorporateId} by {UserId}", result.EmployeeId, input.CorporateId, user.Id);   // no personal data in logs

                var msg = $"Profile created for {input.FirstName} {input.LastName}.";
                TempData["EP_Message"] = msg;                      // shown on the fresh form after the redirect
                var redirect = Url.Action(nameof(Create));         // a blank form for the next employee (or your employee list)
                if (!IsAjax) return Redirect(redirect);
                return Json(new { ok = true, message = msg, redirectUrl = redirect });
            }
            catch (Rights_And_Polices.Models.ServiceException ex) when (ex.Status == 400)
            {
                // the CBT service refused the save with a reason for the user (a check of the employee store): show it on the form
                docs.DeleteFolder(folder);
                guard.Release(user.Id, input.SubmissionId);
                var reason = ex.Fields.Count > 0 ? string.Join(" ", ex.Fields.Values.Distinct()) : ex.Message;
                return await Invalid(input, new Dictionary<string, string> { [""] = reason });
            }
            catch (Exception ex)
            {
                docs.DeleteFolder(folder);
                guard.Release(user.Id, input.SubmissionId);
                var reference = Guid.NewGuid().ToString("N")[..8].ToUpperInvariant();
                log.LogError(ex, "EmployeeProfile.Create failed ref={Reference}", reference);   // details only in server logs
                try   // the same file the CBT refusals go to, so a ref from the screen can be looked up on a server with no console
                {
                    System.IO.File.AppendAllText(System.IO.Path.Combine(System.IO.Path.GetTempPath(), "rp-cbt-errors.log"),
                        $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} EmployeeProfile.Create ref {reference}: {ex.GetType().Name}: {ex.Message}{Environment.NewLine}    at: {ex.StackTrace?.Split('\n').FirstOrDefault()?.Trim()}{Environment.NewLine}");
                }
                catch (System.IO.IOException) { }
                Response.StatusCode = 500;
                return Json(new { ok = false, message = $"We could not save the profile (ref {reference}). Your changes are kept — please try again." });
            }
        }

        // ------------------------------------------------------------------ edit / update (same form, Edit mode)
        /// <summary>Loads an existing employee into the profile form in Edit mode. 404 unless the user may manage its corporate.</summary>
        [HttpGet]
        public async Task<IActionResult> Edit(long id)
        {
            var saved = id > 0 ? await LoadEditableAsync(id) : null;
            if (saved == null) return NotFound();
            var vm = EmployeeProfileViewModel.From(saved.Profile);
            vm.PassportDocumentId = saved.PassportDocumentId;
            await FillAsync(vm);
            return View(nameof(Create), vm);
        }

        [HttpPost]
        [RequestSizeLimit(1_000_000)]
        [RequestFormLimits(ValueCountLimit = 4000)]
        public async Task<IActionResult> Update([FromForm] EmployeeProfileInput input)
        {
            var user = Me;
            var errors = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var kv in ModelState.Where(k => k.Value.Errors.Count > 0))
                errors[kv.Key] = "Enter a valid value.";

            input.Mode = "save";                                  // drafts are for new profiles only; every update is validated in full
            input.DraftId = null;
            if (input.EmployeeId is not long id || id <= 0) return BadRequest();
            if (!string.IsNullOrEmpty(input.RowVersion) && (input.RowVersion.Length > 24 || !Convert.TryFromBase64String(input.RowVersion, new byte[18], out var n) || n != 8))
                return BadRequest();

            // 1. the employee must exist and be in this user's scope (the procedure checks again under a lock)
            var saved = await LoadEditableAsync(id);
            if (saved == null) return Gone("This employee no longer exists, or you do not have access to it.", StatusCodes.Status404NotFound);

            // 2. read-only after creation: the stored values always win, whatever was posted
            input.CorporateId = saved.Profile.CorporateId;
            input.EmployeeCode = saved.Profile.EmployeeCode;

            // 3. same field rules as Create, plus uploads and email uniqueness (excluding this employee)
            var fields = await CorporateFieldsAsync(input.CorporateId);
            EmployeeProfileValidator.Validate(input, errors, fields);
            CheckUploads(input, user.Id, errors);
            repo.CheckStorageRules(input, errors);
            if (!errors.ContainsKey("Email") && !string.IsNullOrEmpty(input.Email) && !await repo.IsEmailAvailableAsync(input.Email, id))
                errors["Email"] = "This email is already assigned to another employee.";
            if (errors.Count > 0) return await Invalid(input, errors);

            // 4. exactly once per issued SubmissionId (double clicks, retries, replays)
            if (!guard.TryBegin(user.Id, input.SubmissionId))
                return await Invalid(input, new Dictionary<string, string> { [""] = "These changes have already been submitted. Reload the page to edit this employee again." });

            var folder = Guid.NewGuid().ToString("N");
            try
            {
                var docPaths = PromoteUploads(input, user.Id, folder);
                var result = await repo.UpdateEmployeeAsync(input, user.Id, docPaths);
                if (!result.Success)
                {
                    docs.DeleteFolder(folder);
                    guard.Release(user.Id, input.SubmissionId);
                    if (result.NotFound) return Gone("This employee no longer exists, or you do not have access to it.", StatusCodes.Status404NotFound);
                    if (result.Conflict) return Gone("Someone else saved changes to this profile after you opened it. Reload the page to see the latest version, then make your changes again.", StatusCodes.Status409Conflict);
                    if (result.RefusedMessage != null) return await Invalid(input, new Dictionary<string, string> { [result.RefusedField ?? ""] = result.RefusedMessage });
                    return await Invalid(input, new Dictionary<string, string> { ["Email"] = "This email was assigned to another employee moments ago." });
                }

                guard.Complete(user.Id, input.SubmissionId);
                docs.DeleteTemp(input.PassportDocumentToken, user.Id);
                foreach (var v in input.Visas) docs.DeleteTemp(v.DocumentToken, user.Id);
                foreach (var path in result.RemovedDocumentPaths) docs.DeleteFile(path);      // replaced / removed scans
                log.LogInformation("Employee {EmployeeId} updated by {UserId}", id, user.Id);   // no personal data in logs

                var msg = $"Profile updated for {input.FirstName} {input.LastName}.";
                TempData["EP_Message"] = msg;                      // shown on the refreshed employee list
                var redirect = Url.Action("Index", "Employees");
                if (!IsAjax) return Redirect(redirect);
                return Json(new { ok = true, message = msg, redirectUrl = redirect });
            }
            catch (Exception ex)
            {
                docs.DeleteFolder(folder);
                guard.Release(user.Id, input.SubmissionId);
                var reference = Guid.NewGuid().ToString("N")[..8].ToUpperInvariant();
                log.LogError(ex, "EmployeeProfile.Update failed ref={Reference}", reference);
                Response.StatusCode = 500;
                return Json(new { ok = false, message = $"We could not update the profile (ref {reference}). Your changes are kept — please try again." });
            }
        }

        /// <summary>The stored employee if this user may edit it (corporate scope + a corporate-admin login's own corporate), else null.</summary>
        async Task<SavedEmployeeProfile> LoadEditableAsync(long id)
        {
            var user = Me;
            var saved = await repo.GetEmployeeAsync(id, user.Id);
            if (saved == null) return null;
            if (!string.IsNullOrEmpty(user.LockedCorporate) && saved.Profile.CorporateId != user.LockedCorporate) return null;
            saved.Profile.UpgradeSaved();
            return saved;
        }

        IActionResult Gone(string message, int status)
        {
            if (!IsAjax) return StatusCode(status);
            Response.StatusCode = status;
            return Json(new { ok = false, message });
        }

        void CheckUploads(EmployeeProfileInput input, string userId, IDictionary<string, string> errors)
        {
            if (!string.IsNullOrEmpty(input.PassportDocumentToken) && !docs.OwnsTemp(input.PassportDocumentToken, userId))
                errors["PassportDocumentToken"] = "The passport document has expired. Please upload it again.";
            for (int i = 0; i < input.Visas.Count; i++)
                if (!string.IsNullOrEmpty(input.Visas[i].DocumentToken) && !docs.OwnsTemp(input.Visas[i].DocumentToken, userId))
                    errors[$"Visas[{i}].DocumentToken"] = $"VISA {i + 1}: document has expired. Please upload it again.";
        }

        Dictionary<string, string> PromoteUploads(EmployeeProfileInput input, string userId, string folder)
        {
            var paths = new Dictionary<string, string>();
            if (!string.IsNullOrEmpty(input.PassportDocumentToken)) paths["passport"] = docs.Promote(input.PassportDocumentToken, userId, folder, "passport");
            for (int i = 0; i < input.Visas.Count; i++)
                if (!string.IsNullOrEmpty(input.Visas[i].DocumentToken)) paths["visa" + i] = docs.Promote(input.Visas[i].DocumentToken, userId, folder, "visa");
            return paths;
        }

        async Task<IActionResult> Invalid(EmployeeProfileInput input, IDictionary<string, string> errors)
        {
            if (IsAjax)
                return Json(new { ok = false, message = errors.TryGetValue("", out var g) ? g : "Please fix the highlighted fields.", errors = errors.Where(e => e.Key != "").ToDictionary(e => e.Key, e => e.Value) });
            var vm = EmployeeProfileViewModel.From(input);       // non-JS fallback: re-render with inline errors
            vm.ServerErrors = errors;
            if (input.EmployeeId is long id && await LoadEditableAsync(id) is { } saved) vm.PassportDocumentId = saved.PassportDocumentId;
            var keep = input.SubmissionId;
            await FillAsync(vm);
            if (!string.IsNullOrEmpty(keep) && !errors.ContainsKey("")) vm.SubmissionId = keep;
            return View(nameof(Create), vm);
        }

        async Task FillAsync(EmployeeProfileViewModel vm)
        {
            var user = Me; var o = options.Value;
            vm.SubmissionId = guard.Issue(user.Id);
            vm.DraftScopeKey = user.ScopeKey();
            vm.ShowApprovals = o.ShowApprovals;
            vm.ShowWelcomeMail = o.ShowWelcomeMail;
            vm.BookType ??= o.DefaultBookType;
            if (!string.IsNullOrEmpty(user.LockedCorporate)) { vm.CorporateId = user.LockedCorporate; vm.CorporateLocked = true; }
            if (!string.IsNullOrEmpty(vm.CorporateId)) vm.CorporateName = await repo.GetCorporateNameAsync(user.Id, vm.CorporateId);
            vm.PassportIssuingCountryName = countries.Name(vm.PassportIssuingCountry);
            vm.NationalityName = countries.Name(vm.Nationality);
            vm.AddressCountryName = countries.Name(vm.AddressCountry);
            foreach (var v in vm.Visas) v.CountryName ??= countries.Name(v.CountryCode);
            if (roles != null)          // "Assign role": active roles, and the one already given even if it was switched off since
                vm.ScreenRoles = (await roles.ListAsync())
                    .Where(r => r.IsActive || r.Id == vm.ScreenRoleId)
                    .Select(r => new Microsoft.AspNetCore.Mvc.Rendering.SelectListItem { Value = r.Id, Text = r.IsActive ? r.Name : r.Name + " (inactive)", Selected = r.Id == vm.ScreenRoleId })
                    .ToList();
        }

        // ------------------------------------------------------------------ AJAX helpers (rate-limited)
        /// <summary>
        /// Email availability + employee lookup (one call, so the form makes one request per email).
        ///  • Create mode: if the email belongs to an employee of a corporate this user may manage, the basic profile
        ///    fields come back so the form can show them; otherwise only "taken" is reported (nothing is disclosed).
        ///  • Edit mode (employeeId given): the employee's own email is available; no details are returned.
        /// </summary>
        [HttpPost, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> CheckEmail([FromBody] AjaxQuery q)
        {
            var value = EmployeeProfileValidator.Clean(q?.Value);
            if (!EmployeeProfileValidator.IsEmail(value)) return Json(new { available = false, invalid = true, message = "Enter a valid email address." });
            value = value.ToLowerInvariant();
            var me = Me;
            var editingId = q.EmployeeId is > 0 ? q.EmployeeId : null;

            var match = await repo.FindEmployeeByEmailAsync(value, me.Id);
            if (match == null)
            {
                var ok = await repo.IsEmailAvailableAsync(value, editingId);   // keeps any extra (legacy) check in EP_CheckEmail
                return Json(new { available = ok, message = ok ? null : "This email is already registered to another employee." });
            }
            if (editingId == match.EmployeeId) return Json(new { available = true });

            var inScope = match.CanManage && (string.IsNullOrEmpty(me.LockedCorporate) || me.LockedCorporate == match.CorporateId);
            if (editingId != null || !inScope)
                return Json(new { available = false, message = "This email is already registered to another employee." });

            return Json(new
            {
                available = false,
                message = "This email belongs to an existing employee. Open their profile to update it.",
                employee = new
                {
                    match.EmployeeId, match.CorporateId, match.CorporateName, match.Title, match.FirstName, match.MiddleName, match.LastName,
                    DateOfBirth = match.DateOfBirth?.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture),
                    match.PassengerType, match.Language, match.MobileCountryCode, match.MobileNumber, match.Address, match.EmployeeCode,
                    EditUrl = Url.Action(nameof(Edit), new { id = match.EmployeeId })
                }
            });
        }

        [HttpPost, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> CheckEmployeeCode([FromBody] AjaxQuery q)
        {
            var value = EmployeeProfileValidator.Clean(q?.Value);
            if (value == null || value.Length > 15 || string.IsNullOrEmpty(q.CorporateId)) return Json(new { available = true });
            if (!await repo.CanManageCorporateAsync(Me.Id, q.CorporateId)) return Forbid();
            var ok = await repo.IsEmployeeCodeAvailableAsync(q.CorporateId, value);
            return Json(new { available = ok, message = ok ? null : "This employee code already exists in the selected corporate." });
        }

        [HttpPost, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Lookup([FromBody] AjaxQuery q)
        {
            var term = EmployeeProfileValidator.Clean(q?.Term);
            if (q == null || !LookupTypes.Contains(q.Type ?? "") || term == null || term.Length < 2 || term.Length > 50) return Json(new { items = Array.Empty<object>() });
            var user = Me.Id;
            // corporates are user-scoped (never cached across users); reference data is shared
            var items = q.Type == "corporates"
                ? await repo.LookupAsync(user, q.Type, term)
                : await Cached($"lk|{q.Type}|{term.ToLowerInvariant()}", TimeSpan.FromMinutes(30), () => repo.LookupAsync(user, q.Type, term));
            return Json(new { items });
        }

        /// <summary>
        /// Every corporate this user may manage (same service and procedure as the Employees page filter, EP_GetUserCorporates),
        /// so the form can list them as soon as it opens and filter in the browser. User-scoped: never cached across users.
        /// </summary>
        [HttpGet, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Corporates()
        {
            var user = Me;
            if (!string.IsNullOrEmpty(user.LockedCorporate)) return Json(new { items = Array.Empty<object>() });   // fixed corporate: nothing to choose
            var list = await directory.GetCorporatesAsync(user.Id);
            return Json(new { items = list.Select(c => new LookupItem { value = c.Id, label = c.Name, sub = c.Id }) });
        }

        [HttpPost, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> CorporateAttributes([FromBody] AjaxQuery q)
        {
            if (string.IsNullOrEmpty(q?.CorporateId) || !await repo.CanManageCorporateAsync(Me.Id, q.CorporateId)) return Forbid();
            return Json(new { fields = await CorporateFieldsAsync(q.CorporateId) });
        }

        [HttpPost, EnableRateLimiting(EpPolicies.RateLimitUploads)]
        [RequestSizeLimit(1_048_576)]                     // above the 500 KB rule so the user gets the friendly size message
        [RequestFormLimits(MultipartBodyLengthLimit = 1_048_576)]
        public async Task<IActionResult> UploadDocument(IFormFile file, [FromForm] string kind, CancellationToken ct)
        {
            var r = await docs.SaveTempAsync(file, kind, Me.Id, ct);
            if (!r.Ok) return BadRequest(new { message = r.Error });
            return Json(new { token = r.Token, name = r.Name, size = r.Size });
        }

        [HttpGet]
        public async Task<IActionResult> Document(long id, string kind)
        {
            if (kind is not ("passport" or "visa")) return NotFound();
            var path = await repo.GetDocumentPathAsync(id, kind, Me.Id);     // null unless this user may see it
            if (path == null) return NotFound();
            var stream = docs.Open(path, out var type);
            Response.Headers.ContentSecurityPolicy = "default-src 'none'; img-src 'self'; sandbox";
            return File(stream, type);   // inline view; never cached (controller-level NoStore)
        }

        /// <summary>The Approvers screen's approver catalog (ApproverRules): product sections, policies, book types, types, most approvers.</summary>
        [HttpGet]
        public IActionResult ApproverCatalog() => Json(new
        {
            sections = Rights_And_Polices.Models.ApproverRules.ProductSections,
            policies = Rights_And_Polices.Models.ApproverRules.PolicyCodes,
            bookTypes = Rights_And_Polices.Models.ApproverRules.BookTypes,
            types = new[] { Rights_And_Polices.Models.ApproverRules.TypeApproval, Rights_And_Polices.Models.ApproverRules.TypeIntimation },
            maxApprovers = Rights_And_Polices.Models.ApproverRules.MaxLines
        });

        [HttpPost, EnableRateLimiting(EpPolicies.RateLimitLookups)]
        public async Task<IActionResult> Partial([FromBody] AjaxQuery q)
        {
            var name = q?.Name;
            if (!Partials.Contains(name ?? "")) return NotFound();
            var user = Me.Id;
            if (!string.IsNullOrEmpty(q.CorporateId) && !await repo.CanManageCorporateAsync(user, q.CorporateId)) return Forbid();
            if (name == "approvals")
                return PartialView("_Approvals", new ApprovalsPartialModel { Products = await repo.GetApprovalProductsAsync(q.CorporateId) });
            if (name == "assignCorporate")      // travel co-ordinator: groups -> corporates (not tied to the employee's own corporate)
                return PartialView("_CoordinatorScope", new CoordinatorScopePartialModel { Rows = await repo.GetCoordinatorScopeAsync(user) });
            if (name == "apiCorporate")         // API user: the same picker, posted as ApiCorporates
                return PartialView("_CoordinatorScope", new CoordinatorScopePartialModel
                {
                    Rows = await repo.GetCoordinatorScopeAsync(user), FieldName = "ApiCorporates", IdPrefix = "epApi"
                });
            return PartialView("_CheckList", new CheckListPartialModel
            {
                Name = name switch { "assignCorporate" => "AssignedCorporates", _ => "PreferredHotels" },
                EmptyText = "Nothing to configure for this corporate.",
                Items = await repo.GetCheckListAsync(name, user, q.CorporateId),
                Selected = new HashSet<string>()
            });
        }

        // ------------------------------------------------------------------ helpers
        Task<IList<AttributeField>> CorporateFieldsAsync(string corporateId) =>
            Cached("attrs|" + corporateId, TimeSpan.FromMinutes(10), () => repo.GetCorporateAttributesAsync(Me.Id, corporateId));   // callers check access first

        async Task<T> Cached<T>(string key, TimeSpan ttl, Func<Task<T>> load) where T : class
        {
            if (cache.TryGetValue("ep|" + key, out T hit)) return hit;
            var v = await load();
            if (v != null) cache.Set("ep|" + key, v, ttl);
            return v;
        }
    }
}
