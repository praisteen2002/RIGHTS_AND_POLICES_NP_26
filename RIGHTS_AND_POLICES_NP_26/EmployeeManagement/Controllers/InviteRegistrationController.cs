#nullable enable
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
using Employee_Management.Invitations;
using Employee_Management.Operations.Validators;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;
using Rights_And_Polices.Models;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// The public employee registration page, opened from the invitation e-mail (/Invite/Register?token=…). Anonymous: the invited employee
    /// is not an app user and has no CBT sign-in. The token is moved at once into an encrypted, time-limited, HttpOnly cookie and the page
    /// redirects to /Invite/Register, so it never stays in the address bar, history or Referer. Corporate and e-mail come from CBT
    /// <c>validate</c> and are shown locked; CBT <c>submit</c> takes them from the invitation, never from the form. The POST is anti-forgery
    /// checked (EmployeeManagementSetup convention) and rate limited per address. The token is never logged.
    /// </summary>
    [AllowAnonymous]
    [Route("Invite/Register")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public sealed partial class InviteRegistrationController(CbtPublicRegistrationClient api, RegistrationLookups lookups, IDataProtectionProvider protection,
        IOptions<InviteRegistrationOptions> options, ILogger<InviteRegistrationController> logger) : Controller
    {
        private const string CookieName = "__inv_reg";
        private const string CookiePath = "/Invite";

        private ITimeLimitedDataProtector Protector =>
            protection.CreateProtector("Employee_Management.InviteRegistration.Token.v1").ToTimeLimitedDataProtector();

        [GeneratedRegex(@"^[A-Za-z0-9_\-]{20,200}={0,2}$")]
        private static partial Regex TokenShape();

        [HttpGet("")]
        [EnableRateLimiting(InvitationSetup.RateLimitRegisterPage)]
        public async Task<IActionResult> Register(string? token, CancellationToken ct)
        {
            Response.Headers["Referrer-Policy"] = "no-referrer";
            Response.Headers["X-Robots-Tag"] = "noindex, nofollow";
            if (token is not null)
            {
                // Keep the token out of the address bar: remember it (encrypted) and reload without it.
                if (TokenShape().IsMatch(token)) SetTokenCookie(token);
                else DeleteTokenCookie();
                return RedirectToAction(nameof(Register), new { token = (string?)null });
            }

            var model = new RegisterViewModel { LoginUrl = SafeUrl(options.Value.LoginUrl) };
            var saved = ReadTokenCookie();
            if (saved is null) return View("Register", model with { State = "INVALID" });

            RegistrationLink link;
            try { link = await api.ValidateAsync(saved, ct); }
            catch (ServiceException ex)
            {
                logger.LogWarning("Invitation link check failed: HTTP {Status}", ex.Status);   // never the token
                if (ex.Status is 400 or 404 or 410) { DeleteTokenCookie(); return View("Register", model with { State = "INVALID" }); }
                return View("Register", model with { State = "UNAVAILABLE", Message = ex.Message });
            }
            if (!link.Valid)
            {
                DeleteTokenCookie();
                var reason = (link.Reason ?? "INVALID").Trim().ToUpperInvariant();
                return View("Register", model with { State = reason is "EXPIRED" or "USED" or "CORPORATE_INACTIVE" or "ALREADY_REGISTERED" ? reason : "INVALID" });
            }

            RegistrationOptions lists;
            var listsMissing = false;
            try { lists = await api.OptionsAsync(saved, ct); }
            catch (ServiceException ex)
            {
                logger.LogWarning("Registration options could not be loaded: HTTP {Status}", ex.Status);
                lists = new RegistrationOptions();
                listsMissing = true;
            }
            return View("Register", model with
            {
                State = "FORM", Link = link, Options = Complete(lists), OptionsMissing = listsMissing, States = lookups.States
            });
        }

        /// <summary>Saves the registration through CBT submit. Answers {ok, message?, fields?:{name: message}} (fields use the form's names).</summary>
        [HttpPost("Submit")]
        [EnableRateLimiting(InvitationSetup.RateLimitRegisterSubmit)]
        [RequestSizeLimit(64_000)]
        public async Task<IActionResult> Submit([FromBody] RegistrationInput? input, CancellationToken ct)
        {
            var saved = ReadTokenCookie();
            if (saved is null) return Answer(410, "Your registration session has ended. Open the link in your invitation e-mail again.", reason: "INVALID");
            if (input is null) return Answer(400, "The form could not be read. Please try again.");

            var fields = Check(input);
            if (fields.Count > 0) return Answer(400, "Please correct the highlighted fields.", fields);

            try
            {
                var result = await api.SubmitAsync(saved, ToEmployee(input), ct);
                if (!result.Ok) return Answer(400, "Your registration could not be saved. Please check the form and try again.");
                DeleteTokenCookie();
                logger.LogInformation("Invitation registration completed");
                return Json(new { ok = true, loginUrl = SafeUrl(options.Value.LoginUrl) });
            }
            catch (ServiceException ex) when (ex.Status is 400 or 409 or 410 or 422)
            {
                var mapped = ex.Fields.Where(f => !string.IsNullOrEmpty(f.Key))
                    .GroupBy(f => FormName(f.Key)).ToDictionary(g => g.Key, g => g.First().Value);
                // A token CBT no longer accepts (used, expired, revoked) ends the session: 410, a "token" field error, or a reason code.
                var reason = ex.Status == 410 || ex.Fields.Keys.Any(k => k.EndsWith("token", StringComparison.OrdinalIgnoreCase)) ? ReasonOf(ex.Message) ?? "INVALID"
                    : mapped.Count == 0 ? ReasonOf(ex.Message) : null;
                mapped.Remove("Token");
                if (reason is not null) DeleteTokenCookie();
                return Answer(400, mapped.Count > 0 ? "Please correct the highlighted fields." : ex.Message, mapped, reason);
            }
            catch (ServiceException ex)
            {
                logger.LogWarning("Invitation registration failed: HTTP {Status}", ex.Status);
                return Answer(ex.Status == 429 ? 429 : 503, ex.Message);
            }
        }

        // ------------------------------------------------------------------ token cookie

        private void SetTokenCookie(string token)
        {
            var minutes = Math.Clamp(options.Value.TokenCookieMinutes, 10, 24 * 60);
            Response.Cookies.Append(CookieName, Protector.Protect(token, TimeSpan.FromMinutes(minutes)), new CookieOptions
            {
                HttpOnly = true, Secure = Request.IsHttps, Path = CookiePath, IsEssential = true,
                // Lax: the link is opened from a mail client (a cross-site navigation); Strict would drop the cookie on the redirect.
                SameSite = SameSiteMode.Lax, MaxAge = TimeSpan.FromMinutes(minutes)
            });
        }

        private string? ReadTokenCookie()
        {
            var raw = Request.Cookies[CookieName];
            if (string.IsNullOrEmpty(raw)) return null;
            try { return Protector.Unprotect(raw); }
            catch (System.Security.Cryptography.CryptographicException) { DeleteTokenCookie(); return null; }
        }

        private void DeleteTokenCookie() =>
            Response.Cookies.Delete(CookieName, new CookieOptions { Path = CookiePath, HttpOnly = true, Secure = Request.IsHttps, SameSite = SameSiteMode.Lax });

        // ------------------------------------------------------------------ helpers

        private JsonResult Answer(int status, string message, Dictionary<string, string>? fields = null, string? reason = null) =>
            new(new { ok = false, message, fields = fields ?? [], reason }) { StatusCode = status };

        /// <summary>A reason code (as CBT validate names them, upper case) in a refusal message; null when there is none.</summary>
        private static string? ReasonOf(string message) =>
            ReasonCode().Match(message ?? "") is { Success: true } m ? m.Groups[1].Value : null;

        [GeneratedRegex(@"\b(EXPIRED|USED|ALREADY_REGISTERED|CORPORATE_INACTIVE|INVALID|REVOKED)\b")]
        private static partial Regex ReasonCode();

        private static string? SafeUrl(string? url) =>
            Uri.TryCreate(url, UriKind.Absolute, out var u) && (u.Scheme == Uri.UriSchemeHttps || u.Scheme == Uri.UriSchemeHttp) ? u.ToString() : null;

        /// <summary>Defaults for lists CBT did not send (the same values as the Employee Creation form).</summary>
        private RegistrationOptions Complete(RegistrationOptions o) => o with
        {
            Titles = o.Titles.Count > 0 ? o.Titles : [new("Mr.", "Mr."), new("Mrs.", "Mrs."), new("Ms.", "Ms."), new("Dr.", "Dr.")],
            Genders = o.Genders.Count > 0 ? o.Genders : [new("Male", "Male"), new("Female", "Female"), new("Other", "Other")],
            PassengerTypes = o.PassengerTypes.Count > 0 ? o.PassengerTypes : [new("None", "None"), new("VIP", "VIP"), new("CIP", "CIP")],
            Countries = o.Countries.Count > 0
                ? [.. o.Countries.Select(c => c.Dial is null ? c with { Dial = lookups.Countries.FirstOrDefault(x => x.Code.Equals(c.Code, StringComparison.OrdinalIgnoreCase))?.Dial } : c)]
                : [.. lookups.Countries]
        };

        /// <summary>CBT field names (P_EMP_V1_SAVE parameters, maybe prefixed "employee.") → the form's field names.</summary>
        private static string FormName(string field)
        {
            var f = field.StartsWith("employee.", StringComparison.OrdinalIgnoreCase) ? field[9..] : field;
            if (f.StartsWith("data.", StringComparison.OrdinalIgnoreCase)) f = f[5..];
            return f.ToLowerInvariant() switch
            {
                "phone" => "MobileNumber",
                "altemail" => "AlternateEmail",
                "officephone" => "OfficeContactNumber",
                "emergencyrelation" => "EmergencyRelationship",
                "address" => "AddressLine1",
                "meal" => "MealPreference",
                "nctype" => "NameConfirmationType",
                "hierarchy" => "Hierarchy",
                _ => f.Length > 0 ? char.ToUpperInvariant(f[0]) + f[1..] : f
            };
        }

        [GeneratedRegex(@"^[A-Za-z][A-Za-z .'\-]*$")] private static partial Regex NamePattern();
        [GeneratedRegex(@"^[A-Za-z0-9][A-Za-z0-9 ._/\-]*$")] private static partial Regex CodePattern();
        [GeneratedRegex(@"^\+[1-9]\d{0,3}$")] private static partial Regex DialPattern();
        [GeneratedRegex(@"^[0-9]{6,12}$")] private static partial Regex PhonePattern();
        [GeneratedRegex(@"^[0-9]{1,15}$")] private static partial Regex OfficePattern();
        [GeneratedRegex(@"^[1-9][0-9]{5}$")] private static partial Regex IndiaPin();
        [GeneratedRegex(@"^[A-Za-z0-9 \-]{3,10}$")] private static partial Regex OtherPin();

        /// <summary>The same rules as the Employee Creation form (required fields, patterns, lengths); CBT checks again.</summary>
        private static Dictionary<string, string> Check(RegistrationInput m)
        {
            var e = new Dictionary<string, string>();
            void Req(string name, string? v, string label) { if (string.IsNullOrWhiteSpace(v)) e.TryAdd(name, label + " is required."); }
            void Max(string name, string? v, int max, string label) { if (v is not null && v.Trim().Length > max) e.TryAdd(name, $"{label} can have at most {max} characters."); }
            void Pat(string name, string? v, Regex rx, string msg) { if (!string.IsNullOrWhiteSpace(v) && !rx.IsMatch(v.Trim())) e.TryAdd(name, msg); }
            const string letters = "Use letters only (spaces, dot, apostrophe and hyphen are allowed).";

            Req("Title", m.Title, "Title"); Max("Title", m.Title, 10, "Title");
            Req("FirstName", m.FirstName, "First name"); Max("FirstName", m.FirstName, 30, "First name"); Pat("FirstName", m.FirstName, NamePattern(), letters);
            Req("LastName", m.LastName, "Last name"); Max("LastName", m.LastName, 30, "Last name"); Pat("LastName", m.LastName, NamePattern(), letters);
            Req("Gender", m.Gender, "Gender"); Max("Gender", m.Gender, 10, "Gender");
            Req("Nationality", m.Nationality, "Nationality"); Max("Nationality", m.Nationality, 3, "Nationality");
            Req("PassengerType", m.PassengerType, "Passenger type"); Max("PassengerType", m.PassengerType, 10, "Passenger type");
            Req("EmployeeCode", m.EmployeeCode, "Employee code"); Max("EmployeeCode", m.EmployeeCode, 15, "Employee code");
            Pat("EmployeeCode", m.EmployeeCode, CodePattern(), "Use letters, numbers, space, dot, slash, hyphen or underscore.");

            var today = DateTime.Today;
            if (m.DateOfBirth is not { } dob) e.TryAdd("DateOfBirth", "Date of birth is required.");
            else if (dob.Date >= today || dob.Year < 1900) e.TryAdd("DateOfBirth", "Enter a valid date of birth in the past.");
            if (m.DateOfJoining is { } doj)
            {
                if (doj.Date > today || doj.Year < 1950) e.TryAdd("DateOfJoining", "Enter a valid date of joining.");
                else if (m.DateOfBirth is { } b && doj.Date <= b.Date) e.TryAdd("DateOfJoining", "Date of joining must be after the date of birth.");
            }

            if (!string.IsNullOrWhiteSpace(m.AlternateEmail) && (m.AlternateEmail.Trim().Length > 100 || !FieldRules.IsValidEmail(m.AlternateEmail.Trim())))
                e.TryAdd("AlternateEmail", "Enter a valid email address.");
            if (!string.IsNullOrWhiteSpace(m.MobileNumber))
            {
                Pat("MobileNumber", m.MobileNumber, PhonePattern(), "Enter 6–12 digits without spaces or the country code.");
                if (string.IsNullOrWhiteSpace(m.MobileCountryCode) || !DialPattern().IsMatch(m.MobileCountryCode.Trim())) e.TryAdd("MobileNumber", "Choose a valid country code.");
            }
            Pat("OfficeContactNumber", m.OfficeContactNumber, OfficePattern(), "Use digits only (max 15).");
            Max("EmergencyName", m.EmergencyName, 100, "Emergency contact name"); Pat("EmergencyName", m.EmergencyName, NamePattern(), letters);
            Max("EmergencyRelationship", m.EmergencyRelationship, 20, "Relationship");
            if (!string.IsNullOrWhiteSpace(m.EmergencyPhone))
            {
                Pat("EmergencyPhone", m.EmergencyPhone, PhonePattern(), "Enter 6–12 digits without spaces or the country code.");
                if (string.IsNullOrWhiteSpace(m.EmergencyCountryCode) || !DialPattern().IsMatch(m.EmergencyCountryCode.Trim())) e.TryAdd("EmergencyPhone", "Choose a valid country code.");
                if (m.EmergencyPhone.Trim() == m.MobileNumber?.Trim() && m.EmergencyCountryCode?.Trim() == m.MobileCountryCode?.Trim())
                    e.TryAdd("EmergencyPhone", "Use a different number from your own mobile.");
            }

            Req("AddressLine1", m.AddressLine1, "Address line 1"); Max("AddressLine1", m.AddressLine1, 100, "Address line 1");
            Max("AddressLine2", m.AddressLine2, 100, "Address line 2"); Max("AddressLandmark", m.AddressLandmark, 100, "Landmark");
            Req("AddressCity", m.AddressCity, "City"); Max("AddressCity", m.AddressCity, 60, "City"); Pat("AddressCity", m.AddressCity, NamePattern(), "Use letters only.");
            Req("AddressCountry", m.AddressCountry, "Country"); Max("AddressCountry", m.AddressCountry, 3, "Country");
            Req("AddressState", m.AddressState, "State"); Max("AddressState", m.AddressState, 60, "State");
            Req("AddressPin", m.AddressPin, "PIN code");
            Pat("AddressPin", m.AddressPin, string.Equals(m.AddressCountry, "IN", StringComparison.OrdinalIgnoreCase) ? IndiaPin() : OtherPin(),
                string.Equals(m.AddressCountry, "IN", StringComparison.OrdinalIgnoreCase) ? "Enter the 6-digit PIN code." : "Enter a valid postal code.");
            if (m.AddressType is not ("HOME" or "BUSINESS")) e.TryAdd("AddressType", "Address type is required.");

            if (!string.IsNullOrEmpty(m.NameConfirmationType) && m.NameConfirmationType is not ("Domestic" or "International"))
                e.TryAdd("NameConfirmationType", "Choose a name source.");
            Max("NcTitle", m.NcTitle, 10, "Title");
            Max("NcFirstName", m.NcFirstName, 30, "First name"); Pat("NcFirstName", m.NcFirstName, NamePattern(), "Use letters only.");
            Max("NcLastName", m.NcLastName, 30, "Last name"); Pat("NcLastName", m.NcLastName, NamePattern(), "Use letters only.");

            if (!string.IsNullOrEmpty(m.MealPreference) && m.MealPreference is not ("VEG" or "NVEG")) e.TryAdd("MealPreference", "Choose a meal preference.");
            foreach (var (name, p) in new[] { ("SeatWindowPriority", m.SeatWindowPriority), ("SeatMiddlePriority", m.SeatMiddlePriority), ("SeatAislePriority", m.SeatAislePriority) })
                if (!string.IsNullOrEmpty(p) && p is not ("P1" or "P2" or "P3")) e.TryAdd(name, "Choose a priority.");

            if (m.Attributes is { Count: > 30 }) e.TryAdd("Hierarchy", "Too many hierarchy values.");
            foreach (var a in m.Attributes ?? [])
                if (a.Key is not { Length: > 0 and <= 50 } || a.Value is { Length: > 100 }) { e.TryAdd("Hierarchy", "A hierarchy value is not valid."); break; }
            return e;
        }

        /// <summary>
        /// The <c>employee</c> object of CBT submit: the P_EMP_V1_SAVE parameters a self-registering employee may fill, named as
        /// CbtEmployeeRepository names them. ClientId and Email are not sent (CBT takes them from the invitation); neither are the
        /// administrator-only fields (book type, user type, allow login, approvals, documents, train login).
        /// </summary>
        private static Dictionary<string, object?> ToEmployee(RegistrationInput m)
        {
            static string? N(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();
            static string? Day(DateTime? d) => d?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            static int? Seat(bool chosen, string? priority) => !chosen ? null : priority is { Length: 2 } && priority[0] == 'P' && char.IsDigit(priority[1]) ? priority[1] - '0' : 0;
            static string? Join(string? code, string? number) => N(number) is null ? null : N(string.Join(' ', new[] { code, number }.Where(s => !string.IsNullOrWhiteSpace(s)).Select(s => s!.Trim())));
            var line = N(m.AddressLine1) is { } l1 ? l1 + (N(m.AddressLine2) is { } l2 ? "\n" + l2 : "") : null;
            return new Dictionary<string, object?>
            {
                ["EmployeeCode"] = N(m.EmployeeCode),
                ["Title"] = N(m.Title),
                ["FirstName"] = N(m.FirstName),
                ["LastName"] = N(m.LastName),
                ["Gender"] = N(m.Gender),
                ["DateOfBirth"] = Day(m.DateOfBirth),
                ["Nationality"] = N(m.Nationality)?.ToUpperInvariant(),
                ["PassengerType"] = N(m.PassengerType),
                ["DateOfJoining"] = Day(m.DateOfJoining),
                ["Phone"] = Join(m.MobileCountryCode, m.MobileNumber),
                ["AltEmail"] = N(m.AlternateEmail)?.ToLowerInvariant(),
                ["OfficePhone"] = N(m.OfficeContactNumber),
                ["EmergencyName"] = N(m.EmergencyName),
                ["EmergencyRelation"] = N(m.EmergencyRelationship),
                ["EmergencyPhone"] = Join(m.EmergencyCountryCode, m.EmergencyPhone),
                ["Address"] = line,
                ["AddressLandmark"] = N(m.AddressLandmark),
                ["AddressCity"] = N(m.AddressCity),
                ["AddressState"] = N(m.AddressState),
                ["AddressPin"] = N(m.AddressPin),
                ["AddressCountry"] = N(m.AddressCountry)?.ToUpperInvariant(),
                ["AddressType"] = N(m.AddressType),
                ["NcType"] = N(m.NameConfirmationType),
                ["NcTitle"] = N(m.NcTitle),
                ["NcFirstName"] = N(m.NcFirstName),
                ["NcLastName"] = N(m.NcLastName),
                ["Meal"] = N(m.MealPreference),
                ["Wheelchair"] = m.Wheelchair,
                ["SeatWindow"] = Seat(m.SeatWindow, m.SeatWindowPriority),
                ["SeatMiddle"] = Seat(m.SeatMiddle, m.SeatMiddlePriority),
                ["SeatAisle"] = Seat(m.SeatAisle, m.SeatAislePriority),
                ["Hierarchy"] = JsonSerializer.Serialize((m.Attributes ?? [])
                    .Where(a => !string.IsNullOrEmpty(a.Key) && !string.IsNullOrWhiteSpace(a.Value)).Select(a => new { k = a.Key, v = a.Value!.Trim() }))
            };
        }
    }

    /// <summary>What the registration form posts (JSON; the form's field names, as on Employee Creation).</summary>
    public sealed class RegistrationInput
    {
        public string? Title { get; set; }
        public string? FirstName { get; set; }
        public string? LastName { get; set; }
        public string? Gender { get; set; }
        public DateTime? DateOfBirth { get; set; }
        public string? Nationality { get; set; }
        public string? PassengerType { get; set; }
        public string? EmployeeCode { get; set; }
        public DateTime? DateOfJoining { get; set; }
        public string? AlternateEmail { get; set; }
        public string? MobileCountryCode { get; set; }
        public string? MobileNumber { get; set; }
        public string? OfficeContactNumber { get; set; }
        public string? EmergencyName { get; set; }
        public string? EmergencyRelationship { get; set; }
        public string? EmergencyCountryCode { get; set; }
        public string? EmergencyPhone { get; set; }
        public string? AddressLine1 { get; set; }
        public string? AddressLine2 { get; set; }
        public string? AddressLandmark { get; set; }
        public string? AddressCity { get; set; }
        public string? AddressCountry { get; set; }
        public string? AddressState { get; set; }
        public string? AddressPin { get; set; }
        public string? AddressType { get; set; }
        public string? NameConfirmationType { get; set; }
        public string? NcTitle { get; set; }
        public string? NcFirstName { get; set; }
        public string? NcLastName { get; set; }
        public string? MealPreference { get; set; }
        public bool Wheelchair { get; set; }
        public bool SeatWindow { get; set; }
        public string? SeatWindowPriority { get; set; }
        public bool SeatMiddle { get; set; }
        public string? SeatMiddlePriority { get; set; }
        public bool SeatAisle { get; set; }
        public string? SeatAislePriority { get; set; }
        /// <summary>Hierarchy: level id (levelMasterId from CBT options) → value code.</summary>
        public Dictionary<string, string?>? Attributes { get; set; }
    }

    public sealed record RegisterViewModel
    {
        /// <summary>FORM, INVALID, EXPIRED, USED, CORPORATE_INACTIVE, ALREADY_REGISTERED or UNAVAILABLE.</summary>
        public string State { get; init; } = "INVALID";
        public string? Message { get; init; }
        public RegistrationLink? Link { get; init; }
        public RegistrationOptions Options { get; init; } = new();
        public bool OptionsMissing { get; init; }
        public IReadOnlyDictionary<string, string[]> States { get; init; } = new Dictionary<string, string[]>();
        public string? LoginUrl { get; init; }
    }
}
