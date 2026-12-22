using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    /// <summary>
    /// Hands this app the user's CBT sign-in. The CBT front end (or anything holding the user's CBT access token) either
    /// sends "Authorization: Bearer &lt;token&gt;" with each /Data request, or once POSTs {"token":"..."} to /Session/Start,
    /// which checks the token with the CBT service and keeps it in an HttpOnly cookie for the browser's next requests.
    /// </summary>
    public class SessionController : Controller
    {
        const string ClientHeader = "X-RP-Client";

        public class StartRequest
        {
            public string Token { get; set; }
        }

        /// <summary>The page that takes the CBT access token (the app comes here on a 401).</summary>
        [HttpGet]
        public ActionResult Index()
        {
            ViewBag.Title = "Sign in to CBT · Rights & Policies";
            return View();
        }

        /// <summary>Checks the token with the CBT service and keeps it in the RP_CBT_TOKEN cookie. JSON with the app's header only (no cross-site sign-in).</summary>
        [HttpPost]
        public async Task<ActionResult> Start()
        {
            if (!(Request.ContentType ?? "").StartsWith("application/json", StringComparison.OrdinalIgnoreCase) || string.IsNullOrEmpty(Request.Headers[ClientHeader].ToString()))
                return Answer(403, "This request must come from the Rights & Policies app.");
            string text;
            using (var reader = new StreamReader(Request.Body, Encoding.UTF8)) text = await reader.ReadToEndAsync(HttpContext.RequestAborted);
            StartRequest req;
            try { req = JsonSerializer.Deserialize<StartRequest>(text, new JsonSerializerOptions(JsonSerializerDefaults.Web)); }
            catch (JsonException) { req = null; }
            var token = (req == null ? null : req.Token ?? "").Trim();
            if (token.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)) token = token.Substring(7).Trim();
            if (token.Length == 0) return Answer(400, "The CBT token is missing.");
            if (CbtService.TenantOf(token) != AppConfig.TenantCode) return Answer(403, "This app works with tenant " + AppConfig.TenantCode + ": sign in with a " + AppConfig.TenantCode + " user.");
            try { CbtService.Check(token); }
            catch (ServiceException ex) { return Answer(ex.Status, ex.Message); }
            Response.Cookies.Append(CbtService.TokenCookie, token, new CookieOptions
            {
                HttpOnly = true, Secure = Request.IsHttps, SameSite = SameSiteMode.Strict, Path = "/", IsEssential = true
            });
            return Answer(200, null);
        }

        public class SignInRequest
        {
            public string Step { get; set; }        // login, choose (otp/send), otp (otp/verify), mfa (mfa/verify)
            public string TenantCode { get; set; }
            public string Username { get; set; }
            public string LoginType { get; set; }   // S staff / admin, E employee, A agent, C customer (CBT requires it)
            public string Password { get; set; }
            public string Ticket { get; set; }
            public string Method { get; set; }
            public string Code { get; set; }
        }

        /// <summary>
        /// Signs in to CBT from this page, one step per call: login (tenant, username, password), then, when CBT asks, the method choice
        /// and the OTP / authenticator code. When CBT answers with an access token it is kept in the RP_CBT_TOKEN cookie; the password is
        /// only passed on to the CBT service, never kept or logged here.
        /// </summary>
        [HttpPost]
        public async Task<ActionResult> SignIn()
        {
            if (!(Request.ContentType ?? "").StartsWith("application/json", StringComparison.OrdinalIgnoreCase) || string.IsNullOrEmpty(Request.Headers[ClientHeader].ToString()))
                return Answer(403, "This request must come from the Rights & Policies app.");
            string text;
            using (var reader = new StreamReader(Request.Body, Encoding.UTF8)) text = await reader.ReadToEndAsync(HttpContext.RequestAborted);
            SignInRequest req;
            try { req = JsonSerializer.Deserialize<SignInRequest>(text, new JsonSerializerOptions(JsonSerializerDefaults.Web)); }
            catch (JsonException) { req = null; }
            if (req == null) return Answer(400, "The sign-in request is not valid.");

            JsonElement answer;
            try
            {
                switch ((req.Step ?? "login").ToLowerInvariant())
                {
                    case "choose": answer = CbtService.SignInStep("otp/send", new { ticket = req.Ticket, method = req.Method }); break;
                    case "otp": answer = CbtService.SignInStep("otp/verify", new { ticket = req.Ticket, code = (req.Code ?? "").Trim() }); break;
                    case "mfa": answer = CbtService.SignInStep("mfa/verify", new { ticket = req.Ticket, code = (req.Code ?? "").Trim() }); break;
                    default:
                        answer = CbtService.SignInStep("login", new { tenantCode = AppConfig.TenantCode, username = (req.Username ?? "").Trim(), password = req.Password, platform = "RightsAndPolicies", loginType = string.IsNullOrWhiteSpace(req.LoginType) ? "S" : req.LoginType.Trim().ToUpperInvariant() });
                        break;
                }
            }
            catch (ServiceException ex) { return Answer(ex.Status, ex.Message); }

            var token = CbtService.Str(answer, "accessToken");
            if (!string.IsNullOrEmpty(token))
            {
                Response.Cookies.Append(CbtService.TokenCookie, token, new CookieOptions
                {
                    HttpOnly = true, Secure = Request.IsHttps, SameSite = SameSiteMode.Strict, Path = "/", IsEssential = true
                });
                return Answer(200, null);
            }
            // The next step CBT asks for: the ticket goes back to the page, nothing else is kept.
            JsonElement methods;
            var list = answer.ValueKind == JsonValueKind.Object && answer.TryGetProperty("methods", out methods) && methods.ValueKind == JsonValueKind.Array
                ? methods.EnumerateArray().Select(m => m.GetString()).ToArray() : new string[0];
            var r = Content(JsonSerializer.Serialize(new { step = CbtService.Str(answer, "step"), ticket = CbtService.Str(answer, "ticket"), methods = list, deliveredVia = CbtService.Str(answer, "deliveredVia") }),
                "application/json", Encoding.UTF8);
            r.StatusCode = 200;
            return r;
        }

        /// <summary>Forgets the sign-in cookie.</summary>
        [HttpPost]
        public ActionResult End()
        {
            if (string.IsNullOrEmpty(Request.Headers[ClientHeader].ToString())) return Answer(403, "This request must come from the Rights & Policies app.");
            Response.Cookies.Delete(CbtService.TokenCookie, new CookieOptions { Path = "/" });
            return Answer(200, null);
        }

        ContentResult Answer(int status, string error)
        {
            var r = Content(error == null ? "{\"ok\":true}" : JsonSerializer.Serialize(new { error }), "application/json", Encoding.UTF8);
            r.StatusCode = status;
            return r;
        }
    }
}
