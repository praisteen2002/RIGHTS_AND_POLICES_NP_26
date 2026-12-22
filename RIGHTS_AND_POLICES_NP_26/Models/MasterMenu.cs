using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Rights_And_Polices.Models
{
    /// <summary>One row of the Master Menu (dbo.T_M_RP_MASTER_MENU), with the rights a submenu shows.</summary>
    public class MenuNode
    {
        public string Code { get; set; }
        /// <summary>Code of the parent row; null for a module.</summary>
        public string Parent { get; set; }
        /// <summary>1 module, 2 tab, 3 submenu.</summary>
        public int Level { get; set; }
        public string Name { get; set; }
        public string Icon { get; set; }
        /// <summary>Modules: RIGHTS, POLICIES or APPROVERS (the screen the module opens).</summary>
        public string Screen { get; set; }
        /// <summary>Tabs: the product (Common, Air... under a RIGHTS module; ALL, Air... under POLICIES).</summary>
        public string Product { get; set; }
        /// <summary>Submenus: Domestic / International (a trip-type menu), or null.</summary>
        public string Trip { get; set; }
        public int Sort { get; set; }
        /// <summary>Modules: shown in the left navigation.</summary>
        public bool Nav { get; set; }
        public bool Active { get; set; }
        /// <summary>Submenus: the keys of the rights shown, in order.</summary>
        public List<string> Rights { get; set; }
        /// <summary>Submenus: per right key, the options of that right switched off ("N" in MM_RIGHTS).</summary>
        public Dictionary<string, List<string>> Hide { get; set; }
        public string ChangedOn { get; set; }
        public string ChangedBy { get; set; }
    }

    /// <summary>
    /// The Master Menu: the modules, tabs and submenus the screens show, read from dbo.T_M_RP_MASTER_MENU
    /// (Database/T_M_RP_MASTER_MENU.sql). While that table is missing or empty, the built-in menus
    /// (<see cref="Default"/>, the menus the app always had) are shown.
    /// Where a right is shown never changes where it is saved (see SqlSource: rights are stored by their built-in menu).
    /// </summary>
    public static class MasterMenu
    {
        public const string ScreenRights = "RIGHTS", ScreenPolicies = "POLICIES", ScreenApprovers = "APPROVERS";
        public static readonly string[] Screens = { ScreenRights, ScreenPolicies, ScreenApprovers };
        public static readonly string[] Trips = { "Domestic", "International" };

        /// <summary>Product tabs of a RIGHTS module (value, label, icon), in the order the app always showed them.</summary>
        public static readonly string[][] RightsTabs =
        {
            new[] { "Common", "General Rights", "toggle" }, new[] { "Air", "Air", "plane" }, new[] { "Hotel", "Hotel", "bed" },
            new[] { "Car", "Car", "car" }, new[] { "Bus", "Bus", "bus" }, new[] { "Train", "Train", "train" },
            new[] { "Insurance", "Insurance", "shield" }, new[] { "Visa", "Visa", "globe" }
        };
        static readonly Dictionary<string, string> ProductIcon = new Dictionary<string, string>
        {
            { "Air", "plane" }, { "Hotel", "bed" }, { "Bus", "bus" }, { "Car", "car" }
        };
        /// <summary>Icons of the General Rights categories (as on the screen).</summary>
        static readonly Dictionary<string, string> CategoryIcon = new Dictionary<string, string>
        {
            { "Travel Request Form", "plane" }, { "Hotel configuration", "bed" }, { "Car configuration", "car" }, { "Train configuration", "train" },
            { "Bus configuration", "bus" }, { "Payment mode configuration", "card" }, { "Balance check", "check" }, { "Booking access", "key" }, { "Login & security", "lock" },
            { "Airline search", "search" }, { "Fare types", "receipt" }, { "SSR", "layers" }, { "Departure & fare display", "clock" },
            { "Booking actions", "check" }, { "Layover & stop over", "pin" }, { "Communication & itinerary", "bell" }, { "Branding & documents", "palette" },
            { "Approver Option", "sliders" }, { "Trip", "approval" }, { "Booking experience", "sparkles" }, { "Notifications & alerts", "bell" },
            { "Integrations & reports", "plug" }
        };
        /// <summary>Icons of the policy rule categories (as in the policy editor).</summary>
        static readonly Dictionary<string, string> RuleCategoryIcon = new Dictionary<string, string>
        {
            { "Fare controls", "sliders" }, { "Booking window", "clock" }, { "Hotel controls", "bed" }, { "Products & search", "search" }
        };
        /// <summary>Does a policy rule apply on a product tab (ALL = the All products tab, where every rule is offered)?</summary>
        public static bool RuleForProduct(RuleDefinition r, string product)
        {
            return product == "ALL" || r.Products == null || r.Products.Contains("All") || r.Products.Contains(product);
        }

        /// <summary>Icons the Master Menu screen offers (all exist in rp-app.js).</summary>
        public static readonly string[] Icons =
        {
            "toggle", "shield", "approval", "layers", "plane", "globe", "bed", "car", "bus", "train", "card", "key", "lock", "search",
            "receipt", "clock", "check", "pin", "bell", "palette", "sliders", "sparkles", "plug", "grid", "users", "user", "building",
            "home", "briefcase", "activity", "hash", "info", "panel", "group", "level"
        };

        static readonly object Sync = new object();
        /// <summary>The menu as read for one sign-in (each CBT token's tenant has its own menu).</summary>
        sealed class Cached
        {
            public List<MenuNode> Rows;   // as stored (null: not read yet)
            public string Source;         // "table", "builtin" (table empty) or "error" (the service could not be read)
            public string Error;
        }

        static readonly Dictionary<string, Cached> ByKey = new Dictionary<string, Cached>();

        static Cached Mine
        {
            get
            {
                var key = CbtService.SessionKey();
                Cached c;
                if (!ByKey.TryGetValue(key, out c))
                {
                    if (ByKey.Count >= 200) ByKey.Clear();   // old sign-ins: read again when used
                    c = new Cached();
                    ByKey[key] = c;
                }
                return c;
            }
        }

        static List<MenuNode> _rows { get { return Mine.Rows; } set { Mine.Rows = value; } }
        static string _source { get { return Mine.Source; } set { Mine.Source = value; } }
        static string _error { get { return Mine.Error; } set { Mine.Error = value; } }

        /// <summary>The screen rights (the rights a submenu can show): the Rights sheet plus the approval options.</summary>
        public static List<RightDefinition> ScreenRightDefs()
        {
            return Catalog.Rights.Where(r => r.InRightsSheet || r.Category == "Approver Option").ToList();
        }

        // ------------------------------------------------------------------ options of a right

        /// <summary>
        /// The options of a right, in screen order, each with the settings it covers: a group of settings
        /// (Airline, Accommodation, Domestic, International...) or, for a setting not in a group, the setting itself.
        /// These are the Y / N entries of the right in MM_RIGHTS.
        /// </summary>
        public static List<KeyValuePair<string, List<string>>> Options(RightDefinition def)
        {
            return Options(def == null ? null : def.Fields);
        }

        /// <summary>The options of a policy rule (its settings), as for a right.</summary>
        public static List<KeyValuePair<string, List<string>>> Options(RuleDefinition def)
        {
            return Options(def == null ? null : def.Fields);
        }

        static List<KeyValuePair<string, List<string>>> Options(List<RuleField> fields)
        {
            var list = new List<KeyValuePair<string, List<string>>>();
            if (fields == null) return list;
            foreach (var f in fields)
            {
                var name = string.IsNullOrEmpty(f.Group) ? f.Label : f.Group;
                var at = list.FindIndex(o => o.Key == name);
                if (at >= 0 && !string.IsNullOrEmpty(f.Group)) { list[at].Value.Add(f.Key); continue; }
                if (at >= 0) { var n = 2; while (list.Any(o => o.Key == name + " " + n)) n++; name = name + " " + n; }
                list.Add(new KeyValuePair<string, List<string>>(name, new List<string> { f.Key }));
            }
            return list;
        }

        static Dictionary<string, RightDefinition> _defsByKey;
        static Dictionary<string, RightDefinition> DefsByKey()
        {
            return _defsByKey ?? (_defsByKey = ScreenRightDefs().GroupBy(d => d.Key).ToDictionary(g => g.Key, g => g.First()));
        }
        static Dictionary<string, RuleDefinition> _rulesByKey;
        static Dictionary<string, RuleDefinition> RulesByKey()
        {
            return _rulesByKey ?? (_rulesByKey = Catalog.Rules.GroupBy(d => d.Key).ToDictionary(g => g.Key, g => g.First()));
        }

        /// <summary>The options of a right (policy = false) or a policy rule (policy = true); empty when the key is unknown.</summary>
        static List<KeyValuePair<string, List<string>>> OptionsOf(string key, bool policy)
        {
            if (policy) { RuleDefinition r; return RulesByKey().TryGetValue(key, out r) ? Options(r) : new List<KeyValuePair<string, List<string>>>(); }
            RightDefinition d; return DefsByKey().TryGetValue(key, out d) ? Options(d) : new List<KeyValuePair<string, List<string>>>();
        }

        /// <summary>Is this row (a submenu) under the Policies module? Then it lists policy rules, else rights.</summary>
        static bool UnderPolicies(MenuNode m, IEnumerable<MenuNode> rows)
        {
            var by = rows.Where(x => x.Code != null).GroupBy(x => x.Code, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
            var cur = m; var guard = 0;
            while (cur != null && cur.Level > 1 && cur.Parent != null && guard++ < 5) by.TryGetValue(cur.Parent, out cur);
            return cur != null && cur.Screen == ScreenPolicies;
        }

        /// <summary>MM_RIGHTS of a submenu: {"rightKey":"Y", "rightWithOptions":{"Airline":"Y","Accommodation":"N"}, ...}.</summary>
        public static string RightsJson(MenuNode m, bool policy = false)
        {
            var o = new System.Text.Json.Nodes.JsonObject();
            foreach (var k in (m.Rights ?? new List<string>()).Distinct())
            {
                var opts = OptionsOf(k, policy);
                if (opts.Count == 0) { o[k] = "Y"; continue; }
                List<string> off = null;
                if (m.Hide != null) m.Hide.TryGetValue(k, out off);
                var inner = new System.Text.Json.Nodes.JsonObject();
                foreach (var op in opts) inner[op.Key] = off != null && off.Contains(op.Key) ? "N" : "Y";
                o[k] = inner;
            }
            return o.ToJsonString(new System.Text.Json.JsonSerializerOptions { Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping });
        }

        /// <summary>Reads MM_RIGHTS into the rights (in order) and the options switched off.</summary>
        static void ParseRights(MenuNode m, string json)
        {
            m.Rights = new List<string>();
            m.Hide = new Dictionary<string, List<string>>();
            if (string.IsNullOrWhiteSpace(json)) return;
            using (var doc = System.Text.Json.JsonDocument.Parse(json))
            {
                if (doc.RootElement.ValueKind != System.Text.Json.JsonValueKind.Object) return;
                foreach (var p in doc.RootElement.EnumerateObject())
                {
                    if (p.Value.ValueKind == System.Text.Json.JsonValueKind.String)
                    {
                        if (!string.Equals(p.Value.GetString(), "N", StringComparison.OrdinalIgnoreCase)) m.Rights.Add(p.Name);
                        continue;
                    }
                    if (p.Value.ValueKind != System.Text.Json.JsonValueKind.Object) continue;
                    m.Rights.Add(p.Name);
                    var off = p.Value.EnumerateObject()
                        .Where(x => x.Value.ValueKind == System.Text.Json.JsonValueKind.String && string.Equals(x.Value.GetString(), "N", StringComparison.OrdinalIgnoreCase))
                        .Select(x => x.Name).ToList();
                    if (off.Count > 0) m.Hide[p.Name] = off;
                }
            }
        }

        // ------------------------------------------------------------------ the built-in menus

        /// <summary>The menus the app showed before the Master Menu existed (also what an empty table starts from).</summary>
        public static List<MenuNode> Default()
        {
            var list = new List<MenuNode>();
            var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Func<string, string> unique = code =>
            {
                var c = code; int n = 2;
                while (used.Contains(c)) c = code + "_" + n++;
                used.Add(c);
                return c;
            };
            Func<string, string, int, string, string, MenuNode> add = (code, parent, level, name, icon) =>
            {
                var m = new MenuNode
                {
                    Code = unique(code), Parent = parent, Level = level, Name = name, Icon = icon,
                    Sort = list.Count(x => x.Parent == parent) + 1, Nav = true, Active = true, Rights = new List<string>(),
                    Hide = new Dictionary<string, List<string>>()
                };
                list.Add(m);
                return m;
            };

            var rights = add("RIGHTS", null, 1, "General Rights", "toggle");
            rights.Screen = ScreenRights;
            foreach (var t in RightsTabs)
            {
                var tab = add(Code(t[0]), rights.Code, 2, t[1], t[2]);
                tab.Product = t[0];
                foreach (var m in SqlSource.Menus.Where(x => x.Product == Code(t[0])))
                {
                    var icon = m.Trip != null
                        ? (m.Trip == "International" && t[0] != "Visa" ? "globe" : t[2])
                        : (CategoryIcon.ContainsKey(m.Name) ? CategoryIcon[m.Name] : "toggle");
                    var sub = add(m.ModuleId, tab.Code, 3, m.Name, icon);
                    sub.Trip = m.Trip;
                    sub.Rights = m.Rights.Select(r => r.Key).ToList();
                }
            }

            // Policies: hidden from the left navigation (as before); its product filters are its tabs.
            var pol = add("POLICIES", null, 1, "Policies", "shield");
            pol.Screen = ScreenPolicies;
            pol.Nav = false;
            // Each tab's submenus are the rule categories of the policy editor, with the rules for that product.
            Action<MenuNode> ruleSubs = tab =>
            {
                foreach (var cat in Catalog.RuleCategories)
                {
                    var rules = Catalog.Rules.Where(r => r.Category == cat && RuleForProduct(r, tab.Product)).Select(r => r.Key).ToList();
                    if (rules.Count == 0) continue;
                    var sub = add(tab.Code + "_" + Code(cat), tab.Code, 3, cat, RuleCategoryIcon.ContainsKey(cat) ? RuleCategoryIcon[cat] : "toggle");
                    sub.Rights = rules;
                }
            };
            var all = add("POLICY_ALL", pol.Code, 2, "All products", "layers");
            all.Product = "ALL";
            ruleSubs(all);
            foreach (var p in Catalog.Products)
            {
                var tab = add("POLICY_" + Code(p), pol.Code, 2, p, ProductIcon.ContainsKey(p) ? ProductIcon[p] : "layers");
                tab.Product = p;
                ruleSubs(tab);
            }

            var ap = add("APPROVERS", null, 1, "Approvers", "approval");
            ap.Screen = ScreenApprovers;
            KeepBalanceCheckInPaymentMode(list);
            return list;
        }

        /// <summary>"Booking actions" -> "BOOKING_ACTIONS" (as the module ids in T_M_CORPORATE_RIGHTS_V2).</summary>
        /// <summary>The app's own spelling of a product the database sends in another case (COMMON → Common); others unchanged.</summary>
        static string KnownProduct(string p)
        {
            if (string.IsNullOrEmpty(p)) return p;
            var known = RightsTabs.Select(t => t[0]).Concat(new[] { "ALL" }).Concat(Catalog.Products);
            return known.FirstOrDefault(k => string.Equals(k, p, StringComparison.OrdinalIgnoreCase)) ?? p;
        }

        public static string Code(string s)
        {
            var sb = new StringBuilder();
            foreach (var ch in s ?? "") sb.Append(char.IsLetterOrDigit(ch) && ch < 128 ? char.ToUpperInvariant(ch) : '_');
            var code = sb.ToString();
            while (code.Contains("__")) code = code.Replace("__", "_");
            return code.Trim('_');
        }

        // ------------------------------------------------------------------ read

        /// <summary>Every row (inactive ones too), from the table or built in. Source: table, builtin or missing.</summary>
        public static List<MenuNode> All(out string source, bool reload = false)
        {
            lock (Sync)
            {
                if (_rows == null || reload) Read();
                source = _source;
                return _rows ?? Default();
            }
        }


        /// <summary>Why the table could not be read (null when it was).</summary>
        public static string Error { get { lock (Sync) return _error; } }

        /// <summary>Reads the menu of the signed-in user's tenant through the CBT service (api/user/corporate-master-menu/manage).</summary>
        static void Read()
        {
            _error = null;
            try
            {
                var rows = new List<MenuNode>();
                var answer = CbtService.FetchMasterMenu();
                JsonElement menus;
                if (answer.ValueKind == JsonValueKind.Object && answer.TryGetProperty("menus", out menus) && menus.ValueKind == JsonValueKind.Array)
                    foreach (var r in menus.EnumerateArray())
                    {
                        Func<string, string> col = name => CbtService.Str(r, name);
                        var m = new MenuNode
                        {
                            Code = col("MM_CODE"), Parent = col("MM_PARENT_CODE"), Level = CbtService.Int(r, "MM_LEVEL") ?? 0,
                            Name = col("MM_NAME"), Screen = col("MM_SCREEN"), Product = KnownProduct(col("MM_PRODUCT")), Trip = col("MM_TRIP"),
                            Sort = rows.Count + 1,   // rows come by level, then id: the order siblings show in
                            Nav = col("MM_SHOW_IN_NAV") != "N", Active = col("MM_ACTIVE") != "N",
                            ChangedOn = col("MM_CHANGED_ON"), ChangedBy = col("MM_CHANGED_BY")
                        };
                        ParseRights(m, col("MM_RIGHTS"));
                        rows.Add(m);
                    }
                SetIcons(rows);
                DropCommonRepeats(rows);
                _rows = rows.Count > 0 ? rows : Default();
                _source = rows.Count > 0 ? "table" : "builtin";
            }
            catch (ServiceException ex) when (ex.Status != 401 && ex.Status != 403)
            {
                // The service is down or refused: show the built-in menu and say why.
                _rows = Default();
                _source = "error";
                _error = ex.Message;
            }
        }

        /// <summary>
        /// Guards the General Rights (Common) tab against a menu row that lists too much (as a database where
        /// Payment mode configuration still lists every right): product rights and their per-product copies
        /// (Ticket Copy Format of Air, Hotel…) belong to the product tabs, so they are left out here; and a right
        /// listed in several submenus shows once, in the submenu of its own category when that one lists it.
        /// </summary>
        public static void DropCommonRepeats(List<MenuNode> rows)
        {
            var defs = ScreenRightDefs().GroupBy(r => r.Key).ToDictionary(g => g.Key, g => g.First());
            var modules = rows.Where(x => x.Level == 1 && x.Screen == ScreenRights).Select(x => x.Code).ToList();
            foreach (var tab in rows.Where(x => x.Level == 2 && modules.Contains(x.Parent) && string.Equals(x.Product, "Common", StringComparison.OrdinalIgnoreCase)))
            {
                var subs = rows.Where(x => x.Level == 3 && x.Parent == tab.Code && x.Rights != null).ToList();
                RightDefinition d;
                foreach (var s in subs)
                    s.Rights.RemoveAll(k => defs.TryGetValue(k, out d) && !d.Common && d.Product != "Common" && d.Product != "All");
                foreach (var k in subs.SelectMany(s => s.Rights).GroupBy(k => k).Where(g => g.Count() > 1).Select(g => g.Key).ToList())
                {
                    var having = subs.Where(s => s.Rights.Contains(k)).ToList();
                    var home = defs.TryGetValue(k, out d)
                        ? having.FirstOrDefault(s => Code(s.Name) == Code(d.Category) || string.Equals(s.Code, Code(d.Category), StringComparison.OrdinalIgnoreCase))
                        : null;
                    foreach (var s in having.Where(s => s != (home ?? having[0]))) s.Rights.Remove(k);
                }
                foreach (var s in subs.Where(s => s.Hide != null))
                    foreach (var h in s.Hide.Keys.Where(h => !s.Rights.Contains(h)).ToList()) s.Hide.Remove(h);
            }
            KeepBalanceCheckInPaymentMode(rows);
            KeepGeneralRightsInTheirSubmenu(rows);
        }

        /// <summary>Rights always shown in a General Rights submenu, even when the saved menu does not list them: those that were product-wise, and newer ones.</summary>
        static readonly Dictionary<string, string> GeneralRightHomes = new Dictionary<string, string>
        {
            { "ticketCopyFormat", "Branding & documents" }, { "printTicket", "Branding & documents" }, { "hideServiceFee", "Branding & documents" },
            { "pgBookingAlert", "Notifications & alerts" }, { "failedPendingAlert", "Notifications & alerts" }
        };

        /// <summary>Rights removed from the app (Product Wise Configuration; Policy Based Approver, now an Approval Type): dropped from any menu that still lists them.</summary>
        static readonly string[] RemovedRights = { "productWiseConfig", "policyBasedApprover" };

        /// <summary>
        /// Ticket Copy Format, Print Ticket, Hide Service Fee and GST, PG Booking Alert and Failed & Pending Alert Mail are no
        /// longer product-wise: the product tabs drop them and their per-product copies (ticketCopyFormat_Air...), and the
        /// General Rights (Common) tab shows each once, in its submenu of GeneralRightHomes (added if the tab has none).
        /// Rights in RemovedRights are dropped from every tab. A menu saved before the change reads the same.
        /// </summary>
        public static void KeepGeneralRightsInTheirSubmenu(List<MenuNode> rows)
        {
            var modules = rows.Where(x => x.Level == 1 && x.Screen == ScreenRights).Select(x => x.Code).ToList();
            var copies = new HashSet<string>(GeneralRightHomes.Keys.SelectMany(k => Catalog.ScreenProducts.Select(p => Catalog.ProductCopyKey(k, p))), StringComparer.OrdinalIgnoreCase);
            // Rights taken out of the app, with their per-product copies: no tab shows them.
            foreach (var k in RemovedRights) { copies.Add(k); foreach (var p in Catalog.ScreenProducts) copies.Add(Catalog.ProductCopyKey(k, p)); }
            foreach (var tab in rows.Where(x => x.Level == 2 && modules.Contains(x.Parent)).ToList())
            {
                var common = string.Equals(tab.Product, "Common", StringComparison.OrdinalIgnoreCase);
                var subs = rows.Where(x => x.Level == 3 && x.Parent == tab.Code && x.Rights != null).ToList();
                // Auto Save FFN / Hotel Membership was one right on Air and Hotel: on the Hotel tab it is now Auto Save Hotel Membership.
                if (string.Equals(tab.Product, "Hotel", StringComparison.OrdinalIgnoreCase))
                    foreach (var s in subs.Where(s => s.Rights.Contains("autoSaveFfn")))
                    {
                        var i = s.Rights.IndexOf("autoSaveFfn");
                        if (s.Rights.Contains("autoSaveHotelMembership")) s.Rights.RemoveAt(i); else s.Rights[i] = "autoSaveHotelMembership";
                        if (s.Hide != null) s.Hide.Remove("autoSaveFfn");
                    }
                foreach (var s in subs)
                {
                    var drop = s.Rights.Where(k => copies.Contains(k) || (!common && GeneralRightHomes.ContainsKey(k))).ToList();
                    if (drop.Count == 0) continue;
                    foreach (var k in drop) { s.Rights.Remove(k); if (s.Hide != null) s.Hide.Remove(k); }
                    if (s.Rights.Count == 0) rows.Remove(s);
                }
                if (!common) continue;
                foreach (var cat in GeneralRightHomes.Values.Distinct())
                {
                    subs = rows.Where(x => x.Level == 3 && x.Parent == tab.Code && x.Rights != null).ToList();
                    var home = subs.FirstOrDefault(s => Code(s.Name) == Code(cat));
                    if (home == null)
                    {
                        var code = tab.Code + "_" + Code(cat);
                        while (rows.Any(x => string.Equals(x.Code, code, StringComparison.OrdinalIgnoreCase))) code += "_2";
                        home = new MenuNode
                        {
                            Code = code, Parent = tab.Code, Level = 3, Name = cat, Screen = ScreenRights,
                            Icon = CategoryIcon.ContainsKey(cat) ? CategoryIcon[cat] : "toggle",
                            Sort = subs.Count + 1, Nav = true, Active = true, Rights = new List<string>(), Hide = new Dictionary<string, List<string>>()
                        };
                        rows.Insert(subs.Count > 0 ? rows.IndexOf(subs.Last()) + 1 : rows.IndexOf(tab) + 1, home);
                    }
                    foreach (var k in GeneralRightHomes.Where(h => h.Value == cat).Select(h => h.Key))
                    {
                        foreach (var s in subs.Where(s => s != home && s.Rights.Contains(k))) { s.Rights.Remove(k); if (s.Hide != null) s.Hide.Remove(k); }
                        if (!home.Rights.Contains(k)) home.Rights.Add(k);
                    }
                }
            }
        }

        /// <summary>
        /// Balance Check is shown with Payment mode configuration, as its own row just above it (not inside its card),
        /// never as a submenu of its own: on every tab that has Payment mode configuration, Balance Check moves into that
        /// submenu right before it, and a submenu left with no rights by the move is dropped. Where it is saved does not change.
        /// </summary>
        public static void KeepBalanceCheckInPaymentMode(List<MenuNode> rows)
        {
            const string pay = "paymentModeConfig", bal = "balanceCheck";
            foreach (var tab in rows.Where(x => x.Level == 2).ToList())
            {
                var subs = rows.Where(x => x.Level == 3 && x.Parent == tab.Code && x.Rights != null).ToList();
                var home = subs.FirstOrDefault(s => s.Rights.Contains(pay));
                if (home == null) continue;
                List<string> hidden = null;
                foreach (var s in subs.Where(s => s != home && s.Rights.Contains(bal)))
                {
                    s.Rights.Remove(bal);
                    List<string> h;
                    if (s.Hide != null && s.Hide.TryGetValue(bal, out h)) { hidden = hidden ?? h; s.Hide.Remove(bal); }
                    if (s.Rights.Count == 0) rows.Remove(s);
                }
                if (!home.Rights.Contains(bal)) home.Rights.Insert(home.Rights.IndexOf(pay), bal);
                if (hidden != null)
                {
                    if (home.Hide == null) home.Hide = new Dictionary<string, List<string>>();
                    if (!home.Hide.ContainsKey(bal)) home.Hide[bal] = hidden;
                }
            }
        }

        static readonly Dictionary<string, string> ScreenIcon = new Dictionary<string, string>
        {
            { ScreenRights, "toggle" }, { ScreenPolicies, "shield" }, { ScreenApprovers, "approval" }
        };

        /// <summary>
        /// Icons are not stored: a module's comes from its screen, a tab's from its product, a submenu's from its
        /// name (the known categories), its trip type or else its tab.
        /// </summary>
        public static void SetIcons(List<MenuNode> rows)
        {
            var by = rows.Where(x => x.Code != null).GroupBy(x => x.Code, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
            Func<string, MenuNode> get = c => { MenuNode n; return c != null && by.TryGetValue(c, out n) ? n : null; };
            Func<MenuNode, string> tabIcon = t =>
            {
                if (t == null) return "layers";
                var rt = RightsTabs.FirstOrDefault(x => x[0] == t.Product);
                if (rt != null && (get(t.Parent) == null || get(t.Parent).Screen != ScreenPolicies)) return rt[2];
                return t.Product != null && ProductIcon.ContainsKey(t.Product) ? ProductIcon[t.Product] : "layers";
            };
            foreach (var m in rows)
            {
                if (m.Level == 1) m.Icon = m.Screen != null && ScreenIcon.ContainsKey(m.Screen) ? ScreenIcon[m.Screen] : "toggle";
                else if (m.Level == 2) m.Icon = tabIcon(m);
                else
                {
                    var tab = get(m.Parent);
                    if (m.Trip != null) m.Icon = m.Trip == "International" && (tab == null || tab.Product != "Visa") ? "globe" : tabIcon(tab);
                    else if (m.Name != null && CategoryIcon.ContainsKey(m.Name)) m.Icon = CategoryIcon[m.Name];
                    else if (m.Name != null && RuleCategoryIcon.ContainsKey(m.Name)) m.Icon = RuleCategoryIcon[m.Name];
                    else m.Icon = "toggle";
                }
            }
        }


        /// <summary>
        /// What the screens show: the active modules, tabs and submenus (an inactive row hides everything under it),
        /// in order, each submenu with its rights (rights not on any screen are left out).
        /// </summary>
        public static object ForScreens()
        {
            string source;
            var rows = All(out source);
            var known = new HashSet<string>(ScreenRightDefs().Select(r => r.Key));
            var knownRules = new HashSet<string>(Catalog.Rules.Select(r => r.Key));
            Func<string, IEnumerable<MenuNode>> kids = code => rows.Where(x => x.Active && string.Equals(x.Parent, code, StringComparison.OrdinalIgnoreCase))
                .OrderBy(x => x.Sort).ThenBy(x => x.Name);
            return new
            {
                source,
                modules = rows.Where(x => x.Level == 1 && x.Active).OrderBy(x => x.Sort).ThenBy(x => x.Name).Select(m => new
                {
                    m.Code, m.Name, m.Icon, m.Screen, m.Nav,
                    tabs = kids(m.Code).Where(t => t.Level == 2).Select(t => new
                    {
                        t.Code, t.Name, t.Icon, t.Product,
                        subs = kids(t.Code).Where(s => s.Level == 3).Select(s => new
                        {
                            s.Code, s.Name, s.Icon, s.Trip,
                            // Policies: the rules of the policy editor; other modules: rights.
                            rights = (s.Rights ?? new List<string>()).Where(m.Screen == ScreenPolicies ? (Func<string, bool>)knownRules.Contains : known.Contains).Distinct().ToList(),
                            // per right / rule: the keys of the settings switched off here (options marked N)
                            hide = HiddenFields(s, m.Screen == ScreenPolicies)
                        }).ToList()
                    }).ToList()
                }).ToList()
            };
        }

        /// <summary>Per right of a submenu, the setting keys its options marked N cover (rights with none left out).</summary>
        static Dictionary<string, List<string>> HiddenFields(MenuNode s, bool policy)
        {
            var outp = new Dictionary<string, List<string>>();
            if (s.Hide == null) return outp;
            foreach (var h in s.Hide)
            {
                var keys = OptionsOf(h.Key, policy).Where(o => h.Value.Contains(o.Key)).SelectMany(o => o.Value).ToList();
                if (keys.Count > 0) outp[h.Key] = keys;
            }
            return outp;
        }

        // ------------------------------------------------------------------ save

        static readonly Regex CodeRx = new Regex("^[A-Z0-9_]{1,60}$");
        static readonly Regex IconRx = new Regex("^[A-Za-z]{1,40}$");

        /// <summary>Why this tree cannot be saved, or null when it can.</summary>
        public static string Validate(List<MenuNode> rows)
        {
            if (rows == null || rows.Count == 0) return "The menu is empty.";
            var byCode = new Dictionary<string, MenuNode>(StringComparer.OrdinalIgnoreCase);
            foreach (var m in rows)
            {
                if (m == null) return "The menu has an empty row.";
                m.Code = (m.Code ?? "").Trim().ToUpperInvariant();
                m.Name = (m.Name ?? "").Trim();
                m.Parent = string.IsNullOrWhiteSpace(m.Parent) ? null : m.Parent.Trim().ToUpperInvariant();
                if (!CodeRx.IsMatch(m.Code)) return "Code “" + m.Code + "” must be 1 to 60 capital letters, digits or _.";
                if (byCode.ContainsKey(m.Code)) return "Code " + m.Code + " is used twice. Every module, tab and submenu needs its own code.";
                if (m.Name.Length == 0) return "Give " + m.Code + " a name.";
                if (m.Name.Length > 150) return "The name of " + m.Code + " is longer than 150 characters.";
                byCode[m.Code] = m;
            }
            var screenRights = ScreenRightDefs().Select(r => r.Key).ToList();
            var rightsProducts = RightsTabs.Select(t => t[0]).ToList();
            var policyProducts = new[] { "ALL" }.Concat(Catalog.Products).ToList();
            foreach (var m in rows)
            {
                MenuNode parent = null;
                if (m.Level == 1)
                {
                    if (m.Parent != null) return m.Name + " is a module: it cannot have a parent.";
                    if (!Screens.Contains(m.Screen)) return "Choose the screen module " + m.Name + " opens (General Rights, Policies or Approvers).";
                }
                else if (m.Level == 2 || m.Level == 3)
                {
                    if (m.Parent == null || !byCode.TryGetValue(m.Parent, out parent)) return m.Name + " has no parent.";
                    if (parent.Level != m.Level - 1) return m.Name + " must be under a " + (m.Level == 2 ? "module" : "tab") + ".";
                }
                else return m.Name + ": level must be 1 (module), 2 (tab) or 3 (submenu).";

                if (m.Level == 2)
                {
                    if (parent.Screen == ScreenApprovers) return "The Approvers screen has no tabs, so " + m.Name + " cannot go under " + parent.Name + ".";
                    var allowed = parent.Screen == ScreenPolicies ? policyProducts : rightsProducts;
                    m.Product = KnownProduct(m.Product);   // the page may send COMMON as the database gave it
                    if (!allowed.Contains(m.Product)) return "Choose the product of tab " + m.Name + " (" + string.Join(", ", allowed) + ").";
                    m.Screen = parent.Screen;   // MM_SCREEN on every row: its module's screen
                    m.Trip = null;
                }
                if (m.Level == 3)
                {
                    var module = byCode[parent.Parent];
                    var policy = module.Screen == ScreenPolicies;
                    if (module.Screen != ScreenRights && !policy) return "Only General Rights and Policies tabs have submenus, so " + m.Name + " cannot go under " + parent.Name + ".";
                    if (policy) m.Trip = null;
                    if (m.Trip != null && !Trips.Contains(m.Trip)) return "Trip type of " + m.Name + " must be Domestic, International or none.";
                    var bad = (m.Rights ?? new List<string>()).FirstOrDefault(k => policy ? !RulesByKey().ContainsKey(k) : !screenRights.Contains(k));
                    if (bad != null) return "Unknown " + (policy ? "rule" : "right") + " “" + bad + "” in " + m.Name + ".";
                    if (policy)
                    {
                        var wrong = (m.Rights ?? new List<string>()).Select(k => RulesByKey()[k]).FirstOrDefault(r => !RuleForProduct(r, parent.Product));
                        if (wrong != null) return "Rule “" + wrong.Name + "” is not for " + parent.Product + ", so it cannot be in " + parent.Name + " › " + m.Name + ".";
                    }
                    // Options switched off: only for rights in this submenu, only options those rights have.
                    var hide = new Dictionary<string, List<string>>();
                    foreach (var h in m.Hide ?? new Dictionary<string, List<string>>())
                    {
                        if (m.Rights == null || !m.Rights.Contains(h.Key) || h.Value == null) continue;
                        var names = OptionsOf(h.Key, policy).Select(o => o.Key).ToList();
                        var off = h.Value.Where(names.Contains).Distinct().ToList();
                        if (off.Count > 0) hide[h.Key] = off;
                    }
                    m.Hide = hide;
                    m.Screen = module.Screen;   // MM_SCREEN on every row: its module's screen
                    m.Product = null;
                }
                else { m.Rights = new List<string>(); m.Hide = new Dictionary<string, List<string>>(); }
                if (m.Level == 1) { m.Product = null; m.Trip = null; }
            }
            if (rows.Count(x => x.Level == 1 && x.Screen == ScreenPolicies) > 1) return "Only one module can open the Policies screen.";
            if (rows.Count(x => x.Level == 1 && x.Screen == ScreenApprovers) > 1) return "Only one module can open the Approvers screen.";
            if (!rows.Any(x => x.Level == 1 && x.Active && x.Screen == ScreenRights)) return "Keep at least one active General Rights module.";
            return null;
        }

        /// <summary>Saves the whole tree (already validated). Returns the procedure's counts.</summary>
        public static Dictionary<string, int> Save(List<MenuNode> rows, string user)
        {
            var json = DataStore.Serializer().Serialize(new
            {
                menus = rows.Select(m => new
                {
                    code = m.Code, parent = m.Parent, level = m.Level, name = m.Name, screen = m.Screen,
                    product = m.Product, trip = m.Trip, nav = m.Nav ? "Y" : "N", active = m.Active ? "Y" : "N",
                    rights = m.Level == 3 ? RightsJson(m, UnderPolicies(m, rows)) : null
                })
            });
            var result = new Dictionary<string, int>();
            lock (Sync)
            {
                result = CbtService.SaveMasterMenu(json);
                _rows = null;   // read again (with the dates the database gave)
            }
            return result;
        }
    }
}
