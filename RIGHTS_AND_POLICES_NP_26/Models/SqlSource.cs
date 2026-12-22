using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.Json;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// The app's data, read and written only through the CBT service (Models/CbtService.cs, OTA.AppService
    /// CorporatePoliciesController); this app has no database connection. The service works on the tenant of the
    /// signed-in user's CBT token and stores the data in TENANT_APP_DEV through the dbo.usp_RP_* procedures.
    ///   Read only:   groups, corporates, hierarchies and their values, employees (api/user/corporate-directory/manage).
    ///   Read/write:  rights (api/user/corporate-rights/manage), one row per left-menu item (module BOOKING_ACTIONS,
    ///                DOMESTIC_FLIGHT...), value = {"Allow Cancellation":"Y", "Right with settings":{"Enabled":"Y",...}}.
    ///                A group row holds what the group sets; a corporate / hierarchy / employee row holds only the
    ///                rights set there (a right missing from it is inherited).
    ///   Policies:    each assignment is one rights row holding only the policy's number (product and module 'POLICY');
    ///                the policies with all their rules through api/user/corporate-policies/manage.
    ///   Approvers:   the Approver Details mapping in T_M_APPROVER_DETAILS (api/user/corporate-approvers/manage), one row per approver and product.
    ///   Activity:    api/user/corporate-policy-activity/manage.
    /// What was last read or written is kept per sign-in (<see cref="State"/>), so only changes are sent.
    /// </summary>
    public static class SqlSource
    {
        /// <summary>Always true: the app reads and writes through the CBT service only (no local file).</summary>
        public static bool Enabled
        {
            get { return true; }
        }

        /// <summary>What was last read / written for one sign-in. DataStore switches it (under its lock) with <see cref="Use"/>.</summary>
        public sealed class State
        {
            internal Dictionary<string, string> Snapshot = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            internal readonly Dictionary<int, string> CorpBranch = new Dictionary<int, string>();
            internal readonly Dictionary<int, string> ComboLevels = new Dictionary<int, string>();
            internal Dictionary<int, string> PolicySnap = new Dictionary<int, string>();
            internal readonly Dictionary<int, string> PolicyClient = new Dictionary<int, string>();
            internal readonly Dictionary<string, int> PolicyOrphans = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            internal HashSet<string> ActivitySnap = new HashSet<string>();
            internal Dictionary<string, string> ApproverSnap = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            internal object Who;
        }

        static State _state = new State();

        /// <summary>Makes <paramref name="state"/> the one Load / Save work on. Called by DataStore while it holds its lock.</summary>
        public static void Use(State state) { _state = state ?? new State(); }

        // ------------------------------------------------------------------ what the app knows about each row
        class Who
        {
            public string GroupId, BranchId, ClientId = "", Levels = "", LevelText, EmpId = "", EmpMail;
            public string Key { get { return GroupId + "|" + ClientId + "|" + Levels + "|" + EmpId; } }
        }

        // Rows of menu modules this app manages, as last read / written: "who|PRODUCT|MODULE" -> value.
        static Dictionary<string, string> _snapshot { get { return _state.Snapshot; } set { _state.Snapshot = value; } }
        static Dictionary<int, string> CorpBranch { get { return _state.CorpBranch; } }
        // The levels as stored for a hierarchy combination ('30564,0,0,0' and '30564' are the same choice): reused when saving.
        static Dictionary<int, string> ComboLevels { get { return _state.ComboLevels; } }

        // ------------------------------------------------------------------ the menus (same rules as the screen)
        public class Menu
        {
            public string Product, ModuleId, Name, Tab, Trip;
            public List<RightDefinition> Rights = new List<RightDefinition>();
        }

        static readonly string Dot = " · ";
        static readonly Dictionary<string, string> TripOnly = new Dictionary<string, string> { { "singleInvoiceRoundtrip", "International" } };
        static readonly Dictionary<string, string[]> TrfFields = new Dictionary<string, string[]>
        {
            { "Domestic", new[] { "domestic", "domApproval", "domCabin" } },
            { "International", new[] { "international", "intlApproval", "intlCabin" } }
        };

        static List<Menu> _menus;
        public static List<Menu> Menus { get { return _menus ?? (_menus = BuildMenus()); } }

        static bool InProduct(RightDefinition d, string p)
        {
            if (p == "Common") return d.Product == "Common" || d.Category == "Approver Option";
            return (d.Product ?? "").Split(new[] { Dot }, StringSplitOptions.None).Contains(p);
        }

        static bool InTrip(RightDefinition d, string trip)
        {
            string only;
            if (TripOnly.TryGetValue(d.Key, out only)) return only == trip;
            var f = d.Fields ?? new List<RuleField>();
            if (d.Category == "Travel Request Form") return f.Any(x => TrfFields[trip].Contains(x.Key));
            var g = f.Where(x => x.Group == "Domestic" || x.Group == "International").ToList();
            if (g.Count == 0 || g.Count < f.Count) return true;
            return g.Any(x => x.Group == trip);
        }

        static List<Menu> BuildMenus()
        {
            var tabs = new[]
            {
                new { V = "Common", Code = "COMMON", Label = "General Rights", Menu = (string)null, Trips = new string[0] },
                new { V = "Air", Code = "AIR", Label = "Air", Menu = "Flight", Trips = new[] { "Domestic", "International" } },
                new { V = "Hotel", Code = "HOTEL", Label = "Hotel", Menu = "Hotel", Trips = new[] { "Domestic", "International" } },
                new { V = "Car", Code = "CAR", Label = "Car", Menu = "Car", Trips = new[] { "Domestic" } },
                new { V = "Bus", Code = "BUS", Label = "Bus", Menu = "Bus", Trips = new[] { "Domestic" } },
                new { V = "Train", Code = "TRAIN", Label = "Train", Menu = "Train", Trips = new[] { "Domestic" } },
                new { V = "Insurance", Code = "INSURANCE", Label = "Insurance", Menu = "Insurance", Trips = new[] { "Domestic" } },
                new { V = "Visa", Code = "VISA", Label = "Visa", Menu = "Visa", Trips = new[] { "International" } },
            };
            var screen = Catalog.Rights.Where(r => r.InRightsSheet || r.Category == "Approver Option").ToList();
            var cats = Catalog.RightCategories.ToList();
            var menus = new List<Menu>();
            foreach (var t in tabs)
            {
                var defs = screen.Where(r => InProduct(r, t.V)).ToList();
                if (t.Menu != null)
                    foreach (var trip in t.Trips)
                        menus.Add(new Menu
                        {
                            Product = t.Code, Tab = t.Label, Trip = trip, Name = trip + " " + t.Menu,
                            ModuleId = Code(trip + " " + t.Menu),
                            Rights = defs.Where(r => InTrip(r, trip)).OrderBy(r => cats.IndexOf(r.Category)).ThenBy(r => screen.IndexOf(r)).ToList()
                        });
                else
                    foreach (var c in cats)
                    {
                        var list = defs.Where(r => r.Category == c).ToList();
                        if (list.Count > 0) menus.Add(new Menu { Product = t.Code, Tab = t.Label, Name = c, ModuleId = Code(c), Rights = list });
                    }
            }
            return menus;
        }

        static string Code(string s)
        {
            var sb = new StringBuilder();
            foreach (var ch in s) sb.Append(char.IsLetterOrDigit(ch) && ch < 128 ? char.ToUpperInvariant(ch) : '_');
            var code = sb.ToString();
            while (code.Contains("__")) code = code.Replace("__", "_");
            return code.Trim('_');
        }

        /// <summary>The settings of a right shown in this menu (a trip menu shows only that trip's settings), with their JSON names.</summary>
        static List<KeyValuePair<string, RuleField>> MenuFields(RightDefinition d, string trip)
        {
            var result = new List<KeyValuePair<string, RuleField>>();
            if (d.Fields == null) return result;
            string other = trip == "Domestic" ? "International" : trip == "International" ? "Domestic" : null;
            var seen = new HashSet<string> { "Enabled" };
            foreach (var f in d.Fields)
            {
                if (other != null && (f.Group == other || (d.Category == "Travel Request Form" && TrfFields[other].Contains(f.Key)))) continue;
                var name = string.IsNullOrEmpty(f.Label) ? f.Key : f.Label;
                if (!string.IsNullOrEmpty(f.Group) && !(trip != null && (f.Group == "Domestic" || f.Group == "International"))) name = f.Group + " - " + name;
                if (seen.Contains(name)) name = name + " (" + f.Key + ")";
                seen.Add(name);
                result.Add(new KeyValuePair<string, RuleField>(name, f));
            }
            return result;
        }

        static List<KeyValuePair<string, RightDefinition>> MenuRights(Menu m)
        {
            var seen = new HashSet<string>();
            var result = new List<KeyValuePair<string, RightDefinition>>();
            foreach (var r in m.Rights)
            {
                var name = r.Name;
                if (seen.Contains(name)) name = name + " (" + r.Key + ")";
                seen.Add(name);
                result.Add(new KeyValuePair<string, RightDefinition>(name, r));
            }
            return result;
        }

        // ------------------------------------------------------------------ load
/// <summary>
        /// Fills everything from SQL Server: the organisation, rights, policies (and where they are assigned), approvers
        /// and the activity list. <paramref name="legacy"/> (the old local file) is used once, while dbo.T_M_RP_POLICY_V2
        /// is still empty: its policies, approvers and activity are taken over and written to SQL Server by the next save.
        /// Returns true when the legacy file was taken over.
        /// </summary>
        public static bool Load(DataRoot d, Func<DataRoot> legacy)
        {
            bool imported = false;
            LoadMasters(d);
            LoadPolicyDefinitions(d);
            LoadActivity(d);
            if (d.Policies.Count == 0 && legacy != null)
            {
                var old = legacy();
                if (old != null && old.Policies != null && old.Policies.Count > 0)
                {
                    d.Policies = old.Policies;
                    if (old.Approvers != null && old.Approvers.Count > 0) d.Approvers = old.Approvers;
                    if (d.Activity.Count == 0 && old.Activity != null) d.Activity = old.Activity;
                    imported = true;
                }
            }
            // One read of every rights row the app manages: the menus, the policy assignments and the approvers.
            var rows = CbtService.FetchRights(string.Join(",", Menus.Select(m => m.Product).Distinct().Concat(new[] { PolicyProduct })));
            LoadRights(d, rows);   // also the policy assignments
            LoadApprovers(d, imported);
            return imported;
        }

        static string S(JsonElement e, string name) { return CbtService.Str(e, name); }

        /// <summary>Every row of a directory kind, 500 at a time (the service pages by name, then id).</summary>
        static List<JsonElement> DirAll(string kind, Dictionary<string, object> filter, string sortName)
        {
            const int Page = 500;
            var all = new List<JsonElement>();
            string afterName = null;
            int? afterId = null;
            while (true)
            {
                var f = new Dictionary<string, object>(filter ?? new Dictionary<string, object>()) { { "kind", kind }, { "pageSize", Page } };
                if (afterName != null) { f["afterName"] = afterName; f["afterId"] = afterId; }
                var items = CbtService.DirectoryItems(CbtService.Directory(f));
                all.AddRange(items);
                if (items.Count < Page) return all;
                var last = items[items.Count - 1];
                afterName = S(last, sortName) ?? "";
                afterId = CbtService.Int(last, "id");
            }
        }

        static void LoadMasters(DataRoot d)
        {
            d.Groups = new List<Group>();
            d.Corporates = new List<Corporate>();
            d.Employees = new List<Employee>();
            CorpBranch.Clear();
            var groupByCode = new Dictionary<string, Group>(StringComparer.OrdinalIgnoreCase);
            var corpByCode = new Dictionary<string, Corporate>(StringComparer.OrdinalIgnoreCase);

            foreach (var r in DirAll("GROUPS", null, "name"))
            {
                var g = new Group { Id = CbtService.Int(r, "id") ?? 0, Code = S(r, "code"), Name = S(r, "name") ?? S(r, "code"), Region = S(r, "region") };
                if (string.IsNullOrEmpty(g.Code) || groupByCode.ContainsKey(g.Code)) continue;
                groupByCode[g.Code] = g;
                d.Groups.Add(g);
            }

            foreach (var r in DirAll("CORPORATES", null, "name"))
            {
                Group g;
                var code = S(r, "code");
                if (string.IsNullOrEmpty(code) || corpByCode.ContainsKey(code) || !groupByCode.TryGetValue(S(r, "groupCode") ?? "", out g)) continue;
                var c = new Corporate { Id = CbtService.Int(r, "id") ?? 0, GroupId = g.Id, Code = code, Name = S(r, "name") ?? code, City = S(r, "city"), Departments = new List<Department>() };
                corpByCode[code] = c;
                CorpBranch[c.Id] = S(r, "branchId");
                d.Corporates.Add(c);
            }

            // Hierarchy names per corporate and position, and each corporate's hierarchy values.
            var names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var deptOf = new Dictionary<string, Department>();
            var displayNames = new Dictionary<Department, Dictionary<string, int>>();
            foreach (var c in d.Corporates)
            {
                var h = CbtService.Directory(new Dictionary<string, object> { { "kind", "HIERARCHY" }, { "corporateId", c.Id }, { "counts", false } });
                JsonElement levels, values;
                if (h.ValueKind != JsonValueKind.Object) continue;
                if (h.TryGetProperty("levels", out levels) && levels.ValueKind == JsonValueKind.Array)
                    foreach (var l in levels.EnumerateArray())
                    {
                        var no = CbtService.Int(l, "levelNo");
                        if (no.HasValue) names[c.Code + "|" + no.Value] = S(l, "name");
                    }
                if (!h.TryGetProperty("values", out values) || values.ValueKind != JsonValueKind.Array) continue;
                foreach (var r in values.EnumerateArray())
                {
                    var no = CbtService.Int(r, "levelNo");
                    var id = CbtService.Int(r, "id");
                    if (!no.HasValue || no.Value < 0 || no.Value > 99 || !id.HasValue) continue;
                    Department dept;
                    var k = c.Code + "|" + no.Value;
                    if (!deptOf.TryGetValue(k, out dept))
                    {
                        dept = new Department { Id = c.Id * 100 + no.Value, Levels = new List<Level>() };
                        deptOf[k] = dept;
                        displayNames[dept] = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                        c.Departments.Add(dept);
                    }
                    var dn = S(r, "displayName") ?? "";
                    int count;
                    displayNames[dept].TryGetValue(dn, out count);
                    displayNames[dept][dn] = count + 1;
                    dept.Levels.Add(new Level { Id = id.Value, Name = S(r, "name") ?? "", Rank = dept.Levels.Count + 1 });
                }
            }

            var text = CultureInfo.InvariantCulture.TextInfo;
            var levelById = new Dictionary<int, Corporate>();
            foreach (var c in d.Corporates)
            {
                c.Departments = c.Departments.OrderBy(x => x.Id).ToList();
                var codes = new HashSet<string>();
                foreach (var dept in c.Departments)
                {
                    int no = dept.Id - c.Id * 100;
                    string n;
                    if (!names.TryGetValue(c.Code + "|" + no, out n) || string.IsNullOrWhiteSpace(n))
                        n = displayNames[dept].OrderByDescending(kv => kv.Value).Select(kv => kv.Key).FirstOrDefault();
                    if (string.IsNullOrWhiteSpace(n)) n = "Level " + no;
                    dept.Name = text.ToTitleCase(n.Trim().ToLowerInvariant());
                    var u = dept.Name.ToUpperInvariant();
                    var code = u.Contains("LOCATION") ? HierarchyLevels.LocationCode
                        : u.Contains("DEPART") ? HierarchyLevels.DepartmentCode
                        : u.Contains("BAND") || u.Contains("GRADE") ? HierarchyLevels.JobBandCode
                        : u.Contains("COST") ? HierarchyLevels.CostCenterCode
                        : "H" + no;
                    if (!codes.Add(code)) { code = code + no; codes.Add(code); }
                    dept.Code = code;
                    foreach (var l in dept.Levels) if (!levelById.ContainsKey(l.Id)) levelById[l.Id] = c;
                }
            }

            foreach (var c in d.Corporates.ToList())
                foreach (var r in DirAll("EMPLOYEES", new Dictionary<string, object> { { "corporateId", c.Id } }, "firstName"))
                {
                    if (string.IsNullOrEmpty(S(r, "code"))) continue;
                    var name = ((S(r, "firstName") ?? "") + " " + (S(r, "lastName") ?? "")).Trim();
                    var e = new Employee
                    {
                        Id = CbtService.Int(r, "id") ?? 0, CorporateId = c.Id, Code = S(r, "code"),
                        Name = name.Length > 0 ? name : (S(r, "userName") ?? S(r, "code")),
                        Email = S(r, "email"), Designation = S(r, "designation"), Values = new List<int>()
                    };
                    // One value per hierarchy, in hierarchy order.
                    var mine = new Dictionary<int, int>();
                    foreach (var part in (S(r, "levelValues") ?? "").Split(','))
                    {
                        int v;
                        Corporate owner;
                        if (!int.TryParse(part.Trim(), out v) || !levelById.TryGetValue(v, out owner) || owner.Id != c.Id) continue;
                        var dept = c.Departments.First(x => x.Levels.Any(l => l.Id == v));
                        if (!mine.ContainsKey(dept.Id)) mine[dept.Id] = v;
                    }
                    e.Values = c.Departments.Where(x => mine.ContainsKey(x.Id)).Select(x => mine[x.Id]).ToList();
                    var depValue = c.Departments.FirstOrDefault(x => x.Code == HierarchyLevels.DepartmentCode);
                    if (depValue != null && mine.ContainsKey(depValue.Id)) e.LevelId = mine[depValue.Id];
                    d.Employees.Add(e);
                }
        }

        /// <summary>Finds the app's scope ("G:77", "C:501", "X:3", "E:9001") of a table row's who-columns.</summary>
        class WhoIndex
        {
            readonly DataRoot _d;
            readonly Dictionary<string, Group> _groups;
            readonly Dictionary<string, Corporate> _corps;
            readonly Dictionary<string, Employee> _emps = new Dictionary<string, Employee>(StringComparer.OrdinalIgnoreCase);

            public WhoIndex(DataRoot d)
            {
                _d = d;
                if (d.Combos == null) d.Combos = new List<HierarchyCombo>();
                _groups = d.Groups.ToDictionary(g => g.Code, StringComparer.OrdinalIgnoreCase);
                _corps = d.Corporates.ToDictionary(c => c.Code, StringComparer.OrdinalIgnoreCase);
                foreach (var e in d.Employees) _emps[e.CorporateId + "|" + e.Code] = e;
            }

            /// <summary>The scope key, or null when the row's group / corporate / employee is not (or no longer) known.</summary>
            public string ScopeKey(string group, string client, string levels, string emp)
            {
                Group g;
                if (!_groups.TryGetValue(group ?? "", out g)) return null;
                if (client == "") return "G:" + g.Id;
                Corporate c;
                if (!_corps.TryGetValue(client, out c) || c.GroupId != g.Id) return null;
                if (emp != "")
                {
                    Employee e;
                    return _emps.TryGetValue(c.Id + "|" + emp, out e) ? "E:" + e.Id : null;
                }
                if (levels == "") return "C:" + c.Id;
                var values = levels.Split(',').Select(x => { int v; return int.TryParse(x.Trim(), out v) ? v : 0; }).Where(v => v > 0).Distinct().OrderBy(v => v).ToList();
                if (values.Count == 0) return null;
                var combo = _d.Combos.FirstOrDefault(x => x.CorporateId == c.Id && x.Values.OrderBy(v => v).SequenceEqual(values));
                if (combo == null)
                {
                    combo = new HierarchyCombo { Id = _d.Combos.Count == 0 ? 1 : _d.Combos.Max(x => x.Id) + 1, CorporateId = c.Id, Values = values };
                    _d.Combos.Add(combo);
                }
                if (!ComboLevels.ContainsKey(combo.Id)) ComboLevels[combo.Id] = levels;
                else if (ComboLevels[combo.Id] != levels) return null;   // the same choice saved twice: the first one is used
                return "X:" + combo.Id;
            }
        }

        static Dictionary<string, object> ParseObject(string raw)
        {
            try { return DataStore.Serializer().DeserializeObject(raw) as Dictionary<string, object>; }
            catch (ArgumentException) { return null; }
        }

        static void LoadRights(DataRoot d, List<CbtService.RightRow> rows)
        {
            d.Rights = new Dictionary<string, Dictionary<string, bool>>();
            d.RightSettings = new Dictionary<string, Dictionary<string, Dictionary<string, object>>>();
            _snapshot = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            ComboLevels.Clear();
            var who = new WhoIndex(d);
            var menus = Menus.ToDictionary(m => m.Product + "|" + m.ModuleId);

            // Only the menu modules: other rows (policies, approvers, old per-right modules) are read elsewhere or left alone.
            foreach (var r in rows)
            {
                Menu m;
                if (!menus.TryGetValue(r.ProductId + "|" + r.ModuleId, out m)) continue;
                var scopeKey = who.ScopeKey(r.GroupId, r.ClientId, r.Levels, r.EmpId);
                if (scopeKey == null) continue;
                var raw = r.Value ?? "";
                var obj = ParseObject(raw);
                if (obj == null) continue;
                _snapshot[string.Join("|", r.GroupId, r.ClientId, r.Levels, r.EmpId, m.Product, m.ModuleId)] = raw;
                ApplyRow(d, scopeKey, m, obj);
            }
            LoadPolicies(d, who, rows);
            LoadPolicyApprovals(d, who, rows);
            _who = who;
        }

        /// <summary>Policy Based Approver: one row per corporate and policy (<see cref="PolicyApprovalRules.Module"/>).</summary>
        static void LoadPolicyApprovals(DataRoot d, WhoIndex who, List<CbtService.RightRow> rows)
        {
            d.PolicyApprovals = new List<PolicyApproval>();
            foreach (var r in rows.Where(x => string.Equals(x.ProductId, PolicyProduct, StringComparison.OrdinalIgnoreCase)))
            {
                var policyId = PolicyApprovalRules.PolicyOf(r.ModuleId);
                if (!policyId.HasValue) continue;
                var scopeKey = who.ScopeKey(r.GroupId, r.ClientId, r.Levels, r.EmpId);
                if (scopeKey == null || !scopeKey.StartsWith("C:")) continue;
                var s = PolicyApprovalRules.Read(r.Value ?? "", int.Parse(scopeKey.Substring(2)), policyId.Value);
                if (s == null) continue;
                _snapshot[string.Join("|", r.GroupId, r.ClientId, r.Levels, r.EmpId, PolicyProduct, PolicyApprovalRules.Module(policyId.Value))] = PolicyApprovalRules.Write(s);   // as read: a row saved by an older version is not sent again unless it is edited
                d.PolicyApprovals.Add(s);
            }
        }

        static WhoIndex _who { get { return (WhoIndex)_state.Who; } set { _state.Who = value; } }

        // ------------------------------------------------------------------ policy definitions (api/user/corporate-policies/manage)
        static Dictionary<int, string> _policySnap { get { return _state.PolicySnap; } set { _state.PolicySnap = value; } }

        /// <summary>The client ID stored on each policy (RPP_CLIENT_ID); nothing for a policy the service returned without one (an older service).</summary>
        static Dictionary<int, string> _policyClient { get { return _state.PolicyClient; } }

        /// <summary>The one corporate a policy is used by (directly, or through its hierarchies / employees); "" for none, several, or a whole group.</summary>
        static string PolicyClientId(DataRoot d, int policyId)
        {
            var codes = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var a in (d.Assignments ?? new List<Assignment>()).Where(x => x.PolicyId == policyId))
            {
                if (a.Scope == Scopes.Group) return "";
                var who = Resolve(d, RightStore.Prefix(a.Scope) + a.TargetId);
                if (who != null && !string.IsNullOrEmpty(who.ClientId)) codes.Add(who.ClientId);
            }
            return codes.Count == 1 ? codes.First() : "";
        }

        static string PolicyJson(Policy p)
        {
            return Json(new object[] { p.Name, p.Description, p.Color, p.Status, p.Products, p.Rules, p.CreatedOn, p.UpdatedOn });
        }

        static void LoadPolicyDefinitions(DataRoot d)
        {
            d.Policies = new List<Policy>();
            _policySnap = new Dictionary<int, string>();
            _policyClient.Clear();
            var ser = DataStore.Serializer();
            foreach (var r in CbtService.FetchPolicies())
            {
                List<string> products;
                List<PolicyRule> rules;
                try { products = ser.Deserialize<List<string>>(r.Products ?? "[]") ?? new List<string>(); }
                catch (ArgumentException) { products = new List<string>(); }
                try { rules = ser.Deserialize<List<PolicyRule>>(r.Rules ?? "[]") ?? new List<PolicyRule>(); }
                catch (ArgumentException) { rules = new List<PolicyRule>(); }
                var p = new Policy
                {
                    Id = r.Id, Name = r.Name, Description = r.Description ?? "", Color = r.Color ?? "#5b4ff5",
                    Status = r.Status ?? "Active", Products = products, Rules = rules, CreatedOn = r.CreatedOn, UpdatedOn = r.UpdatedOn
                };
                d.Policies.Add(p);
                _policySnap[p.Id] = PolicyJson(p);
                if (r.ClientId != null) _policyClient[p.Id] = r.ClientId;
            }
        }

        // ------------------------------------------------------------------ activity (api/user/corporate-policy-activity/manage)
        static HashSet<string> _activitySnap { get { return _state.ActivitySnap; } set { _state.ActivitySnap = value; } }
        static string ActivityKey(ActivityEntry a) { return a.At + "|" + a.Kind + "|" + a.Text; }

        static void LoadActivity(DataRoot d)
        {
            d.Activity = new List<ActivityEntry>();
            _activitySnap = new HashSet<string>();
            foreach (var a in CbtService.FetchActivity(60))
            {
                d.Activity.Add(a);
                _activitySnap.Add(ActivityKey(a));
            }
        }

        // ------------------------------------------------------------------ approvers
        // The Approver Details mapping lives in dbo.T_M_APPROVER_DETAILS (api/user/corporate-approvers/manage), one row per approver
        // and product: for an employee (empCode) or a hierarchy combination (levels) of a corporate. Products are the approver
        // product codes (AIRD, AIRI, ...), or ALL when the approvers are the same for every product (not "product wise").
        // Approvers and behalf-of people are stored by e-mail address. Only the mapping is stored: no other set-up option.

        const string AllProducts = "ALL";
        /// <summary>The products this screen owns in T_M_APPROVER_DETAILS (other products belong to Employee Creation).</summary>
        static IEnumerable<string> ApproverProducts { get { return new[] { AllProducts }.Concat(ApproverRules.ProductCodes); } }
        /// <summary>Longest approver / behalf-of e-mail address the table holds (APD_APPROVER, APD_BEHALF_OF).</summary>
        public const int MaxApproverMail = 50;

        // Approver rows of each target as last read / written: "client|empCode|levels" -> rows signature.
        static Dictionary<string, string> _approverSnap { get { return _state.ApproverSnap; } set { _state.ApproverSnap = value; } }

        static string Mail(DataRoot d, int id)
        {
            var ix = _ix ?? new SaveIndex(d);
            Employee e;
            var m = ix.Emps.TryGetValue(id, out e) ? (e.Email ?? "").Trim() : "";
            return m.Length > 0 && m.Length <= MaxApproverMail && m.IndexOf('@') > 0 ? m : null;
        }

        /// <summary>Why the set-up can't be stored (an approver without a usable e-mail address), or null.</summary>
        public static string ApproverMailProblem(DataRoot d, ApproverSetup s)
        {
            foreach (var g in ApproverRules.AllGroups(s))
                foreach (var l in g.Approvers ?? new List<ApproverLine>())
                    foreach (var id in new[] { (int?)l.EmployeeId, l.BehalfOf }.Where(x => x.HasValue).Select(x => x.Value))
                        if (Mail(d, id) == null)
                        {
                            var e = d.Employees.FirstOrDefault(x => x.Id == id);
                            var who = e == null ? "An approver" : e.Name + " (" + e.Code + ")";
                            return who + " has no e-mail address of at most " + MaxApproverMail + " characters, so they can't be saved in the approver details.";
                        }
            return null;
        }

        /// <summary>The table rows of one set-up (empty when it has no approver details).</summary>
        static List<CbtService.ApproverRow> ApproverRows(DataRoot d, Who who, ApproverSetup s)
        {
            // the same mapping as Employee Creation (ApproverRules.RowsOf)
            return ApproverRules.RowsOf(s, id => Mail(d, id)).Select(r => new CbtService.ApproverRow
            {
                ClientId = who.ClientId ?? "", EmpCode = who.EmpId ?? "", Levels = who.Levels ?? "", Product = r.Product, Approver = r.Approver,
                BehalfOf = r.BehalfOf, Type = r.Type, Serial = r.Serial, Policies = r.Policies, BookingType = r.BookingType
            }).ToList();
        }

        static string ApproverSignature(IEnumerable<CbtService.ApproverRow> rows)
        {
            return string.Join("\n", rows.Select(r => string.Join("|", r.Product, r.Serial, (r.Approver ?? "").ToLowerInvariant(), (r.BehalfOf ?? "").ToLowerInvariant(),
                r.Type, r.Policies ?? "", r.BookingType ?? "")).OrderBy(x => x, StringComparer.Ordinal));
        }

        static void LoadApprovers(DataRoot d, bool keepImported)
        {
            _approverSnap = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var fromSql = new List<ApproverSetup>();
            var corps = d.Corporates.GroupBy(c => c.Code, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
            var groups = d.Groups.GroupBy(g => g.Id).ToDictionary(g => g.Key, g => g.First());
            List<CbtService.ApproverRow> fetched;
            try { fetched = CbtService.FetchApprovers(ApproverProducts); }
            catch (ServiceException ex) when (ex.Status == 404 || ex.Status == 405)
            {
                // A CBT service without api/user/corporate-approvers (not deployed yet): the rest of the screen still works.
                Console.Error.WriteLine("Approver Details not loaded: the CBT service has no api/user/corporate-approvers/manage (" + ex.Message + ")");
                if (!keepImported) d.Approvers = fromSql;
                return;
            }
            _ix = new SaveIndex(d);   // employee lookups of this load (rebuilt when a new hierarchy combination appears)
            try
            {
            // One set-up per employee mapping (levels empty) or per hierarchy combination: a hierarchy mapping is stored once for
            // each employee it reaches (empCode + levels), all alike, or with an empty empCode while the hierarchy has nobody.
            foreach (var target in fetched.GroupBy(r => r.Levels != "" ? r.ClientId + "||" + r.Levels : r.ClientId + "|" + r.EmpCode + "|", StringComparer.OrdinalIgnoreCase))
            {
                var first = target.First();
                var isAll = string.Equals(first.Levels, CorporateLevels, StringComparison.OrdinalIgnoreCase);   // the corporate's approvers
                var isCombo = first.Levels != "" && !isAll;
                Corporate corp;
                Group grp;
                if (!corps.TryGetValue(first.ClientId ?? "", out corp) || !groups.TryGetValue(corp.GroupId, out grp)) continue;
                var scopeKey = isAll ? "C:" + corp.Id : _who.ScopeKey(grp.Code, corp.Code, isCombo ? first.Levels : "", isCombo ? "" : first.EmpCode ?? "");
                // the set-up is read from one employee's rows (the hierarchy's own rows when it has nobody)
                var src = isCombo || isAll
                    ? target.GroupBy(r => r.EmpCode ?? "", StringComparer.OrdinalIgnoreCase).OrderBy(g => g.Key == "" ? 0 : 1).ThenBy(g => g.Key, StringComparer.Ordinal).First().ToList()
                    : target.ToList();
                if (scopeKey == null || !(scopeKey.StartsWith("E:") || scopeKey.StartsWith("X:") || scopeKey.StartsWith("C:"))) continue;

                // Approvers by e-mail address: the corporate's own employees first, then anyone's.
                Func<string, int?> byMail = m =>
                {
                    if (string.IsNullOrWhiteSpace(m)) return null;
                    var e = d.Employees.FirstOrDefault(x => x.CorporateId == corp.Id && string.Equals((x.Email ?? "").Trim(), m.Trim(), StringComparison.OrdinalIgnoreCase))
                         ?? d.Employees.FirstOrDefault(x => string.Equals((x.Email ?? "").Trim(), m.Trim(), StringComparison.OrdinalIgnoreCase));
                    return e == null ? (int?)null : e.Id;
                };
                // the rows -> approver details: the same mapping as Employee Creation (ApproverRules.SetupOf)
                var s = ApproverRules.SetupOf(src.Select(r => new ApproverRules.StoredRow
                {
                    Product = r.Product, Approver = r.Approver, BehalfOf = r.BehalfOf, Type = r.Type, Serial = r.Serial, Policies = r.Policies, BookingType = r.BookingType
                }), byMail);
                if (s.Groups.Count == 0 && (s.PolicySets == null || s.PolicySets.Count == 0)) continue;   // nobody known: the rows are left as they are
                s.Scope = scopeKey.StartsWith("E:") ? Scopes.Employee : scopeKey.StartsWith("C:") ? Scopes.Corporate : Scopes.Combo;
                s.TargetId = int.Parse(scopeKey.Substring(2));
                fromSql.Add(s);
                // What is in the table now, per stored target, so a save sends only the targets that differ.
                foreach (var stored in target.GroupBy(r => r.ClientId + "|" + r.EmpCode + "|" + r.Levels, StringComparer.OrdinalIgnoreCase))
                    _approverSnap[stored.Key] = ApproverSignature(stored);
            }
            }
            finally { _ix = null; }
            if (!keepImported || fromSql.Count > 0) d.Approvers = fromSql;
        }

        /// <summary>Writes the approver mapping of every target whose rows changed since the last load / save.</summary>
        /// <summary>APD_LEVELS of the corporate's own approvers (Approvers â€º Corporate tab).</summary>
        const string CorporateLevels = "ALL";

        static void SaveApprovers(DataRoot d)
        {
            var desired = new Dictionary<string, List<CbtService.ApproverRow>>(StringComparer.OrdinalIgnoreCase);
            Action<Who, ApproverSetup> add = (who, s) =>
            {
                var rows = ApproverRows(d, who, s);
                if (rows.Count == 0) return;
                var key = who.ClientId + "|" + (who.EmpId ?? "") + "|" + (who.Levels ?? "");
                List<CbtService.ApproverRow> list;
                if (desired.TryGetValue(key, out list)) list.AddRange(rows); else desired[key] = rows;
            };
            var setups = (d.Approvers ?? new List<ApproverSetup>()).ToList();
            var ownEmployees = new HashSet<int>(setups.Where(s => s.Scope == Scopes.Employee).Select(s => s.TargetId));

            // An employee's own mapping: their code, no levels.
            foreach (var s in setups.Where(s => s.Scope == Scopes.Employee))
            {
                var who = Resolve(d, "E:" + s.TargetId);
                if (who != null && !string.IsNullOrEmpty(who.ClientId) && !string.IsNullOrEmpty(who.EmpId)) add(who, s);
            }

            // A hierarchy mapping: one copy per employee it reaches (their code + the levels), like the screen shows it: an employee
            // without their own mapping gets the most specific combination they hold (more values, then the right-most hierarchy,
            // then the newest). A combination that reaches nobody keeps its rows under an empty employee code.
            var combos = setups.Where(s => s.Scope == Scopes.Combo).GroupBy(s => s.TargetId).ToDictionary(g => g.Key, g => g.ToList());
            // The corporate's approvers (Corporate tab): stored like a hierarchy mapping, with levels "ALL", once per employee
            // that has neither their own mapping nor a hierarchy one (under an empty employee code while that is nobody).
            var corpSetups = setups.Where(s => s.Scope == Scopes.Corporate).GroupBy(s => s.TargetId).ToDictionary(g => g.Key, g => g.ToList());
            foreach (var corp in d.Corporates)
            {
                List<ApproverSetup> cs;
                corpSetups.TryGetValue(corp.Id, out cs);
                var cw = cs == null ? null : Resolve(d, "C:" + corp.Id);
                if (cw != null && string.IsNullOrEmpty(cw.ClientId)) cw = null;
                var corpReached = false;
                var mine = (d.Combos ?? new List<HierarchyCombo>()).Where(x => x.CorporateId == corp.Id && combos.ContainsKey(x.Id))
                    .Select(x => new
                    {
                        Combo = x,
                        Rank = x.Values.Select(v => corp.Departments.FindIndex(dep => dep.Levels.Any(l => l.Id == v))).DefaultIfEmpty(-1).Max(),
                        Who = Resolve(d, "X:" + x.Id)
                    })
                    .Where(x => x.Who != null && !string.IsNullOrEmpty(x.Who.ClientId))
                    .OrderByDescending(x => x.Combo.Values.Count).ThenByDescending(x => x.Rank).ThenByDescending(x => x.Combo.Id).ToList();
                if (mine.Count == 0 && cw == null) continue;
                var reached = new HashSet<int>();
                foreach (var e in d.Employees.Where(e => e.CorporateId == corp.Id && !string.IsNullOrEmpty(e.Code) && !ownEmployees.Contains(e.Id)))
                {
                    var values = e.Values != null && e.Values.Count > 0 ? e.Values : new List<int> { e.LevelId };
                    var best = mine.FirstOrDefault(x => x.Combo.Values.All(values.Contains));
                    if (best == null)
                    {
                        if (cw == null) continue;
                        corpReached = true;
                        var cwho = new Who { GroupId = cw.GroupId, ClientId = cw.ClientId, Levels = CorporateLevels, EmpId = e.Code };
                        foreach (var s in cs) add(cwho, s);
                        continue;
                    }
                    reached.Add(best.Combo.Id);
                    var who = new Who { GroupId = best.Who.GroupId, ClientId = best.Who.ClientId, Levels = best.Who.Levels, EmpId = e.Code };
                    foreach (var s in combos[best.Combo.Id]) add(who, s);
                }
                foreach (var x in mine.Where(x => !reached.Contains(x.Combo.Id)))
                    foreach (var s in combos[x.Combo.Id]) add(x.Who, s);
                if (cw != null && !corpReached)
                    foreach (var s in cs) add(new Who { GroupId = cw.GroupId, ClientId = cw.ClientId, Levels = CorporateLevels, EmpId = "" }, s);
            }
            var changed = desired.Where(kv => { string old; return !_approverSnap.TryGetValue(kv.Key, out old) || old != ApproverSignature(kv.Value); }).Select(kv => kv.Key).ToList();
            var removed = _approverSnap.Keys.Where(k => !desired.ContainsKey(k)).ToList();
            if (changed.Count + removed.Count == 0) return;
            CbtService.SaveApprovers(ApproverProducts, changed.Concat(removed).ToList(), changed.SelectMany(k => desired[k]).ToList());
            foreach (var k in changed) _approverSnap[k] = ApproverSignature(desired[k]);
            foreach (var k in removed) _approverSnap.Remove(k);
        }

        // ------------------------------------------------------------------ policies
        // The policy and all its rules are kept in T_M_RP_POLICY only. Where it applies is one row in T_M_CORPORATE_RIGHTS per
        // group / corporate / hierarchy / employee, whose own columns name the client:
        //   product 'POLICY', module 'POLICY', value {"policyId":5}
        // Older rows (one per rule, module 'POLICY_' + rule, with a copy of the rule) are still read; the next save replaces them.
        // A row whose policy is not in T_M_RP_POLICY (deleted there) is not shown; it is removed when a new policy gets that number,
        // so the new policy does not take over the old one's place.
        // Rows without "policyId" (written by hand or by the seed scripts) are left alone.
        /// <summary>The module of the one row that maps a policy.</summary>
        const string PolicyMapModule = "POLICY";
        const string PolicyProduct = "POLICY";

        /// <summary>The module of an older row (one per rule); only read, never written.</summary>
        public static string PolicyModule(string ruleKey)
        {
            var s = System.Text.RegularExpressions.Regex.Replace(ruleKey, "([a-z0-9])([A-Z])", "$1_$2");
            s = System.Text.RegularExpressions.Regex.Replace(s, "([A-Z]+)([A-Z][a-z])", "$1_$2");
            return "POLICY_" + Code(s);
        }

        /// <summary>Rows of a policy that is not in T_M_RP_POLICY: row key -> policy number.</summary>
        static Dictionary<string, int> _policyOrphans { get { return _state.PolicyOrphans; } }

        static void LoadPolicies(DataRoot d, WhoIndex who, List<CbtService.RightRow> rows)
        {
            var modules = Catalog.Rules.ToDictionary(r => PolicyModule(r.Key), r => r, StringComparer.OrdinalIgnoreCase);
            var fromSql = new Dictionary<string, Assignment>();
            _policyOrphans.Clear();
            {
                foreach (var r in rows.Where(x => string.Equals(x.ProductId, PolicyProduct, StringComparison.OrdinalIgnoreCase)))
                    {
                        RuleDefinition def;
                        if (!modules.TryGetValue(r.ModuleId ?? "", out def)) continue;
                        var raw = r.Value ?? "";
                        var obj = ParseObject(raw);
                        object pid;
                        if (obj == null || !obj.TryGetValue("policyId", out pid) || !(pid is int)) continue;   // not written by the app
                        string client = r.ClientId, levels = r.Levels, emp = r.EmpId;
                        var scopeKey = who.ScopeKey(r.GroupId, client, levels, emp);
                        if (scopeKey == null) continue;
                        var policyId = (int)pid;
                        var key = string.Join("|", r.GroupId, client, levels, emp, PolicyProduct, PolicyModule(def.Key));
                        if (!d.Policies.Any(x => x.Id == policyId)) { _policyOrphans[key] = policyId; continue; }
                        _snapshot[key] = raw;
                        var scope = scopeKey.StartsWith("G:") ? Scopes.Group : scopeKey.StartsWith("C:") ? Scopes.Corporate
                                  : scopeKey.StartsWith("X:") ? Scopes.Combo : Scopes.Employee;
                        fromSql[scope + "|" + scopeKey.Substring(2)] = new Assignment { Scope = scope, TargetId = int.Parse(scopeKey.Substring(2)), PolicyId = policyId };
                    }
            }
            // The mapping rows; where a scope has one, it decides over any older rows still there.
            foreach (var r in rows.Where(x => string.Equals(x.ProductId, PolicyProduct, StringComparison.OrdinalIgnoreCase) && string.Equals(x.ModuleId, PolicyMapModule, StringComparison.OrdinalIgnoreCase)))
            {
                var raw = r.Value ?? "";
                var obj = ParseObject(raw);
                object pid;
                if (obj == null || !obj.TryGetValue("policyId", out pid) || !(pid is int)) continue;
                var scopeKey = who.ScopeKey(r.GroupId, r.ClientId, r.Levels, r.EmpId);
                if (scopeKey == null) continue;
                var key = string.Join("|", r.GroupId, r.ClientId, r.Levels, r.EmpId, PolicyProduct, PolicyMapModule);
                if (!d.Policies.Any(x => x.Id == (int)pid)) { _policyOrphans[key] = (int)pid; continue; }
                _snapshot[key] = raw;
                var scope = scopeKey.StartsWith("G:") ? Scopes.Group : scopeKey.StartsWith("C:") ? Scopes.Corporate : scopeKey.StartsWith("X:") ? Scopes.Combo : Scopes.Employee;
                fromSql[scope + "|" + scopeKey.Substring(2)] = new Assignment { Scope = scope, TargetId = int.Parse(scopeKey.Substring(2)), PolicyId = (int)pid };
            }
            d.Assignments = fromSql.Values.ToList();   // where policies apply: only what the table holds
        }

        static bool? YesNo(object v)
        {
            if (v is bool) return (bool)v;
            var s = v as string;
            if (s == null) return null;
            if (s.Equals("Y", StringComparison.OrdinalIgnoreCase) || s.Equals("true", StringComparison.OrdinalIgnoreCase)) return true;
            if (s.Equals("N", StringComparison.OrdinalIgnoreCase) || s.Equals("false", StringComparison.OrdinalIgnoreCase)) return false;
            return null;
        }

        static void ApplyRow(DataRoot d, string scopeKey, Menu m, Dictionary<string, object> obj)
        {
            foreach (var kv in MenuRights(m))
            {
                object v;
                if (!obj.TryGetValue(kv.Key, out v)) continue;
                var def = kv.Value;
                var asObj = v as Dictionary<string, object>;
                var on = asObj != null ? (asObj.ContainsKey("Enabled") ? YesNo(asObj["Enabled"]) : true) : YesNo(v);
                if (!on.HasValue) continue;
                // A right in both trip menus: the first row read gives the switch; each adds its own settings.
                if (!RightStore.Value(d, scopeKey, def.Key).HasValue) RightStore.SetValue(d, scopeKey, def.Key, on.Value);
                if (def.Fields == null || def.Fields.Count == 0) continue;
                var settings = RightStore.Settings(d, scopeKey, def.Key);
                if (settings == null) { settings = RuleValidator.Defaults(def.Fields); RightStore.SetSettings(d, scopeKey, def.Key, settings); }
                if (asObj == null) continue;
                foreach (var f in MenuFields(def, m.Trip))
                {
                    object fv;
                    if (!asObj.TryGetValue(f.Key, out fv)) continue;
                    if (f.Value.Type == "bool") { var b = YesNo(fv); if (b.HasValue) settings[f.Value.Key] = b.Value; }
                    // An Approval Type that is not in the list reads as Default, so the right can still be saved.
                    else if (def.Key == "corpApprovalType" && !f.Value.Options.Contains(fv as string)) continue;
                    else settings[f.Value.Key] = fv;
                }
            }
            // The former "Policy Based Approver" switch, saved ON for a corporate: it is now the Approval Type "Policy based Approval".
            object old;
            if (scopeKey.StartsWith("C:") && obj.TryGetValue("Policy Based Approver", out old) && YesNo(old) == true && MenuRights(m).Any(x => x.Value.Key == "corpApprovalType"))
            {
                RightStore.SetValue(d, scopeKey, "corpApprovalType", true);
                RightStore.SetSettings(d, scopeKey, "corpApprovalType", new Dictionary<string, object> { { "type", Catalog.PolicyApprovalType } });
            }
        }

        // ------------------------------------------------------------------ save
        /// <summary>Id lookups for one save, so resolving each scope is a dictionary hit, not a list scan.</summary>
        class SaveIndex
        {
            public readonly Dictionary<int, Group> Groups = new Dictionary<int, Group>();
            public readonly Dictionary<int, Corporate> Corps = new Dictionary<int, Corporate>();
            public readonly Dictionary<int, Employee> Emps = new Dictionary<int, Employee>();
            public readonly Dictionary<int, HierarchyCombo> Combos = new Dictionary<int, HierarchyCombo>();
            public SaveIndex(DataRoot d)
            {
                foreach (var g in d.Groups) Groups[g.Id] = g;
                foreach (var c in d.Corporates) Corps[c.Id] = c;
                foreach (var e in d.Employees) Emps[e.Id] = e;
                foreach (var x in d.Combos ?? new List<HierarchyCombo>()) Combos[x.Id] = x;
            }
        }
        [ThreadStatic] static SaveIndex _ix;

        static Who Resolve(DataRoot d, string scopeKey)
        {
            int id;
            if (scopeKey.Length < 3 || !int.TryParse(scopeKey.Substring(2), out id)) return null;
            var ix = _ix ?? new SaveIndex(d);
            var kind = scopeKey.Substring(0, 2);
            if (kind == "G:")
            {
                Group g;
                return ix.Groups.TryGetValue(id, out g) ? new Who { GroupId = g.Code } : null;
            }
            Corporate c = null;
            var who = new Who();
            if (kind == "C:") ix.Corps.TryGetValue(id, out c);
            else if (kind == "E:")
            {
                Employee e;
                if (!ix.Emps.TryGetValue(id, out e)) return null;
                ix.Corps.TryGetValue(e.CorporateId, out c);
                who.EmpId = e.Code;
                var mail = (e.Email ?? "").Trim();
                who.EmpMail = mail.Length > 0 && mail.Length <= 256 && !mail.Contains(" ") && mail.IndexOf('@') > 0 && mail.LastIndexOf('.') > mail.IndexOf('@') + 1 && !mail.EndsWith(".") ? mail : null;
            }
            else if (kind == "X:")
            {
                HierarchyCombo x;
                if (!ix.Combos.TryGetValue(id, out x) || x.Values.Count == 0) return null;
                if (!ix.Corps.TryGetValue(x.CorporateId, out c)) return null;
                var chosen = c.Departments.Select(dep => new { dep, level = dep.Levels.FirstOrDefault(l => x.Values.Contains(l.Id)) })
                    .Where(p => p.level != null).ToList();
                if (chosen.Count == 0) return null;
                string stored;
                who.Levels = ComboLevels.TryGetValue(x.Id, out stored) ? stored
                    : string.Join(",", chosen.Select(p => p.level.Id.ToString(CultureInfo.InvariantCulture)));
                who.LevelText = string.Concat(chosen.Select(p => p.dep.Name + "|" + p.level.Name + ","));
                if (who.LevelText.Length > 1000) who.LevelText = who.LevelText.Substring(0, 1000);
            }
            else return null;
            if (c == null) return null;
            Group grp;
            if (!ix.Groups.TryGetValue(c.GroupId, out grp)) return null;
            who.GroupId = grp.Code;
            who.ClientId = c.Code;
            string branch;
            who.BranchId = CorpBranch.TryGetValue(c.Id, out branch) && !string.IsNullOrEmpty(branch) ? branch : null;
            return who;
        }

        static string Json(object v)
        {
            return DataStore.Serializer().Serialize(v);
        }

        /// <summary>The menu's row value for a scope, or null when nothing of the menu is set there.</summary>
        static string MenuValue(DataRoot d, string scopeKey, Menu m)
        {
            var parts = new List<string>();
            foreach (var kv in MenuRights(m))
            {
                var def = kv.Value;
                var on = RightStore.Value(d, scopeKey, def.Key);
                if (!on.HasValue) continue;
                var yn = on.Value ? "\"Y\"" : "\"N\"";
                var fields = MenuFields(def, m.Trip);
                if (fields.Count == 0) { parts.Add(Json(kv.Key) + ":" + yn); continue; }
                var settings = RightStore.SettingsOrDefaults(d, scopeKey, def);
                var inner = new List<string> { "\"Enabled\":" + yn };
                foreach (var f in fields)
                {
                    object fv;
                    if (!settings.TryGetValue(f.Value.Key, out fv)) fv = f.Value.Default;
                    inner.Add(Json(f.Key) + ":" + (f.Value.Type == "bool" ? (fv is bool && (bool)fv ? "\"Y\"" : "\"N\"") : Json(fv)));
                }
                parts.Add(Json(kv.Key) + ":{" + string.Join(",", inner) + "}");
            }
            return parts.Count == 0 ? null : "{" + string.Join(",", parts) + "}";
        }

        /// <summary>Writes the rights that changed since the last load / save to T_M_CORPORATE_RIGHTS_V2.</summary>
        public static void Save(DataRoot d)
        {
            _ix = new SaveIndex(d);
            try { SaveCore(d); }
            finally { _ix = null; }
        }

        static void SaveCore(DataRoot d)
        {
            var desired = new Dictionary<string, KeyValuePair<Who, KeyValuePair<Menu, string>>>(StringComparer.OrdinalIgnoreCase);
            var scopes = new HashSet<string>(d.Rights.Keys);
            foreach (var scopeKey in scopes)
            {
                if (!(scopeKey.StartsWith("G:") || scopeKey.StartsWith("C:") || scopeKey.StartsWith("X:") || scopeKey.StartsWith("E:"))) continue;
                var who = Resolve(d, scopeKey);
                if (who == null) continue;
                foreach (var m in Menus)
                {
                    var value = MenuValue(d, scopeKey, m);
                    if (value == null) continue;
                    desired[who.Key + "|" + m.Product + "|" + m.ModuleId] = new KeyValuePair<Who, KeyValuePair<Menu, string>>(who, new KeyValuePair<Menu, string>(m, value));
                }
            }

            // Policies: one mapping row (the policy's number only) per group / corporate / hierarchy / employee; the rules are in T_M_RP_POLICY.
            foreach (var a in d.Assignments ?? new List<Assignment>())
            {
                var prefix = RightStore.Prefix(a.Scope);
                if (prefix != "G:" && prefix != "C:" && prefix != "X:" && prefix != "E:") continue;
                if (!d.Policies.Any(p => p.Id == a.PolicyId)) continue;
                var who = Resolve(d, prefix + a.TargetId);
                if (who == null) continue;
                desired[who.Key + "|" + PolicyProduct + "|" + PolicyMapModule] = new KeyValuePair<Who, KeyValuePair<Menu, string>>(who,
                    new KeyValuePair<Menu, string>(new Menu { Product = PolicyProduct, ModuleId = PolicyMapModule }, "{\"policyId\":" + a.PolicyId.ToString(CultureInfo.InvariantCulture) + "}"));
            }

            // Policy Based Approver: one row per corporate and policy.
            foreach (var s in d.PolicyApprovals ?? new List<PolicyApproval>())
            {
                var who = Resolve(d, "C:" + s.CorporateId);
                if (who == null) continue;
                var module = PolicyApprovalRules.Module(s.PolicyId);
                desired[who.Key + "|" + PolicyProduct + "|" + module] = new KeyValuePair<Who, KeyValuePair<Menu, string>>(who,
                    new KeyValuePair<Menu, string>(new Menu { Product = PolicyProduct, ModuleId = module }, PolicyApprovalRules.Write(s)));
            }

            var upserts = desired.Where(kv => { string old; return !_snapshot.TryGetValue(kv.Key, out old) || old != kv.Value.Value.Value; }).ToList();
            var deletes = _snapshot.Keys.Where(k => !desired.ContainsKey(k)).ToList();
            deletes.AddRange(_policyOrphans.Where(o => !desired.ContainsKey(o.Key) && d.Policies.Any(p => p.Id == o.Value)).Select(o => o.Key));

            // Policy definitions (dbo.T_M_RP_POLICY_V2) and new activity entries (dbo.T_M_RP_ACTIVITY_V2).
            var policyClients = d.Policies.ToDictionary(p => p.Id, p => PolicyClientId(d, p.Id));
            var policySaves = d.Policies.Where(p =>
            {
                string old, client;
                return !_policySnap.TryGetValue(p.Id, out old) || old != PolicyJson(p)
                    || (_policyClient.TryGetValue(p.Id, out client) && !string.Equals(client, policyClients[p.Id], StringComparison.OrdinalIgnoreCase));
            }).ToList();
            var policyDeletes = _policySnap.Keys.Where(id => !d.Policies.Any(p => p.Id == id)).ToList();
            var newActivity = d.Activity.Where(a => !_activitySnap.Contains(ActivityKey(a))).Reverse().ToList();   // oldest first
            // Approver Details: the mapping rows in T_M_APPROVER_DETAILS (their own call, only the targets that changed).
            SaveApprovers(d);
            if (upserts.Count == 0 && deletes.Count == 0 && policySaves.Count == 0 && policyDeletes.Count == 0 && newActivity.Count == 0) return;

            // Through the CBT service: the policies, then the new activity lines, then every changed rights row in one call.
            foreach (var p in policySaves) SavePolicy(p, policyClients[p.Id]);
            foreach (var id in policyDeletes) CbtService.DeletePolicy(id);
            foreach (var a in newActivity) CbtService.AddActivity(new ActivityEntry { At = a.At ?? DateTime.UtcNow.ToString("o"), Kind = a.Kind, Text = a.Text });
            if (upserts.Count + deletes.Count > 0)
            {
                var rows = new List<CbtService.RightRow>();
                foreach (var kv in upserts)
                {
                    var who = kv.Value.Key;
                    var m = kv.Value.Value.Key;
                    rows.Add(new CbtService.RightRow
                    {
                        GroupId = who.GroupId, BranchId = who.BranchId, ClientId = who.ClientId ?? "", Levels = who.Levels ?? "", LevelText = who.LevelText,
                        EmpId = who.EmpId ?? "", EmpMail = who.EmpMail, ProductId = m.Product, ModuleId = m.ModuleId, Value = kv.Value.Value.Value
                    });
                }
                foreach (var key in deletes)
                {
                    var p = key.Split('|');   // group|client|levels|emp|product|module; no value = delete
                    if (p.Length == 6) rows.Add(new CbtService.RightRow { GroupId = p[0], ClientId = p[1], Levels = p[2], EmpId = p[3], ProductId = p[4], ModuleId = p[5] });
                }
                CbtService.SaveRights(rows);
            }
            foreach (var kv in upserts) _snapshot[kv.Key] = kv.Value.Value.Value;
            foreach (var k in deletes) { _snapshot.Remove(k); _policyOrphans.Remove(k); }
            foreach (var k in upserts) _policyOrphans.Remove(k.Key);
            foreach (var p in policySaves) { _policySnap[p.Id] = PolicyJson(p); _policyClient[p.Id] = policyClients[p.Id]; }
            foreach (var id in policyDeletes) { _policySnap.Remove(id); _policyClient.Remove(id); }
            foreach (var a in newActivity) _activitySnap.Add(ActivityKey(a));
        }

        /// <summary>INSERT when the service does not have the policy yet, else UPDATE.</summary>
        static void SavePolicy(Policy p, string clientId)
        {
            CbtService.SavePolicy(new CbtService.PolicyRow
            {
                Id = p.Id, Name = p.Name ?? "", Description = p.Description, Color = p.Color, Status = p.Status == "Draft" ? "Draft" : "Active",
                Products = Json(p.Products ?? new List<string>()), Rules = Json(p.Rules ?? new List<PolicyRule>()), CreatedOn = p.CreatedOn, UpdatedOn = p.UpdatedOn, ClientId = clientId
            }, _policySnap.ContainsKey(p.Id));
        }
    }
}