#nullable enable
using System.Net;
using System.Text.Json;
using Rights_And_Polices.Models;
using static Employee_Management.Invitations.CbtInvitationTransport;

namespace Employee_Management.Invitations;

/// <summary>
/// The public employee registration endpoints of the CBT service (contract section 4):
/// <c>POST api/public/employee-registration/{validate|options|submit}</c>. Anonymous: no Authorization header is sent; the invitation token
/// in the body is the only credential. Same base address as every CBT call (AppSettings:CbtServiceUrl). The token and the e-mail address
/// are never logged.
/// <list type="bullet">
/// <item><c>validate</c> {token} → {valid, reason, clientId, clientName, email, mobileNo, bookingType, expiresAt}</item>
/// <item><c>options</c> {token, kind:"ALL"} → {titles, genders, passengerTypes, countries, levels:[{levelMasterId, levelName, displayOrder, required, values}]}</item>
/// <item><c>submit</c> {token, employee:{…}} → {ok, empId}, or 400 {errors:[{field, message}]}</item>
/// </list>
/// </summary>
public sealed class CbtPublicRegistrationClient(ILogger<CbtPublicRegistrationClient> logger)
{
    public const string Base = "api/public/employee-registration/";

    public const string RouteMissingMessage = "Registration is not available yet. Please try again later or contact your administrator.";

    private static readonly TimeSpan CallTimeout = TimeSpan.FromSeconds(60);

    public async Task<RegistrationLink> ValidateAsync(string token, CancellationToken ct) =>
        Read<RegistrationLink>(await CallAsync("validate", new { token }, ct)) ?? new RegistrationLink { Valid = false, Reason = "INVALID" };

    /// <summary>The lookup lists of the form, normalised to [{code, name}] lists (missing lists come back empty: the page has defaults).</summary>
    public async Task<RegistrationOptions> OptionsAsync(string token, CancellationToken ct)
    {
        var e = await CallAsync("options", new { token, kind = "ALL" }, ct);
        if (e is not { ValueKind: JsonValueKind.Object } root) return new RegistrationOptions();
        return new RegistrationOptions
        {
            Titles = Codes(root, "titles"),
            Genders = Codes(root, "genders"),
            PassengerTypes = Codes(root, "passengerTypes"),
            Countries = Codes(root, "countries"),
            Levels = Levels(root)
        };
    }

    /// <summary>Saves the employee. Field refusals come back as <see cref="ServiceException"/> 400 with <see cref="ServiceException.Fields"/>.</summary>
    public async Task<RegistrationSubmitResult> SubmitAsync(string token, IReadOnlyDictionary<string, object?> employee, CancellationToken ct) =>
        Read<RegistrationSubmitResult>(await CallAsync("submit", new { token, employee }, ct)) ?? new RegistrationSubmitResult { Ok = true };

    private async Task<JsonElement?> CallAsync(string action, object body, CancellationToken ct)
    {
        HttpStatusCode status;
        string text;
        try
        {
            (status, text) = await SendAsync(Base + action, body, null, CallTimeout, ct);
        }
        catch (HttpRequestException ex)
        {
            logger.LogWarning("CBT public registration {Action} could not be sent: {Error}", action, ex.Message);
            throw new ServiceException(503, "We could not reach the registration service right now. Please try again in a few minutes.");
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new ServiceException(504, action == "submit"
                ? "The registration service did not answer in time. Open your invitation link again to check whether you are registered."
                : "The registration service did not answer in time. Please try again.");
        }

        if ((int)status is >= 200 and < 300) return Unwrap(Parse(text));
        if (status == HttpStatusCode.NotFound && !HasServiceError(text)) throw new ServiceException(503, RouteMissingMessage);
        logger.LogInformation("CBT public registration {Action} refused: HTTP {Status}", action, (int)status);
        var message = status == HttpStatusCode.TooManyRequests ? "Too many attempts. Please wait a minute and try again." : ErrorText(status, text);
        throw new ServiceException((int)status, message, ErrorFields(text));
    }

    // ------------------------------------------------------------------ lenient readers of the options answer

    private static bool Prop(JsonElement e, string name, out JsonElement value)
    {
        value = default;
        if (e.ValueKind != JsonValueKind.Object) return false;
        foreach (var p in e.EnumerateObject())
            if (string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase)) { value = p.Value; return true; }
        return false;
    }

    private static string? Text(JsonElement e, params string[] names)
    {
        foreach (var n in names)
            if (Prop(e, n, out var v) && v.ValueKind is not (JsonValueKind.Null or JsonValueKind.Undefined))
            {
                var s = v.ValueKind == JsonValueKind.String ? v.GetString() : v.GetRawText();
                if (!string.IsNullOrWhiteSpace(s)) return s.Trim();
            }
        return null;
    }

    /// <summary>[{code,name}] (also {value,label} / {id,name} or plain strings).</summary>
    private static List<RegistrationCode> Codes(JsonElement root, string name)
    {
        var list = new List<RegistrationCode>();
        if (!Prop(root, name, out var arr) || arr.ValueKind != JsonValueKind.Array) return list;
        foreach (var x in arr.EnumerateArray())
        {
            if (x.ValueKind == JsonValueKind.String) { var s = x.GetString(); if (!string.IsNullOrWhiteSpace(s)) list.Add(new RegistrationCode(s.Trim(), s.Trim())); continue; }
            var code = Text(x, "code", "value", "id");
            if (code is null) continue;
            list.Add(new RegistrationCode(code, Text(x, "name", "label", "text") ?? code, DialDigits(Text(x, "dial", "dialCode"))));
        }
        return list;
    }

    /// <summary>A dial code as digits only ("+91" and "91" both give "91"): the page adds the "+" itself (countries.json has no "+").</summary>
    private static string? DialDigits(string? dial)
    {
        var digits = dial is null ? "" : new string(dial.Where(char.IsAsciiDigit).ToArray());
        return digits.Length is > 0 and <= 4 ? digits : null;
    }

    private static List<RegistrationLevel> Levels(JsonElement root)
    {
        var list = new List<RegistrationLevel>();
        if (!Prop(root, "levels", out var arr) || arr.ValueKind != JsonValueKind.Array) return list;
        foreach (var x in arr.EnumerateArray())
        {
            var id = Text(x, "levelMasterId", "id", "code");
            if (id is null) continue;
            var order = int.TryParse(Text(x, "displayOrder"), out var o) ? o : list.Count + 1;
            var required = Text(x, "required", "isRequired", "mandatory") is { } r && (r.Equals("true", StringComparison.OrdinalIgnoreCase) || r is "1" or "Y" or "y");
            list.Add(new RegistrationLevel(id, Text(x, "levelName", "name") ?? id, order, required, Codes(x, "values")));
        }
        return [.. list.OrderBy(l => l.DisplayOrder)];
    }
}

public sealed record RegistrationLink
{
    public bool Valid { get; init; }
    public string? Reason { get; init; }
    public string? ClientId { get; init; }
    public string? ClientName { get; init; }
    public string? Email { get; init; }
    public string? MobileNo { get; init; }
    public string? BookingType { get; init; }
    public string? ExpiresAt { get; init; }
}

public sealed record RegistrationCode(string Code, string Name, string? Dial = null);

public sealed record RegistrationLevel(string LevelMasterId, string LevelName, int DisplayOrder, bool Required, List<RegistrationCode> Values);

public sealed record RegistrationOptions
{
    public List<RegistrationCode> Titles { get; init; } = [];
    public List<RegistrationCode> Genders { get; init; } = [];
    public List<RegistrationCode> PassengerTypes { get; init; } = [];
    public List<RegistrationCode> Countries { get; init; } = [];
    public List<RegistrationLevel> Levels { get; init; } = [];
}

public sealed record RegistrationSubmitResult
{
    public bool Ok { get; init; }
    public string? EmpId { get; init; }
}
