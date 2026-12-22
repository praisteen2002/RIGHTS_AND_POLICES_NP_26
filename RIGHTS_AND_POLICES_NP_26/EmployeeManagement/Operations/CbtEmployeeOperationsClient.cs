#nullable enable
using System.Buffers;
using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Services;
using Employee_Management.Operations.Services.Interfaces;
using Microsoft.Extensions.Options;
using Rights_And_Polices.Models;

namespace Employee_Management.Operations;

/// <summary>
/// The one backend of Employee Bulk Upload / Update / Transfer: the CBT service's <c>POST api/user/employee-operations/manage</c>
/// (CorporatePoliciesController, right SCREEN_CORPORATE_POLICY), called with the signed-in user's CBT token, like every other call of the
/// Rights &amp; Policies app (see Models/CbtService.cs). Tenant and user are always taken from the token by the service.
/// Replaces the source app's MasterDataCorporateApiClient (api/master/*) and BulkUploadServiceClient (api/employee/bulk-upload).
/// <list type="bullet">
/// <item>FETCH, <c>filter.kind</c>: GROUPS, CORPORATES {groupId}, CORPORATE {clientId}, CODES {clientId}, EMPLOYEES {clientId}, STATUSES.</item>
/// <item>INSERT: one batch, <c>data</c> = {batchId, uploadId, batchNumber, uploadType, clientCode, destinationClientCode?, hierarchyGroupWide, keys, records}.</item>
/// </list>
/// Errors come back as <see cref="ServiceException"/> (HTTP status + message). A 404 without a service error body means the CBT build does
/// not have the endpoint yet; it is reported as 503 with a message that says so.
/// </summary>
public sealed class CbtEmployeeOperationsClient(IOptions<UploadOptions> options, ILogger<CbtEmployeeOperationsClient> logger)
{
    public const string Screen = "employee-operations";
    public const string Endpoint = "api/user/" + Screen + "/manage";

    public const string RouteMissingMessage =
        "The CBT service does not offer employee operations yet (api/user/employee-operations/manage was not found). " +
        "Deploy the CBT update with this endpoint, then try again.";

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web) { Converters = { new LenientStringConverter() } };
    private static readonly TimeSpan FetchTimeout = TimeSpan.FromSeconds(120);
    private static HttpClient? _http;
    private static string? _httpFor;
    private static readonly Lock HttpSync = new();

    // ------------------------------------------------------------------ FETCH

    public async Task<IReadOnlyList<GroupDto>> FetchGroupsAsync(CancellationToken ct) =>
        Read<List<GroupDto>>(await FetchAsync("GROUPS", null, false, ct)) ?? [];

    public async Task<IReadOnlyList<ClientDto>> FetchCorporatesAsync(string groupId, CancellationToken ct) =>
        Read<List<ClientDto>>(await FetchAsync("CORPORATES", new { groupId }, false, ct)) ?? [];

    /// <summary>Corporates of any group whose name or code contains <paramref name="search"/> (first 20), that the user may see.</summary>
    public async Task<IReadOnlyList<ClientDto>> SearchCorporatesAsync(string search, CancellationToken ct) =>
        Read<List<ClientDto>>(await FetchAsync("CORPORATES", new { search }, false, ct)) ?? [];

    /// <summary>The corporate when the user may see it (F_USER_VISIBLE_CLIENTS and tenant); null when CBT answers 404.</summary>
    public async Task<ClientDto?> FetchCorporateAsync(string clientId, CancellationToken ct)
    {
        var e = await FetchAsync("CORPORATE", new { clientId }, true, ct);
        if (e is not { } el) return null;
        // One row; tolerate a one-element list.
        if (el.ValueKind == JsonValueKind.Array) el = el.EnumerateArray().FirstOrDefault();
        return el.ValueKind == JsonValueKind.Object ? el.Deserialize<ClientDto>(Json) : null;
    }

    public async Task<CodesDto?> FetchCodesAsync(string clientId, CancellationToken ct) =>
        Read<CodesDto>(await FetchAsync("CODES", new { clientId }, true, ct));

    public async Task<IReadOnlyList<EmployeeDto>> FetchEmployeesAsync(string clientId, CancellationToken ct) =>
        Read<List<EmployeeDto>>(await FetchAsync("EMPLOYEES", new { clientId }, false, ct)) ?? [];

    public async Task<IReadOnlyList<CodeDto>> FetchStatusesAsync(CancellationToken ct) =>
        Read<List<CodeDto>>(await FetchAsync("STATUSES", null, false, ct)) ?? [];

    private static T? Read<T>(JsonElement? e) => e is { } el && el.ValueKind is not (JsonValueKind.Null or JsonValueKind.Undefined) ? el.Deserialize<T>(Json) : default;

    /// <summary>One FETCH. <paramref name="notFoundIsNull"/>: a 404 refusal of the service (with its error body) answers null.</summary>
    private async Task<JsonElement?> FetchAsync(string kind, object? filter, bool notFoundIsNull, CancellationToken ct)
    {
        var f = new Dictionary<string, object?> { ["kind"] = kind };
        if (filter is not null)
            foreach (var p in JsonSerializer.SerializeToElement(filter, Json).EnumerateObject()) f[p.Name] = p.Value;
        var token = Token();

        HttpStatusCode status;
        string body;
        try
        {
            (status, body) = await SendAsync(new { flag = "FETCH", id = (string?)null, version = (string?)null, data = (object?)null, filter = f }, token, FetchTimeout, ct);
        }
        catch (HttpRequestException ex)
        {
            logger.LogWarning(ex, "CBT {Endpoint} FETCH {Kind} could not be sent", Endpoint, kind);
            throw new ServiceException(503, "The CBT service could not be reached. Please try again shortly.");
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new ServiceException(504, "The CBT service did not answer in time.");
        }

        if ((int)status is >= 200 and < 300) return Unwrap(Parse(body));
        if (status == HttpStatusCode.NotFound)
        {
            if (!HasServiceError(body)) throw new ServiceException(503, RouteMissingMessage);
            if (notFoundIsNull) return null;
        }
        logger.LogInformation("CBT {Endpoint} FETCH {Kind} refused: HTTP {Status}", Endpoint, kind, (int)status);
        throw new ServiceException((int)status, ErrorText(status, body));
    }

    // ------------------------------------------------------------------ INSERT (one batch)

    /// <summary>
    /// Sends one batch (port of the source BulkUploadServiceClient): timeouts and service errors are retried with the SAME batch id, which
    /// the service processes at most once. A refusal before anything was written (400, 401, 403, missing endpoint) fails every record;
    /// a batch that may have reached the database without a usable reply throws <see cref="Models.Api.UncertainOutcomeException"/>.
    /// </summary>
    public async Task<BatchSubmitResult> SubmitBatchAsync(LegacyBatchPayload payload)
    {
        if (payload.BatchId is null || payload.ClientCode is null) throw new InvalidOperationException("Batch identity is missing.");
        var token = Token();
        var data = new JsonObject
        {
            ["batchId"] = payload.BatchId,
            ["uploadId"] = payload.UploadId,
            ["batchNumber"] = payload.BatchNumber,
            ["uploadType"] = payload.UploadType,
            ["clientCode"] = payload.ClientCode,
            ["destinationClientCode"] = payload.DestinationClientCode,
            ["hierarchyGroupWide"] = payload.HierarchyGroupWide,
            ["keys"] = new JsonArray([.. payload.Keys.Select(k => (JsonNode?)JsonValue.Create(k))]),
            ["records"] = JsonNode.Parse(payload.InputDet)
        };
        var request = new JsonObject { ["flag"] = "INSERT", ["id"] = null, ["version"] = null, ["data"] = data, ["filter"] = null };

        var attempts = options.Value.SubmitRetryCount + 1;
        var timeout = TimeSpan.FromSeconds(options.Value.SubmitTimeoutSeconds);
        var reachedService = false;
        string? lastError = null;

        for (var attempt = 1; attempt <= attempts; attempt++)
        {
            if (attempt > 1) await Task.Delay(TimeSpan.FromSeconds(2 * (attempt - 1)), CancellationToken.None);
            try
            {
                var sw = Stopwatch.StartNew();
                // Not cancellable once sent: aborting mid-request would leave the database outcome uncertain.
                var (status, body) = await SendAsync(request, token, timeout, CancellationToken.None);
                reachedService = true;
                if ((int)status is >= 200 and < 300)
                {
                    var response = (Unwrap(Parse(body)) is { } el ? el.Deserialize<BatchResponse>(Json) : null)
                        ?? throw new JsonException("Empty response.");
                    logger.LogInformation("CBT batch {BatchId}: {Ok} succeeded, {Failed} failed; API {ApiMs} ms, service {Ms} ms, database {DbMs} ms{Repeat}",
                        response.BatchId, response.Succeeded, response.Failed, sw.ElapsedMilliseconds, response.ProcessingMs, response.DbMs,
                        response.AlreadyProcessed ? " (stored outcome of an earlier request)" : "");
                    // Employee Update / Transfer: a saved row keeps its note ("No changes …", "Transferred from … to …").
                    var keepNotes = payload.UploadType is "UE" or "UEH" or "UES" or "TE" or "TEH";
                    return Map(response, payload.Keys.Count, keepNotes) with { ApiMs = sw.ElapsedMilliseconds, DbMs = response.DbMs };
                }
                var problem = ErrorText(status, body);
                // Refused before anything was written.
                if (status == HttpStatusCode.NotFound && !HasServiceError(body)) return FailAll(payload.Keys.Count, RouteMissingMessage);
                if (status is HttpStatusCode.BadRequest or HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.NotFound)
                    return FailAll(payload.Keys.Count, $"Rejected by the upload service: {problem}");
                lastError = $"The upload service returned {(int)status}: {problem}";
            }
            catch (HttpRequestException ex) when (ex.HttpRequestError == HttpRequestError.ConnectionError)
            {
                lastError = "The CBT service is unavailable.";
            }
            catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or JsonException)
            {
                reachedService = true;
                lastError = ex is OperationCanceledException ? "The CBT service timed out." : "The upload service response could not be read.";
            }
            logger.LogWarning("Batch {BatchId} attempt {Attempt}/{Attempts} failed: {Error}", payload.BatchId, attempt, attempts, lastError);
        }

        // Never connected: nothing can have been saved.
        if (!reachedService)
            return FailAll(payload.Keys.Count, "The CBT service is unavailable. Nothing was saved; retry these records.");
        throw new Models.Api.UncertainOutcomeException($"{lastError} The batch was resent with the same batch id {attempts} time(s); its outcome is unknown.");
    }

    private static BatchSubmitResult Map(BatchResponse body, int count, bool keepSuccessNotes)
    {
        var outcomes = new (RecordOutcome, string?)[count];
        Array.Fill(outcomes, (RecordOutcome.Unknown, "The service did not report a result for this record."));
        foreach (var r in body.Results ?? [])
            if (r.Seq >= 0 && r.Seq < count)
                outcomes[r.Seq] = string.Equals(r.Status, "Success", StringComparison.OrdinalIgnoreCase)
                    ? (RecordOutcome.Success, keepSuccessNotes ? r.Message : null)
                    : (RecordOutcome.Failed, r.Message ?? "Invalid Request");
        return new BatchSubmitResult(outcomes);
    }

    private static BatchSubmitResult FailAll(int count, string message) =>
        new(Enumerable.Repeat((RecordOutcome.Failed, (string?)message), count).ToList());

    // ------------------------------------------------------------------ transport

    /// <summary>The signed-in user's CBT token (Authorization header or the RP_CBT_TOKEN cookie), as every CBT call of the app uses.</summary>
    private static string Token() =>
        CbtService.CurrentToken() ?? throw new ServiceException(401, "Sign in to CBT first: this app works with your CBT sign-in (no token was sent).");

    private static HttpClient Http
    {
        get
        {
            var url = (AppConfig.CbtServiceUrl ?? "").Trim();
            if (url.Length == 0)
                throw new ServiceException(503, AppConfig.NoCbtServiceUrl);
            lock (HttpSync)
            {
                if (_http is null || _httpFor != url)
                {
                    // Time limits are set per call (fetch: 2 minutes; batch: BulkUpload:SubmitTimeoutSeconds).
                    _http = new HttpClient { BaseAddress = new Uri(url.EndsWith('/') ? url : url + "/"), Timeout = Timeout.InfiniteTimeSpan };
                    _httpFor = url;
                }
                return _http;
            }
        }
    }

    private static async Task<(HttpStatusCode Status, string Body)> SendAsync(object request, string token, TimeSpan timeout, CancellationToken ct)
    {
        using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        cts.CancelAfter(timeout);
        using var msg = new HttpRequestMessage(HttpMethod.Post, Endpoint);
        msg.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        msg.Content = new StringContent(request is JsonNode node ? node.ToJsonString(Json) : JsonSerializer.Serialize(request, Json), Encoding.UTF8, "application/json");
        using var resp = await Http.SendAsync(msg, cts.Token);
        var body = await resp.Content.ReadAsStringAsync(cts.Token);
        return (resp.StatusCode, body);
    }

    private static JsonElement? Parse(string body) =>
        string.IsNullOrWhiteSpace(body) ? null : JsonDocument.Parse(body).RootElement.Clone();

    /// <summary>The answer itself; tolerates a {"data": …} wrapper.</summary>
    private static JsonElement? Unwrap(JsonElement? e)
    {
        if (e is not { ValueKind: JsonValueKind.Object } el) return e;
        JsonElement? data = null;
        var count = 0;
        foreach (var p in el.EnumerateObject())
        {
            count++;
            if (string.Equals(p.Name, "data", StringComparison.OrdinalIgnoreCase)) data = p.Value;
        }
        return data is not null && count <= 2 ? data : el;
    }

    /// <summary>True when the body is a refusal of the service itself ({"errors":[{field,message}]} or a plain message), not an unknown route.</summary>
    private static bool HasServiceError(string body)
    {
        if (string.IsNullOrWhiteSpace(body)) return false;
        try
        {
            var root = JsonDocument.Parse(body).RootElement;
            if (root.ValueKind == JsonValueKind.String) return !string.IsNullOrWhiteSpace(root.GetString());
            return root.ValueKind == JsonValueKind.Object && root.TryGetProperty("errors", out var errors) && errors.ValueKind == JsonValueKind.Array
                && errors.EnumerateArray().Any(x => x.ValueKind == JsonValueKind.Object && x.TryGetProperty("message", out _));
        }
        catch (JsonException) { return false; }
    }

    /// <summary>The service's message (errors[].message, detail, title or a plain string), else a generic text per status. No body is logged.</summary>
    private static string ErrorText(HttpStatusCode status, string body)
    {
        try
        {
            if (!string.IsNullOrWhiteSpace(body))
            {
                var root = JsonDocument.Parse(body).RootElement;
                if (root.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(root.GetString())) return root.GetString()!;
                if (root.ValueKind == JsonValueKind.Object)
                {
                    if (root.TryGetProperty("errors", out var errors) && errors.ValueKind == JsonValueKind.Array)
                    {
                        var lines = errors.EnumerateArray()
                            .Select(x => x.ValueKind == JsonValueKind.Object && x.TryGetProperty("message", out var m) && m.ValueKind == JsonValueKind.String ? m.GetString() : null)
                            .Where(m => !string.IsNullOrWhiteSpace(m)).ToList();
                        if (lines.Count > 0) return string.Join(" ", lines);
                    }
                    if (root.TryGetProperty("detail", out var d) && d.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(d.GetString())) return d.GetString()!;
                    if (root.TryGetProperty("title", out var t) && t.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(t.GetString())) return t.GetString()!;
                }
            }
        }
        catch (JsonException)
        {
            var text = body.Trim();
            if (text.Length is > 0 and < 300 && !text.StartsWith('<')) return text;
        }
        return status switch
        {
            HttpStatusCode.Unauthorized => "Your CBT sign-in has expired or is not valid. Sign in to CBT again.",
            HttpStatusCode.Forbidden => "You do not have the Corporate Policy screen right in CBT.",
            HttpStatusCode.Conflict => "The batch is being processed by another request. Please try again.",
            _ => $"The CBT service refused the request (HTTP {(int)status})."
        };
    }

    // ------------------------------------------------------------------ answers (camelCase, same shapes as the source api/master/*)

    public sealed record GroupDto(string GroupId, string GroupName, int ClientCount);

    public sealed record ClientDto(string ClientId, string ClientName, string? TenantId, string? GroupId, string? GroupName, string? ClientType, string? BranchId);

    public sealed record CodeDto(string Code, string Name);

    public sealed record LevelDto(string LevelMasterId, string LevelName, int DisplayOrder, List<CodeDto>? Values);

    public sealed record CodesDto(List<CodeDto>? OrgUnits, List<CodeDto>? Grades, List<CodeDto>? Products, List<LevelDto>? Levels, List<CodeDto>? Approvers);

    public sealed record EmployeeDto(string Email, string? EmployeeCode, string? Status, string? LoginStatus = null);

    /// <summary>Ids such as clientId / levelMasterId may come as JSON numbers; they are read as text.</summary>
    private sealed class LenientStringConverter : System.Text.Json.Serialization.JsonConverter<string>
    {
        public override string? Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options) => reader.TokenType switch
        {
            JsonTokenType.String => reader.GetString(),
            JsonTokenType.Number => Encoding.UTF8.GetString(reader.HasValueSequence ? reader.ValueSequence.ToArray() : reader.ValueSpan.ToArray()),
            JsonTokenType.True => "true",
            JsonTokenType.False => "false",
            JsonTokenType.Null => null,
            _ => throw new JsonException("A text value was expected.")
        };

        public override void Write(Utf8JsonWriter writer, string value, JsonSerializerOptions options) => writer.WriteStringValue(value);
    }

    private sealed record RecordResult(int Seq, string? Key, string? Status, string? Message);

    private sealed record BatchResponse(string? BatchId, string? Status, int Total, int Succeeded, int Failed, long ProcessingMs,
        long DbMs, bool AlreadyProcessed, string? Error, List<RecordResult>? Results);
}
