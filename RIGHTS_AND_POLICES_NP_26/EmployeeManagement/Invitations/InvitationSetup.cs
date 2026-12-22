#nullable enable
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

namespace Employee_Management.Invitations;

/// <summary>Settings of the public registration page (appsettings.json "InviteRegistration"). Nothing secret.</summary>
public sealed class InviteRegistrationOptions
{
    public const string SectionName = "InviteRegistration";

    /// <summary>Where the employee signs in after registering (shown on the success and "already registered" screens). Empty = no link.</summary>
    public string? LoginUrl { get; set; }

    /// <summary>How long the invitation token is kept (encrypted, HttpOnly cookie) after the link was opened.</summary>
    public int TokenCookieMinutes { get; set; } = 120;
}

/// <summary>
/// Invite Employee (/EmployeeOperations/Invite, signed-in) and the public employee registration page (/Invite/Register, anonymous).
/// Every read and write goes to the CBT service: api/user/employee-invitations/manage with the user's token
/// (<see cref="CbtEmployeeInvitationsClient"/>) and api/public/employee-registration/* with the invitation token only
/// (<see cref="CbtPublicRegistrationClient"/>).
/// </summary>
public static class InvitationSetup
{
    /// <summary>Rate limit of the public registration POST (per client address).</summary>
    public const string RateLimitRegisterSubmit = "invite-register-submit";
    /// <summary>Rate limit of opening the public registration page (each open checks the token with CBT).</summary>
    public const string RateLimitRegisterPage = "invite-register-page";

    public static IServiceCollection AddInvitations(this IServiceCollection services, IConfiguration configuration)
    {
        services.Configure<InviteRegistrationOptions>(configuration.GetSection(InviteRegistrationOptions.SectionName));
        services.AddSingleton<CbtEmployeeInvitationsClient>();
        services.AddSingleton<CbtPublicRegistrationClient>();
        services.AddSingleton<RegistrationLookups>();

        // Adds two policies to the module's rate limiter (EmployeeManagementSetup sets the 429 status and UseRateLimiter).
        services.AddRateLimiter(o =>
        {
            static string Ip(HttpContext c) => c.Connection.RemoteIpAddress?.ToString() ?? "anon";
            o.AddPolicy(RateLimitRegisterSubmit, c => RateLimitPartition.GetFixedWindowLimiter(Ip(c),
                _ => new FixedWindowRateLimiterOptions { PermitLimit = 10, Window = TimeSpan.FromMinutes(1) }));
            o.AddPolicy(RateLimitRegisterPage, c => RateLimitPartition.GetFixedWindowLimiter(Ip(c),
                _ => new FixedWindowRateLimiterOptions { PermitLimit = 30, Window = TimeSpan.FromMinutes(1) }));
        });
        return services;
    }
}
