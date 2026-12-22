using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Reads and writes common-right values and their settings. Scope keys: "G:{id}", "C:{id}", "D:{id}", "L:{id}", "E:{id}".
    /// </summary>
    public static class RightStore
    {
        public static string Prefix(string scope)
        {
            switch (scope)
            {
                case Scopes.Group: return "G:";
                case Scopes.Corporate: return "C:";
                case Scopes.Department: return "D:";
                case Scopes.Level: return "L:";
                case Scopes.Employee: return "E:";
                case Scopes.Combo: return "X:";
                default: return null;
            }
        }

        public static bool? Value(DataRoot d, string scopeKey, string rightKey)
        {
            Dictionary<string, bool> bag;
            bool v;
            return d.Rights.TryGetValue(scopeKey, out bag) && bag.TryGetValue(rightKey, out v) ? v : (bool?)null;
        }

        /// <summary>Sets (true / false) or clears (null) a right at a scope. Clearing also drops its settings there.</summary>
        public static void SetValue(DataRoot d, string scopeKey, string rightKey, bool? value)
        {
            Dictionary<string, bool> bag;
            if (!d.Rights.TryGetValue(scopeKey, out bag))
            {
                if (!value.HasValue) { SetSettings(d, scopeKey, rightKey, null); return; }
                d.Rights[scopeKey] = bag = new Dictionary<string, bool>();
            }
            if (value.HasValue) bag[rightKey] = value.Value;
            else { bag.Remove(rightKey); SetSettings(d, scopeKey, rightKey, null); }
            if (bag.Count == 0) d.Rights.Remove(scopeKey);
        }

        public static Dictionary<string, object> Settings(DataRoot d, string scopeKey, string rightKey)
        {
            if (d.RightSettings == null) return null;
            Dictionary<string, Dictionary<string, object>> bag;
            Dictionary<string, object> s;
            return d.RightSettings.TryGetValue(scopeKey, out bag) && bag.TryGetValue(rightKey, out s) ? s : null;
        }

        public static void SetSettings(DataRoot d, string scopeKey, string rightKey, Dictionary<string, object> settings)
        {
            if (d.RightSettings == null) d.RightSettings = new Dictionary<string, Dictionary<string, Dictionary<string, object>>>();
            Dictionary<string, Dictionary<string, object>> bag;
            if (!d.RightSettings.TryGetValue(scopeKey, out bag))
            {
                if (settings == null) return;
                d.RightSettings[scopeKey] = bag = new Dictionary<string, Dictionary<string, object>>();
            }
            if (settings != null) bag[rightKey] = settings;
            else bag.Remove(rightKey);
            if (bag.Count == 0) d.RightSettings.Remove(scopeKey);
        }

        /// <summary>Removes every right and setting stored at a scope. Returns true when something was there.</summary>
        public static bool ClearScope(DataRoot d, string scopeKey)
        {
            if (d.RightSettings != null) d.RightSettings.Remove(scopeKey);
            return d.Rights.Remove(scopeKey);
        }

        /// <summary>Settings stored at a scope, or the catalogue defaults.</summary>
        public static Dictionary<string, object> SettingsOrDefaults(DataRoot d, string scopeKey, RightDefinition r)
        {
            return Settings(d, scopeKey, r.Key) ?? RuleValidator.Defaults(r.Fields);
        }
    }

    /// <summary>
    /// Data version 7: there is no "All products" tab any more. Every value (and setting) saved on an "All products"
    /// right is copied to that right's copy for each product, at the same scope, so every product starts the same.
    /// </summary>
    public static class AllProductRightsMigration
    {
        public static void Run(DataRoot d)
        {
            var originals = Catalog.SheetProductRights.Where(kv => kv.Value == "All").Select(kv => kv.Key).ToList();
            var products = Catalog.ScreenProducts.ToList();
            int copied = 0;
            foreach (var scopeKey in d.Rights.Keys.ToList())
            {
                foreach (var o in originals)
                {
                    var v = RightStore.Value(d, scopeKey, o);
                    if (!v.HasValue) continue;
                    var settings = RightStore.Settings(d, scopeKey, o);
                    foreach (var p in products)
                    {
                        var key = Catalog.ProductCopyKey(o, p);
                        if (RightStore.Value(d, scopeKey, key).HasValue) continue;
                        RightStore.SetValue(d, scopeKey, key, v.Value);
                        if (settings != null) RightStore.SetSettings(d, scopeKey, key, new Dictionary<string, object>(settings));
                        copied++;
                    }
                }
            }
            if (copied > 0)
                DataStore.Log(d, "rights", "Gave every product its own copy of the “All products” rights (" + copied + " values carried over)");
        }
    }

    /// <summary>
    /// Data version 6: "With / Without approver" moves from the Common Travel Request Form to each product's
    /// Travel Request Form right. A scope's saved choice is copied to every product set at that scope (and to the
    /// group defaults); the Common right then has no settings.
    /// </summary>
    public static class TravelRequestApprovalMigration
    {
        public static void Run(DataRoot d)
        {
            if (d.RightSettings == null) return;
            int scopes = 0;
            foreach (var scopeKey in d.RightSettings.Keys.ToList())
            {
                var s = RightStore.Settings(d, scopeKey, "travelRequestForm");
                if (s == null) continue;
                object dom, intl;
                s.TryGetValue("domApproval", out dom);
                s.TryGetValue("intlApproval", out intl);
                foreach (var p in Catalog.TrfProducts)
                {
                    if (!scopeKey.StartsWith("G:") && !RightStore.Value(d, scopeKey, p.Item1).HasValue) continue;
                    var def = Catalog.Rights.First(r => r.Key == p.Item1);
                    var settings = new Dictionary<string, object>(RightStore.SettingsOrDefaults(d, scopeKey, def));
                    if (p.Item4 && dom != null) settings["domApproval"] = dom;
                    if (p.Item5 && intl != null) settings["intlApproval"] = intl;
                    RightStore.SetSettings(d, scopeKey, p.Item1, settings);
                }
                RightStore.SetSettings(d, scopeKey, "travelRequestForm", null);
                scopes++;
            }
            if (scopes > 0)
                DataStore.Log(d, "rights", "Moved the Travel Request Form approval choice to each product (" + scopes + " scope" + (scopes == 1 ? "" : "s") + ")");
        }
    }

    /// <summary>
    /// Data version 5: the Travel Request Form's product and cabin choices move out of the Common "Travel Request Form"
    /// right into one right per product (trfAir, trfHotel, trfCar…), shown under each product's tab. Every scope that
    /// had settings keeps the same choices; the Common right keeps only the domestic / international approval.
    /// </summary>
    public static class TravelRequestFormMigration
    {
        static List<string> Strings(Dictionary<string, object> s, string key)
        {
            object v;
            if (s == null || !s.TryGetValue(key, out v) || v == null || v is string) return null;
            var e = v as System.Collections.IEnumerable;
            return e == null ? null : e.Cast<object>().Select(x => System.Convert.ToString(x)).ToList();
        }

        public static void Run(DataRoot d)
        {
            if (d.RightSettings == null) return;
            int scopes = 0;
            foreach (var scopeKey in d.RightSettings.Keys.ToList())
            {
                var s = RightStore.Settings(d, scopeKey, "travelRequestForm");
                var dp = Strings(s, "domProducts"); var ip = Strings(s, "intlProducts");
                var dc = Strings(s, "domCabin"); var ic = Strings(s, "intlCabin");
                if (dp == null && ip == null && dc == null && ic == null) continue;
                scopes++;
                dp = dp ?? new List<string> { "Airline", "Accommodation", "Car", "Bus", "Train", "Insurance" };
                ip = ip ?? new List<string> { "Airline", "Accommodation", "Visa" };

                foreach (var p in Catalog.TrfProducts)
                {
                    bool dom = p.Item4 && dp.Contains(p.Item3), intl = p.Item5 && ip.Contains(p.Item3), on = dom || intl;
                    RightStore.SetValue(d, scopeKey, p.Item1, on);
                    var settings = new Dictionary<string, object>();
                    if (p.Item4 && p.Item5) { settings["domestic"] = on ? dom : true; settings["international"] = on ? intl : true; }
                    if (p.Item1 == "trfAir")
                    {
                        settings["domCabin"] = (dc ?? Catalog.TrfDomesticCabins.ToList()).ToArray();
                        settings["intlCabin"] = (ic ?? new List<string> { "Economy", "Premium Economy", "Business" }).ToArray();
                    }
                    if (settings.Count > 0) RightStore.SetSettings(d, scopeKey, p.Item1, settings);
                }

                // The Common right keeps only the approval choices.
                var keep = new Dictionary<string, object>();
                object v;
                if (s.TryGetValue("domApproval", out v)) keep["domApproval"] = v;
                if (s.TryGetValue("intlApproval", out v)) keep["intlApproval"] = v;
                RightStore.SetSettings(d, scopeKey, "travelRequestForm", keep);
            }
            if (scopes > 0)
                DataStore.Log(d, "rights", "Split the Travel Request Form into per-product rights (" + scopes + " scope" + (scopes == 1 ? "" : "s") + " carried over)");
        }
    }

    /// <summary>
    /// Data version 4: the approval options (Escalation, Approve and Book, Bypass Approval, Pre-Approval Issuance,
    /// Re-route on cost-center change) move from policy rules to Common Rights. Every scope a policy is assigned to
    /// gets the same switches the policy had (on with its settings, or off), so employees keep what applied to them.
    /// </summary>
    public static class ApprovalOptionsMigration
    {
        public static void Run(DataRoot d)
        {
            if (d.RightSettings == null) d.RightSettings = new Dictionary<string, Dictionary<string, Dictionary<string, object>>>();
            var moved = new HashSet<string>(Catalog.MovedToRights);
            var used = Catalog.MovedToRights.Where(k => d.Policies.Any(p => p.Rules != null && p.Rules.Any(r => r.Key == k))).ToList();

            if (used.Count > 0)
            {
                var policies = d.Policies.ToDictionary(p => p.Id);
                int scopes = 0;
                foreach (var a in d.Assignments)
                {
                    Policy p;
                    var prefix = RightStore.Prefix(a.Scope);
                    if (prefix == null || !policies.TryGetValue(a.PolicyId, out p)) continue;
                    var key = prefix + a.TargetId;
                    scopes++;
                    foreach (var rk in used)
                    {
                        // The "All products" entry wins; otherwise the first product-specific one.
                        var rule = (p.Rules ?? new List<PolicyRule>()).Where(r => r.Key == rk)
                            .OrderBy(r => r.Product == null || r.Product == "All" ? 0 : 1).FirstOrDefault();
                        var def = Catalog.Rights.FirstOrDefault(x => x.Key == rk);   // Escalation is no longer a right
                        if (def == null) continue;
                        RightStore.SetValue(d, key, rk, rule != null);
                        if (rule != null && def.Fields != null)
                        {
                            Dictionary<string, object> clean;
                            var input = RuleValidator.Defaults(def.Fields);
                            foreach (var kv in rule.Params ?? new Dictionary<string, object>()) input[kv.Key] = kv.Value;
                            RightStore.SetSettings(d, key, rk, RuleValidator.ValidateRightSettings(def, input, out clean) == null ? clean : RuleValidator.Defaults(def.Fields));
                        }
                    }
                }
                DataStore.Log(d, "rights", "Moved the approval options from policies to Common Rights (" + scopes + " assignment" + (scopes == 1 ? "" : "s") + " carried over)");
            }

            foreach (var p in d.Policies)
                if (p.Rules != null) p.Rules.RemoveAll(r => moved.Contains(r.Key));
        }
    }

    /// <summary>
    /// Data version 8: removes stored values and settings of rights that are no longer in the catalogue
    /// (e.g. the removed Escalation option, with the employee e-mail it held), so they no longer count as
    /// exceptions on the Overview and can't linger as personal data.
    /// </summary>
    public static class OrphanRightsCleanup
    {
        public static void Run(DataRoot d)
        {
            int removed = 0;
            if (d.Rights != null)
                foreach (var bag in d.Rights.Values)
                    foreach (var k in bag.Keys.Where(k => !Catalog.RightKeys.Contains(k)).ToList()) { bag.Remove(k); removed++; }
            if (d.RightSettings != null)
                foreach (var bag in d.RightSettings.Values)
                    foreach (var k in bag.Keys.Where(k => !Catalog.RightKeys.Contains(k)).ToList()) bag.Remove(k);
            if (d.Rights != null)
                foreach (var k in d.Rights.Where(kv => kv.Value.Count == 0).Select(kv => kv.Key).ToList()) d.Rights.Remove(k);
            if (d.RightSettings != null)
                foreach (var k in d.RightSettings.Where(kv => kv.Value.Count == 0).Select(kv => kv.Key).ToList()) d.RightSettings.Remove(k);
            if (removed > 0)
                DataStore.Log(d, "rights", "Removed " + removed + " stored value" + (removed == 1 ? "" : "s") + " of rights that no longer exist");
        }
    }
}
