using System.Threading.RateLimiting;
using Employee_Management.Data;
using Employee_Management.Infrastructure;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ApplicationModels;

namespace Employee_Management
{
    /// <summary>
    /// The Program.cs of Employee_Management, as it runs inside the Rights &amp; Policies app. Its settings are kept; what would
    /// change the rest of the app is scoped to the Employee Management pages (/Employees, /EmployeeProfile, /EmployeeManagementHome):
    /// anti-forgery on every POST, the security headers and strict CSP, the friendly status and error pages.
    /// Data: employees, corporates and hierarchy go through the CBT service (CbtEmployeeRepository, CbtCorporateCatalog);
    /// drafts and lookups stay in memory as in the original. Sign-in: the user's CBT sign-in (CbtSignInHandler).
    /// Left out on purpose: the global 2 MB request limit (the actions keep their own limits), HTTPS redirection and HSTS
    /// (the app is served over plain HTTP on the LAN), and the global ProblemDetails responses.
    /// </summary>
    public static class EmployeeManagementSetup
    {
        static readonly string[] Paths = ["/Employees", "/EmployeeProfile", "/EmployeeManagementHome", "/EmployeeOperations", "/Invite", "/UserRoleAccess"];

        static bool IsEmployeeManagement(HttpContext ctx) => Paths.Any(p => ctx.Request.Path.StartsWithSegments(p, StringComparison.OrdinalIgnoreCase));

        public static void AddEmployeeManagement(this WebApplicationBuilder builder)
        {
            // ---------------------------------------------------------------- Employee Profile settings
            var epSection = builder.Configuration.GetSection("EmployeeProfile");
            builder.Services.Configure<EmployeeProfileOptions>(epSection);
            var ep = epSection.Get<EmployeeProfileOptions>() ?? new EmployeeProfileOptions();

            // ---------------------------------------------------------------- anti-forgery on every POST of the module's controllers
            builder.Services.Configure<MvcOptions>(o => o.Conventions.Add(new AntiforgeryOnModuleControllers()));
            builder.Services.AddAntiforgery(o =>
            {
                o.HeaderName = "RequestVerificationToken";       // ep.js sends the token in this header for AJAX calls
                o.Cookie.Name = "__ep_af";
                o.Cookie.HttpOnly = true;
                o.Cookie.SameSite = SameSiteMode.Strict;
                o.Cookie.SecurePolicy = CookieSecurePolicy.SameAsRequest;
            });

            builder.Services.AddMemoryCache();
            // Data Protection encrypts drafts and the train key, so its keys must survive restarts. Kept outside wwwroot and,
            // on Windows, encrypted at rest with DPAPI.
            var keyRing = Path.GetFullPath(string.IsNullOrWhiteSpace(ep.KeyRingPath) ? Path.Combine(builder.Environment.ContentRootPath, "App_Data", "keys") : ep.KeyRingPath);
            if (keyRing.StartsWith(Path.GetFullPath(builder.Environment.WebRootPath), StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("EmployeeProfile:KeyRingPath must be outside wwwroot.");
            var dataProtection = builder.Services.AddDataProtection()
                .SetApplicationName("Employee_Management")
                .PersistKeysToFileSystem(Directory.CreateDirectory(keyRing));
            if (OperatingSystem.IsWindows()) dataProtection.ProtectKeysWithDpapi(protectToLocalMachine: true);
            builder.Services.AddSingleton<SubmissionGuard>();
            builder.Services.AddSingleton<Countries>();
            builder.Services.AddSingleton<DocumentStore>();
            builder.Services.AddHostedService<TempUploadCleanup>();     // hourly: drop abandoned temp uploads (>24h)
            builder.Services.AddSingleton<EpProtection>();

            // ---------------------------------------------------------------- data: through the CBT service
            builder.Services.AddSingleton<ICorporateCatalog, CbtCorporateCatalog>();
            builder.Services.AddSingleton(sp => new InMemoryEmployeeProfileRepository(sp.GetRequiredService<EpProtection>(), sp.GetRequiredService<ICorporateCatalog>()));
            builder.Services.AddSingleton(sp => new CbtEmployeeRepository(sp.GetRequiredService<InMemoryEmployeeProfileRepository>()));
            builder.Services.AddSingleton<IEmployeeProfileRepository>(sp => sp.GetRequiredService<CbtEmployeeRepository>());
            builder.Services.AddSingleton<IEmployeeDirectory>(sp => sp.GetRequiredService<CbtEmployeeRepository>());
            // Employee Role Access (T_M_EMP_ROLE / T_M_EMP_ROLE_SCREEN through the CBT service); also the profile's "Assign role" list
            builder.Services.AddSingleton<IUserRoleRepository, CbtUserRoleRepository>();

            // Employee Bulk Upload / Update / Transfer (/EmployeeOperations): Excel, validation and sessions here, data through CBT employee-operations.
            Employee_Management.Operations.EmployeeOperationsSetup.AddEmployeeOperations(builder.Services, builder.Configuration);
            // Invite Employee (/EmployeeOperations/Invite) and the public registration page (/Invite/Register): data through CBT.
            Employee_Management.Invitations.InvitationSetup.AddInvitations(builder.Services, builder.Configuration);

            // Unhandled exceptions of AJAX calls (X-Requested-With) answer { ok, message } with a reference; other requests are left to the error pages.
            builder.Services.AddExceptionHandler<EpExceptionHandler>();

            // ---------------------------------------------------------------- sign-in: the CBT sign-in of the Rights & Policies app
            builder.Services.AddAuthentication(CbtSignInHandler.SchemeName)
                .AddScheme<AuthenticationSchemeOptions, CbtSignInHandler>(CbtSignInHandler.SchemeName, null);
            // The CBT service checks the user's screen right on every call; here the page only needs a CBT sign-in.
            builder.Services.AddAuthorization(o => o.AddPolicy(EpPolicies.EmployeeAdmin, p => p.RequireAuthenticatedUser()));

            // ---------------------------------------------------------------- abuse protection (email/code probing, upload floods)
            builder.Services.AddRateLimiter(o =>
            {
                o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
                static string Who(HttpContext c) => c.User.Identity?.Name ?? c.Connection.RemoteIpAddress?.ToString() ?? "anon";
                o.AddPolicy(EpPolicies.RateLimitLookups, c => RateLimitPartition.GetFixedWindowLimiter(Who(c),
                    _ => new FixedWindowRateLimiterOptions { PermitLimit = 120, Window = TimeSpan.FromMinutes(1) }));
                o.AddPolicy(EpPolicies.RateLimitUploads, c => RateLimitPartition.GetFixedWindowLimiter(Who(c),
                    _ => new FixedWindowRateLimiterOptions { PermitLimit = 20, Window = TimeSpan.FromMinutes(1) }));
                o.AddPolicy(EpPolicies.RateLimitExports, c => RateLimitPartition.GetFixedWindowLimiter(Who(c),
                    _ => new FixedWindowRateLimiterOptions { PermitLimit = 5, Window = TimeSpan.FromMinutes(5) }));
            });
        }

        /// <summary>Before UseRouting: the module's own error pages and security headers, on its pages only.</summary>
        public static void UseEmployeeManagementPages(this WebApplication app)
        {
            app.UseWhen(IsEmployeeManagement, branch =>
            {
                if (!app.Environment.IsDevelopment())
                    branch.UseExceptionHandler("/EmployeeManagementHome/Error");   // EpExceptionHandler logs + answers AJAX; pages re-execute to the error view
                branch.UseStatusCodePagesWithReExecute("/EmployeeManagementHome/Status/{0}");   // friendly 403/404 pages instead of a blank response

                // Security headers. No inline script/style anywhere in the module, so CSP can be strict.
                branch.Use(async (ctx, next) =>
                {
                    var h = ctx.Response.Headers;
                    h.XContentTypeOptions = "nosniff";
                    h.XFrameOptions = "DENY";
                    h["Referrer-Policy"] = "same-origin";
                    h["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
                    // Browsers honour COOP only on HTTPS or localhost; elsewhere (plain-HTTP LAN IP) they ignore it and log a console error.
                    if (ctx.Request.IsHttps || System.Net.IPAddress.IsLoopback(ctx.Connection.LocalIpAddress ?? System.Net.IPAddress.None))
                        h["Cross-Origin-Opener-Policy"] = "same-origin";
                    if (!h.ContainsKey("Content-Security-Policy"))
                        h.ContentSecurityPolicy = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' blob: data:; " +
                                                  "connect-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'self'; object-src 'none'";
                    await next();
                });
            });
        }

        /// <summary>After UseRouting: sign-in, authorization and rate limits (only endpoints that ask for them are affected).</summary>
        public static void UseEmployeeManagementSecurity(this WebApplication app)
        {
            app.UseAuthentication();
            app.UseAuthorization();
            app.UseRateLimiter();                                // after authentication, so limits are per user
        }

        /// <summary>The original added AutoValidateAntiforgeryToken as a global filter; here it is added to the module's controllers only.</summary>
        sealed class AntiforgeryOnModuleControllers : IControllerModelConvention
        {
            public void Apply(ControllerModel controller)
            {
                if (controller.ControllerType.Namespace == "Employee_Management.Controllers")
                    controller.Filters.Add(new AutoValidateAntiforgeryTokenAttribute());
            }
        }
    }
}
