using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace Employee_Management.Infrastructure
{
    /// <summary>Settings from appsettings.json → "EmployeeProfile".</summary>
    public sealed class EmployeeProfileOptions
    {
        public string[] AllowedRoles { get; set; } = { "EmployeeAdmin" };
        /// <summary>Folder for passport / VISA scans. Must be OUTSIDE wwwroot. Empty = {ContentRoot}/App_Data/EmployeeDocuments.</summary>
        public string? DocumentRoot { get; set; }
        public bool ShowApprovals { get; set; } = true;
        public bool ShowWelcomeMail { get; set; } = true;
        /// <summary>Book type pre-selected on a new profile: T (self booking), D (travel desk), C (travel co-ordinator); empty = none.</summary>
        public string? DefaultBookType { get; set; }
        /// <summary>Development only: sign every request in as a demo admin so the page can be tried without a login screen.</summary>
        public bool DevSignIn { get; set; }
        public string DevUserId { get; set; } = "dev.admin";
        /// <summary>Folder for the Data Protection key ring (outside wwwroot). Empty = {ContentRoot}/App_Data/keys.</summary>
        public string? KeyRingPath { get; set; }
    }

    public static class EpPolicies
    {
        /// <summary>Authorization policy required by every Employee Profile action.</summary>
        public const string EmployeeAdmin = "EmployeeAdmin";
        /// <summary>Claim that pins a corporate-admin login to one corporate.</summary>
        public const string LockedCorporateClaim = "ep:corporate";
        public const string RateLimitLookups = "ep-lookups";
        public const string RateLimitUploads = "ep-uploads";
        public const string RateLimitExports = "ep-exports";
    }

    /// <summary>The signed-in administrator. One place to adapt to the host application's sign-in.</summary>
    public sealed class CurrentUser
    {
        CurrentUser(string id, string? lockedCorporate) { Id = id; LockedCorporate = lockedCorporate; }

        public string Id { get; }
        public string? LockedCorporate { get; }

        public static CurrentUser From(ClaimsPrincipal user)
        {
            var id = user.FindFirstValue(ClaimTypes.NameIdentifier) ?? user.Identity?.Name;
            if (string.IsNullOrEmpty(id)) throw new InvalidOperationException("Employee Profile actions require an authenticated user.");
            return new CurrentUser(id, user.FindFirstValue(EpPolicies.LockedCorporateClaim));
        }

        /// <summary>Opaque per-user key (no personal data) used to namespace the browser draft.</summary>
        public string ScopeKey() => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes("ep-draft|" + Id)), 0, 12).ToLowerInvariant();
    }

    /// <summary>
    /// One-time submission tokens: issued with each form render, consumed only after a successful save,
    /// so double-clicks, retries and replayed posts cannot create duplicates. Database unique keys stay
    /// the final guard. For a web farm, back this with a distributed cache or a table with a unique key.
    /// </summary>
    public sealed class SubmissionGuard(IMemoryCache cache)
    {
        const string Issued = "issued", Busy = "busy", Used = "used";
        readonly Lock _gate = new();
        static string Key(string userId, string id) => "ep-sub|" + userId + "|" + id;

        public string Issue(string userId)
        {
            var id = Guid.NewGuid().ToString("N");
            cache.Set(Key(userId, id), Issued, TimeSpan.FromHours(8));
            return id;
        }

        /// <summary>Atomically moves issued → busy. False for unknown, in-flight or used tokens.</summary>
        public bool TryBegin(string userId, string? id)
        {
            if (string.IsNullOrEmpty(id) || id.Length > 64) return false;
            lock (_gate)
            {
                if (!Issued.Equals(cache.Get(Key(userId, id)))) return false;
                cache.Set(Key(userId, id), Busy, TimeSpan.FromHours(8));
                return true;
            }
        }

        public void Release(string userId, string id) { lock (_gate) cache.Set(Key(userId, id), Issued, TimeSpan.FromHours(8)); }
        public void Complete(string userId, string id) { lock (_gate) cache.Set(Key(userId, id), Used, TimeSpan.FromDays(1)); }
    }

    /// <summary>
    /// DEVELOPMENT ONLY. Signs every request in as a demo administrator so the page works before the real
    /// login exists. Program.cs registers it only when the environment is Development AND
    /// EmployeeProfile:DevSignIn is true; it can never be active in Production.
    /// </summary>
    public sealed class DevSignInHandler(IOptionsMonitor<AuthenticationSchemeOptions> o, ILoggerFactory l, UrlEncoder e, IOptions<EmployeeProfileOptions> ep)
        : AuthenticationHandler<AuthenticationSchemeOptions>(o, l, e)
    {
        public const string SchemeName = "DevSignIn";

        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            var opts = ep.Value;
            var claims = new List<Claim> { new(ClaimTypes.NameIdentifier, opts.DevUserId), new(ClaimTypes.Name, opts.DevUserId) };
            claims.AddRange(opts.AllowedRoles.Select(r => new Claim(ClaimTypes.Role, r)));
            var ticket = new AuthenticationTicket(new ClaimsPrincipal(new ClaimsIdentity(claims, SchemeName)), SchemeName);
            return Task.FromResult(AuthenticateResult.Success(ticket));
        }
    }
}
