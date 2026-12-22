using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// The CBT service (OTA.AppService, CorporatePoliciesController) is the app's only data source: every fetch, insert and
    /// update goes through its api/user/&lt;screen&gt;/manage endpoints; this app has no database connection of its own.
    /// Each call carries the signed-in user's CBT token, taken from the request this app is answering: the
    /// "Authorization: Bearer ..." header, else the RP_CBT_TOKEN cookie set by /Session/Start. The service takes the tenant
    /// from that token and checks the user's SCREEN_CORPORATE_POLICY right. The address is that of the service chosen with
    /// AppSettings:CbtService (Local or Beta, see AppConfig.CbtServiceUrl).
    /// </summary>
    public static class CbtService
    {
        public const string TokenCookie = "RP_CBT_TOKEN";

        /// <summary>Set by Program.cs: gives the request being answered (for its token).</summary>
        public static IHttpContextAccessor Accessor { get; set; }

        static readonly JsonSerializerOptions Json = new JsonSerializerOptions(JsonSerializerDefaults.Web);
        static HttpClient _http;
        static string _httpFor;
        static readonly object HttpSync = new object();

        static HttpClient Http
        {
            get
            {
                var url = (AppConfig.CbtServiceUrl ?? "").Trim();
                if (url.Length == 0) throw new ServiceException(503, AppConfig.NoCbtServiceUrl);
                lock (HttpSync)
                {
                    if (_http == null || _httpFor != url)
                    {
                        // Connections are renewed often: Beta closes idle ones, and a stale one fails with "An error occurred while sending the request".
                        var handler = new SocketsHttpHandler { PooledConnectionLifetime = TimeSpan.FromMinutes(2), PooledConnectionIdleTimeout = TimeSpan.FromSeconds(30) };
                        _http = new HttpClient(handler) { BaseAddress = new Uri(url.EndsWith("/") ? url : url + "/"), Timeout = TimeSpan.FromSeconds(120) };
                        _httpFor = url;
                    }
                    return _http;
                }
            }
        }

        // ------------------------------------------------------------------ the user's token

        /// <summary>The CBT token of the request being answered, or null.</summary>
        public static string CurrentToken()
        {
            var ctx = Accessor == null ? null : Accessor.HttpContext;
            if (ctx == null) return null;
            var auth = ctx.Request.Headers["Authorization"].ToString();
            if (auth.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase) && auth.Length > 7) return auth.Substring(7).Trim();
            var cookie = ctx.Request.Cookies[TokenCookie];
            if (string.IsNullOrWhiteSpace(cookie)) return null;
            cookie = cookie.Trim();
            if (Expired(cookie)) return null;   // an expired sign-in counts as signed out (no call to the service, no 401 thrown)
            return TenantOf(cookie) == AppConfig.TenantCode ? cookie : null;   // a sign-in of another tenant counts as signed out
        }

        /// <summary>True when the token's exp claim (seconds since 1970, UTC) has passed; false when it has none or is unreadable.</summary>
        public static bool Expired(string token)
        {
            JsonElement e;
            var root = Payload(token);
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("exp", out e)) return false;
            long exp;
            if (e.ValueKind == JsonValueKind.Number ? !e.TryGetInt64(out exp) : !long.TryParse(e.ValueKind == JsonValueKind.String ? e.GetString() : "", out exp)) return false;
            return DateTimeOffset.UtcNow.ToUnixTimeSeconds() >= exp - 30;   // 30 s early, so a call does not fail on the way
        }

        /// <summary>The payload of a JWT (not checked: the service checks the signature); default when unreadable.</summary>
        static JsonElement Payload(string token)
        {
            try
            {
                var parts = (token ?? "").Split('.');
                if (parts.Length < 2) return default;
                var p = parts[1].Replace('-', '+').Replace('_', '/');
                p = p.PadRight(p.Length + (4 - p.Length % 4) % 4, '=');
                return JsonDocument.Parse(Convert.FromBase64String(p)).RootElement.Clone();
            }
            catch (FormatException) { return default; }
            catch (JsonException) { return default; }
        }

        /// <summary>The USR_TENANT_CODE claim of a CBT token (read only, not checked: the service checks the signature); null when unreadable.</summary>
        public static string TenantOf(string token)
        {
            var t = Claim(token, "USR_TENANT_CODE");
            return t == null ? null : t.ToUpperInvariant();
        }

        /// <summary>A string claim of a CBT token (read only, not checked: the service checks the signature); null when unreadable.</summary>
        public static string Claim(string token, string name)
        {
            JsonElement t;
            var root = Payload(token);
            return root.ValueKind == JsonValueKind.Object && root.TryGetProperty(name, out t) && t.ValueKind == JsonValueKind.String ? t.GetString().Trim() : null;
        }

        /// <summary>The signed-in user's CBT id (USR_ID claim), for Created By / Updated By; null without a sign-in.</summary>
        public static string CurrentUserId()
        {
            var u = Claim(CurrentToken(), "USR_ID");
            return u != null && u.Length > 15 ? u.Substring(0, 15) : u;
        }

        static string Token()
        {
            var t = CurrentToken();
            if (t == null) throw new ServiceException(401, "Sign in to CBT first: this app works with your CBT sign-in (no token was sent).");
            return t;
        }

        /// <summary>A key for what is held in memory for this sign-in (a hash of the token, never the token itself).</summary>
        public static string SessionKey()
        {
            using (var sha = SHA256.Create())
                return Convert.ToHexString(sha.ComputeHash(Encoding.UTF8.GetBytes(Token())));
        }

        // ------------------------------------------------------------------ one call

        static JsonElement Post(string screen, object request, string token = null)
        {
            return Send("api/user/" + screen + "/manage", request, token ?? Token());
        }

        /// <summary>
        /// One CBT sign-in step (api/user/auth/login, otp/send, otp/verify, mfa/verify), sent without a token. The password is passed
        /// straight to the service and never kept or logged here.
        /// </summary>
        public static JsonElement SignInStep(string step, object request)
        {
            return Send("api/user/auth/" + step, request, null);
        }

        /// <summary>Retries of a call the service turned away as too many requests (429); sign-in steps are not retried.</summary>
        const int RateLimitRetries = 3;
        /// <summary>The longest wait before one retry, whatever Retry-After asks for.</summary>
        static readonly TimeSpan RateLimitMaxWait = TimeSpan.FromSeconds(10);

        static JsonElement Send(string path, object request, string token)
        {
            for (var attempt = 0; ; attempt++)
            using (var msg = new HttpRequestMessage(HttpMethod.Post, path))
            {
                if (token != null) msg.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
                msg.Content = new StringContent(JsonSerializer.Serialize(request, Json), Encoding.UTF8, "application/json");
                HttpResponseMessage resp;
                try { resp = Http.Send(msg); }
                catch (HttpRequestException ex) { throw new ServiceException(503, "The CBT service could not be reached (" + Http.BaseAddress + "): " + ex.Message + (ex.InnerException == null ? "" : " " + ex.InnerException.Message)); }
                catch (TaskCanceledException) { throw new ServiceException(504, "The CBT service did not answer in time."); }
                // Too many requests: the service did no work, so wait as long as it asks (Retry-After, capped) and send again.
                if ((int)resp.StatusCode == 429 && token != null && attempt < RateLimitRetries)
                {
                    var wait = resp.Headers.RetryAfter?.Delta ?? TimeSpan.FromSeconds(2 << attempt);
                    resp.Dispose();
                    System.Threading.Thread.Sleep(wait > RateLimitMaxWait ? RateLimitMaxWait : wait < TimeSpan.FromSeconds(1) ? TimeSpan.FromSeconds(1) : wait);
                    continue;
                }
                using (resp)
                {
                    string text;
                    using (var reader = new System.IO.StreamReader(resp.Content.ReadAsStream(), Encoding.UTF8)) text = reader.ReadToEnd();
                    if (resp.IsSuccessStatusCode)
                        return string.IsNullOrWhiteSpace(text) ? default : JsonDocument.Parse(text).RootElement.Clone();
                    // Which call failed and what the service said (its answer only, never the request: a sign-in carries a password).
                    var action = "";
                    try { using (var d = JsonDocument.Parse(JsonSerializer.Serialize(request, Json))) { JsonElement a; if (d.RootElement.ValueKind == JsonValueKind.Object && d.RootElement.TryGetProperty("flag", out a)) action = " " + a;
                        // the FETCH kind too (e.g. EMAIL_IN_USE), so the failing procedure can be named
                        JsonElement fl, k; if (d.RootElement.ValueKind == JsonValueKind.Object && d.RootElement.TryGetProperty("filter", out fl) && fl.ValueKind == JsonValueKind.Object && fl.TryGetProperty("kind", out k) && k.ValueKind == JsonValueKind.String) action += " kind=" + k.GetString(); } } catch (JsonException) { }
                    var line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " CBT " + (int)resp.StatusCode + " on " + path + action + " (" + Http.BaseAddress + "): " +
                        (text.Length > 1500 ? text.Substring(0, 1500) + "..." : text);
                    // the app's own methods that made the call (no values), so the screen / button can be told
                    var callers = string.Join(" < ", new System.Diagnostics.StackTrace().GetFrames()
                        .Select(f => f.GetMethod()).Where(m => m != null && m.DeclaringType != null && m.DeclaringType.FullName.StartsWith("Rights", StringComparison.Ordinal)
                            || m != null && m.DeclaringType != null && m.DeclaringType.FullName.StartsWith("Employee_Management", StringComparison.Ordinal))
                        .Select(m => m.DeclaringType.Name + "." + m.Name).Distinct().Take(8));
                    Console.Error.WriteLine(line);
                    try { System.IO.File.AppendAllText(System.IO.Path.Combine(System.IO.Path.GetTempPath(), "rp-cbt-errors.log"), line + Environment.NewLine + "    from: " + callers + Environment.NewLine); }
                    catch (System.IO.IOException) { }
                    throw new ServiceException((int)resp.StatusCode, ErrorText(resp.StatusCode, text), ErrorFields(text));
                }
            }
        }

        static string ErrorText(HttpStatusCode status, string body)
        {
            try
            {
                var root = JsonDocument.Parse(body).RootElement;
                if (root.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(root.GetString())) return root.GetString();   // e.g. Unauthorized("The password is invalid...")
                JsonElement detail;
                if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty("detail", out detail) && detail.ValueKind == JsonValueKind.String) return detail.GetString();
                JsonElement errors;
                if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty("errors", out errors) && errors.ValueKind == JsonValueKind.Array)
                {
                    var lines = errors.EnumerateArray().Select(e => Str(e, "message")).Where(m => !string.IsNullOrEmpty(m)).ToList();
                    if (lines.Count > 0) return string.Join(" ", lines);
                }
            }
            catch (JsonException)
            {
                var text = (body ?? "").Trim();
                if (text.Length > 0 && text.Length < 300 && !text.StartsWith("<")) return text;   // a plain-text refusal
            }
            switch (status)
            {
                case HttpStatusCode.Unauthorized: return "Your CBT sign-in has expired or is not valid. Sign in to CBT again.";
                case HttpStatusCode.Forbidden: return "You do not have the Corporate Policy screen right in CBT.";
                default: return "The CBT service refused the request (HTTP " + (int)status + ").";
            }
        }

        /// <summary>The field errors of a refusal ({"errors":[{"field","message"}]}); empty when it names none.</summary>
        static Dictionary<string, string> ErrorFields(string body)
        {
            var result = new Dictionary<string, string>();
            try
            {
                JsonElement errors;
                var root = JsonDocument.Parse(body).RootElement;
                if (root.ValueKind == JsonValueKind.Object && root.TryGetProperty("errors", out errors) && errors.ValueKind == JsonValueKind.Array)
                    foreach (var e in errors.EnumerateArray())
                    {
                        var f = Str(e, "field");
                        var m = Str(e, "message");
                        if (!string.IsNullOrEmpty(f) && !string.IsNullOrEmpty(m) && !result.ContainsKey(f)) result[f] = m;
                    }
            }
            catch (JsonException) { }
            return result;
        }

        static object Req(string flag, object data = null, object filter = null, string id = null)
        {
            return new { flag, id, data, filter };
        }

        /// <summary>
        /// Employee Creation (api/user/employee-profile/manage): FETCH with filter.kind, INSERT / UPDATE with data (the P_EMP_V1_SAVE
        /// parameters), DELETE with id. The answer is what the procedure returned: {"sets":[{"columns":[...],"rows":[[...]]}],"outputs":{...}}.
        /// </summary>
        public static JsonElement EmployeeProfile(string flag, object data = null, object filter = null, string id = null, string version = null)
        {
            return Post("employee-profile", new { flag, id, version, data, filter });
        }

        /// <summary>
        /// Employee Role Access (api/user/employee-roles/manage): FETCH (no id: the list, filter.term / filter.status; id: one role), INSERT / UPDATE
        /// (data: name, isActive, remarks, rights [{screen, access}]; update with id and version), DELETE (id, version). Answers as for EmployeeProfile.
        /// </summary>
        public static JsonElement EmployeeRoles(string flag, object data = null, object filter = null, string id = null, string version = null)
        {
            return Post("employee-roles", new { flag, id, version, data, filter });
        }

        // ------------------------------------------------------------------ reading the answers

        static IEnumerable<JsonElement> Items(JsonElement e)
        {
            JsonElement items;
            return e.ValueKind == JsonValueKind.Object && e.TryGetProperty("items", out items) && items.ValueKind == JsonValueKind.Array
                ? items.EnumerateArray() : Enumerable.Empty<JsonElement>();
        }

        /// <summary>A property by name, case ignored (the service camel-cases names: MM_CODE comes as mM_CODE).</summary>
        static bool Prop(JsonElement e, string name, out JsonElement value)
        {
            value = default;
            if (e.ValueKind != JsonValueKind.Object) return false;
            foreach (var p in e.EnumerateObject())
                if (string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase)) { value = p.Value; return true; }
            return false;
        }

        public static string Str(JsonElement e, string name)
        {
            JsonElement v;
            if (!Prop(e, name, out v) || v.ValueKind == JsonValueKind.Null || v.ValueKind == JsonValueKind.Undefined) return null;
            var s = v.ValueKind == JsonValueKind.String ? v.GetString() : v.GetRawText();
            return s == null ? null : s.Trim();
        }

        public static int? Int(JsonElement e, string name)
        {
            int n;
            var s = Str(e, name);
            return s != null && int.TryParse(s, NumberStyles.Integer, CultureInfo.InvariantCulture, out n) ? n : (int?)null;
        }

        // ------------------------------------------------------------------ rights

        public class RightRow
        {
            public string GroupId, BranchId, ClientId, Levels, LevelText, EmpId, EmpMail, ProductId, ModuleId, Value;
        }

        /// <summary>Every rights row of the products (comma list of the app's product names).</summary>
        public static List<RightRow> FetchRights(string products)
        {
            return Items(Post("corporate-rights", Req("FETCH", filter: new { products }))).Select(r => new RightRow
            {
                GroupId = Str(r, "groupId"), ClientId = Str(r, "clientId") ?? "", Levels = Str(r, "levels") ?? "", EmpId = Str(r, "empId") ?? "",
                ProductId = Str(r, "productId"), ModuleId = Str(r, "moduleId"), Value = Str(r, "value")
            }).ToList();
        }

        /// <summary>Saves the rows (a row without a value is deleted). The service takes at most 10,000 rows a call.</summary>
        public static void SaveRights(List<RightRow> rows)
        {
            for (var i = 0; i < rows.Count; i += 5000)
            {
                var data = new
                {
                    rows = rows.Skip(i).Take(5000).Select(r => new
                    {
                        groupId = r.GroupId, branchId = r.BranchId, clientId = r.ClientId, levels = r.Levels, levelText = r.LevelText,
                        empId = r.EmpId, empMail = r.EmpMail, productId = r.ProductId, moduleId = r.ModuleId, value = r.Value
                    }).ToList()
                };
                try { Post("corporate-rights", Req("UPDATE", data)); }
                catch (ServiceException ex) when (ex.Status >= 500)
                {
                    // Keep the rows the service failed on (rights settings only), to replay them on a database and see its error.
                    var file = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "rp-failed-rights-save.json");
                    try { System.IO.File.WriteAllText(file, JsonSerializer.Serialize(data, Json)); Console.Error.WriteLine("Rows of the failed rights save: " + file); }
                    catch (System.IO.IOException) { }
                    throw;
                }
            }
        }

        // ------------------------------------------------------------------ approver details (T_M_APPROVER_DETAILS)

        /// <summary>One approver of an employee (EmpCode) or hierarchy combination (Levels) for one product. Approver / BehalfOf are e-mail addresses.</summary>
        public class ApproverRow
        {
            public string ClientId, EmpCode, Levels, Product, Approver, BehalfOf, Type, Policies, BookingType;
            public int Serial;
        }

        /// <summary>The active approver rows of the products (api/user/corporate-approvers/manage FETCH).</summary>
        public static List<ApproverRow> FetchApprovers(IEnumerable<string> products)
        {
            return Items(Post("corporate-approvers", Req("FETCH", filter: new { products = products.ToList() }))).Select(r => new ApproverRow
            {
                ClientId = Str(r, "clientId") ?? "", EmpCode = Str(r, "empCode") ?? "", Levels = Str(r, "levels") ?? "", Product = Str(r, "product"),
                Approver = Str(r, "approver"), BehalfOf = Str(r, "behalfOf"), Type = Str(r, "type"), Serial = Int(r, "serial") ?? 1,
                Policies = Str(r, "policies"), BookingType = Str(r, "bookingType")
            }).ToList();
        }

        /// <summary>Replaces the approver rows of the targets ("client|empCode|levels") with <paramref name="rows"/>; a target with no rows loses its mapping.</summary>
        public static void SaveApprovers(IEnumerable<string> products, List<string> targets, List<ApproverRow> rows)
        {
            // At most 1000 targets and (unless one target alone has more) 20000 rows a call, the service's limit.
            var rowCount = rows.GroupBy(r => r.ClientId + "|" + r.EmpCode + "|" + r.Levels, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.Count(), StringComparer.OrdinalIgnoreCase);
            for (var i = 0; i < targets.Count;)
            {
                var part = new List<string>();
                for (int n = 0, c; i < targets.Count && part.Count < 1000; i++)
                {
                    rowCount.TryGetValue(targets[i], out c);
                    if (part.Count > 0 && n + c > 20000) break;
                    part.Add(targets[i]); n += c;
                }
                var keys = new HashSet<string>(part, StringComparer.OrdinalIgnoreCase);
                var data = new
                {
                    products = products.ToList(),
                    targets = part.Select(t => t.Split('|')).Select(p => new { clientId = p[0], empCode = p[1], levels = p[2] }).ToList(),
                    rows = rows.Where(r => keys.Contains(r.ClientId + "|" + r.EmpCode + "|" + r.Levels)).Select(r => new
                    {
                        clientId = r.ClientId, empCode = r.EmpCode, levels = r.Levels, product = r.Product, approver = r.Approver, behalfOf = r.BehalfOf,
                        type = r.Type, serial = r.Serial, policies = r.Policies, bookingType = r.BookingType
                    }).ToList()
                };
                Post("corporate-approvers", Req("UPDATE", data));
            }
        }

        // ------------------------------------------------------------------ policies

        public class PolicyRow
        {
            public int Id;
            public string Name, Description, Color, Status, Products, Rules, CreatedOn, UpdatedOn;
            /// <summary>The policy's corporate (RPP_CLIENT_ID); "" when it has none, null when the service does not return it (an older one).</summary>
            public string ClientId;
        }

        public static List<PolicyRow> FetchPolicies()
        {
            return Items(Post("corporate-policies", Req("FETCH", filter: new { }))).Select(r => new PolicyRow
            {
                Id = Int(r, "id") ?? 0, Name = Str(r, "name"), Description = Str(r, "description"), Color = Str(r, "color"), Status = Str(r, "status"),
                Products = Str(r, "products"), Rules = Str(r, "rules"), CreatedOn = Str(r, "createdOn"), UpdatedOn = Str(r, "updatedOn"),
                ClientId = Str(r, "clientId")
            }).ToList();
        }

        /// <summary>INSERT (a new policy) or UPDATE (one the service already has).</summary>
        public static void SavePolicy(PolicyRow p, bool exists)
        {
            var id = p.Id.ToString(CultureInfo.InvariantCulture);
            Post("corporate-policies", Req(exists ? "UPDATE" : "INSERT", new
            {
                id = p.Id, name = p.Name, description = p.Description, color = p.Color, status = p.Status,
                products = p.Products, rules = p.Rules, createdOn = p.CreatedOn, updatedOn = p.UpdatedOn, clientId = p.ClientId
            }, id: id));
        }

        public static void DeletePolicy(int id)
        {
            try { Post("corporate-policies", Req("DELETE", id: id.ToString(CultureInfo.InvariantCulture))); }
            catch (ServiceException ex) when (ex.Status == 404) { }   // already gone
        }

        // ------------------------------------------------------------------ activity

        public static List<ActivityEntry> FetchActivity(int top)
        {
            return Items(Post("corporate-policy-activity", Req("FETCH", filter: new { pageSize = top })))
                .Select(r => new ActivityEntry { At = Str(r, "at"), Kind = Str(r, "kind"), Text = Str(r, "text") }).ToList();
        }

        public static void AddActivity(ActivityEntry a)
        {
            var text = a.Text ?? "";
            Post("corporate-policy-activity", Req("INSERT", new { at = a.At, kind = a.Kind ?? "", text = text.Length > 1000 ? text.Substring(0, 1000) : text }));
        }

        // ------------------------------------------------------------------ directory

        /// <summary>One page of the directory (kind GROUPS, CORPORATES, HIERARCHY or EMPLOYEES); the filter as the service names it.</summary>
        public static JsonElement Directory(Dictionary<string, object> filter)
        {
            return Post("corporate-directory", Req("FETCH", filter: filter));
        }

        public static List<JsonElement> DirectoryItems(JsonElement page)
        {
            return Items(page).ToList();
        }

        // ------------------------------------------------------------------ Hierarchy Master / Hierarchy Creation

        /// <summary>Every hierarchy of T_M_HIERARCHY_MASTER of the signed-in tenant, not deleted (api/user/corporate-hierarchy-master/manage).</summary>
        public static List<HmMaster> LevelMasters()
        {
            return Items(Post("corporate-hierarchy-master", Req("FETCH"))).Select(r => new HmMaster
            {
                Id = Str(r, "id"), Rcode = Int(r, "rcode") ?? 0, Name = Str(r, "name"), GroupName = Str(r, "groupName"),
                IsActive = !string.Equals(Str(r, "isActive"), "N", StringComparison.OrdinalIgnoreCase),
                CreatedBy = Str(r, "createdBy"), CreatedDate = Date(r, "createdDate"),
                UpdatedBy = Str(r, "updatedBy"), UpdatedDate = Date(r, "updatedDate"), Levels = Int(r, "levels") ?? 0
            }).Where(m => !string.IsNullOrEmpty(m.Id)).ToList();
        }

        /// <summary>Deletes a hierarchy that nothing uses (no level, no level mapping); the service refuses one that is mapped.</summary>
        public static void DeleteLevelMaster(string id)
        {
            Post("corporate-hierarchy-master", Req("DELETE", id: id));
        }

        /// <summary>Adds hierarchies (update false: name, groupName) or changes their grouping (update true: id, groupName), all or nothing; the ids saved.</summary>
        public static List<string> SaveLevelMasters(bool update, object[] items)
        {
            return Strings(Post("corporate-hierarchy-master", Req(update ? "UPDATE" : "INSERT", new { items })), "ids");
        }

        /// <summary>The clients of a selection (a corporate, or every active corporate of a group) and all their levels.</summary>
        public static List<string> HierarchyScope(int? corporateId, int? groupId, out List<HmLevel> levels)
        {
            var e = Post("corporate-hierarchy", Req("FETCH", filter: new { corporateId, groupId }));
            JsonElement arr;
            levels = (Prop(e, "levels", out arr) && arr.ValueKind == JsonValueKind.Array ? arr.EnumerateArray() : Enumerable.Empty<JsonElement>()).Select(r => new HmLevel
            {
                Id = Str(r, "id"), Rcode = Int(r, "rcode") ?? 0, ClientId = Str(r, "clientId"), MasterId = Str(r, "masterId"), Code = Str(r, "code"), Name = Str(r, "name"),
                Email = Str(r, "email"), IsActive = Str(r, "isActive") == "Y", LevelNo = Int(r, "levelNo"),
                CreatedBy = Str(r, "createdBy"), CreatedDate = Date(r, "createdDate"), UpdatedBy = Str(r, "updatedBy"), UpdatedDate = Date(r, "updatedDate"),
                CostCenter = Str(r, "costCenter") == "Y", ReportFilter = Str(r, "reportFilter") == "Y", MappingActive = Str(r, "mappingActive") != "N"
            }).Where(l => !string.IsNullOrEmpty(l.Id)).ToList();
            return (Prop(e, "clients", out arr) && arr.ValueKind == JsonValueKind.Array ? arr.EnumerateArray() : Enumerable.Empty<JsonElement>())
                .Select(c => Str(c, "clientId")).Where(c => !string.IsNullOrEmpty(c)).ToList();
        }

        /// <summary>Adds levels to every client of the selection, all or nothing; the LVL_IDs added and the hierarchies the save added.</summary>
        public static List<string> SaveHierarchyLevels(int? corporateId, int? groupId, object[] items, out List<string> createdHierarchies)
        {
            var e = Post("corporate-hierarchy", Req("INSERT", new { corporateId, groupId, items }));
            createdHierarchies = Strings(e, "createdHierarchies");
            return Strings(e, "ids");
        }

        /// <summary>One Hierarchy Creation change (flag UPDATE with data.action, or DELETE); the rows changed.</summary>
        public static int HierarchyAction(string flag, Dictionary<string, object> data)
        {
            return Int(Post("corporate-hierarchy", Req(flag, data)), "affected") ?? 0;
        }

        static List<string> Strings(JsonElement e, string name)
        {
            JsonElement arr;
            return Prop(e, name, out arr) && arr.ValueKind == JsonValueKind.Array
                ? arr.EnumerateArray().Where(x => x.ValueKind == JsonValueKind.String).Select(x => x.GetString()).ToList() : new List<string>();
        }

        static readonly TimeZoneInfo India = FindIndia();

        static TimeZoneInfo FindIndia()
        {
            foreach (var id in new[] { "India Standard Time", "Asia/Kolkata" })
                try { return TimeZoneInfo.FindSystemTimeZoneById(id); }
                catch (TimeZoneNotFoundException) { }
                catch (InvalidTimeZoneException) { }
            return TimeZoneInfo.CreateCustomTimeZone("IST", TimeSpan.FromHours(5.5), "India Standard Time", "India Standard Time");
        }

        /// <summary>A date of the hierarchy tables as UTC: they keep India Standard Time (their column defaults).</summary>
        static DateTime? Date(JsonElement e, string name)
        {
            DateTime d;
            var s = Str(e, name);
            if (s == null || !DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out d)) return null;
            return d.Kind == DateTimeKind.Unspecified ? TimeZoneInfo.ConvertTimeToUtc(d, India) : d.ToUniversalTime();
        }

        // ------------------------------------------------------------------ master menu

        public static JsonElement FetchMasterMenu()
        {
            return Post("corporate-master-menu", Req("FETCH"));
        }

        /// <summary>Saves the whole tree; the answer's counts (Inserted, Updated, Deleted, Rights).</summary>
        public static Dictionary<string, int> SaveMasterMenu(string json)
        {
            var e = Post("corporate-master-menu", Req("UPDATE", new { json }));
            var result = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            foreach (var k in new[] { "Inserted", "Updated", "Deleted", "Rights" }) result[k] = Int(e, k) ?? 0;
            return result;
        }

        // ------------------------------------------------------------------ Attribute Creation / Attribute Mapping

        // Attribute Creation (api/user/corporate-attributes/manage) and Attribute Mapping (api/user/corporate-attribute-mapping/manage)
        // both run on dbo.usp_Manage_Attribute_Configuration: one T_M_ATTRIBUTES_MASTER_V1 row per attribute name, group and corporate,
        // groupings in T_M_ATTRIBUTE_HEIRARCHY_GROUPING, mappings in T_M_ATTRIBUTE_MAPPING_V1. Group ids are CGR_ID texts, corporate ids CLI_ID texts.

        /// <summary>One attribute row: a name for one group and one corporate. Values is the JSON array text of the table (texts, or objects as AttrValue).</summary>
        public class AttrRow
        {
            public int Id;
            public string Name, GroupId, CorporateId, GroupingName, Type, Values, CreatedBy, UpdatedBy;
            public DateTime? CreatedDate, UpdatedDate;
        }

        /// <summary>One entry of an attribute's values: a Text Box has one with only Format, Min and Max, the list types use Value (and, by type, the others).</summary>
        public class AttrValue
        {
            public string Value { get; set; }
            public string Header { get; set; }
            public string Format { get; set; }
            public int? Min { get; set; }
            public int? Max { get; set; }
        }

        /// <summary>One grouping row (Type "A" attribute, "H" hierarchy) of a group and corporate.</summary>
        public class AttrGrouping
        {
            public int Id, Position;
            public string Name, Type, GroupId, CorporateId;
        }

        /// <summary>A dropdown row (kind GROUPS, CORPORATES, GROUPINGS, PRODUCT, AIRPORT...): id and name, plus what the kind has.</summary>
        public class AttrOption
        {
            public string Id, Name, GroupId, GroupName, Code;
            public int? Count;
        }

        /// <summary>One mapping row (T_M_ATTRIBUTE_MAPPING_V1) with the names the service joins to it.</summary>
        public class AttrMapRow
        {
            public int Id, AttributeId, Order;
            public string AttributeName, AttributeType, GroupId, GroupName, CorporateId, CorporateName, GroupingName, AppType, BookingType,
                Products, ProductNames, Airport, AirportName, Mandatory, Compliance, Policy, PnrWise, PaxWise, Billable, CustomInfo, RmElement,
                CreatedBy, UpdatedBy;
            public DateTime? CreatedDate, UpdatedDate;
        }

        /// <summary>The fields of a mapping INSERT / UPDATE (all texts as the procedure takes them: Y / N, "Y|N", "ALL" or PRD_IDs, ALL / D / I).</summary>
        public class AttrMapData
        {
            public string GroupId, CorporateId, GroupingName, AppType, BookingType, Products, Airport, Mandatory, Compliance, Policy, PnrWise, PaxWise,
                Billable, CustomInfo, RmElement;
            /// <summary>"GROUP" for a mapping of the whole group (no corporate); null for one corporate's.</summary>
            public string Scope;
            public int AttributeId;
            public int? Order;
        }

        static object AttrFilter(string kind, string groupId, string corporateId, int? id = null, string groupingType = null)
        {
            return new { kind, groupId, corporateId, groupingType, id };
        }

        /// <summary>
        /// The corporate id the app gives an attribute of a whole group (stored with no corporate): every corporate of the group gets it unless it has
        /// its own attribute of that name. The screens use the same value.
        /// </summary>
        public const string WholeGroup = "*GROUP";

        public static bool IsWholeGroup(string corporateId) { return string.Equals(corporateId, WholeGroup, StringComparison.Ordinal); }

        static List<string> AttrIds(JsonElement e)
        {
            JsonElement arr;
            var ids = new List<string>();
            if (Prop(e, "ids", out arr) && arr.ValueKind == JsonValueKind.Array)
                foreach (var x in arr.EnumerateArray())
                {
                    var s = x.ValueKind == JsonValueKind.String ? x.GetString() : x.ValueKind == JsonValueKind.Number ? x.GetRawText() : null;
                    if (!string.IsNullOrEmpty(s)) ids.Add(s.Trim());
                }
            return ids;
        }

        static List<AttrOption> AttrOptions(JsonElement answer)
        {
            return Items(answer).Select(r => new AttrOption
            {
                Id = Str(r, "id"), Name = Str(r, "name"), GroupId = Str(r, "groupId"), GroupName = Str(r, "groupName"), Code = Str(r, "code"),
                Count = Int(r, "corporates") ?? Int(r, "corporateCount")
            }).Where(o => !string.IsNullOrEmpty(o.Id)).ToList();
        }

        // ---- Attribute Creation (api/user/corporate-attributes/manage)

        /// <summary>The active attribute rows of the tenant, optionally of one group and / or corporate, or the row with this id.</summary>
        public static List<AttrRow> AttrFetch(string groupId = null, string corporateId = null, int? id = null)
        {
            // scope ALL: the group's own attributes too (an older service ignores it and answers the corporate ones)
            var filter = new { kind = "ATTRIBUTES", groupId, corporateId = IsWholeGroup(corporateId) ? null : corporateId, groupingType = (string)null, id, scope = "ALL" };
            return Items(Post("corporate-attributes", Req("FETCH", filter: filter))).Select(r => new AttrRow
            {
                Id = Int(r, "id") ?? 0, Name = Str(r, "name"), GroupId = Str(r, "groupId"),
                CorporateId = string.IsNullOrWhiteSpace(Str(r, "corporateId")) ? WholeGroup : Str(r, "corporateId"), GroupingName = Str(r, "groupingName"),
                Type = Str(r, "type"), Values = Str(r, "values"),
                CreatedBy = Str(r, "createdBy"), CreatedDate = Date(r, "createdDate"), UpdatedBy = Str(r, "updatedBy"), UpdatedDate = Date(r, "updatedDate")
            }).Where(a => a.Id > 0).ToList();
        }

        /// <summary>The groupings of a group and / or corporate; groupingType "A" (attribute), "H" (hierarchy) or null for both.</summary>
        public static List<AttrGrouping> AttrFetchGroupings(string groupId = null, string corporateId = null, string groupingType = null)
        {
            return Items(Post("corporate-attributes", Req("FETCH", filter: AttrFilter("GROUPINGS", groupId, corporateId, null, groupingType)))).Select(r => new AttrGrouping
            {
                Id = Int(r, "id") ?? 0, Name = Str(r, "name"), Type = Str(r, "type"), Position = Int(r, "position") ?? 0,
                GroupId = Str(r, "groupId"), CorporateId = Str(r, "corporateId")
            }).Where(g => g.Id > 0).ToList();
        }

        /// <summary>Groups that have at least one active grouping (kind GROUPS).</summary>
        public static List<AttrOption> AttrFetchGroups(string corporateId = null)
        {
            return AttrOptions(Post("corporate-attributes", Req("FETCH", filter: AttrFilter("GROUPS", null, corporateId))));
        }

        /// <summary>Active corporates, optionally of one group (kind CORPORATES).</summary>
        public static List<AttrOption> AttrFetchCorporates(string groupId = null)
        {
            return AttrOptions(Post("corporate-attributes", Req("FETCH", filter: AttrFilter("CORPORATES", groupId, null))));
        }

        /// <summary>Adds the attribute for every corporate of the list (one row each, the procedure checks duplicates); the ATT_DATA_IDs, ordered by corporate id.</summary>
        public static List<string> AttrInsert(string name, string groupId, IEnumerable<string> corporateIds, string groupingName, string type,
            List<AttrValue> values)
        {
            var all = corporateIds.ToList();
            var ids = new List<string>();
            // the whole group's attribute is a row of its own (no corporate)
            if (all.Any(IsWholeGroup))
                ids.AddRange(AttrIds(Post("corporate-attributes", Req("INSERT", new
                {
                    kind = "ATTRIBUTE", name, groupId, corporateIds = new string[0], groupingName, type, values, scope = "GROUP"
                }))));
            var corps = all.Where(c => !IsWholeGroup(c)).ToList();
            if (corps.Count > 0)
                ids.AddRange(AttrIds(Post("corporate-attributes", Req("INSERT", new
                {
                    kind = "ATTRIBUTE", name, groupId, corporateIds = corps, groupingName, type, values
                }))));
            return ids;
        }

        /// <summary>Changes one attribute row (one corporate).</summary>
        public static void AttrUpdate(int id, string name, string groupId, string corporateId, string groupingName, string type, List<AttrValue> values)
        {
            object data = IsWholeGroup(corporateId)
                ? (object)new { kind = "ATTRIBUTE", id, name, groupId, corporateIds = new string[0], groupingName, type, values, scope = "GROUP" }
                : new { kind = "ATTRIBUTE", id, name, groupId, corporateIds = new[] { corporateId }, groupingName, type, values };
            Post("corporate-attributes", Req("UPDATE", data, id: id.ToString(CultureInfo.InvariantCulture)));
        }

        /// <summary>Deletes (soft) one attribute row; the service refuses with the procedure's message when it is mapped.</summary>
        public static void AttrDelete(int id)
        {
            Post("corporate-attributes", Req("DELETE", new { kind = "ATTRIBUTE", id }, id: id.ToString(CultureInfo.InvariantCulture)));
        }

        /// <summary>Adds a grouping (type "A" or "H") of a group and corporate at a row position; its AHG_NO.</summary>
        public static string AttrGroupingInsert(string name, string groupingType, string groupId, string corporateId, int position)
        {
            return AttrIds(Post("corporate-attributes", Req("INSERT", new { kind = "GROUPING", name, groupingType, groupId, corporateId, position }))).FirstOrDefault();
        }

        // ---- Hierarchy and Attribute Grouping (api/user/corporate-groupings/manage)

        /// <summary>One tenant-wide grouping (Type "H" hierarchy, "A" attribute); Position counts within its type, UsageCount = records linked to it.</summary>
        public class GroupingRow
        {
            public int Id, Position, UsageCount;
            public string Name, Type, CreatedBy, UpdatedBy;
            public bool Active;
            public DateTime? CreatedDate, UpdatedDate;
        }

        /// <summary>What a grouping save did and every grouping as saved.</summary>
        public class GroupingSaved
        {
            public int Created, Updated, Deleted;
            public List<GroupingRow> Items;
        }

        static GroupingRow GroupingRowOf(JsonElement r)
        {
            JsonElement a;
            return new GroupingRow
            {
                Id = Int(r, "id") ?? 0, Name = Str(r, "name"), Type = (Str(r, "type") ?? "").Trim().ToUpperInvariant(), Position = Int(r, "position") ?? 0,
                Active = !(Prop(r, "active", out a) && a.ValueKind == JsonValueKind.False), UsageCount = Int(r, "usageCount") ?? 0,
                CreatedBy = Str(r, "createdBy"), CreatedDate = Date(r, "createdDate"), UpdatedBy = Str(r, "updatedBy"), UpdatedDate = Date(r, "updatedDate")
            };
        }

        /// <summary>Every tenant-wide grouping (active and inactive), in position order.</summary>
        public static List<GroupingRow> GroupingFetch()
        {
            return Items(Post("corporate-groupings", Req("FETCH", filter: new { }))).Select(GroupingRowOf).Where(g => g.Id > 0).ToList();
        }

        /// <summary>The Update button of the grid: all changes in one transaction. A refusal is a ServiceException (409 duplicate / linked, 400 with field names data.rows.{key}.groupingName).</summary>
        public static GroupingSaved GroupingSave(object rows, IEnumerable<int> deleted, IEnumerable<string> hierarchyOrder, IEnumerable<string> attributeOrder)
        {
            var e = Post("corporate-groupings", Req("UPDATE", new { rows, deleted = deleted.ToList(), hierarchyOrder = hierarchyOrder.ToList(), attributeOrder = attributeOrder.ToList() }));
            return new GroupingSaved { Created = Int(e, "created") ?? 0, Updated = Int(e, "updated") ?? 0, Deleted = Int(e, "deleted") ?? 0, Items = Items(e).Select(GroupingRowOf).ToList() };
        }

        // ---- Attribute Mapping (api/user/corporate-attribute-mapping/manage)

        static AttrMapRow AttrMapRowOf(JsonElement r)
        {
            return new AttrMapRow
            {
                Id = Int(r, "id") ?? 0, AttributeId = Int(r, "attributeId") ?? 0, Order = Int(r, "order") ?? 0,
                AttributeName = Str(r, "attributeName"), AttributeType = Str(r, "attributeType"), GroupId = Str(r, "groupId"), GroupName = Str(r, "groupName"),
                CorporateId = Str(r, "corporateId"), CorporateName = Str(r, "corporateName"), GroupingName = Str(r, "groupingName"),
                AppType = Str(r, "appType"), BookingType = Str(r, "bookingType"), Products = Str(r, "products"), ProductNames = Str(r, "productNames"),
                Airport = Str(r, "airport"), AirportName = Str(r, "airportName"), Mandatory = Str(r, "mandatory"), Compliance = Str(r, "compliance"),
                Policy = Str(r, "policy"), PnrWise = Str(r, "pnrWise"), PaxWise = Str(r, "paxWise"), Billable = Str(r, "billable"),
                CustomInfo = Str(r, "customInfo"), RmElement = Str(r, "rmElement"),
                CreatedBy = Str(r, "createdBy"), CreatedDate = Date(r, "createdDate"), UpdatedBy = Str(r, "updatedBy"), UpdatedDate = Date(r, "updatedDate")
            };
        }

        /// <summary>The mappings of a group and / or corporate (kind MAPPINGS).</summary>
        public static List<AttrMapRow> AttrMapFetch(string groupId, string corporateId = null, bool groupScope = false)
        {
            // groupScope: the group's own mappings (no corporate), which its corporates inherit. Sent only then, so an older service still answers.
            object filter = groupScope ? (object)new { kind = "MAPPINGS", groupId, scope = "GROUP" } : new { kind = "MAPPINGS", groupId, corporateId };
            return Items(Post("corporate-attribute-mapping", Req("FETCH", filter: filter)))
                .Select(AttrMapRowOf).Where(m => m.Id > 0).ToList();
        }

        /// <summary>A dropdown of the mapping screen: GROUPS, CORPORATES, GROUPINGS, APP_TYPE, BOOKING_TYPE, CUSTOM_INFO, AIRPORT or PRODUCT.</summary>
        public static List<AttrOption> AttrMapOptions(string kind, string groupId = null, string corporateId = null)
        {
            return AttrOptions(Post("corporate-attribute-mapping", Req("FETCH", filter: new { kind, groupId, corporateId })));
        }

        static object AttrMapBody(AttrMapData d, int? id)
        {
            if (d.Scope != null)
                return new
                {
                    id, groupId = d.GroupId, corporateId = (string)null, scope = d.Scope, attributeId = d.AttributeId, groupingName = d.GroupingName,
                    appType = d.AppType, bookingType = d.BookingType, products = d.Products, airport = d.Airport, mandatory = d.Mandatory,
                    compliance = d.Compliance, policy = d.Policy, pnrWise = d.PnrWise, paxWise = d.PaxWise, billable = d.Billable,
                    customInfo = d.CustomInfo, rmElement = d.RmElement, order = d.Order
                };
            return new
            {
                id, groupId = d.GroupId, corporateId = d.CorporateId, attributeId = d.AttributeId, groupingName = d.GroupingName,
                appType = d.AppType, bookingType = d.BookingType, products = d.Products, airport = d.Airport, mandatory = d.Mandatory,
                compliance = d.Compliance, policy = d.Policy, pnrWise = d.PnrWise, paxWise = d.PaxWise, billable = d.Billable,
                customInfo = d.CustomInfo, rmElement = d.RmElement, order = d.Order
            };
        }

        /// <summary>Adds one mapping; its ATM_RCODE.</summary>
        public static string AttrMapInsert(AttrMapData d)
        {
            return AttrIds(Post("corporate-attribute-mapping", Req("INSERT", AttrMapBody(d, null)))).FirstOrDefault();
        }

        public static void AttrMapUpdate(int id, AttrMapData d)
        {
            Post("corporate-attribute-mapping", Req("UPDATE", AttrMapBody(d, id), id: id.ToString(CultureInfo.InvariantCulture)));
        }

        public static void AttrMapDelete(int id)
        {
            Post("corporate-attribute-mapping", Req("DELETE", new { id }, id: id.ToString(CultureInfo.InvariantCulture)));
        }

        // ------------------------------------------------------------------ sign-in check

        /// <summary>True when the service accepts <paramref name="token"/> for this screen (one small read).</summary>
        public static void Check(string token)
        {
            Post("corporate-policy-activity", Req("FETCH", filter: new { pageSize = 1 }), token);
        }
    }

    /// <summary>The CBT service refused or failed a call; Status is the HTTP status to answer with.</summary>
    public class ServiceException : Exception
    {
        public ServiceException(int status, string message, Dictionary<string, string> fields = null) : base(message)
        {
            Status = status;
            Fields = fields ?? new Dictionary<string, string>();
        }
        public int Status { get; private set; }
        /// <summary>The service's field errors (e.g. data.items[0].levelCode → message), when it named fields.</summary>
        public Dictionary<string, string> Fields { get; private set; }
    }
}
