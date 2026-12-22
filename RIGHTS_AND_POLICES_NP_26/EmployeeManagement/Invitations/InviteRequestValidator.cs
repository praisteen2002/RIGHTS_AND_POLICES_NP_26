#nullable enable
using System.Text.RegularExpressions;
using Employee_Management.Operations.Validators;

namespace Employee_Management.Invitations;

/// <summary>One invitation entered on the Invite Employee screen (Single Invite: one; Multiple Invite: many, mobile empty).</summary>
public sealed record InviteEntry(string? Email, string? CountryCode, string? MobileNo);

/// <summary>Checked entry: Email / Mobile normalised when valid; Error = why it is not sent (null = valid).</summary>
public sealed record CheckedInvite(int Index, string Input, string? Email, string? Mobile, string? Error, bool Duplicate);

/// <summary>
/// Server-side rules for Single and Multiple Invite (port of the source InviteRequestValidator; the browser shows the same rules inline,
/// this is the authority). The CBT procedure checks the database again: registered employees, user logins, open invitations, the corporate.
/// </summary>
public static partial class InviteRequestValidator
{
    public const int MaxPerRequest = 1000;
    /// <summary>Mobile number without the country code: digits 0-9 only, 4 to 10 digits (optional field).</summary>
    public const int MobileMinDigits = 4, MobileMaxDigits = 10;
    public const int EmailMaxLength = 150;

    [GeneratedRegex(@"^\+[1-9]\d{0,3}$")]
    private static partial Regex CountryCode();

    public static IReadOnlyList<CheckedInvite> Check(IReadOnlyList<InviteEntry> entries)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var list = new List<CheckedInvite>(entries.Count);
        for (var i = 0; i < entries.Count; i++)
        {
            var e = entries[i] ?? new InviteEntry(null, null, null);
            var raw = e.Email ?? "";
            var email = raw.Trim();
            string? error = null, mobile = null;
            if (email.Length == 0) error = "Email address is required.";
            else if (email.IndexOfAny([' ', ',', ';', '\n', '\r', '\t']) >= 0 || email.Count(c => c == '@') != 1) error = "Enter one email address.";
            else if (email.Length > EmailMaxLength || !FieldRules.IsValidEmail(email)) error = "Email address is not valid.";

            if (error is null && !string.IsNullOrWhiteSpace(e.MobileNo))
            {
                var number = e.MobileNo.Trim();
                var code = string.IsNullOrWhiteSpace(e.CountryCode) ? null : e.CountryCode.Trim();
                if (code is null || !CountryCode().IsMatch(code)) error = "Choose a valid country code.";
                else if (!number.All(char.IsAsciiDigit)) error = "Mobile number may contain digits (0-9) only.";
                else if (number.Length is < MobileMinDigits or > MobileMaxDigits) error = $"Mobile number must have {MobileMinDigits} to {MobileMaxDigits} digits.";
                else mobile = $"{code} {number}";   // country code (separate, not counted) + digits, leading zeros kept
            }

            var duplicate = error is null && !seen.Add(email);
            list.Add(new CheckedInvite(i, raw.Length > 200 ? raw[..200] : raw, error is null ? email.ToLowerInvariant() : null, mobile,
                duplicate ? "Duplicate email in this list." : error, duplicate));
        }
        return list;
    }
}
