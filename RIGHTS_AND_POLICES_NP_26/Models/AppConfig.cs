using System;
using Microsoft.Extensions.Configuration;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Application settings (formerly Web.config &lt;appSettings&gt;, read with ConfigurationManager.AppSettings).
    /// They live under "AppSettings" in the app's configuration: appsettings.json, then appsettings.Development.json and
    /// User Secrets (Development) and environment variables such as AppSettings__CbtService, which override it.
    /// Program.cs sets Configuration at start-up.
    ///
    /// Which CBT service the app talks to is chosen with AppSettings:CbtService, the name of an entry of AppSettings:CbtServices
    /// ("Local" or "Beta"); each entry has its Url and TenantCode. appsettings.json is read again when it is saved, so the choice can be
    /// changed while the app runs: the next call goes to the new service (users of the other one sign in again).
    /// AppSettings:CbtServiceUrl / AppSettings:TenantCode, when set, still win over the chosen entry (an address forced from outside).
    /// </summary>
    public static class AppConfig
    {
        public static IConfiguration Configuration { get; set; }

        /// <summary>The chosen CBT service (AppSettings:CbtService), as written in AppSettings:CbtServices; "Local" when not set.</summary>
        public static string CbtServiceName
        {
            get
            {
                var name = (Get("CbtService") ?? "").Trim();
                if (name.Length == 0) return "Local";
                var services = Configuration?.GetSection("AppSettings:CbtServices");
                if (services != null)
                    foreach (var s in services.GetChildren())
                        if (string.Equals(s.Key, name, StringComparison.OrdinalIgnoreCase)) return s.Key;
                return name;
            }
        }

        /// <summary>A setting of the chosen CBT service (AppSettings:CbtServices:&lt;name&gt;:&lt;key&gt;); null when not set.</summary>
        static string ServiceSetting(string key)
        {
            var v = Configuration?["AppSettings:CbtServices:" + CbtServiceName + ":" + key];
            return string.IsNullOrWhiteSpace(v) ? null : v.Trim();
        }

        /// <summary>The address of the CBT service: AppSettings:CbtServiceUrl when set, else the Url of the chosen service; null when neither.</summary>
        public static string CbtServiceUrl
        {
            get
            {
                var forced = (Get("CbtServiceUrl") ?? "").Trim();
                return forced.Length > 0 ? forced : ServiceSetting("Url");
            }
        }

        /// <summary>The message shown when no address is configured for the chosen service.</summary>
        public static string NoCbtServiceUrl =>
            "No address is set for the CBT service '" + CbtServiceName + "': set AppSettings:CbtServices:" + CbtServiceName +
            ":Url in appsettings.json, or choose another service with AppSettings:CbtService (Local or Beta).";

        /// <summary>
        /// The CBT tenant every sign-in uses: AppSettings:TenantCode when set, else the TenantCode of the chosen service; AA04 when neither.
        /// The data then follows the token's tenant.
        /// </summary>
        public static string TenantCode
        {
            get
            {
                var t = (Get("TenantCode") ?? ServiceSetting("TenantCode") ?? "").Trim().ToUpperInvariant();
                return t.Length == 4 ? t : "AA04";
            }
        }

        /// <summary>The value of an app setting, e.g. AppConfig.Get("CacheMinutes"); null when it is not set or blank.</summary>
        public static string Get(string key)
        {
            var c = Configuration;
            if (c == null) return null;
            var v = c["AppSettings:" + key] ?? c[key];
            return string.IsNullOrWhiteSpace(v) ? null : v;
        }
    }
}
