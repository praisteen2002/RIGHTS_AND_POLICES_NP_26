using System;
using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Approver details ↔ T_M_APPROVER_DETAILS rows. One copy of the mapping, used by the Approvers screen (SqlSource) and by
    /// Employee Creation, so an employee's approvers are stored and read back the same way on both.
    /// </summary>
    public static partial class ApproverRules
    {
        /// <summary>APD_PRODUCT of approver details that are not product-wise (one set of approvers for every product).</summary>
        public const string AllProducts = "ALL";

        /// <summary>One row of T_M_APPROVER_DETAILS (without its target). Approver / BehalfOf are e-mail addresses.</summary>
        public class StoredRow
        {
            public string Product, Approver, BehalfOf, Type, Policies, BookingType;
            public int Serial;
        }

        // Policy Based Approver: the rows of a policy set carry its policies in APD_POLICIES, after the policy codes, as RP:<policy number>
        // ("OP,WP,RP:3,RP:7"). Rows without a tag are for every other policy.
        const string PolicyTagPrefix = "RP:";
        /// <summary>Longest list of policy tags one row takes (APD_POLICIES holds 500 characters, the policy codes included).</summary>
        const int MaxPolicyTag = 450;

        static string PolicyTag(IEnumerable<int> ids) { return string.Join(",", ids.OrderBy(x => x).Select(x => PolicyTagPrefix + x)); }

        /// <summary>The policies a row is tagged with (empty: every other policy).</summary>
        static List<int> TaggedPolicies(string policies)
        {
            int id;
            return (policies ?? "").Split(',').Select(x => x.Trim()).Where(x => x.StartsWith(PolicyTagPrefix, StringComparison.OrdinalIgnoreCase))
                .Select(x => int.TryParse(x.Substring(PolicyTagPrefix.Length), out id) ? id : 0).Where(x => x > 0).Distinct().OrderBy(x => x).ToList();
        }

        /// <summary>
        /// The table rows of one set-up (empty when it has no approver details). <paramref name="mail"/> gives an approver's
        /// e-mail address (null: the approver is left out).
        /// </summary>
        public static List<StoredRow> RowsOf(ApproverSetup s, Func<int, string> mail)
        {
            var rows = new List<StoredRow>();
            var groups = (s.Groups ?? new List<ApprovalGroup>()).Where(g => g != null).ToList();
            if (!s.ProductWise) groups = groups.Take(1).ToList();
            foreach (var g in groups)
            {
                var products = s.ProductWise ? (g.Products ?? new List<string>()) : new List<string> { AllProducts };
                // Serial: the first approver is 1; a "Serial" approver comes after the one before it (next number), the others share its number.
                var serial = 1;
                var lines = (g.Approvers ?? new List<ApproverLine>()).Where(l => l != null).ToList();
                var placed = new List<KeyValuePair<ApproverLine, int>>();
                for (var i = 0; i < lines.Count; i++)
                {
                    if (i > 0 && lines[i].Serial) serial++;
                    placed.Add(new KeyValuePair<ApproverLine, int>(lines[i], Math.Min(serial, 9)));
                }
                foreach (var p in products)
                    foreach (var kv in placed)
                    {
                        var l = kv.Key;
                        var m = mail(l.EmployeeId);
                        if (m == null) continue;   // refused when the set-up is saved; an older one is left out
                        var behalf = l.BehalfOf.HasValue ? mail(l.BehalfOf.Value) : null;
                        rows.Add(new StoredRow
                        {
                            Product = p, Approver = m, BehalfOf = behalf == m ? null : behalf,
                            Type = l.Type == TypeIntimation ? "INTIMATION" : "APPROVAL", Serial = kv.Value,
                            Policies = string.Join(",", l.Policies ?? new List<string>()), BookingType = s.ProductWise ? (g.BookType ?? "") : ""
                        });
                    }
            }
            foreach (var p in s.PolicySets ?? new List<PolicyApproverSet>())
                foreach (var r in RowsOf(AsSetup(p), mail))
                {
                    r.Policies = string.Join(",", new[] { r.Policies, PolicyTag(p.PolicyIds) }.Where(x => !string.IsNullOrEmpty(x)));
                    rows.Add(r);
                }
            return rows;
        }

        /// <summary>
        /// The approver details of one target's rows: ALL rows give one set for every product, else products with the same book type
        /// and the same approvers make one product group. <paramref name="byMail"/> finds the employee of an e-mail address
        /// (null: that row is left out). Groups is empty when no row has a known approver.
        /// </summary>
        public static ApproverSetup SetupOf(IEnumerable<StoredRow> rows, Func<string, int?> byMail)
        {
            var src = rows.ToList();
            // Policy Based Approver: rows tagged with policies make one policy set per list of policies.
            var tagged = src.Where(r => TaggedPolicies(r.Policies).Count > 0).ToList();
            if (tagged.Count > 0)
            {
                var main = SetupOf(src.Except(tagged), byMail);
                main.PolicySets = tagged.GroupBy(r => PolicyTag(TaggedPolicies(r.Policies))).Select(g =>
                {
                    var t = SetupOf(g.Select(r => new StoredRow
                    {
                        Product = r.Product, Approver = r.Approver, BehalfOf = r.BehalfOf, Type = r.Type, Serial = r.Serial, BookingType = r.BookingType,
                        Policies = string.Join(",", r.Policies.Split(',').Where(x => !x.Trim().StartsWith(PolicyTagPrefix, StringComparison.OrdinalIgnoreCase)))
                    }), byMail);
                    return new PolicyApproverSet { PolicyIds = TaggedPolicies(g.First().Policies), ProductWise = t.ProductWise, Groups = t.Groups };
                }).Where(p => p.Groups.Count > 0).OrderBy(p => p.PolicyIds[0]).ToList();
                if (main.Groups.Count == 0) { main.ProductWise = false; main.Flow = Normal; }
                return main;
            }
            Func<List<StoredRow>, List<ApproverLine>> linesOf = list =>
            {
                var lines = new List<ApproverLine>();
                int? prev = null;
                foreach (var r in list.OrderBy(x => x.Serial))
                {
                    var id = byMail(r.Approver);
                    if (!id.HasValue || lines.Any(l => l.EmployeeId == id.Value)) continue;
                    var type = string.Equals(r.Type, "INTIMATION", StringComparison.OrdinalIgnoreCase) ? TypeIntimation : TypeApproval;
                    var policies = string.IsNullOrWhiteSpace(r.Policies) || string.Equals(r.Policies, "ALL", StringComparison.OrdinalIgnoreCase)
                        ? PolicyCodes.Select(c => c.Key).ToList()
                        : r.Policies.Split(',').Select(x => x.Trim().ToUpperInvariant()).Where(x => PolicyCodes.Any(c => c.Key == x)).Distinct().ToList();
                    var behalf = byMail(r.BehalfOf);
                    lines.Add(new ApproverLine
                    {
                        EmployeeId = id.Value, Type = type, Policies = policies, BehalfOf = behalf == id ? null : behalf,
                        Serial = prev.HasValue && r.Serial > prev.Value && type == TypeApproval
                    });
                    prev = r.Serial;
                }
                return lines.Take(MaxLines).ToList();
            };

            var s = new ApproverSetup { Product = "All", Groups = new List<ApprovalGroup>() };
            var all = src.Where(r => string.Equals(r.Product, AllProducts, StringComparison.OrdinalIgnoreCase)).ToList();
            if (all.Count > 0)
            {
                s.ProductWise = false;
                var lines = linesOf(all);
                if (lines.Count > 0) s.Groups.Add(new ApprovalGroup { Products = new List<string>(), Approvers = lines });
            }
            else
            {
                s.ProductWise = true;
                // Products with the same book type and the same approvers make one product group.
                var perProduct = src.Where(r => ProductCodes.Contains(r.Product)).GroupBy(r => r.Product)
                    .Select(g => new { Product = g.Key, BookType = g.Select(x => x.BookingType).FirstOrDefault(x => !string.IsNullOrEmpty(x)) ?? "EB", Lines = linesOf(g.ToList()) })
                    .Where(x => x.Lines.Count > 0).ToList();
                foreach (var same in perProduct
                    .GroupBy(x => x.BookType + "#" + string.Join(";", x.Lines.Select(l => l.EmployeeId + "," + l.Type + "," + l.Serial + "," + l.BehalfOf + "," + string.Join("+", l.Policies))))
                    .OrderBy(g => g.Min(x => ProductCodes.IndexOf(x.Product))))
                    s.Groups.Add(new ApprovalGroup
                    {
                        Products = same.Select(x => x.Product).OrderBy(ProductCodes.IndexOf).ToList(),
                        BookType = same.First().BookType, Approvers = same.First().Lines
                    });
            }
            if (s.Groups.Count > 0) Derive(s);
            return s;
        }

        /// <summary>
        /// Rows of the older per-product format (product AIR / HTL / BUS / CAR, several book types) in the current product codes:
        /// the product's codes, and its first book type. Rows already in the current format are kept as they are.
        /// </summary>
        public static List<StoredRow> UpgradeRows(IEnumerable<StoredRow> rows)
        {
            var named = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "AIR", "Air" }, { "HTL", "Hotel" }, { "BUS", "Bus" }, { "CAR", "Car" } };
            var outRows = new List<StoredRow>();
            foreach (var r in rows)
            {
                string name; string[] codes;
                if (r.Product == null || !named.TryGetValue(r.Product, out name) || !CodesOfProduct.TryGetValue(name, out codes)) { outRows.Add(r); continue; }
                var book = (r.BookingType ?? "").Split(',').Select(x => x.Trim()).FirstOrDefault(x => BookTypes.Any(b => b.Key == x)) ?? "";
                foreach (var c in codes)
                    outRows.Add(new StoredRow { Product = c, Approver = r.Approver, BehalfOf = r.BehalfOf, Type = r.Type, Serial = r.Serial, Policies = r.Policies, BookingType = book });
            }
            return outRows;
        }
    }
}
