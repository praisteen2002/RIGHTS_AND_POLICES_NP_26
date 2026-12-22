using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    public class ApprovalFlow
    {
        public string Name { get; set; }
        public string Description { get; set; }
        /// <summary>0 = approvers are worked out at run time, 1 = Level 1 list, 2 = Level 1 and Level 2 lists.</summary>
        public int NamedLevels { get; set; }
    }

    /// <summary>Approver catalogue, validation and resolution. Approvers are set per level or employee, per product.</summary>
    public static partial class ApproverRules
    {
        /// <summary>Flow name of set-ups made before named approvers existed (data migration only).</summary>
        public const string Default = "Reporting hierarchy";
        public const string NoApproval = "No approval";

        /// <summary>One approver (the first approver) approves.</summary>
        public const string Normal = "Normal approver";
        /// <summary>Approvers approve one after another, in the order given (first, second, third…).</summary>
        public const string Serial = "Serial approval";

        public const int MaxApprovers = 10;
        public const int MaxHours = 720;

        /// <summary>The flows that can be chosen. Serial is the "Serial" tick box in the approver details.</summary>
        public static readonly List<ApprovalFlow> Flows = new List<ApprovalFlow>
        {
            new ApprovalFlow { Name = Normal, Description = "The first approver approves the trip.", NamedLevels = 1 },
            new ApprovalFlow { Name = Serial, Description = "Approvers approve one after another, in the order listed.", NamedLevels = 1 },
        };

        /// <summary>Flows of older set-ups. Still read (and migrated) but no longer offered; editing one moves it to a current flow.</summary>
        public static readonly List<ApprovalFlow> LegacyFlows = new List<ApprovalFlow>
        {
            new ApprovalFlow { Name = Default, Description = "The traveller's reporting manager approves.", NamedLevels = 0 },
            new ApprovalFlow { Name = "Single-level approval", Description = "Any one of the chosen approvers approves.", NamedLevels = 1 },
            new ApprovalFlow { Name = "Two-level approval", Description = "A level 1 approver approves first, then a level 2 approver.", NamedLevels = 2 },
            new ApprovalFlow { Name = "Cost-center owner", Description = "The owner of the debit cost center approves.", NamedLevels = 0 },
            new ApprovalFlow { Name = "Project manager", Description = "The manager of the trip's project approves.", NamedLevels = 0 },
            new ApprovalFlow { Name = NoApproval, Description = "Trips are booked without approval.", NamedLevels = 0 },
        };

        static IEnumerable<ApprovalFlow> AllFlows { get { return Flows.Concat(LegacyFlows); } }

        public static bool IsScope(string scope) { return scope == Scopes.Corporate || scope == Scopes.Department || scope == Scopes.Level || scope == Scopes.Employee || scope == Scopes.Combo; }

        public static bool IsProduct(string product) { return product == "All" || Catalog.Products.Contains(product); }

        // ------------------------------------------------------------------ actions & approvals (data version 9)

        public const int MaxLines = 6;
        public const string TypeApproval = "Approval", TypeIntimation = "Intimation";

        public class Code { public string Key { get; set; } public string Name { get; set; } }
        public class CodeRow { public string Label { get; set; } public List<Code> Items { get; set; } }
        public class CodeSection { public string Key { get; set; } public string Name { get; set; } public List<CodeRow> Rows { get; set; } }

        static Code C(string k, string n) { return new Code { Key = k, Name = n }; }
        static CodeRow Row(string label, params Code[] items) { return new CodeRow { Label = label, Items = items.ToList() }; }

        /// <summary>The products of a product group, as on the old Actions &amp; Approvals screen (same codes).</summary>
        public static readonly List<CodeSection> ProductSections = new List<CodeSection>
        {
            new CodeSection { Key = "air", Name = "Airline", Rows = new List<CodeRow> {
                Row(null, C("AIRD", "Domestic"), C("AIRI", "International"), C("ANCI", "Ancillary Services"), C("RES", "Reschedule")) } },
            new CodeSection { Key = "other", Name = "Other products", Rows = new List<CodeRow> {
                Row(null, C("BUSD", "Bus"), C("INSD", "Insurance"), C("TRND", "Train"), C("CARD", "Car"), C("VISAD", "Visa"), C("FOREXD", "Forex"), C("OFFH", "Offline Hotel")) } },
            new CodeSection { Key = "ccr", Name = "Accommodation – Corporate Contracted Rates", Rows = new List<CodeRow> {
                Row("Domestic", C("GCRD", "GDS"), C("CHOD", "Hotel"), C("CGHD", "Guest House"), C("CSAD", "Service Apartments")),
                Row("International", C("GCRI", "GDS"), C("CHOI", "Hotel"), C("CGHI", "Guest House"), C("CSAI", "Service Apartments")) } },
            new CodeSection { Key = "rcr", Name = "Accommodation – Riya Contracted Rates", Rows = new List<CodeRow> {
                Row("Domestic", C("ONLINED", "Online"), C("GRRD", "GDS"), C("GRED", "GDS Retail"), C("RHOD", "Hotel"), C("RGHD", "Guest House"), C("RSAD", "Service Apartments")),
                Row("International", C("ONLINEI", "Online"), C("GRRI", "GDS"), C("GREI", "GDS Retail"), C("RHOI", "Hotel"), C("RGHI", "Guest House"), C("RSAI", "Service Apartments")) } },
        };

        public static readonly List<string> ProductCodes = ProductSections.SelectMany(s => s.Rows).SelectMany(r => r.Items).Select(i => i.Key).ToList();

        public static readonly List<Code> PolicyCodes = new List<Code>
        {
            C("OP", "Outside policy"), C("WP", "Within policy"), C("CF", "Compliant"), C("NC", "Non-compliant"),
            C("EA", "Exceptional / Deviation"), C("CS", "Chargeable SSR")
        };

        public static readonly List<Code> BookTypes = new List<Code> { C("EB", "Self booking"), C("TD", "Travel desk"), C("TC", "Travel co-ordinator") };

        /// <summary>The old per-product set-ups (Product tabs) and the product codes they become.</summary>
        static readonly Dictionary<string, string[]> CodesOfProduct = new Dictionary<string, string[]>
        {
            { "Air", new[] { "AIRD", "AIRI", "ANCI", "RES" } },
            { "Hotel", ProductSections.Where(s => s.Key == "ccr" || s.Key == "rcr").SelectMany(s => s.Rows).SelectMany(r => r.Items).Select(i => i.Key)
                .Concat(new[] { "OFFH" }).ToArray() },
            { "Bus", new[] { "BUSD" } },
            { "Car", new[] { "CARD" } },
        };

        /// <summary>
        /// Checks and cleans the approver details (groups) of a set-up in place. Returns an error message, or null.
        /// </summary>
        public static string NormalizeDetails(ApproverSetup s)
        {
            var groups = (s.Groups ?? new List<ApprovalGroup>()).Where(g => g != null).ToList();
            if (groups.Count == 0) return "Add at least one approver.";
            if (!s.ProductWise) groups = groups.Take(1).ToList();
            if (groups.Count > ProductCodes.Count) return "Too many product groups.";
            var owner = new Dictionary<string, int>();
            for (var gi = 0; gi < groups.Count; gi++)
            {
                var g = groups[gi];
                var where = s.ProductWise ? "Product group " + (gi + 1) + ": " : "";
                if (s.ProductWise)
                {
                    g.Products = (g.Products ?? new List<string>()).Where(ProductCodes.Contains).Distinct().OrderBy(ProductCodes.IndexOf).ToList();
                    if (g.Products.Count == 0) return where + "choose at least one product.";
                    foreach (var p in g.Products)
                    {
                        if (owner.ContainsKey(p))
                            return where + ProductName(p) + " is already in product group " + (owner[p] + 1) + ". A product can be in one group only.";
                        owner[p] = gi;
                    }
                    if (!BookTypes.Any(b => b.Key == g.BookType)) return where + "choose the book type.";
                }
                else { g.Products = new List<string>(); g.BookType = null; }

                var lines = (g.Approvers ?? new List<ApproverLine>()).Where(l => l != null).ToList();
                if (lines.Count == 0) return where == "" ? "Add the first approver." : where + "add the first approver.";
                if (lines.Count > MaxLines) return (where == "" ? "At most " : where + "at most ") + MaxLines + " approvers.";
                var seen = new HashSet<int>();
                for (var i = 0; i < lines.Count; i++)
                {
                    var l = lines[i];
                    var who = where + Ordinal(i + 1) + " approver: ";
                    if (l.EmployeeId <= 0) return who + "choose the approver.";
                    if (!seen.Add(l.EmployeeId)) return who + "the same person is listed twice.";
                    if (l.Type != TypeApproval && l.Type != TypeIntimation) return who + "choose the type (Approval or Intimation).";
                    l.Policies = (l.Policies ?? new List<string>()).Where(p => PolicyCodes.Any(c => c.Key == p)).Distinct()
                        .OrderBy(p => PolicyCodes.FindIndex(c => c.Key == p)).ToList();
                    if (l.Policies.Count == 0) return who + "choose at least one policy.";
                    if (l.BehalfOf.HasValue && l.BehalfOf.Value <= 0) l.BehalfOf = null;
                    if (l.BehalfOf == l.EmployeeId) return who + "can't approve on behalf of themselves.";
                    if (l.Type == TypeIntimation) l.Serial = false;
                }
                g.Approvers = lines;
            }
            s.Groups = groups;
            Derive(s);
            s.EscalateHours = 0; s.EscalateTo = null; s.ApproveAndBook = false; s.BypassHours = 0; s.PreApprovalHours = 0; s.HidePnr = false; s.RerouteOnCostCenter = false;
            return null;
        }

        /// <summary>The approver details of a policy set, as a set-up of their own.</summary>
        static ApproverSetup AsSetup(PolicyApproverSet p) { return new ApproverSetup { Product = "All", ProductWise = p.ProductWise, Groups = p.Groups ?? new List<ApprovalGroup>() }; }

        /// <summary>Every group of a set-up: its own and those of its policy sets.</summary>
        public static IEnumerable<ApprovalGroup> AllGroups(ApproverSetup s)
        {
            return (s.Groups ?? new List<ApprovalGroup>()).Concat((s.PolicySets ?? new List<PolicyApproverSet>()).Where(p => p != null).SelectMany(p => p.Groups ?? new List<ApprovalGroup>())).Where(g => g != null);
        }

        /// <summary>
        /// Checks and cleans the approvers of a set-up with policy sets in place: the details for every other policy (optional)
        /// and those of each policy set. Returns an error message, or null.
        /// </summary>
        public static string NormalizePolicySets(ApproverSetup s, Func<int, string> policyName)
        {
            s.Groups = (s.Groups ?? new List<ApprovalGroup>()).Where(g => g != null).ToList();
            if (s.Groups.Count > 0)
            {
                var error = NormalizeDetails(s);
                if (error != null) return "All policies: " + error;
            }
            else
            {
                s.ProductWise = false; s.Flow = Normal; s.Level1 = new List<int>(); s.Level2 = new List<int>(); s.BehalfOf = new List<int>(); s.BehalfMultiple = false;
                s.EscalateHours = 0; s.EscalateTo = null; s.ApproveAndBook = false; s.BypassHours = 0; s.PreApprovalHours = 0; s.HidePnr = false; s.RerouteOnCostCenter = false;
            }
            s.PolicySets = s.PolicySets.Where(p => p != null).ToList();
            var seen = new HashSet<int>();
            foreach (var p in s.PolicySets)
            {
                p.PolicyIds = (p.PolicyIds ?? new List<int>()).Distinct().OrderBy(x => x).ToList();
                if (p.PolicyIds.Count == 0) return "Choose the policy the approvers are for.";
                var name = policyName(p.PolicyIds[0]);
                foreach (var id in p.PolicyIds)
                    if (!seen.Add(id)) return "“" + policyName(id) + "” has two sets of approvers.";
                if (PolicyTag(p.PolicyIds).Length > MaxPolicyTag) return "“" + name + "”: too many policies share these approvers. Use fewer policies in one set.";
                var t = AsSetup(p);
                var error = NormalizeDetails(t);
                if (error != null) return "“" + name + "”: " + error;
                p.ProductWise = t.ProductWise; p.Groups = t.Groups;
            }
            return null;
        }

        /// <summary>Takes a deleted policy out of the approvers: its number can be used again by a new policy.</summary>
        public static void RemovePolicy(DataRoot d, int policyId)
        {
            foreach (var a in d.Approvers.Where(a => a.PolicySets != null && a.PolicySets.Any(p => p.PolicyIds.Contains(policyId))).ToList())
            {
                foreach (var p in a.PolicySets) p.PolicyIds.Remove(policyId);
                a.PolicySets.RemoveAll(p => p.PolicyIds.Count == 0);
                if (a.PolicySets.Count == 0 && a.Groups.Count == 0) d.Approvers.Remove(a);
            }
        }

        /// <summary>Fills Flow, Level1 and BehalfOf from the groups (used by summaries, reports and older code).</summary>
        public static void Derive(ApproverSetup s)
        {
            var lines = (s.Groups ?? new List<ApprovalGroup>()).SelectMany(g => g.Approvers ?? new List<ApproverLine>()).ToList();
            if (lines.Count == 0) return;
            s.Level1 = lines.Select(l => l.EmployeeId).Distinct().ToList();
            s.Level2 = new List<int>();
            s.BehalfOf = lines.Where(l => l.BehalfOf.HasValue).Select(l => l.BehalfOf.Value).Distinct().ToList();
            s.BehalfMultiple = s.BehalfOf.Count > 1;
            s.Flow = lines.Any(l => l.Serial) ? Serial : Normal;
        }

        public static string ProductName(string code)
        {
            foreach (var sec in ProductSections)
                foreach (var r in sec.Rows)
                {
                    var i = r.Items.FirstOrDefault(x => x.Key == code);
                    if (i != null) return (sec.Key == "air" ? "Airline " : sec.Key == "ccr" ? "Corporate contracted " : sec.Key == "rcr" ? "Riya contracted " : "") +
                        (r.Label != null ? r.Label + " " : "") + i.Name;
                }
            return code;
        }

        static string Ordinal(int n)
        {
            var names = new[] { "First", "Second", "Third", "Fourth", "Fifth", "Sixth", "Seventh", "Eighth", "Ninth", "Tenth" };
            return n >= 1 && n <= names.Length ? names[n - 1] : n + "th";
        }

        /// <summary>Approver lines for an older set-up (first approver, serial approvers, behalf of).</summary>
        static List<ApproverLine> LinesFrom(ApproverSetup s)
        {
            var ids = (s.Level1 ?? new List<int>()).Concat(s.Level2 ?? new List<int>()).Distinct().Take(MaxLines).ToList();
            var behalf = (s.BehalfOf ?? new List<int>()).FirstOrDefault();
            var all = PolicyCodes.Select(c => c.Key).ToList();
            return ids.Select((id, i) => new ApproverLine
            {
                EmployeeId = id, Serial = i > 0 && (s.Flow == Serial || s.Flow == "Two-level approval"),
                BehalfOf = i == 0 && behalf != 0 && behalf != id ? behalf : (int?)null,
                Type = TypeApproval, Policies = new List<string>(all)
            }).ToList();
        }

        /// <summary>
        /// Data version 9: turns approver set-ups into approver details. Set-ups with named approvers get one group;
        /// a target with per-product set-ups (the old product tabs) gets one product-wise set-up whose groups hold
        /// those products, plus a group with the remaining products from its All products setting. Set-ups of the
        /// old flows without named approvers (reporting hierarchy…) are kept as they are and show as old settings.
        /// </summary>
        public static void MigrateToDetails(DataRoot d)
        {
            if (d.Approvers == null) return;
            int converted = 0;
            foreach (var target in d.Approvers.GroupBy(a => a.Scope + ":" + a.TargetId).ToList())
            {
                var list = target.ToList();
                var all = list.FirstOrDefault(a => (a.Product ?? "All") == "All");
                var perProduct = list.Where(a => (a.Product ?? "All") != "All" && CodesOfProduct.ContainsKey(a.Product) && LinesFrom(a).Count > 0).ToList();
                if (perProduct.Count == 0)
                {
                    // Product set-ups without named approvers have no screen any more (no product tabs).
                    var t0 = list.First();
                    d.Approvers.RemoveAll(a => a.Scope == t0.Scope && a.TargetId == t0.TargetId && (a.Product ?? "All") != "All");
                    if (all != null && (all.Groups == null || all.Groups.Count == 0) && LinesFrom(all).Count > 0)
                    {
                        all.ProductWise = false;
                        all.Groups = new List<ApprovalGroup> { new ApprovalGroup { Approvers = LinesFrom(all) } };
                        Derive(all);
                        converted++;
                    }
                    continue;
                }
                var first = list.First();
                var setup = all ?? CopySettings(first, first.Scope, first.TargetId, "All");
                setup.Product = "All";
                setup.ProductWise = true;
                setup.Groups = new List<ApprovalGroup>();
                var used = new HashSet<string>();
                foreach (var p in perProduct.OrderBy(p => Array.IndexOf(Catalog.Products, p.Product)))
                {
                    var codes = CodesOfProduct[p.Product].Where(c => used.Add(c)).ToList();
                    if (codes.Count > 0) setup.Groups.Add(new ApprovalGroup { Products = codes, BookType = "EB", Approvers = LinesFrom(p) });
                }
                var rest = ProductCodes.Where(c => !used.Contains(c)).ToList();
                if (all != null && rest.Count > 0 && LinesFrom(all).Count > 0)
                    setup.Groups.Add(new ApprovalGroup { Products = rest, BookType = "EB", Approvers = LinesFrom(all) });
                Derive(setup);
                d.Approvers.RemoveAll(a => a.Scope == first.Scope && a.TargetId == first.TargetId && a != setup);
                if (!d.Approvers.Contains(setup)) d.Approvers.Add(setup);
                converted++;
            }
            if (converted > 0)
                DataStore.Log(d, "approver", "Moved " + converted + " approver set-up" + (converted == 1 ? "" : "s") + " to approver details (actions & approvals)");
        }

        /// <summary>Cleans a set-up in place before saving. Returns an error message, or null when it is valid.</summary>
        public static string Normalize(ApproverSetup s)
        {
            if (s.Groups != null && s.Groups.Count > 0) return NormalizeDetails(s);
            if (!Flows.Any(f => f.Name == s.Flow)) return "Choose the first approver.";

            // Level1 is the ordered approver list: [0] is the first approver, then second, third… for serial approval.
            s.Level1 = (s.Level1 ?? new List<int>()).Distinct().ToList();
            s.Level2 = new List<int>();
            if (s.Level1.Count == 0) return "Choose the first approver.";
            if (s.Flow == Normal && s.Level1.Count > 1) s.Level1 = s.Level1.Take(1).ToList();
            if (s.Flow == Serial && s.Level1.Count < 2) return "Serial approval needs at least a first and a second approver.";
            if (s.Level1.Count > MaxApprovers) return "Serial approval can have at most " + MaxApprovers + " approvers.";
            // Behalf of works like the approvers: one person, or several when "Multiple" is ticked.
            s.BehalfOf = (s.BehalfOf ?? new List<int>()).Distinct().ToList();
            if (!s.BehalfMultiple && s.BehalfOf.Count > 1) s.BehalfOf = s.BehalfOf.Take(1).ToList();
            if (s.BehalfOf.Count > MaxApprovers) return "Behalf of can have at most " + MaxApprovers + " people.";
            var both = s.BehalfOf.FirstOrDefault(s.Level1.Contains);
            if (both != 0) return "The same person can't be both an approver and a “behalf of” person.";

            foreach (var h in new[] { s.EscalateHours, s.BypassHours, s.PreApprovalHours })
                if (h < 0 || h > MaxHours) return "Hours must be between 0 and " + MaxHours + ".";
            if (s.EscalateHours == 0) s.EscalateTo = null;
            if (s.PreApprovalHours == 0) s.HidePnr = false;
            return null;
        }

        /// <summary>Every employee id a set-up refers to.</summary>
        public static IEnumerable<int> People(ApproverSetup s)
        {
            var ids = (s.Level1 ?? new List<int>()).Concat(s.Level2 ?? new List<int>());
            if (s.EscalateTo.HasValue) ids = ids.Concat(new[] { s.EscalateTo.Value });
            if (s.BehalfOf != null) ids = ids.Concat(s.BehalfOf);
            foreach (var g in AllGroups(s))
                foreach (var l in g.Approvers ?? new List<ApproverLine>())
                {
                    ids = ids.Concat(new[] { l.EmployeeId });
                    if (l.BehalfOf.HasValue) ids = ids.Concat(new[] { l.BehalfOf.Value });
                }
            return ids;
        }

        /// <summary>Copies the approval settings (not the target) from one set-up to another.</summary>
        public static ApproverSetup CopySettings(ApproverSetup from, string scope, int targetId, string product)
        {
            return new ApproverSetup
            {
                Scope = scope, TargetId = targetId, Product = product,
                Flow = from.Flow,
                Level1 = new List<int>(from.Level1 ?? new List<int>()),
                Level2 = new List<int>(from.Level2 ?? new List<int>()),
                EscalateHours = from.EscalateHours, EscalateTo = from.EscalateTo,
                BehalfOf = new List<int>(from.BehalfOf ?? new List<int>()), BehalfMultiple = from.BehalfMultiple,
                ApproveAndBook = from.ApproveAndBook, BypassHours = from.BypassHours,
                PreApprovalHours = from.PreApprovalHours, HidePnr = from.HidePnr,
                RerouteOnCostCenter = from.RerouteOnCostCenter,
                ProductWise = from.ProductWise,
                Groups = CopyGroups(from.Groups),
                PolicySets = from.PolicySets == null ? null : from.PolicySets.Select(p => new PolicyApproverSet
                {
                    PolicyIds = new List<int>(p.PolicyIds), ProductWise = p.ProductWise, Groups = CopyGroups(p.Groups)
                }).ToList(),
                UpdatedOn = DateTime.UtcNow.ToString("o")
            };
        }

        static List<ApprovalGroup> CopyGroups(List<ApprovalGroup> from)
        {
            return (from ?? new List<ApprovalGroup>()).Select(g => new ApprovalGroup
            {
                Products = new List<string>(g.Products ?? new List<string>()), BookType = g.BookType,
                Approvers = (g.Approvers ?? new List<ApproverLine>()).Select(l => new ApproverLine
                {
                    EmployeeId = l.EmployeeId, Serial = l.Serial, BehalfOf = l.BehalfOf, Type = l.Type,
                    Policies = new List<string>(l.Policies ?? new List<string>())
                }).ToList()
            }).ToList();
        }

        static string Signature(ApproverSetup s)
        {
            return string.Join("|", s.Flow, string.Join(",", s.Level1), string.Join(",", s.Level2), s.EscalateHours, s.EscalateTo, string.Join(",", s.BehalfOf ?? new List<int>()), s.BehalfMultiple,
                s.ApproveAndBook, s.BypassHours, s.PreApprovalHours, s.HidePnr, s.RerouteOnCostCenter);
        }

        // ------------------------------------------------------------------ migration (data version 1 → 2)

        /// <summary>Policy rule keys that used to hold the approval flow. They now live in Approvers.</summary>
        public static readonly string[] LegacyRuleKeys = { "approvalType", "approveAndBook", "bypassApproval", "preApprovalIssuance", "changeCostCenter" };

        /// <summary>
        /// Moves the approval rules out of policies into department / level / employee approver set-ups,
        /// keeping what everyone had. Each level gets the approval settings of the policy that applied to it;
        /// when every level of a department has settings, the most common one becomes the department default
        /// and only the levels that differ keep their own. An employee with their own policy gets its settings
        /// when they differ from their level's. Expects departments to exist (data version 3).
        /// </summary>
        public static void MigrateFromPolicies(DataRoot d)
        {
            if (d.Approvers == null) d.Approvers = new List<ApproverSetup>();

            // Approval settings of each policy, per product ("All" plus any product that differs).
            var templates = new Dictionary<int, Dictionary<string, ApproverSetup>>();
            foreach (var p in d.Policies)
            {
                var t = Templates(p);
                if (t != null) templates[p.Id] = t;
            }

            var resolver = new PolicyResolver(d);
            int employees = 0;
            Action<string, int, Dictionary<string, ApproverSetup>> add = (scope, id, t) =>
            {
                foreach (var kv in t) d.Approvers.Add(CopySettings(kv.Value, scope, id, kv.Key));
            };

            foreach (var c in d.Corporates)
                foreach (var dept in c.Departments)
                    foreach (var l in dept.Levels)
                    {
                        var pid = resolver.ForLevel(l.Id, dept.Id, c.Id).PolicyId;
                        Dictionary<string, ApproverSetup> t;
                        if (pid.HasValue && templates.TryGetValue(pid.Value, out t)) add(Scopes.Level, l.Id, t);
                    }
            var moved = ConsolidateIntoDepartments(d);
            var departments = moved.Item1;
            var levels = d.Approvers.Count(a => a.Scope == Scopes.Level && a.Product == "All");

            var empById = d.Employees.ToDictionary(e => e.Id);
            foreach (var a in d.Assignments.Where(a => a.Scope == Scopes.Employee))
            {
                Employee e;
                Dictionary<string, ApproverSetup> own, lvl;
                if (!empById.TryGetValue(a.TargetId, out e) || !templates.TryGetValue(a.PolicyId, out own)) continue;
                var levelPid = resolver.ForLevel(e.LevelId, e.DepartmentId, e.CorporateId).PolicyId;
                if (levelPid.HasValue && templates.TryGetValue(levelPid.Value, out lvl) && Same(own, lvl)) continue;
                add(Scopes.Employee, e.Id, own);
                employees++;
            }

            int policies = 0;
            foreach (var p in d.Policies)
                if (p.Rules.RemoveAll(r => LegacyRuleKeys.Contains(r.Key)) > 0) policies++;

            if (policies > 0)
                DataStore.Log(d, "approver", "Moved the approval rules of " + policies + " polic" + (policies == 1 ? "y" : "ies") +
                    " into Approvers (" + departments + " departments, " + levels + " levels, " + employees + " employees)");
        }

        /// <summary>
        /// For each department whose levels all have their own approvers and no department default yet, makes the
        /// most common level setting the department default and removes it from the levels that match it.
        /// Nobody's effective approvers change. Returns (departments given a default, level set-ups removed).
        /// </summary>
        public static Tuple<int, int> ConsolidateIntoDepartments(DataRoot d)
        {
            int departments = 0, removed = 0;
            Func<List<ApproverSetup>, string> key = list =>
                string.Join(";", list.OrderBy(s => s.Product).Select(s => s.Product + "=" + Signature(s)));

            foreach (var dept in d.Corporates.SelectMany(c => c.Departments))
            {
                if (dept.Levels.Count == 0 || d.Approvers.Any(a => a.Scope == Scopes.Department && a.TargetId == dept.Id)) continue;
                var perLevel = dept.Levels.Select(l => d.Approvers.Where(a => a.Scope == Scopes.Level && a.TargetId == l.Id).ToList()).ToList();
                // Only when every level has an "All products" setting, so levels without one don't start inheriting.
                if (perLevel.Any(list => !list.Any(s => s.Product == "All"))) continue;

                var best = perLevel.GroupBy(key).OrderByDescending(g => g.Count()).First();
                var bestKey = best.Key;
                foreach (var s in best.First()) d.Approvers.Add(CopySettings(s, Scopes.Department, dept.Id, s.Product));
                departments++;
                foreach (var list in perLevel.Where(list => key(list) == bestKey))
                    foreach (var s in list) { d.Approvers.Remove(s); removed++; }
            }
            return Tuple.Create(departments, removed);
        }

        static bool Same(Dictionary<string, ApproverSetup> a, Dictionary<string, ApproverSetup> b)
        {
            return a.Count == b.Count && a.All(kv => b.ContainsKey(kv.Key) && Signature(kv.Value) == Signature(b[kv.Key]));
        }

        static Dictionary<string, ApproverSetup> Templates(Policy p)
        {
            var rules = p.Rules.Where(r => LegacyRuleKeys.Contains(r.Key)).ToList();
            if (rules.Count == 0) return null;

            // Products that may need their own set-up: product-specific approval rules, and the products a
            // "Bypass approval" rule was limited to.
            var products = new HashSet<string>(rules.Where(r => !string.IsNullOrEmpty(r.Product) && r.Product != "All").Select(r => r.Product));
            var bypassAll = rules.FirstOrDefault(r => r.Key == "bypassApproval" && (r.Product ?? "All") == "All");
            var bypassProducts = bypassAll != null ? Strings(Param(bypassAll, "products")) : null;
            if (bypassProducts != null && bypassProducts.Count > 0 && !Catalog.Products.All(bypassProducts.Contains))
                foreach (var pr in bypassProducts.Where(Catalog.Products.Contains)) products.Add(pr);

            var all = Build(rules, "All");
            var result = new Dictionary<string, ApproverSetup> { { "All", all } };
            foreach (var pr in products)
            {
                var s = Build(rules, pr);
                if (Signature(s) != Signature(all)) result[pr] = s;
            }
            return result;
        }

        /// <summary>Approval settings for one product: the "All" rules, overridden by that product's rules.</summary>
        static ApproverSetup Build(List<PolicyRule> rules, string product)
        {
            var s = new ApproverSetup { Flow = Default };
            var applied = rules.Where(r => (r.Product ?? "All") == "All")
                .Concat(product == "All" ? Enumerable.Empty<PolicyRule>() : rules.Where(r => r.Product == product));
            foreach (var r in applied)
            {
                switch (r.Key)
                {
                    case "approvalType":
                        var flow = Param(r, "flow") as string;
                        s.Flow = AllFlows.Any(f => f.Name == flow) ? flow : Default;
                        s.EscalateHours = Hours(Param(r, "escalateHours"));
                        break;
                    case "approveAndBook":
                        s.ApproveAndBook = Bool(Param(r, "onBehalf"), true);
                        break;
                    case "bypassApproval":
                        var list = Strings(Param(r, "products"));
                        var applies = list == null || list.Count == 0 || (product == "All" ? Catalog.Products.All(list.Contains) : list.Contains(product));
                        s.BypassHours = applies ? Hours(Param(r, "hours")) : 0;
                        break;
                    case "preApprovalIssuance":
                        s.PreApprovalHours = Hours(Param(r, "hours"));
                        s.HidePnr = Bool(Param(r, "hidePnr"), true);
                        break;
                    case "changeCostCenter":
                        s.RerouteOnCostCenter = Bool(Param(r, "reroute"), true);
                        break;
                }
            }
            // Named-approver flows had no approvers in policies; fall back to the reporting hierarchy.
            if (AllFlows.First(f => f.Name == s.Flow).NamedLevels > 0) s.Flow = Default;
            if (s.EscalateHours == 0) s.EscalateTo = null;
            if (s.PreApprovalHours == 0) s.HidePnr = false;
            return s;
        }

        static object Param(PolicyRule r, string key)
        {
            object v;
            return r.Params != null && r.Params.TryGetValue(key, out v) ? v : null;
        }

        static int Hours(object v)
        {
            try { return Math.Max(0, Math.Min(MaxHours, Convert.ToInt32(v ?? 0))); }
            catch (Exception) { return 0; }
        }

        static bool Bool(object v, bool fallback) { return v is bool ? (bool)v : fallback; }

        static List<string> Strings(object v)
        {
            if (v == null || v is string) return null;
            var e = v as IEnumerable;
            return e == null ? null : e.Cast<object>().Select(x => Convert.ToString(x)).ToList();
        }
    }
}
