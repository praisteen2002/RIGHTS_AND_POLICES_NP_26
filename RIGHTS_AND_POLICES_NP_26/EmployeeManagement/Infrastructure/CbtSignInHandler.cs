using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Options;
using Rights_And_Polices.Models;

namespace Employee_Management.Infrastructure
{
    /// <summary>
    /// The sign-in of Employee Management inside the Rights &amp; Policies app: the user's CBT sign-in (the RP_CBT_TOKEN cookie set by
    /// /Session/Start, or an "Authorization: Bearer" header), the same token every CBT call carries. Replaces the original's cookie
    /// login / development sign-in. The token is only read here (expiry and tenant, as CbtService.CurrentToken does): the CBT service
    /// checks its signature and the user's Corporate Policy screen right on every call.
    /// Pages without a sign-in go to the app's sign-in page (/Session); AJAX calls get 401, which ep.js shows as "session expired".
    /// </summary>
    public sealed class CbtSignInHandler(IOptionsMonitor<AuthenticationSchemeOptions> o, ILoggerFactory l, UrlEncoder e)
        : AuthenticationHandler<AuthenticationSchemeOptions>(o, l, e)
    {
        public const string SchemeName = "CbtSignIn";

        protected override Task<AuthenticateResult> HandleAuthenticateAsync()
        {
            var token = CbtService.CurrentToken();
            var userId = token == null ? null : CbtService.Claim(token, "USR_ID");
            if (string.IsNullOrEmpty(userId)) return Task.FromResult(AuthenticateResult.NoResult());
            if (userId.Length > 15) userId = userId.Substring(0, 15);
            var claims = new List<Claim> { new(ClaimTypes.NameIdentifier, userId), new(ClaimTypes.Name, userId) };
            var ticket = new AuthenticationTicket(new ClaimsPrincipal(new ClaimsIdentity(claims, SchemeName)), SchemeName);
            return Task.FromResult(AuthenticateResult.Success(ticket));
        }

        protected override Task HandleChallengeAsync(AuthenticationProperties properties)
        {
            if (Request.Headers.XRequestedWith == "XMLHttpRequest") Response.StatusCode = StatusCodes.Status401Unauthorized;
            else Response.Redirect("/Session");
            return Task.CompletedTask;
        }

        protected override Task HandleForbiddenAsync(AuthenticationProperties properties)
        {
            if (Request.Headers.XRequestedWith == "XMLHttpRequest") Response.StatusCode = StatusCodes.Status403Forbidden;
            else Response.Redirect("/EmployeeManagementHome/Status/403");
            return Task.CompletedTask;
        }
    }
}
