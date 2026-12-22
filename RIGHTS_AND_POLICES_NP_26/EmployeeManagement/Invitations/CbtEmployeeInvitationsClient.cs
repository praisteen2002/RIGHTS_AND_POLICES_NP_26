#nullable enable
using System.Net;
using System.Text.Json;
using Rights_And_Polices.Models;
using static Employee_Management.Invitations.CbtInvitationTransport;

namespace Employee_Management.Invitations;

/// <summary>
/// The one backend of Invite Employee: the CBT service's <c>POST api/user/employee-invitations/manage</c> (CorporatePoliciesController,
/// right SCREEN_CORPORATE_POLICY), called with the signed-in user's CBT token like every other call of the app (Models/CbtService.cs).
/// Tenant and user always come from the token; CBT checks the corporate against F_USER_VISIBLE_CLIENTS and the tenant.
/// Replaces the source app's InvitationApiClient (api/invitations/*). Contract: EmployeeManagement/Employee_Operations_Contract.md, section 2.
/// <list type="bullet">
/// <item>FETCH, <c>filter.kind</c>: SUMMARY {clientId, uploadId?}; LIST {clientId, uploadId?, state?, search?, page, pageSize}.</item>
/// <item>INSERT: <c>data</c> = {requestId, clientId, invitations:[{email, mobileNo?}]}.</item>
/// <item>UPDATE: <c>data</c> = {action:"RESEND", clientId, invitationIds:[…]} or {action:"REVOKE", clientId, invitationId}.</item>
/// </list>
/// Errors come back as <see cref="ServiceException"/>. A 404 without a service error body means the CBT build does not have the endpoint
/// yet; it is reported as 503 with a message that says so.
/// </summary>
public sealed class CbtEmployeeInvitationsClient(ILogger<CbtEmployeeInvitationsClient> logger)
{
    public const string Screen = "employee-invitations";
    public const string Endpoint = "api/user/" + Screen + "/manage";

    public const string RouteMissingMessage =
        "The CBT service does not offer employee invitations yet (api/user/employee-invitations/manage was not found). " +
        "Deploy the CBT update with this endpoint, then try again.";

    private static readonly TimeSpan FetchTimeout = TimeSpan.FromSeconds(60);
    private static readonly TimeSpan WriteTimeout = TimeSpan.FromSeconds(120);

    // ------------------------------------------------------------------ FETCH

    public async Task<InvitationSummary> SummaryAsync(string clientId, Guid? uploadId, CancellationToken ct) =>
        Read<InvitationSummary>(await CallAsync("FETCH", null, new Dictionary<string, object?> { ["kind"] = "SUMMARY", ["clientId"] = clientId, ["uploadId"] = uploadId }, ct))
        ?? new InvitationSummary();

    public async Task<InvitationPage> ListAsync(string clientId, Guid? uploadId, string? state, string? search, int page, int pageSize, CancellationToken ct)
    {
        var filter = new Dictionary<string, object?>
        {
            ["kind"] = "LIST", ["clientId"] = clientId, ["uploadId"] = uploadId,
            ["state"] = string.IsNullOrWhiteSpace(state) ? null : state.Trim().ToUpperInvariant(),
            ["search"] = string.IsNullOrWhiteSpace(search) ? null : search.Trim(),
            ["page"] = page, ["pageSize"] = pageSize
        };
        var result = Read<InvitationPage>(await CallAsync("FETCH", null, filter, ct)) ?? new InvitationPage();
        return result with { Rows = result.Rows ?? [], Page = result.Page <= 0 ? page : result.Page, PageSize = result.PageSize <= 0 ? pageSize : result.PageSize };
    }

    // ------------------------------------------------------------------ INSERT

    /// <summary>
    /// Saves one batch of invitations (Single Invite = one). The request id makes the same request sent twice save once.
    /// bookingType (EB / TD / TC) is stored with each invitation; at registration CBT gives the new employee that book type, never the form's.
    /// </summary>
    public async Task<InvitationSubmitResult> SubmitAsync(Guid requestId, string clientId, IReadOnlyList<(string Email, string? MobileNo)> invitations, CancellationToken ct,
        string? registrationUrl = null, string? bookingType = null)
    {
        var data = new
        {
            requestId,
            clientId,
            registrationUrl,   // this site's own registration page: the e-mailed link opens the address the inviter used (LAN, localhost, ...)
            invitations = invitations.Select(i => new { email = i.Email, mobileNo = i.MobileNo, bookingType }).ToList()
        };
        var result = Read<InvitationSubmitResult>(await CallAsync("INSERT", data, null, ct)) ?? new InvitationSubmitResult();
        return result with { Rows = result.Rows ?? [] };
    }

    // ------------------------------------------------------------------ UPDATE

    public async Task<IReadOnlyList<ResendOutcome>> ResendAsync(string clientId, IReadOnlyList<Guid> invitationIds, CancellationToken ct, string? registrationUrl = null) =>
        Read<List<ResendOutcome>>(await CallAsync("UPDATE", new { action = "RESEND", clientId, invitationIds, registrationUrl }, null, ct)) ?? [];

    public async Task RevokeAsync(string clientId, Guid invitationId, CancellationToken ct) =>
        await CallAsync("UPDATE", new { action = "REVOKE", clientId, invitationId }, null, ct);

    // ------------------------------------------------------------------ transport

    private async Task<JsonElement?> CallAsync(string flag, object? data, object? filter, CancellationToken ct)
    {
        var token = CbtService.CurrentToken()
            ?? throw new ServiceException(401, "Sign in to CBT first: this app works with your CBT sign-in (no token was sent).");
        var kind = filter is Dictionary<string, object?> f && f.TryGetValue("kind", out var k) ? k as string : null;
        var what = kind is null ? flag : $"{flag} {kind}";
        HttpStatusCode status;
        string body;
        try
        {
            (status, body) = await SendAsync(Endpoint, new { flag, id = (string?)null, version = (string?)null, data, filter }, token,
                flag == "FETCH" ? FetchTimeout : WriteTimeout, ct);
        }
        catch (HttpRequestException ex)
        {
            logger.LogWarning(ex, "CBT {Endpoint} {What} could not be sent", Endpoint, what);
            throw new ServiceException(503, "The invitation service is not available right now. Please try again shortly.");
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new ServiceException(504, flag == "INSERT"
                ? "The invitation service did not answer in time. Check Invitation History before sending again."
                : "The invitation service did not answer in time.");
        }

        if ((int)status is >= 200 and < 300) return Unwrap(Parse(body));
        if (status == HttpStatusCode.NotFound && !HasServiceError(body)) throw new ServiceException(503, RouteMissingMessage);
        logger.LogInformation("CBT {Endpoint} {What} refused: HTTP {Status}", Endpoint, what, (int)status);
        throw new ServiceException((int)status, ErrorText(status, body), ErrorFields(body));
    }
}

// ------------------------------------------------------------------ answers (camelCase, contract section 2)

public sealed record InvitationSummary
{
    public int Total { get; init; }
    public int Pending { get; init; }
    public int Sent { get; init; }
    public int Expired { get; init; }
    public int Failed { get; init; }
    public int Uncertain { get; init; }
    public int Registered { get; init; }
    public int Revoked { get; init; }
    public string? MailProblem { get; init; }
    public bool WorkerEnabled { get; init; } = true;
}

public sealed record InvitationRow
{
    public string? InvitationId { get; init; }
    public string? Email { get; init; }
    public string? MobileNo { get; init; }
    public string? BookingType { get; init; }
    public string? Status { get; init; }
    public string? MailStatus { get; init; }
    public string? ExpiresAt { get; init; }
    public string? SentAt { get; init; }
    public int? MailAttempts { get; init; }
    public int? ResendCount { get; init; }
    public string? LastError { get; init; }
    public string? CreatedBy { get; init; }
    public string? CreatedAt { get; init; }
    public string? RegisteredAt { get; init; }
    public bool CanResend { get; init; }
}

public sealed record InvitationPage
{
    public int Page { get; init; }
    public int PageSize { get; init; }
    public int Total { get; init; }
    public List<InvitationRow>? Rows { get; init; }
}

public sealed record InvitationSubmitRow(string? Email, string? Status, string? Message);

public sealed record InvitationSubmitResult
{
    public int Total { get; init; }
    public int Saved { get; init; }
    public int Skipped { get; init; }
    public int Invalid { get; init; }
    public List<InvitationSubmitRow>? Rows { get; init; }
}

public sealed record ResendOutcome(string? InvitationId, bool Success, string? Message);
