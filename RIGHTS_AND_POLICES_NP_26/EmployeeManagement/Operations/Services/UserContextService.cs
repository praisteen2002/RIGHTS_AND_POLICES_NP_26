#nullable enable
using Employee_Management.Infrastructure;
using Employee_Management.Operations.Services.Interfaces;
using Rights_And_Polices.Models;

namespace Employee_Management.Operations.Services;

/// <summary>
/// The signed-in user for the upload services: the CBT sign-in of the Rights &amp; Policies app (CbtSignInHandler; user id = USR_ID, the
/// same id <see cref="CurrentUser"/> gives every Employee Management page) and the app's tenant (AppSettings:TenantCode, which the
/// CBT token must belong to). Null without a sign-in. Upload sessions are scoped to this user id.
/// </summary>
public sealed class UserContextService(IHttpContextAccessor accessor) : IUserContextService
{
    public UserContext? Current
    {
        get
        {
            var principal = accessor.HttpContext?.User;
            if (principal?.Identity?.IsAuthenticated != true) return null;
            CurrentUser me;
            try { me = CurrentUser.From(principal); }
            catch (InvalidOperationException) { return null; }
            return new UserContext(me.Id, principal.Identity.Name ?? me.Id, AppConfig.TenantCode);
        }
    }
}
