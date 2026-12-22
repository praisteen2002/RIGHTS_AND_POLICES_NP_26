#nullable enable
using System.Diagnostics;
using ClosedXML.Excel;
using Employee_Management.Infrastructure;
using Employee_Management.Invitations;
using Employee_Management.Operations;
using Employee_Management.Operations.Models.Api;
using Employee_Management.Operations.Services;
using Employee_Management.Operations.Services.Interfaces;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Rights_And_Polices.Models;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// Invite Employee (ported from ProfileCreationRBT InviteEmployeeController): Single / Multiple Invite (Send) and Invitation History
    /// (summary, list, resend, revoke, Excel report), at /EmployeeOperations/Invite. Every call checks the corporate first (visible to the
    /// signed-in user, CBT FETCH CORPORATE); CBT checks it again against the tenant of the token. Answers use the envelope of the other
    /// /EmployeeOperations pages ({success, data, error:{code, message, correlationId}}). Every POST is anti-forgery checked
    /// (header RequestVerificationToken, EmployeeManagementSetup convention). The anonymous landing page is InviteRegistrationController.
    /// </summary>
    [Authorize(Policy = EpPolicies.EmployeeAdmin)]
    [Route("EmployeeOperations/Invite")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    [TypeFilter(typeof(EmployeeOperationsExceptionFilter))]
    public sealed class InviteEmployeeController(ICorporateService corporates, CbtEmployeeInvitationsClient api,
        ILogger<InviteEmployeeController> logger) : Controller
    {
        /// <summary>BookingType: EB (self booking), TD (travel desk) or TC (travel co-ordinator), for every invitation of the request.</summary>
        public sealed record SendRequest(string? ClientCode, Guid RequestId, IReadOnlyList<InviteEntry>? Invitations, string? BookingType = null);

        /// <summary>Book type codes, as on the Employee profile (EMP_BOOK_TYPE).</summary>
        private static readonly HashSet<string> BookingTypes = new(StringComparer.Ordinal) { "EB", "TD", "TC" };
        public sealed record ResendRequest(string? ClientCode, IReadOnlyList<Guid>? InvitationIds);
        public sealed record RevokeRequest(string? ClientCode, Guid InvitationId);

        private static readonly HashSet<string> States = new(StringComparer.OrdinalIgnoreCase)
            { "PENDING", "SENT", "EXPIRED", "FAILED", "UNCERTAIN", "REGISTERED", "REVOKED" };

        [HttpGet("")]
        public IActionResult Index()
        {
            ViewData["Title"] = "Invite Employee";
            return View("Index");
        }

        /// <summary>
        /// Single Invite (one entry) and Multiple Invite (many) share this path: server-side checks, then one batch to CBT (usp_RP_InviteSubmit →
        /// P_EBU_INVITATION_SUBMIT). E-mails are sent by CBT's mail worker afterwards. RequestId makes a repeated click save once.
        /// </summary>
        [HttpPost("Send")]
        [EnableRateLimiting(EpPolicies.RateLimitUploads)]
        [RequestSizeLimit(1_000_000)]
        public async Task<IActionResult> Send([FromBody] SendRequest? r, CancellationToken ct)
        {
            if (r?.Invitations is not { Count: > 0 }) return Fail(ServiceErrors.Validation, "Enter at least one email address.");
            if (r.Invitations.Count > InviteRequestValidator.MaxPerRequest)
                return Fail(ServiceErrors.Validation, $"Send at most {InviteRequestValidator.MaxPerRequest} invitations at a time.");
            if (r.RequestId == Guid.Empty) return Fail(ServiceErrors.Validation, "The request is incomplete. Please try again.");
            var bookingType = r.BookingType?.Trim().ToUpperInvariant();
            if (string.IsNullOrEmpty(bookingType) || !BookingTypes.Contains(bookingType))
                return Fail(ServiceErrors.Validation, "Select a book type: Self booking, Travel desk or Travel co-ordinator.");
            var (client, error) = await AuthorizeAsync(r.ClientCode, ct);
            if (error is not null) return error;

            var checkedList = InviteRequestValidator.Check(r.Invitations);
            var valid = checkedList.Where(x => x.Error is null).ToList();
            var outcome = checkedList.ToDictionary(x => x.Index, x => x.Error is null
                ? (Status: "Failed", Message: (string?)"The service did not report a result for this email.")
                : (Status: x.Duplicate ? "Duplicate" : "Invalid", Message: x.Error));
            if (valid.Count > 0)
            {
                InvitationSubmitResult saved;
                try
                {
                    saved = await api.SubmitAsync(r.RequestId, client!, [.. valid.Select(v => (v.Email!, v.Mobile))], ct, RegistrationPageUrl(), bookingType);
                }
                catch (ServiceException ex) when (ex.Status is 400 or 409)
                {
                    return Fail(ex.Status == 409 ? ServiceErrors.Conflict : ServiceErrors.Validation, ex.Message);
                }
                // CBT answers per e-mail; the browser gets one row per entry it sent (same order).
                var byEmail = new Dictionary<string, InvitationSubmitRow>(StringComparer.OrdinalIgnoreCase);
                foreach (var row in saved.Rows ?? [])
                    if (!string.IsNullOrWhiteSpace(row.Email)) byEmail.TryAdd(row.Email.Trim(), row);
                foreach (var v in valid)
                {
                    if (!byEmail.TryGetValue(v.Email!, out var row)) continue;
                    var status = Normalize(row.Status);
                    outcome[v.Index] = status == "Saved"
                        ? ("Saved", string.IsNullOrWhiteSpace(row.Message) ? "Invitation saved; the email is being sent." : row.Message)
                        : (status, string.IsNullOrWhiteSpace(row.Message) ? "Not saved." : row.Message.Replace("Skipped: ", ""));
                }
                logger.LogInformation("Invitations submitted for a corporate: {Valid} valid, {Saved} saved", valid.Count, outcome.Values.Count(o => o.Status == "Saved"));
            }
            var rows = checkedList.Select(x => new { email = x.Email ?? x.Input.Trim(), status = outcome[x.Index].Status, message = outcome[x.Index].Message }).ToList();
            return Json(ApiEnvelope.Ok(new
            {
                total = rows.Count,
                saved = rows.Count(x => x.status == "Saved"),
                skipped = rows.Count(x => x.status is "Skipped" or "Duplicate"),
                invalid = rows.Count(x => x.status is "Invalid" or "Failed"),
                rows
            }));
        }

        /// <summary>
        /// This site's public registration page at the address the inviter is using (LAN address, localhost, host name), so the e-mailed
        /// link opens the same site. CBT checks it (accepted hosts, HTTPS outside the local network) before storing it with the invitation.
        /// </summary>
        private string RegistrationPageUrl() => $"{Request.Scheme}://{Request.Host}{Request.PathBase}/Invite/Register";

        private static string Normalize(string? status) => (status ?? "").Trim().ToUpperInvariant() switch
        {
            "SAVED" or "SUCCESS" or "PENDING" => "Saved",
            "SKIPPED" => "Skipped",
            "DUPLICATE" => "Duplicate",
            "INVALID" => "Invalid",
            _ => "Failed"
        };

        [HttpGet("Summary")]
        public async Task<IActionResult> Summary(string? clientCode, Guid? uploadId, CancellationToken ct)
        {
            var (client, error) = await AuthorizeAsync(clientCode, ct);
            if (error is not null) return error;
            return Json(ApiEnvelope.Ok(await api.SummaryAsync(client!, uploadId, ct)));
        }

        [HttpGet("List")]
        public async Task<IActionResult> List(string? clientCode, Guid? uploadId, string? state, string? search, CancellationToken ct, int page = 1, int pageSize = 25)
        {
            var (client, error) = await AuthorizeAsync(clientCode, ct);
            if (error is not null) return error;
            if (!string.IsNullOrWhiteSpace(state) && !States.Contains(state.Trim())) return Fail(ServiceErrors.Validation, "Unknown status filter.");
            if (search is { Length: > 150 }) search = search[..150];
            return Json(ApiEnvelope.Ok(await api.ListAsync(client!, uploadId, state, search, Math.Max(1, page), Math.Clamp(pageSize, 10, 250), ct)));
        }

        [HttpPost("Resend")]
        [EnableRateLimiting(EpPolicies.RateLimitUploads)]
        public async Task<IActionResult> Resend([FromBody] ResendRequest? r, CancellationToken ct)
        {
            if (r?.InvitationIds is not { Count: > 0 } ids || ids.Count > 250 || ids.Any(i => i == Guid.Empty))
                return Fail(ServiceErrors.Validation, "Choose the invitations to resend.");
            var (client, error) = await AuthorizeAsync(r.ClientCode, ct);
            if (error is not null) return error;
            try { return Json(ApiEnvelope.Ok(await api.ResendAsync(client!, ids, ct, RegistrationPageUrl()))); }
            catch (ServiceException ex) when (ex.Status is 400 or 404 or 409) { return Fail(ex.Status == 404 ? ServiceErrors.NotFound : ServiceErrors.Validation, ex.Message); }
        }

        [HttpPost("Revoke")]
        public async Task<IActionResult> Revoke([FromBody] RevokeRequest? r, CancellationToken ct)
        {
            if (r is null || r.InvitationId == Guid.Empty) return Fail(ServiceErrors.Validation, "Choose the invitation to revoke.");
            var (client, error) = await AuthorizeAsync(r.ClientCode, ct);
            if (error is not null) return error;
            try { await api.RevokeAsync(client!, r.InvitationId, ct); }
            catch (ServiceException ex) when (ex.Status is 400 or 404 or 409) { return Fail(ex.Status == 404 ? ServiceErrors.NotFound : ServiceErrors.Validation, ex.Message); }
            return Json(ApiEnvelope.Ok(new { revoked = true }));
        }

        /// <summary>Excel report of the invitations of the corporate (all, or one status / search), read page by page from CBT LIST.</summary>
        [HttpGet("Report")]
        public async Task<IActionResult> Report(string? clientCode, string? state, string? search, CancellationToken ct)
        {
            var (client, error) = await AuthorizeAsync(clientCode, ct);
            if (error is not null) return error;
            if (!string.IsNullOrWhiteSpace(state) && !States.Contains(state.Trim())) state = null;
            using var wb = new XLWorkbook();
            var ws = wb.AddWorksheet("Invitations");
            string[] headers = ["Email ID", "Mobile Number", "Booking Type", "Status", "Mail", "Sent", "Expires", "Attempts", "Resends", "Reason", "Invited by", "Invited", "Registered"];
            for (var i = 0; i < headers.Length; i++) ws.Cell(1, i + 1).Value = headers[i];
            ws.Row(1).Style.Font.Bold = true;
            var row = 2;
            for (var page = 1; page <= 400; page++)   // at most 100,000 rows
            {
                var data = await api.ListAsync(client!, null, state, search, page, 250, ct);
                foreach (var x in data.Rows ?? [])
                {
                    string?[] values = [x.Email, x.MobileNo, x.BookingType, x.Status, x.MailStatus, x.SentAt, x.ExpiresAt, x.MailAttempts?.ToString(),
                        x.ResendCount?.ToString(), x.LastError, x.CreatedBy, x.CreatedAt, x.RegisteredAt];
                    for (var i = 0; i < values.Length; i++) ws.Cell(row, i + 1).SetValue(ExcelTemplateService.ReportSafe(values[i]));
                    row++;
                }
                if ((data.Rows?.Count ?? 0) == 0 || page * 250 >= data.Total) break;
            }
            ws.SheetView.FreezeRows(1);
            ws.Columns().AdjustToContents(1, Math.Min(row, 500), 8, 60);
            using var ms = new MemoryStream();
            wb.SaveAs(ms);
            return File(ms.ToArray(), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                $"Invitations_{new string(client!.Where(char.IsLetterOrDigit).ToArray())}.xlsx");
        }

        // ------------------------------------------------------------------ helpers

        /// <summary>The corporate when the signed-in user may see it (CBT FETCH CORPORATE); its client code is what CBT receives.</summary>
        private async Task<(string? Client, IActionResult? Error)> AuthorizeAsync(string? clientCode, CancellationToken ct)
        {
            if (string.IsNullOrWhiteSpace(clientCode) || clientCode.Length > 50) return (null, Fail(ServiceErrors.Validation, "Please select a corporate."));
            var corp = await corporates.GetAuthorizedCorporateAsync(clientCode, ct);
            if (!corp.Success) return (null, Fail(corp.ErrorCode ?? ServiceErrors.Forbidden, corp.ErrorMessage ?? "You are not authorized for the selected corporate."));
            return (corp.Value!.ClientCode, null);
        }

        private IActionResult Fail(string code, string message) =>
            StatusCode(code switch
            {
                ServiceErrors.Forbidden => 403, ServiceErrors.NotFound => 404, ServiceErrors.Validation => 400, ServiceErrors.Conflict => 409,
                ServiceErrors.Timeout => 504, _ => 503
            }, ApiEnvelope.Fail(code, message, Activity.Current?.Id ?? HttpContext.TraceIdentifier));
    }
}
