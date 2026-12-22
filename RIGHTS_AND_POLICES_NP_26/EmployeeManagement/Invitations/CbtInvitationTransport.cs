#nullable enable
using System.Buffers;
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Rights_And_Polices.Models;

namespace Employee_Management.Invitations;

/// <summary>
/// The HTTP plumbing shared by <see cref="CbtEmployeeInvitationsClient"/> (signed-in, the user's CBT token) and
/// <see cref="CbtPublicRegistrationClient"/> (anonymous, no token): the same base address as every CBT call of the app
/// (AppSettings:CbtServiceUrl), JSON in camelCase, and the service's error bodies read into a message plus field errors.
/// Bodies are never logged (they carry e-mail addresses and invitation tokens).
/// </summary>
internal static class CbtInvitationTransport
{
    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        Converters = { new LenientStringConverter(), new LenientBoolConverter() },
        DefaultIgnoreCondition = JsonIgnoreCondition.Never
    };

    private static HttpClient? _http;
    private static string? _httpFor;
    private static readonly Lock HttpSync = new();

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
                    // Time limits are set per call.
                    _http = new HttpClient { BaseAddress = new Uri(url.EndsWith('/') ? url : url + "/"), Timeout = Timeout.InfiniteTimeSpan };
                    _httpFor = url;
                }
                return _http;
            }
        }
    }

    /// <summary>POSTs <paramref name="request"/> as JSON; <paramref name="token"/> null = no Authorization header (public endpoints).</summary>
    public static async Task<(HttpStatusCode Status, string Body)> SendAsync(string path, object request, string? token, TimeSpan timeout, CancellationToken ct)
    {
        using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        cts.CancelAfter(timeout);
        using var msg = new HttpRequestMessage(HttpMethod.Post, path);
        if (token is not null) msg.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        msg.Content = new StringContent(JsonSerializer.Serialize(request, Json), Encoding.UTF8, "application/json");
        using var resp = await Http.SendAsync(msg, cts.Token);
        var body = await resp.Content.ReadAsStringAsync(cts.Token);
        return (resp.StatusCode, body);
    }

    public static JsonElement? Parse(string body)
    {
        if (string.IsNullOrWhiteSpace(body)) return null;
        try { return JsonDocument.Parse(body).RootElement.Clone(); }
        catch (JsonException) { return null; }
    }

    /// <summary>The answer itself; tolerates a {"data": …} wrapper.</summary>
    public static JsonElement? Unwrap(JsonElement? e)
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

    public static T? Read<T>(JsonElement? e) =>
        e is { } el && el.ValueKind is not (JsonValueKind.Null or JsonValueKind.Undefined) ? el.Deserialize<T>(Json) : default;

    /// <summary>True when the body is a refusal of the service itself ({"errors":[{field,message}]} or a plain message), not an unknown route.</summary>
    public static bool HasServiceError(string body)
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

    /// <summary>The service's message (errors[].message, detail, title or a plain string), else a generic text per status.</summary>
    public static string ErrorText(HttpStatusCode status, string body)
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
                            .Where(m => !string.IsNullOrWhiteSpace(m)).Distinct().ToList();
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
            HttpStatusCode.TooManyRequests => "Too many requests. Please wait a minute and try again.",
            _ => $"The CBT service refused the request (HTTP {(int)status})."
        };
    }

    /// <summary>The field errors of a refusal ({"errors":[{"field","message"}]}); empty when it names none.</summary>
    public static Dictionary<string, string> ErrorFields(string body)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            if (string.IsNullOrWhiteSpace(body)) return result;
            var root = JsonDocument.Parse(body).RootElement;
            if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty("errors", out var errors) && errors.ValueKind == JsonValueKind.Array)
                foreach (var e in errors.EnumerateArray())
                {
                    if (e.ValueKind != JsonValueKind.Object) continue;
                    var f = e.TryGetProperty("field", out var fv) && fv.ValueKind == JsonValueKind.String ? fv.GetString() : null;
                    var m = e.TryGetProperty("message", out var mv) && mv.ValueKind == JsonValueKind.String ? mv.GetString() : null;
                    if (!string.IsNullOrEmpty(f) && !string.IsNullOrEmpty(m)) result.TryAdd(f, m);
                }
        }
        catch (JsonException) { }
        return result;
    }

    /// <summary>Ids, dates and counts may come as JSON numbers or strings; text fields are read as text either way.</summary>
    private sealed class LenientStringConverter : JsonConverter<string>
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

    /// <summary>Flags may come as true/false, 1/0 or "Y"/"N".</summary>
    private sealed class LenientBoolConverter : JsonConverter<bool>
    {
        public override bool Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options) => reader.TokenType switch
        {
            JsonTokenType.True => true,
            JsonTokenType.False or JsonTokenType.Null => false,
            JsonTokenType.Number => reader.TryGetInt64(out var n) && n != 0,
            JsonTokenType.String => reader.GetString()?.Trim().ToUpperInvariant() is "Y" or "YES" or "TRUE" or "1",
            _ => throw new JsonException("A true/false value was expected.")
        };

        public override void Write(Utf8JsonWriter writer, bool value, JsonSerializerOptions options) => writer.WriteBooleanValue(value);
    }
}
