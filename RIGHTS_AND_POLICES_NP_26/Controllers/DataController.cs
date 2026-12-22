using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    /// <summary>JSON API used by the Rights &amp; Policies console (Scripts/rp-app.js).</summary>
    public partial class DataController : Controller
    {
        // ------------------------------------------------------------------ helpers

        /// <summary>The header rp-app.js sends with every POST (see api() in Scripts/rp-app.js).</summary>
        const string ClientHeader = "X-RP-Client";

        /// <summary>
        /// Blocks cross-site requests: a POST must be JSON and carry the app's own header. Another website can't add
        /// a custom header (or a JSON content type) to a request here without a CORS preflight, which this app never allows.
        /// </summary>
        public override void OnActionExecuting(ActionExecutingContext filterContext)
        {
            var req = filterContext.HttpContext.Request;
            if (string.Equals(req.Method, "POST", StringComparison.OrdinalIgnoreCase))
            {
                var json = (req.ContentType ?? "").StartsWith("application/json", StringComparison.OrdinalIgnoreCase);
                if (!json || string.IsNullOrEmpty(req.Headers[ClientHeader].ToString()))
                {
                    filterContext.Result = Fail("This request must come from the Rights & Policies app.", 403);
                    return;
                }
            }
            // No CBT sign-in yet: answer 401 here (the page then opens Connect to CBT) instead of throwing deeper in.
            if (CbtService.CurrentToken() == null)
            {
                filterContext.Result = Fail("Sign in to CBT first: this app works with your CBT sign-in (no token was sent).", 401);
                return;
            }
            base.OnActionExecuting(filterContext);
        }

        /// <summary>The JSON body of this POST, read before the action runs (see OnActionExecutionAsync).</summary>
        string _body;

        /// <summary>
        /// ASP.NET Core only allows asynchronous reads of the request body. The body of an app POST is read here,
        /// asynchronously and before the action runs, so the actions can stay as they are without blocking a server thread.
        /// </summary>
        public override async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
        {
            var req = context.HttpContext.Request;
            if (string.Equals(req.Method, "POST", StringComparison.OrdinalIgnoreCase) &&
                (req.ContentType ?? "").StartsWith("application/json", StringComparison.OrdinalIgnoreCase) &&
                !string.IsNullOrEmpty(req.Headers[ClientHeader].ToString()))
            {
                using (var reader = new StreamReader(req.Body, Encoding.UTF8))
                    _body = await reader.ReadToEndAsync(context.HttpContext.RequestAborted);
            }
            await base.OnActionExecutionAsync(context, next);
        }

        /// <summary>A refusal or failure of the CBT service becomes this app's JSON error with the same status (401 sign in, 403 no right...).</summary>
        public override void OnActionExecuted(ActionExecutedContext context)
        {
            var ex = context.Exception as ServiceException;
            if (ex != null && !context.ExceptionHandled)
            {
                context.Result = Fail(ex.Message, ex.Status);
                context.ExceptionHandled = true;
            }
            base.OnActionExecuted(context);
        }

        new ContentResult Ok(object value)
        {
            var err = value as ApiError;
            if (err != null) return Fail(err.Message, err.Status);
            return JsonText(value);
        }

        ContentResult Fail(string message, int status = 400)
        {
            // The status travels with the result. (Under IIS, TrySkipIisCustomErrors kept IIS from replacing the JSON
            // error with its own error page; ASP.NET Core never does that.)
            var r = JsonText(new { error = message });
            r.StatusCode = status;
            return r;
        }

        ContentResult JsonText(object value)
        {
            var ser = DataStore.Serializer();
            var json = ser.Serialize(Camelize(ser.DeserializeObject(ser.Serialize(value))));
            return Content(json, "application/json", Encoding.UTF8);
        }

        static object Camelize(object o)
        {
            var dict = o as IDictionary<string, object>;
            if (dict != null)
            {
                var r = new Dictionary<string, object>();
                foreach (var kv in dict)
                {
                    // Only C# property names are camel-cased. Keys with ':' (scope keys) or '_' (setting field keys
                    // such as "Air_business") are data and must reach the browser exactly as stored.
                    var k = kv.Key.Length > 0 && char.IsUpper(kv.Key[0]) && !kv.Key.Contains(":") && !kv.Key.Contains("_")
                        ? char.ToLowerInvariant(kv.Key[0]) + kv.Key.Substring(1)
                        : kv.Key;
                    r[k] = Camelize(kv.Value);
                }
                return r;
            }
            if (o is string) return o;
            var list = o as IEnumerable;
            if (list != null) return list.Cast<object>().Select(Camelize).ToArray();
            return o;
        }

        /// <summary>Reads the JSON request body. Returns null for an empty or malformed body.</summary>
        T Body<T>() where T : class
        {
            try
            {
                var text = _body;
                return string.IsNullOrWhiteSpace(text) ? null : DataStore.Serializer().Deserialize<T>(text);
            }
            catch (Exception)
            {
                return null;
            }
        }

        static string Plural(int n, string word)
        {
            return n.ToString("N0") + " " + word + (n == 1 ? "" : "s");
        }

        static bool TargetExists(DataRoot d, string scope, int id)
        {
            switch (scope)
            {
                case Scopes.Group: return d.Groups.Any(g => g.Id == id);
                case Scopes.Corporate: return d.Corporates.Any(c => c.Id == id);
                case Scopes.Department: return d.Corporates.Any(c => c.Departments.Any(x => x.Id == id));
                case Scopes.Level: return d.Corporates.Any(c => c.AllLevels.Any(l => l.Id == id));
                case Scopes.Employee: return d.Employees.Any(e => e.Id == id);
                case Scopes.Combo: return d.Combos.Any(x => x.Id == id);
                default: return false;
            }
        }

        /// <summary>Returns an ApiError naming the first missing target, or null when all exist.</summary>
        static ApiError MissingTargets(DataRoot d, string scope, IEnumerable<int> ids)
        {
            var missing = ids.Where(id => !TargetExists(d, scope, id)).ToList();
            if (missing.Count == 0) return null;
            return new ApiError("Unknown " + scope.ToLowerInvariant() + " id" + (missing.Count == 1 ? " " : "s ") +
                string.Join(", ", missing.Take(5)) + (missing.Count > 5 ? "…" : "") + ". Reload the page and try again.", 404);
        }

        /// <summary>Group default for a right (stored value or catalogue default).</summary>
        static bool GroupRight(DataRoot d, int groupId, RightDefinition r)
        {
            Dictionary<string, bool> bag;
            bool v;
            return d.Rights.TryGetValue("G:" + groupId, out bag) && bag.TryGetValue(r.Key, out v) ? v : r.DefaultOn;
        }

        /// <summary>Corporate value for a right: corporate override, else group default.</summary>
        static bool CorporateRight(DataRoot d, Corporate c, RightDefinition r)
        {
            Dictionary<string, bool> bag;
            bool v;
            return d.Rights.TryGetValue("C:" + c.Id, out bag) && bag.TryGetValue(r.Key, out v) ? v : GroupRight(d, c.GroupId, r);
        }

        static bool? Stored(DataRoot d, string scopeKey, string rightKey)
        {
            return RightStore.Value(d, scopeKey, rightKey);
        }

        /// <summary>Sets or clears (null) a right at a scope; clearing also drops its settings there.</summary>
        static void Store(DataRoot d, string scopeKey, string rightKey, bool? value)
        {
            RightStore.SetValue(d, scopeKey, rightKey, value);
        }

        /// <summary>
        /// The scope keys above a scope, most specific first, ending with the group ("L:", "D:", "C:", "G:").
        /// Null when the target does not exist.
        /// </summary>
        static List<string> ChainAbove(DataRoot d, string scope, int id)
        {
            var list = new List<string>();
            if (scope == Scopes.Group) return list;
            var org = new OrgIndex(d);
            Corporate corp;
            if (scope == Scopes.Corporate)
            {
                corp = d.Corporates.FirstOrDefault(c => c.Id == id);
                if (corp == null) return null;
            }
            else if (scope == Scopes.Department)
            {
                OrgIndex.DeptInfo di;
                if (!org.Departments.TryGetValue(id, out di)) return null;
                corp = di.Corporate;
            }
            else if (scope == Scopes.Employee || scope == Scopes.Combo)
            {
                // Hierarchy combinations the target falls under, most specific first.
                if (scope == Scopes.Employee)
                {
                    var e = d.Employees.FirstOrDefault(x => x.Id == id);
                    if (e == null || !org.Corporates.TryGetValue(e.CorporateId, out corp)) return null;
                    list.AddRange(org.MatchingCombos(e).Select(x => "X:" + x.Id));
                }
                else
                {
                    HierarchyCombo x;
                    if (!org.Combos.TryGetValue(id, out x) || !org.Corporates.TryGetValue(x.CorporateId, out corp)) return null;
                    list.AddRange(org.BroaderCombos(x).Select(b => "X:" + b.Id));
                }
            }
            else
            {
                var levelId = id;
                OrgIndex.LevelInfo li;
                if (!org.Levels.TryGetValue(levelId, out li)) return null;
                list.Add("D:" + li.Department.Id);
                corp = li.Corporate;
            }
            list.Add("C:" + corp.Id);
            list.Add("G:" + corp.GroupId);
            return list;
        }

        /// <summary>Settings a right with fields inherits: from the nearest scope above that stores the right.</summary>
        static Dictionary<string, object> InheritedSettings(DataRoot d, List<string> chain, RightDefinition r)
        {
            foreach (var k in chain)
            {
                var lower = k.StartsWith("D:") || k.StartsWith("L:") || k.StartsWith("E:") || k.StartsWith("X:");
                if (lower && !r.AllowsExceptions) continue;
                if (k.StartsWith("G:") || Stored(d, k, r.Key).HasValue) return RightStore.SettingsOrDefaults(d, k, r);
            }
            return RuleValidator.Defaults(r.Fields);
        }

        /// <summary>
        /// Settings of the rights that have fields, for the Rights screen: "own" where the right is set at this scope
        /// (always for group defaults), and "inherited" from the scope above.
        /// </summary>
        static object SettingsPayload(DataRoot d, string scope, int id)
        {
            var chain = ChainAbove(d, scope, id) ?? new List<string>();
            var ownKey = RightStore.Prefix(scope) + id;
            var own = new Dictionary<string, object>();
            var inherited = new Dictionary<string, object>();
            foreach (var r in Catalog.Rights.Where(x => x.Fields != null))
            {
                if (scope == Scopes.Group || Stored(d, ownKey, r.Key).HasValue) own[r.Key] = RightStore.SettingsOrDefaults(d, ownKey, r);
                if (scope != Scopes.Group) inherited[r.Key] = InheritedSettings(d, chain, r);
            }
            return new { own, inherited };
        }

        // ------------------------------------------------------------------ read

        [HttpGet]
        public ActionResult Bootstrap()
        {
            return Ok(DataStore.ReadOut(d =>
            {
                var resolver = new PolicyResolver(d);
                var empByCorp = d.Employees.GroupBy(e => e.CorporateId).ToDictionary(g => g.Key, g => g.Count());
                // Every employee holds one value in each hierarchy of their corporate.
                var empByLevel = d.Employees.SelectMany(e => (e.Values ?? new List<int>()).Distinct()).GroupBy(v => v).ToDictionary(g => g.Key, g => g.Count());
                var empByDept = new Dictionary<int, int>();
                foreach (var c in d.Corporates)
                    foreach (var x in c.Departments ?? new List<Department>())
                        empByDept[x.Id] = (x.Levels ?? new List<Level>()).Sum(l => empByLevel.ContainsKey(l.Id) ? empByLevel[l.Id] : 0);
                var reach = new Dictionary<int, int>();
                foreach (var e in d.Employees)
                {
                    var eff = resolver.ForEmployee(e);
                    if (eff.PolicyId.HasValue)
                        reach[eff.PolicyId.Value] = (reach.ContainsKey(eff.PolicyId.Value) ? reach[eff.PolicyId.Value] : 0) + 1;
                }
                Func<int, Dictionary<int, int>, int> count = (k, m) => m.ContainsKey(k) ? m[k] : 0;
                var usage = d.Assignments.GroupBy(a => a.PolicyId + "|" + a.Scope).ToDictionary(g => g.Key, g => g.Count());
                Func<int, string, int> used = (pid, scope) => { int n; return usage.TryGetValue(pid + "|" + scope, out n) ? n : 0; };

                return new
                {
                    groups = d.Groups.Select(g => new
                    {
                        g.Id, g.Name, g.Code, g.Region,
                        corporateCount = d.Corporates.Count(c => c.GroupId == g.Id),
                        employeeCount = d.Corporates.Where(c => c.GroupId == g.Id).Sum(c => count(c.Id, empByCorp))
                    }),
                    corporates = d.Corporates.Select(c => new
                    {
                        c.Id, c.GroupId, c.Name, c.Code, c.City,
                        employeeCount = count(c.Id, empByCorp),
                        departments = c.Departments.Select(x => new
                        {
                            x.Id, x.Name, x.Code,
                            employeeCount = count(x.Id, empByDept),
                            levels = x.Levels.OrderBy(l => l.Rank).Select(l => new { l.Id, l.Name, l.Rank, employeeCount = count(l.Id, empByLevel) })
                        })
                    }),
                    policies = d.Policies.Select(p => new
                    {
                        policy = p,
                        usage = new
                        {
                            groups = used(p.Id, Scopes.Group),
                            corporates = used(p.Id, Scopes.Corporate),
                            departments = used(p.Id, Scopes.Department),
                            levels = used(p.Id, Scopes.Level),
                            hierarchies = used(p.Id, Scopes.Combo),
                            employees = used(p.Id, Scopes.Employee),
                            reach = count(p.Id, reach)
                        }
                    }),
                    combos = d.Combos.Select(x => new { x.Id, x.CorporateId, x.Values }),
                    // Employee-level assignments are fetched page by page via Employees().
                    assignments = d.Assignments.Where(a => a.Scope != Scopes.Employee),
                    employeeOverrides = d.Assignments.Where(a => a.Scope == Scopes.Employee)
                        .Join(d.Employees, a => a.TargetId, e => e.Id, (a, e) => e.CorporateId)
                        .GroupBy(x => x).Select(g => new { corporateId = g.Key, count = g.Count() }),
                    totals = new { employees = d.Employees.Count },
                    // The modules, tabs and submenus to show (Master Menu, dbo.T_M_RP_MASTER_MENU).
                    menu = MasterMenu.ForScreens(),
                    catalog = new
                    {
                        products = Catalog.Products,
                        stages = Catalog.Stages,
                        actions = Catalog.Actions,
                        ruleCategories = Catalog.RuleCategories,
                        rules = Catalog.Rules,
                        rightCategories = Catalog.RightCategories,
                        rights = Catalog.Rights,
                        hotelTypes = Catalog.HotelTypes.Select(t => new { code = t.Item1, name = t.Item2 }),
                        hotelCodeTypes = Catalog.HotelCodeTypes,
                        trvProviders = Catalog.TrvInxtProviders,
                        approvalFlows = ApproverRules.Flows,
                        approverDetails = new
                        {
                            sections = ApproverRules.ProductSections,
                            policies = ApproverRules.PolicyCodes,
                            bookTypes = ApproverRules.BookTypes,
                            types = new[] { ApproverRules.TypeApproval, ApproverRules.TypeIntimation },
                            maxApprovers = ApproverRules.MaxLines
                        }
                    }
                };
            }));
        }

        /// <summary>
        /// The Overview dashboards (Policies, Common rights, Approvers) for every corporate, one group or one corporate.
        /// Rows are the groups (everything), the group's corporates, or the corporate's hierarchies.
        /// </summary>
        [HttpGet]
        public ActionResult Overview(int? groupId, int? corporateId)
        {
            var result = DataStore.ReadOut(d =>
            {
                Corporate corp = null;
                Models.Group grp = null;
                if (corporateId.HasValue)
                {
                    corp = d.Corporates.FirstOrDefault(c => c.Id == corporateId.Value);
                    if (corp == null) return null;
                    grp = d.Groups.FirstOrDefault(g => g.Id == corp.GroupId);
                }
                else if (groupId.HasValue)
                {
                    grp = d.Groups.FirstOrDefault(g => g.Id == groupId.Value);
                    if (grp == null) return null;
                }
                var corps = corp != null ? new List<Corporate> { corp }
                    : grp != null ? d.Corporates.Where(c => c.GroupId == grp.Id).ToList() : d.Corporates.ToList();
                var corpIds = new HashSet<int>(corps.Select(c => c.Id));
                var corpGroup = d.Corporates.ToDictionary(c => c.Id, c => c.GroupId);
                var deptCorp = new Dictionary<int, int>();
                var levelDept = new Dictionary<int, int>();
                foreach (var c in corps)
                    foreach (var dp in c.Departments ?? new List<Department>())
                    {
                        deptCorp[dp.Id] = c.Id;
                        foreach (var l in dp.Levels ?? new List<Level>()) levelDept[l.Id] = dp.Id;
                    }
                var employees = d.Employees.Where(e => corpIds.Contains(e.CorporateId)).ToList();
                var empById = employees.ToDictionary(e => e.Id);
                var resolver = new PolicyResolver(d);
                var scope = corp != null ? "corporate" : grp != null ? "group" : "all";

                // The row an employee / a stored item belongs to: its group, corporate or hierarchy.
                Func<int, int> rowOfCorp = cid => scope == "all" ? corpGroup[cid] : cid;
                // Inside a corporate the rows are its hierarchies, and every employee is in each of them.
                // A single row (employee set-ups, exceptions) is the employee's Department hierarchy.
                Func<Employee, int> rowOfEmp = e => scope == "corporate" ? e.DepartmentId : rowOfCorp(e.CorporateId);
                Func<Employee, IEnumerable<int>> rowsOfEmp = e => scope == "corporate"
                    ? (corp.Departments ?? new List<Department>()).Select(x => x.Id)
                    : new[] { rowOfCorp(e.CorporateId) };
                Func<int, int> rowOfDept = did => scope == "corporate" ? did : rowOfCorp(deptCorp[did]);
                var org = new OrgIndex(d);
                // A combination's row: the hierarchy of its first value inside a corporate, else its corporate / group.
                Func<HierarchyCombo, int?> rowOfCombo = x =>
                {
                    if (!corpIds.Contains(x.CorporateId)) return null;
                    if (scope != "corporate") return rowOfCorp(x.CorporateId);
                    var first = x.Values.Where(levelDept.ContainsKey).Select(v => levelDept[v])
                        .OrderBy(h => corp.Departments.FindIndex(dp => dp.Id == h)).FirstOrDefault();
                    return first == 0 ? (int?)null : first;
                };

                // ---- approvers in scope
                var apMap = new Dictionary<string, ApproverSetup>();
                var setups = new List<ApproverSetup>();
                var setupRow = new Dictionary<int, int>();
                foreach (var a in d.Approvers)
                {
                    int row;
                    if (a.Scope == Scopes.Department && deptCorp.ContainsKey(a.TargetId)) row = rowOfDept(a.TargetId);
                    else if (a.Scope == Scopes.Level && levelDept.ContainsKey(a.TargetId)) row = rowOfDept(levelDept[a.TargetId]);
                    else if (a.Scope == Scopes.Employee && empById.ContainsKey(a.TargetId)) row = rowOfEmp(empById[a.TargetId]);
                    else if (a.Scope == Scopes.Combo && org.Combos.ContainsKey(a.TargetId) && rowOfCombo(org.Combos[a.TargetId]).HasValue) row = rowOfCombo(org.Combos[a.TargetId]).Value;
                    else continue;
                    setups.Add(a);
                    setupRow[row] = (setupRow.ContainsKey(row) ? setupRow[row] : 0) + 1;
                    apMap[a.Scope + ":" + a.TargetId + ":" + a.Product] = a;
                }
                Func<string, int, ApproverSetup> apGet = (s, id) => { ApproverSetup v; return apMap.TryGetValue(s + ":" + id + ":All", out v) ? v : null; };

                // ---- per employee: policy source, reach, approver source
                var bySource = new Dictionary<string, int> { { "Employee", 0 }, { "Combo", 0 }, { "Level", 0 }, { "Department", 0 }, { "Corporate", 0 }, { "Group", 0 }, { "None", 0 } };
                var apSource = new Dictionary<string, int> { { "Employee", 0 }, { "Combo", 0 }, { "Level", 0 }, { "Department", 0 }, { "None", 0 } };
                var reach = new Dictionary<int, int>();
                var rowEmp = new Dictionary<int, int>();
                var rowCovered = new Dictionary<int, int>();
                var rowAp = new Dictionary<int, int>();
                var load = new Dictionary<int, int>();
                foreach (var e in employees)
                {
                    var empRows = rowsOfEmp(e).ToList();
                    foreach (var row in empRows) rowEmp[row] = (rowEmp.ContainsKey(row) ? rowEmp[row] : 0) + 1;
                    var eff = resolver.ForEmployee(e);
                    bySource[eff.Source]++;
                    if (eff.PolicyId.HasValue)
                    {
                        foreach (var row in empRows) rowCovered[row] = (rowCovered.ContainsKey(row) ? rowCovered[row] : 0) + 1;
                        reach[eff.PolicyId.Value] = (reach.ContainsKey(eff.PolicyId.Value) ? reach[eff.PolicyId.Value] : 0) + 1;
                    }
                    // Approvers: the employee's own, else the right-most hierarchy value with one, else a whole hierarchy.
                    string src = "Employee";
                    var s = apGet(Scopes.Employee, e.Id);
                    var vals = e.Values ?? new List<int>();
                    // The most specific hierarchy combination the employee matches.
                    if (s == null) { src = "Combo"; foreach (var x in org.MatchingCombos(e)) if (s == null) s = apGet(Scopes.Combo, x.Id); }
                    if (s == null) { src = "Level"; for (int i = vals.Count - 1; i >= 0 && s == null; i--) s = apGet(Scopes.Level, vals[i]); }
                    if (s == null)
                    {
                        src = "Department";
                        Corporate ec;
                        if (org.Corporates.TryGetValue(e.CorporateId, out ec))
                            foreach (var h in Enumerable.Reverse(ec.Departments ?? new List<Department>()))
                                if (s == null) s = apGet(Scopes.Department, h.Id);
                    }
                    if (s == null) src = "None";
                    apSource[src]++;
                    if (s != null)
                    {
                        foreach (var row in empRows) rowAp[row] = (rowAp.ContainsKey(row) ? rowAp[row] : 0) + 1;
                        if (s.Level1 != null && s.Level1.Count > 0) load[s.Level1[0]] = (load.ContainsKey(s.Level1[0]) ? load[s.Level1[0]] : 0) + 1;
                    }
                }

                // ---- common rights (the switches of the Common rights screen)
                var rights = Catalog.Rights.Where(r => r.InRightsSheet || r.Category == "Approver Option").ToList();
                var rowOn = new Dictionary<int, int>();
                var rowTotal = new Dictionary<int, int>();
                var rowOverrides = new Dictionary<int, int>();
                var byProduct = new Dictionary<string, int[]>();
                int on = 0, overrides = 0, corpsWithOverrides = 0;
                foreach (var c in corps)
                {
                    var row = scope == "corporate" ? -1 : rowOfCorp(c.Id);
                    Dictionary<string, bool> bag;
                    d.Rights.TryGetValue("C:" + c.Id, out bag);
                    var own = 0;
                    foreach (var r in rights)
                    {
                        var v = CorporateRight(d, c, r);
                        if (v) on++;
                        var p = string.IsNullOrEmpty(r.Product) ? "Common" : r.Product;
                        if (!byProduct.ContainsKey(p)) byProduct[p] = new int[2];
                        byProduct[p][1]++;
                        if (v) byProduct[p][0]++;
                        if (bag != null && bag.ContainsKey(r.Key)) own++;
                        if (row >= 0)
                        {
                            rowTotal[row] = (rowTotal.ContainsKey(row) ? rowTotal[row] : 0) + 1;
                            if (v) rowOn[row] = (rowOn.ContainsKey(row) ? rowOn[row] : 0) + 1;
                        }
                    }
                    overrides += own;
                    if (own > 0) corpsWithOverrides++;
                    if (row >= 0) rowOverrides[row] = (rowOverrides.ContainsKey(row) ? rowOverrides[row] : 0) + own;
                }
                // Exceptions below the corporate: switches stored for a hierarchy, level or employee.
                var exceptions = 0;
                var rowExceptions = new Dictionary<int, int>();
                foreach (var kv in d.Rights)
                {
                    int id, row;
                    if (kv.Key.Length < 3 || !int.TryParse(kv.Key.Substring(2), out id)) continue;
                    var pre = kv.Key.Substring(0, 2);
                    if (pre == "D:" && deptCorp.ContainsKey(id)) row = rowOfDept(id);
                    else if (pre == "L:" && levelDept.ContainsKey(id)) row = rowOfDept(levelDept[id]);
                    else if (pre == "E:" && empById.ContainsKey(id)) row = rowOfEmp(empById[id]);
                    else if (pre == "X:" && org.Combos.ContainsKey(id) && rowOfCombo(org.Combos[id]).HasValue) row = rowOfCombo(org.Combos[id]).Value;
                    else continue;
                    exceptions += kv.Value.Count;
                    rowExceptions[row] = (rowExceptions.ContainsKey(row) ? rowExceptions[row] : 0) + kv.Value.Count;
                }

                // ---- rights mapping: every switch set for a corporate, hierarchy, level or employee in scope,
                // grouped per corporate, right, value and scope (like the old mapping grid: Hierarchy / Level / Employee or "All").
                var rightDefs = rights.ToDictionary(r => r.Key);
                var deptName = new Dictionary<int, string>();
                var levelName = new Dictionary<int, string>();
                foreach (var c in corps)
                    foreach (var dp in c.Departments ?? new List<Department>())
                    {
                        deptName[dp.Id] = dp.Name;
                        foreach (var l in dp.Levels ?? new List<Level>()) levelName[l.Id] = l.Name;
                    }
                var scopeOrder = new Dictionary<string, int> { { Scopes.Corporate, 0 }, { Scopes.Department, 1 }, { Scopes.Combo, 1 }, { Scopes.Level, 2 }, { Scopes.Employee, 3 } };
                var mapRaw = new List<Tuple<int, string, string, bool, Dictionary<string, object>>>();
                foreach (var kv in d.Rights)
                {
                    int id;
                    if (kv.Key.Length < 3 || !int.TryParse(kv.Key.Substring(2), out id)) continue;
                    var pre = kv.Key.Substring(0, 2);
                    string sc;
                    int cid;
                    var target = new Dictionary<string, object> { { "id", id } };
                    if (pre == "C:" && corpIds.Contains(id)) { sc = Scopes.Corporate; cid = id; }
                    else if (pre == "D:" && deptCorp.ContainsKey(id)) { sc = Scopes.Department; cid = deptCorp[id]; target["hierarchy"] = deptName[id]; }
                    else if (pre == "L:" && levelDept.ContainsKey(id))
                    {
                        sc = Scopes.Level; cid = deptCorp[levelDept[id]];
                        target["hierarchy"] = deptName[levelDept[id]]; target["level"] = levelName[id];
                    }
                    else if (pre == "E:" && empById.ContainsKey(id))
                    {
                        var e = empById[id];
                        sc = Scopes.Employee; cid = e.CorporateId;
                        target["hierarchy"] = org.EmployeeDepartment(e);
                        target["level"] = org.EmployeeBand(e);
                        target["name"] = e.Name; target["email"] = e.Email; target["code"] = e.Code;
                    }
                    else if (pre == "X:" && org.Combos.ContainsKey(id) && corpIds.Contains(org.Combos[id].CorporateId))
                    {
                        sc = Scopes.Combo; cid = org.Combos[id].CorporateId;
                        target["hierarchy"] = org.ComboLabel(org.Combos[id]);
                    }
                    else continue;
                    foreach (var rv in kv.Value)
                        if (rightDefs.ContainsKey(rv.Key)) mapRaw.Add(Tuple.Create(cid, sc, rv.Key, rv.Value, target));
                }
                var corpNames = d.Corporates.ToDictionary(c => c.Id, c => c.Name);
                var mappings = mapRaw
                    .GroupBy(t => new { t.Item1, t.Item2, t.Item3, t.Item4 })
                    .Select(g => new
                    {
                        corporateId = g.Key.Item1, corporate = corpNames[g.Key.Item1], scope = g.Key.Item2,
                        key = g.Key.Item3, name = rightDefs[g.Key.Item3].Name, product = rightDefs[g.Key.Item3].Product,
                        category = rightDefs[g.Key.Item3].Category, value = g.Key.Item4,
                        targets = g.Select(t => t.Item5).ToList()
                    })
                    .OrderBy(m => m.corporate).ThenBy(m => m.name).ThenBy(m => scopeOrder[m.scope])
                    .ToList();

                // ---- approver mapping: every approver set-up in scope, grouped per corporate, scope, product and the same
                // approvers, with the hierarchies / levels / employees it is set for.
                var allEmp = d.Employees.ToDictionary(e => e.Id);
                Func<int, object> person = id => allEmp.ContainsKey(id)
                    ? (object)new Dictionary<string, object> { { "id", id }, { "name", allEmp[id].Name }, { "code", allEmp[id].Code }, { "email", allEmp[id].Email } }
                    : new Dictionary<string, object> { { "id", id }, { "name", "Employee #" + id }, { "code", "" }, { "email", "" } };
                var apRaw = new List<Tuple<int, ApproverSetup, Dictionary<string, object>>>();
                foreach (var a in setups)
                {
                    int cid;
                    var target = new Dictionary<string, object> { { "id", a.TargetId } };
                    if (a.Scope == Scopes.Department) { cid = deptCorp[a.TargetId]; target["hierarchy"] = deptName[a.TargetId]; }
                    else if (a.Scope == Scopes.Combo) { cid = org.Combos[a.TargetId].CorporateId; target["hierarchy"] = org.ComboLabel(org.Combos[a.TargetId]); }
                    else if (a.Scope == Scopes.Level)
                    {
                        var did = levelDept[a.TargetId];
                        cid = deptCorp[did]; target["hierarchy"] = deptName[did]; target["level"] = levelName[a.TargetId];
                    }
                    else
                    {
                        var e = empById[a.TargetId];
                        cid = e.CorporateId;
                        target["hierarchy"] = org.EmployeeDepartment(e);
                        target["level"] = org.EmployeeBand(e);
                        target["name"] = e.Name; target["email"] = e.Email; target["code"] = e.Code;
                    }
                    apRaw.Add(Tuple.Create(cid, a, target));
                }
                Func<List<int>, string> ids = l => string.Join(",", l ?? new List<int>());
                Func<ApproverSetup, string> details = s => (s.ProductWise ? "PW" : "") + "|" + string.Join(";", (s.Groups ?? new List<ApprovalGroup>()).Select(gr =>
                    string.Join(",", gr.Products ?? new List<string>()) + "/" + gr.BookType + "/" + string.Join(",", (gr.Approvers ?? new List<ApproverLine>()).Select(l =>
                        l.EmployeeId + ":" + l.Serial + ":" + l.BehalfOf + ":" + l.Type + ":" + string.Join(".", l.Policies ?? new List<string>())))));
                var apMappings = apRaw
                    .GroupBy(t => new
                    {
                        corp = t.Item1, t.Item2.Scope, product = t.Item2.Product ?? "All", flow = t.Item2.Flow ?? "",
                        l1 = ids(t.Item2.Level1), l2 = ids(t.Item2.Level2), behalf = ids(t.Item2.BehalfOf), det = details(t.Item2)
                    })
                    .Select(g =>
                    {
                        var s = g.First().Item2;
                        return new
                        {
                            corporateId = g.Key.corp, corporate = corpNames[g.Key.corp], scope = g.Key.Scope, product = g.Key.product, flow = g.Key.flow,
                            approvers = (s.Level1 ?? new List<int>()).Concat(s.Level2 ?? new List<int>()).Distinct().Select(person).ToList(),
                            behalfOf = (s.BehalfOf ?? new List<int>()).Select(person).ToList(),
                            productWise = s.ProductWise,
                            groups = (s.Groups ?? new List<ApprovalGroup>()).Select(gr => new
                            {
                                products = (gr.Products ?? new List<string>()).Select(ApproverRules.ProductName).ToList(),
                                bookType = gr.BookType,
                                approvers = (gr.Approvers ?? new List<ApproverLine>()).Select(l => new
                                {
                                    person = person(l.EmployeeId), l.Serial, l.Type, l.Policies,
                                    behalfOf = l.BehalfOf.HasValue ? person(l.BehalfOf.Value) : null
                                }).ToList()
                            }).ToList(),
                            targets = g.Select(t => t.Item3).ToList()
                        };
                    })
                    .OrderBy(m => m.corporate).ThenBy(m => scopeOrder[m.scope]).ThenBy(m => m.product == "All" ? "" : m.product)
                    .ToList();

                Func<Dictionary<int, int>, int, int> at = (m, k) => m.ContainsKey(k) ? m[k] : 0;
                IEnumerable<object> rows;
                if (scope == "all")
                    rows = d.Groups.Select(g => (object)new
                    {
                        g.Id, g.Name, g.Code, sub = g.Region, kind = "group",
                        children = d.Corporates.Count(c => c.GroupId == g.Id),
                        employees = at(rowEmp, g.Id), covered = at(rowCovered, g.Id),
                        policy = resolver.Direct(Scopes.Group, g.Id),
                        policyOverrides = d.Corporates.Count(c => c.GroupId == g.Id && resolver.Direct(Scopes.Corporate, c.Id).HasValue),
                        rightsOn = at(rowOn, g.Id), rightsTotal = at(rowTotal, g.Id), rightOverrides = at(rowOverrides, g.Id), rightExceptions = at(rowExceptions, g.Id),
                        apConfigured = at(rowAp, g.Id), apSetups = at(setupRow, g.Id)
                    }).ToList();
                else if (scope == "group")
                    rows = corps.OrderBy(c => c.Name).Select(c => (object)new
                    {
                        c.Id, c.Name, c.Code, sub = c.City, kind = "corporate",
                        children = (c.Departments ?? new List<Department>()).Count,
                        employees = at(rowEmp, c.Id), covered = at(rowCovered, c.Id),
                        policy = resolver.Direct(Scopes.Corporate, c.Id),
                        policyOverrides = (c.Departments ?? new List<Department>()).Count(x => resolver.Direct(Scopes.Department, x.Id).HasValue),
                        rightsOn = at(rowOn, c.Id), rightsTotal = at(rowTotal, c.Id), rightOverrides = at(rowOverrides, c.Id), rightExceptions = at(rowExceptions, c.Id),
                        apConfigured = at(rowAp, c.Id), apSetups = at(setupRow, c.Id)
                    }).ToList();
                else
                    rows = (corp.Departments ?? new List<Department>()).Select(x => (object)new
                    {
                        x.Id, x.Name, x.Code, sub = x.Code, kind = "department",
                        children = (x.Levels ?? new List<Level>()).Count,
                        employees = at(rowEmp, x.Id), covered = at(rowCovered, x.Id),
                        policy = resolver.Direct(Scopes.Department, x.Id),
                        policyOverrides = (x.Levels ?? new List<Level>()).Count(l => resolver.Direct(Scopes.Level, l.Id).HasValue),
                        rightsOn = 0, rightsTotal = 0, rightOverrides = 0, rightExceptions = at(rowExceptions, x.Id),
                        apConfigured = at(rowAp, x.Id), apSetups = at(setupRow, x.Id)
                    }).ToList();

                var corpName =d.Corporates.ToDictionary(c => c.Id, c => c.Name);
                return (object)new
                {
                    scope,
                    groupId = grp == null ? (int?)null : grp.Id,
                    corporateId = corp == null ? (int?)null : corp.Id,
                    employees = employees.Count,
                    corporates = corps.Count,
                    departments = deptCorp.Count,
                    levels = levelDept.Count,
                    policies = new
                    {
                        bySource,
                        groupPolicy = grp == null ? null : resolver.Direct(Scopes.Group, grp.Id),
                        corporatePolicy = corp == null ? null : resolver.Direct(Scopes.Corporate, corp.Id),
                        reach = reach.Select(kv => new { policyId = kv.Key, count = kv.Value })
                    },
                    rights = new
                    {
                        perCorporate = rights.Count,
                        on, total = rights.Count * corps.Count,
                        overrides, corporatesWithOverrides = corpsWithOverrides, exceptions,
                        byProduct = byProduct.Select(kv => new { product = kv.Key, on = kv.Value[0], total = kv.Value[1] }),
                        mappings
                    },
                    approvers = new
                    {
                        setups = setups.Count,
                        bySource = apSource,
                        byScope = setups.GroupBy(a => a.Scope).Select(g => new { name = g.Key, count = g.Count() }),
                        byFlow = setups.GroupBy(a => a.Flow ?? "").Select(g => new { name = g.Key, count = g.Count() }),
                        byProduct = setups.GroupBy(a => a.Product ?? "All").Select(g => new { name = g.Key, count = g.Count() }),
                        mappings = apMappings,
                        top = load.OrderByDescending(kv => kv.Value).Take(6).Where(kv => allEmp.ContainsKey(kv.Key)).Select(kv => new
                        {
                            id = kv.Key, name = allEmp[kv.Key].Name, code = allEmp[kv.Key].Code,
                            corporate = corpName.ContainsKey(allEmp[kv.Key].CorporateId) ? corpName[allEmp[kv.Key].CorporateId] : "",
                            count = kv.Value
                        })
                    },
                    rows
                };
            });
            if (result == null) return Fail(corporateId.HasValue ? "That corporate no longer exists." : "That group no longer exists.", 404);
            return Ok(result);
        }

        static IEnumerable<Employee> FilterEmployees(DataRoot d, PolicyResolver resolver, int? corporateId, int? groupId,
            int? departmentId, int? levelId, string q, string source, int? directPolicyId)
        {
            IEnumerable<Employee> list = d.Employees;
            if (corporateId.HasValue) list = list.Where(e => e.CorporateId == corporateId.Value);
            if (departmentId.HasValue)
            {
                // Everyone in a corporate holds a value in each of its hierarchies.
                var owner = d.Corporates.Where(c => (c.Departments ?? new List<Department>()).Any(x => x.Id == departmentId.Value)).Select(c => (int?)c.Id).FirstOrDefault();
                list = list.Where(e => e.CorporateId == owner);
            }
            if (groupId.HasValue)
            {
                var ids = new HashSet<int>(d.Corporates.Where(c => c.GroupId == groupId.Value).Select(c => c.Id));
                list = list.Where(e => ids.Contains(e.CorporateId));
            }
            if (levelId.HasValue) list = list.Where(e => e.Values != null && e.Values.Contains(levelId.Value));
            if (!string.IsNullOrWhiteSpace(q))
            {
                var terms = q.Trim().ToLowerInvariant().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                list = list.Where(e =>
                {
                    var hay = (e.Name + " " + e.Code + " " + e.Email + " " + e.Id).ToLowerInvariant();
                    return terms.All(hay.Contains);
                });
            }
            if (directPolicyId.HasValue)
                list = list.Where(e => resolver.Direct(Scopes.Employee, e.Id) == directPolicyId.Value);
            if (!string.IsNullOrEmpty(source))
                list = list.Where(e => resolver.ForEmployee(e).Source == source);
            return list;
        }

        [HttpGet]
        public ActionResult Employees(int? corporateId, int? groupId, int? departmentId, int? levelId, string q, string source,
            int? directPolicyId, int page = 1, int pageSize = 25)
        {
            pageSize = Math.Max(1, Math.Min(pageSize, 200));
            return Ok(DataStore.ReadOut(d =>
            {
                var resolver = new PolicyResolver(d);
                var org = new OrgIndex(d);
                var corps = org.Corporates;
                var all = FilterEmployees(d, resolver, corporateId, groupId, departmentId, levelId, q, source, directPolicyId)
                    .OrderBy(e => e.Name).ThenBy(e => e.Id).ToList();
                var pages = Math.Max(1, (int)Math.Ceiling(all.Count / (double)pageSize));
                page = Math.Max(1, Math.Min(page, pages));
                return new
                {
                    total = all.Count,
                    page,
                    pageSize,
                    pages,
                    items = all.Skip((page - 1) * pageSize).Take(pageSize).Select(e =>
                    {
                        var corp = corps[e.CorporateId];
                        var eff = resolver.ForEmployee(e);
                        return new
                        {
                            e.Id, e.Name, e.Code, e.Email, e.Designation, e.LevelId, e.DepartmentId, e.CorporateId, e.Values,
                            levelName = org.EmployeeBand(e),
                            departmentName = org.EmployeeDepartment(e),
                            corporateName = corp.Name,
                            directPolicyId = resolver.Direct(Scopes.Employee, e.Id),
                            inheritedPolicyId = resolver.Inherited(e).PolicyId,
                            effectivePolicyId = eff.PolicyId,
                            source = eff.Source
                        };
                    })
                };
            }));
        }

        // ------------------------------------------------------------------ directory (CBT service, paged)
        // Groups, corporates, hierarchies and employees read through the CBT service one page at a time
        // (Models/OrgDirectory.cs). Next page: pass back the "next" object of the previous answer.

        static List<int> IdList(string csv)
        {
            return (csv ?? "").Split(',').Select(x => { int v; return int.TryParse(x.Trim(), out v) ? v : 0; }).Where(v => v > 0).Distinct().Take(20).ToList();
        }

        ActionResult Directory(Func<object> read)
        {
            try { return JsonText(read()); }
            catch (ServiceException ex) { return Fail(ex.Status >= 500 ? "The directory could not be read: " + ex.Message : ex.Message, ex.Status); }
        }

        [HttpGet]
        public ActionResult DirGroups(string q, string afterName, int? afterId, int top = 100)
        {
            return Directory(() => OrgDirectory.Groups(q, afterName, afterId, top));
        }

        [HttpGet]
        public ActionResult DirCorporates(int? groupId, string q, string afterName, int? afterId, int top = 100)
        {
            return Directory(() => OrgDirectory.Corporates(groupId, q, afterName, afterId, top));
        }

        [HttpGet]
        public ActionResult DirHierarchy(int corporateId, string values, bool counts = true)
        {
            return Directory(() => new { hierarchies = OrgDirectory.Hierarchy(corporateId, IdList(values), counts) });
        }

        [HttpGet]
        public ActionResult DirEmployees(int? corporateId, int? groupId, string values, string q, string afterName, int? afterId, int top = 50, bool total = false, string ids = null)
        {
            return Directory(() => OrgDirectory.Employees(corporateId, groupId, IdList(values), q, afterName, afterId, top, total, IdList(ids)));
        }

        /// <summary>
        /// Rights of a hierarchy (department), level or employee: own overrides, plus the value and source each
        /// right inherits. Chain: Employee › Level › Hierarchy › Corporate › Group. Only rights the sheet marks
        /// "Corporate / Level / Employee" (AllowsExceptions) can be set below the corporate.
        /// </summary>
        static object LowerScopeRights(DataRoot d, string scope, int id)
        {
            var org = new OrgIndex(d);
            Corporate corp; Department dept = null; Level level = null; Employee emp = null; HierarchyCombo combo = null;
            if (scope == Scopes.Employee)
            {
                emp = d.Employees.FirstOrDefault(e => e.Id == id);
                if (emp == null) return new ApiError("Employee not found.", 404);
                if (!org.Corporates.TryGetValue(emp.CorporateId, out corp)) return new ApiError("The employee's corporate no longer exists.", 404);
            }
            else if (scope == Scopes.Combo)
            {
                if (!org.Combos.TryGetValue(id, out combo) || !org.Corporates.TryGetValue(combo.CorporateId, out corp))
                    return new ApiError("That hierarchy combination no longer exists. Reload the page and try again.", 404);
            }
            else if (scope == Scopes.Level)
            {
                OrgIndex.LevelInfo li;
                if (!org.Levels.TryGetValue(id, out li)) return new ApiError("Level not found.", 404);
                corp = li.Corporate; dept = li.Department; level = li.Level;
            }
            else
            {
                OrgIndex.DeptInfo di;
                if (!org.Departments.TryGetValue(id, out di)) return new ApiError("Hierarchy not found.", 404);
                corp = di.Corporate; dept = di.Department;
            }

            var ownKey = RightStore.Prefix(scope) + id;
            var chain = ChainAbove(d, scope, id) ?? new List<string>();
            var values = new Dictionary<string, bool>();
            var inherited = new Dictionary<string, bool>();
            var from = new Dictionary<string, string>();
            // For a value inherited from a hierarchy combination: which one ("Department: Sales · Job band: L3").
            var fromLabel = new Dictionary<string, string>();
            foreach (var r in Catalog.Rights)
            {
                var own = Stored(d, ownKey, r.Key);
                if (own.HasValue && r.AllowsExceptions) values[r.Key] = own.Value;

                // What this scope would get from above: the nearest combination / level / hierarchy that sets it.
                bool? v = null; string src = null;
                if (r.AllowsExceptions)
                    foreach (var k in chain)
                    {
                        if (k.StartsWith("C:") || k.StartsWith("G:")) break;
                        v = Stored(d, k, r.Key);
                        if (!v.HasValue) continue;
                        src = k.StartsWith("X:") ? Scopes.Combo : k.StartsWith("L:") ? "Level" : "Department";
                        int cid;
                        if (src == Scopes.Combo && int.TryParse(k.Substring(2), out cid) && org.Combos.ContainsKey(cid)) fromLabel[r.Key] = org.ComboLabel(org.Combos[cid]);
                        break;
                    }
                if (!v.HasValue)
                {
                    var c = Stored(d, "C:" + corp.Id, r.Key);
                    if (c.HasValue) { v = c; src = "Corporate"; }
                    else { v = GroupRight(d, corp.GroupId, r); src = "Group"; }
                }
                inherited[r.Key] = v.Value;
                from[r.Key] = src;
            }

            return new
            {
                values,
                inherited,
                inheritedFrom = from,
                inheritedFromLabel = fromLabel,
                corporateOverrides = 0,
                exceptions = new Dictionary<string, int>(),
                rightSettings = SettingsPayload(d, scope, id),
                context = new
                {
                    corporateId = corp.Id, corporateName = corp.Name, groupId = corp.GroupId,
                    departmentId = dept != null ? dept.Id : (int?)null, departmentName = dept != null ? dept.Name : null,
                    levelId = level != null ? level.Id : (int?)null, levelName = level != null ? level.Name : null,
                    comboId = combo != null ? combo.Id : (int?)null,
                    comboLabel = combo != null ? org.ComboLabel(combo) : null,
                    values = combo != null ? combo.Values : emp != null ? emp.Values : null,
                    employee = emp == null ? null : (object)new
                    {
                        emp.Id, emp.Name, emp.Code, emp.Designation,
                        departmentName = org.EmployeeDepartment(emp), levelName = org.EmployeeBand(emp)
                    }
                }
            };
        }

        [HttpGet]
        public ActionResult Rights(string scope, int? id)
        {
            if (!id.HasValue || !Scopes.IsRightsScope(scope))
                return Fail("Rights are read for a group, corporate, hierarchy, level or employee.");
            if (scope == Scopes.Department || scope == Scopes.Level || scope == Scopes.Employee || scope == Scopes.Combo)
                return Ok(DataStore.ReadOut(d => LowerScopeRights(d, scope, id.Value)));

            return Ok(DataStore.ReadOut(d =>
            {
                Func<int, Dictionary<string, bool>> groupValues = gid => Catalog.Rights.ToDictionary(r => r.Key, r => GroupRight(d, gid, r));

                if (scope == Scopes.Group)
                {
                    if (!d.Groups.Any(g => g.Id == id.Value)) return new ApiError("Group not found.", 404);
                    var corpIds = d.Corporates.Where(c => c.GroupId == id.Value).Select(c => "C:" + c.Id).ToList();
                    return new
                    {
                        values = groupValues(id.Value),
                        inherited = (object)null,
                        corporateOverrides = corpIds.Sum(k => d.Rights.ContainsKey(k) ? d.Rights[k].Count : 0),
                        exceptions = new Dictionary<string, int>(),
                        rightSettings = SettingsPayload(d, scope, id.Value)
                    };
                }

                var corp = d.Corporates.FirstOrDefault(c => c.Id == id.Value);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                Dictionary<string, bool> own;
                d.Rights.TryGetValue("C:" + corp.Id, out own);

                // Number of department / level / employee exceptions per right in this corporate.
                var exceptions = new Dictionary<string, int>();
                var scopeKeys = corp.Departments.Select(x => "D:" + x.Id)
                    .Concat(corp.AllLevels.Select(l => "L:" + l.Id))
                    .Concat(d.Combos.Where(x => x.CorporateId == corp.Id).Select(x => "X:" + x.Id))
                    .Concat(d.Employees.Where(e => e.CorporateId == corp.Id).Select(e => "E:" + e.Id));
                foreach (var k in scopeKeys)
                {
                    Dictionary<string, bool> bag;
                    if (!d.Rights.TryGetValue(k, out bag)) continue;
                    foreach (var rk in bag.Keys)
                        exceptions[rk] = (exceptions.ContainsKey(rk) ? exceptions[rk] : 0) + 1;
                }

                return new
                {
                    values = own ?? new Dictionary<string, bool>(),
                    inherited = groupValues(corp.GroupId),
                    corporateOverrides = 0,
                    exceptions,
                    rightSettings = SettingsPayload(d, scope, id.Value)
                };
            }));
        }

        /// <summary>Level and employee exceptions of one right inside a corporate.</summary>
        [HttpGet]
        public ActionResult RightExceptions(int? corporateId, string key)
        {
            var def = Catalog.Rights.FirstOrDefault(r => r.Key == key);
            if (def == null) return Fail("Unknown right.", 404);
            if (!def.AllowsExceptions) return Fail("“" + def.Name + "” is configured at corporate level only.");

            return Ok(DataStore.ReadOut(d =>
            {
                var corp = d.Corporates.FirstOrDefault(c => c.Id == corporateId);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                var org = new OrgIndex(d);
                var emps = d.Employees.Where(e => e.CorporateId == corp.Id).ToList();
                return new
                {
                    corporateValue = CorporateRight(d, corp, def),
                    departments = corp.Departments.Select(x => new
                    {
                        x.Id, x.Name, x.Code,
                        employeeCount = emps.Count,
                        value = Stored(d, "D:" + x.Id, key),
                        levels = x.Levels.OrderBy(l => l.Rank).Select(l => new
                        {
                            l.Id, l.Name, l.Rank,
                            employeeCount = emps.Count(e => e.Values != null && e.Values.Contains(l.Id)),
                            value = Stored(d, "L:" + l.Id, key)
                        })
                    }),
                    // Hierarchy combinations that set this right, with the employees each one covers.
                    combos = d.Combos.Where(x => x.CorporateId == corp.Id)
                        .Select(x => new { x, value = Stored(d, "X:" + x.Id, key) })
                        .Where(x => x.value.HasValue)
                        .OrderBy(x => x.x.Values.Count).ThenBy(x => org.ComboLabel(x.x))
                        .Select(x => new
                        {
                            x.x.Id, x.x.Values, label = org.ComboLabel(x.x), x.value,
                            employeeCount = emps.Count(e => e.Values != null && x.x.Values.All(e.Values.Contains))
                        }),
                    employees = emps
                        .Select(e => new { e, value = Stored(d, "E:" + e.Id, key) })
                        .Where(x => x.value.HasValue)
                        .OrderBy(x => x.e.Name)
                        .Select(x => new
                        {
                            x.e.Id, x.e.Name, x.e.Code, x.e.LevelId, x.e.DepartmentId, x.e.Values,
                            levelName = org.EmployeeBand(x.e),
                            departmentName = org.EmployeeDepartment(x.e),
                            x.value
                        })
                };
            }));
        }

        // ------------------------------------------------------------------ approvers

        static object Person(OrgIndex org, Employee e)
        {
            Corporate corp;
            org.Corporates.TryGetValue(e.CorporateId, out corp);
            return new
            {
                e.Id, e.Name, e.Code, e.Designation, e.CorporateId, e.DepartmentId, e.LevelId, e.Values,
                corporateName = corp != null ? corp.Name : "",
                departmentName = org.EmployeeDepartment(e),
                levelName = org.EmployeeBand(e)
            };
        }

        /// <summary>The policies mapped to a corporate, and where: on the corporate (else its group), a hierarchy or an employee of it.</summary>
        static Dictionary<int, List<string>> MappedPolicies(DataRoot d, Corporate corp)
        {
            var depts = new HashSet<int>(corp.Departments.Select(x => x.Id));
            var levels = new HashSet<int>(corp.AllLevels.Select(l => l.Id));
            var combos = new HashSet<int>(d.Combos.Where(x => x.CorporateId == corp.Id).Select(x => x.Id));
            var emps = new HashSet<int>(d.Employees.Where(e => e.CorporateId == corp.Id).Select(e => e.Id));
            var own = d.Assignments.Any(a => a.Scope == Scopes.Corporate && a.TargetId == corp.Id);
            Func<Assignment, string> at = a =>
                a.Scope == Scopes.Corporate ? (a.TargetId == corp.Id ? "Corporate" : null)
                : a.Scope == Scopes.Group ? (!own && a.TargetId == corp.GroupId ? "Group" : null)
                : a.Scope == Scopes.Department ? (depts.Contains(a.TargetId) ? "Hierarchy" : null)
                : a.Scope == Scopes.Level ? (levels.Contains(a.TargetId) ? "Hierarchy" : null)
                : a.Scope == Scopes.Combo ? (combos.Contains(a.TargetId) ? "Hierarchy" : null)
                : a.Scope == Scopes.Employee && emps.Contains(a.TargetId) ? "Employee" : null;
            return d.Assignments.Select(a => new { a.PolicyId, At = at(a) }).Where(x => x.At != null).GroupBy(x => x.PolicyId)
                .ToDictionary(g => g.Key, g => g.Select(x => x.At).Distinct().ToList());
        }

        /// <summary>True when the corporate's Approval Type is on and is "Policy based Approval": its approvers are mapped per policy.</summary>
        static bool PolicyBasedApprover(DataRoot d, Corporate corp)
        {
            var r = Catalog.Rights.First(x => x.Key == "corpApprovalType");
            object type;
            return CorporateRight(d, corp, r) && InheritedSettings(d, new List<string> { "C:" + corp.Id, "G:" + corp.GroupId }, r).TryGetValue("type", out type)
                && type as string == Catalog.PolicyApprovalType;
        }

        /// <summary>Whether the corporate's Approval Type is by policy, and every policy (as in the policy lists of the Policies screen), with where each is mapped in it.</summary>
        static object PolicyApproverInfo(DataRoot d, Corporate corp)
        {
            var mapped = MappedPolicies(d, corp);
            var used = d.Approvers.Where(a => a.Scope == Scopes.Corporate && a.TargetId == corp.Id && a.PolicySets != null).SelectMany(a => a.PolicySets).SelectMany(p => p.PolicyIds).ToList();
            return new
            {
                on = PolicyBasedApprover(d, corp),
                policies = d.Policies.Select(p => p.Id).Union(used).Select(id => new { id, policy = d.Policies.FirstOrDefault(p => p.Id == id) })
                    .Where(x => x.policy != null || used.Contains(x.id))
                    .Select(x => new { x.id, name = x.policy != null ? x.policy.Name : "Policy " + x.id + " (deleted)", mappedAt = mapped.ContainsKey(x.id) ? mapped[x.id] : new List<string>(),
                        // the policy's own rights that ask for approval (set on the Policies page)
                        approvalRights = x.policy == null ? new List<string>() : x.policy.Rules.Where(r => r.Action == "Exceptional Approval")
                            .Select(r => (Catalog.Rules.Where(c => c.Key == r.Key).Select(c => c.Name).FirstOrDefault() ?? r.Key) + (string.IsNullOrEmpty(r.Product) || r.Product == "All" ? "" : " (" + r.Product + ")")).Distinct().ToList() })
                    .OrderBy(x => x.name, StringComparer.OrdinalIgnoreCase).ToList()
            };
        }

        /// <summary>Every department, level and employee approver set-up of one corporate, plus the people they name.</summary>
        [HttpGet]
        public ActionResult Approvers(int? corporateId)
        {
            // The corporate's "Act as Cost Center" hierarchy (Hierarchy Creation): approvers are mapped on that hierarchy only.
            HashSet<int> ccLevels = null;
            string ccError = null;
            if (corporateId.HasValue)
                try
                {
                    var sc = HierarchyStore.Scope("Corporate", corporateId, null);
                    var masters = new HashSet<string>(sc.AllRows.Where(l => l.CostCenter).Select(l => l.MasterId), StringComparer.OrdinalIgnoreCase);
                    ccLevels = new HashSet<int>(sc.AllRows.Where(l => masters.Contains(l.MasterId)).Select(l => l.Rcode));
                }
                catch (ServiceException ex) when (ex.Status != 401 && ex.Status != 403) { ccError = "The cost center hierarchy could not be read: " + ex.Message; }
            return Ok(DataStore.ReadOut(d =>
            {
                var corp = d.Corporates.FirstOrDefault(c => c.Id == corporateId);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                var ccDepts = ccLevels == null ? new List<Department>() : corp.Departments.Where(x => x.Levels.Any(l => ccLevels.Contains(l.Id))).ToList();
                var ccDept = ccDepts.FirstOrDefault();
                var org = new OrgIndex(d);
                var deptIds = new HashSet<int>(corp.Departments.Select(x => x.Id));
                var levelIds = new HashSet<int>(corp.AllLevels.Select(l => l.Id));
                var emps = d.Employees.Where(e => e.CorporateId == corp.Id).ToDictionary(e => e.Id);
                var combos = d.Combos.Where(x => x.CorporateId == corp.Id).ToList();
                var comboIds = new HashSet<int>(combos.Select(x => x.Id));
                var setups = d.Approvers.Where(a =>
                    (a.Scope == Scopes.Corporate && a.TargetId == corp.Id) ||
                    (a.Scope == Scopes.Department && deptIds.Contains(a.TargetId)) ||
                    (a.Scope == Scopes.Level && levelIds.Contains(a.TargetId)) ||
                    (a.Scope == Scopes.Combo && comboIds.Contains(a.TargetId)) ||
                    (a.Scope == Scopes.Employee && emps.ContainsKey(a.TargetId))).ToList();

                var personIds = new HashSet<int>(setups.SelectMany(ApproverRules.People));
                var byId = d.Employees.Where(e => personIds.Contains(e.Id)).ToList();
                return new
                {
                    // null departmentId: no hierarchy of this corporate acts as cost center (or it could not be read: error)
                    costCenter = new { departmentId = ccDept == null ? (int?)null : ccDept.Id, name = ccDept == null ? null : ccDept.Name, error = ccError, hierarchies = ccDepts.Select(x => new { id = x.Id, name = x.Name }).ToList() },
                    departments = corp.Departments.Select(x => new
                    {
                        x.Id, x.Name, x.Code,
                        employeeCount = emps.Count,
                        levels = x.Levels.OrderBy(l => l.Rank).Select(l => new
                        {
                            l.Id, l.Name, l.Rank,
                            employeeCount = emps.Values.Count(e => e.Values != null && e.Values.Contains(l.Id))
                        })
                    }),
                    setups,
                    policyApprover = PolicyApproverInfo(d, corp),
                    policyApprovals = d.PolicyApprovals.Where(x => x.CorporateId == corp.Id).ToList(),
                    // Hierarchy combinations of this corporate (Location: Chennai · Job band: L3…), with who they cover.
                    combos = combos.Select(x => new
                    {
                        x.Id, x.Values, label = org.ComboLabel(x), rank = org.ComboRank(x),
                        employeeCount = emps.Values.Count(e => e.Values != null && x.Values.All(e.Values.Contains))
                    }),
                    employees = setups.Where(a => a.Scope == Scopes.Employee).Select(a => a.TargetId).Distinct()
                        .Select(id => Person(org, emps[id])),
                    people = byId.Select(e => Person(org, e))
                };
            }));
        }

        public class SaveApproverRequest
        {
            public string Scope { get; set; }
            public List<int> TargetIds { get; set; }
            public string Product { get; set; }
            public ApproverSetup Setup { get; set; }
        }

        static string ApproverTargetName(DataRoot d, string scope, List<int> ids)
        {
            if (ids.Count > 1) return Plural(ids.Count, scope.ToLowerInvariant());
            var id = ids[0];
            if (scope == Scopes.Level || scope == Scopes.Department || scope == Scopes.Combo) return new OrgIndex(d).Path(scope, id);
            if (scope == Scopes.Corporate) return d.Corporates.Where(c => c.Id == id).Select(c => c.Name).FirstOrDefault();
            return d.Employees.Where(e => e.Id == id).Select(e => e.Name + " (" + e.Code + ")").FirstOrDefault();
        }

        /// <summary>Creates or replaces the approver set-up of one or more levels / employees for one product.</summary>
        [HttpPost]
        public ActionResult SaveApprover()
        {
            var req = Body<SaveApproverRequest>();
            if (req == null || !ApproverRules.IsScope(req.Scope)) return Fail("Approvers are set for a hierarchy or an employee.");
            if (req.TargetIds == null || req.TargetIds.Count == 0) return Fail("Choose a hierarchy or an employee.");
            // Products are chosen inside the approver details ("Product wise"), so a set-up is always for all products.
            const string product = "All";
            var s = req.Setup;
            if (s == null) return Fail("Approver settings are missing.");
            var byPolicy = s.PolicySets != null && s.PolicySets.Count > 0;
            if (byPolicy && req.Scope != Scopes.Corporate) return Fail("Approvers by policy are set for a corporate.");
            if (!byPolicy && (s.Groups == null || s.Groups.Count == 0)) return Fail("Add at least one approver.");
            var error = byPolicy ? null : ApproverRules.Normalize(s);
            if (error != null) return Fail(error);
            var ids = req.TargetIds.Distinct().ToList();

            return Ok(DataStore.WriteOut(d =>
            {
                var missing = MissingTargets(d, req.Scope, ids);
                if (missing != null) return missing;
                if (byPolicy)
                {
                    var wrong = ApproverRules.NormalizePolicySets(s, id => d.Policies.Where(p => p.Id == id).Select(p => p.Name).FirstOrDefault() ?? "Policy " + id);
                    if (wrong != null) return new ApiError(wrong);
                    foreach (var corp in d.Corporates.Where(c => ids.Contains(c.Id)))
                    {
                        if (!PolicyBasedApprover(d, corp)) return new ApiError("The Approval Type of " + corp.Name + " is not “" + Catalog.PolicyApprovalType + "”. Choose it in General Rights › Approver Option first.");
                        var allowed = new HashSet<int>(d.Policies.Select(p => p.Id).Concat(d.Approvers.Where(a => a.Scope == Scopes.Corporate && a.TargetId == corp.Id && a.PolicySets != null)
                            .SelectMany(a => a.PolicySets).SelectMany(p => p.PolicyIds)));
                        if (s.PolicySets.Any(p => p.PolicyIds.Any(id => !allowed.Contains(id))))
                            return new ApiError("A chosen policy no longer exists. Close this window and open it again.", 409);
                    }
                }
                var people = ApproverRules.People(s).Distinct().ToList();
                var unknown = people.Where(id => !d.Employees.Any(e => e.Id == id)).ToList();
                if (unknown.Count > 0) return new ApiError("An approver no longer exists (id " + unknown[0] + "). Remove them and try again.", 404);
                // T_M_APPROVER_DETAILS keeps approvers by e-mail address (at most 50 characters).
                var mailProblem = SqlSource.ApproverMailProblem(d, s);
                if (mailProblem != null) return new ApiError(mailProblem);
                if (req.Scope == Scopes.Employee)
                {
                    var self = ids.FirstOrDefault(people.Contains);
                    if (self != 0)
                        return new ApiError(d.Employees.First(e => e.Id == self).Name + " can't approve their own trips.");
                }

                foreach (var id in ids)
                {
                    // No policy sets sent (Approval Type is not by policy): the ones stored are kept for when it is again.
                    var kept = s.PolicySets != null ? null : d.Approvers.Where(a => a.Scope == req.Scope && a.TargetId == id && a.PolicySets != null).Select(a => a.PolicySets).FirstOrDefault();
                    d.Approvers.RemoveAll(a => a.Scope == req.Scope && a.TargetId == id);
                    var stored = ApproverRules.CopySettings(s, req.Scope, id, product);
                    if (kept != null) stored.PolicySets = kept;
                    d.Approvers.Add(stored);
                }
                DataStore.Log(d, "approver", "Set approvers (" + (s.ProductWise ? s.Groups.Count + " product group" + (s.Groups.Count == 1 ? "" : "s") : "all products") +
                    ") for " + ApproverTargetName(d, req.Scope, ids));
                return new { ok = true, count = ids.Count };
            }));
        }

        public class DeleteApproverRequest
        {
            public string Scope { get; set; }
            public List<int> TargetIds { get; set; }
            public string Product { get; set; }
        }

        /// <summary>Removes the set-up of one product, so those levels / employees inherit again.</summary>
        [HttpPost]
        public ActionResult DeleteApprover()
        {
            var req = Body<DeleteApproverRequest>();
            if (req == null || !ApproverRules.IsScope(req.Scope) || req.TargetIds == null || req.TargetIds.Count == 0)
                return Fail("Choose at least one level or employee.");
            var product = string.IsNullOrEmpty(req.Product) ? "All" : req.Product;
            if (!ApproverRules.IsProduct(product)) return Fail("Unknown product.");
            var ids = new HashSet<int>(req.TargetIds);

            return Ok(DataStore.WriteOut(d =>
            {
                var removed = d.Approvers.RemoveAll(a => a.Scope == req.Scope && ids.Contains(a.TargetId) && a.Product == product);
                if (removed == 0) return new ApiError("There was nothing to remove. Reload the page and try again.", 409);
                DataStore.Log(d, "approver", "Removed approvers" + (product == "All" ? "" : " (" + product + ")") + " for " +
                    (ApproverTargetName(d, req.Scope, ids.ToList()) ?? Plural(removed, req.Scope.ToLowerInvariant())));
                return new { ok = true, count = removed };
            }));
        }

        // ------------------------------------------------------------------ write

        public class AssignRequest
        {
            public string Scope { get; set; }
            public List<int> TargetIds { get; set; }
            public int? PolicyId { get; set; }
        }

        [HttpPost]
        public ActionResult Assign()
        {
            var req = Body<AssignRequest>();
            if (req == null || !Scopes.IsPolicyScope(req.Scope) || req.TargetIds == null || req.TargetIds.Count == 0)
                return Fail("Choose at least one target to assign.");

            return Ok(DataStore.WriteOut(d =>
            {
                Policy policy = null;
                if (req.PolicyId.HasValue)
                {
                    policy = d.Policies.FirstOrDefault(p => p.Id == req.PolicyId.Value);
                    if (policy == null) return new ApiError("Policy not found. It may have been deleted.", 404);
                }
                var targets = new HashSet<int>(req.TargetIds);
                var missing = MissingTargets(d, req.Scope, targets);
                if (missing != null) return missing;
                if (policy != null && req.Scope == Scopes.Group)
                {
                    // A policy applies to one group only.
                    if (targets.Count > 1) return new ApiError("A policy can apply to one group only. Choose a single group.");
                    var other = d.Assignments.FirstOrDefault(a => a.Scope == Scopes.Group && a.PolicyId == policy.Id && !targets.Contains(a.TargetId));
                    if (other != null)
                        return new ApiError("“" + policy.Name + "” already applies to " + d.Groups.Where(g => g.Id == other.TargetId).Select(g => g.Name).FirstOrDefault() +
                            ". A policy can apply to one group only — remove it there first, or choose another policy.", 409);
                }

                d.Assignments.RemoveAll(a => a.Scope == req.Scope && targets.Contains(a.TargetId));
                if (policy != null)
                    foreach (var t in targets)
                        d.Assignments.Add(new Assignment { Scope = req.Scope, TargetId = t, PolicyId = policy.Id });

                string what;
                if (targets.Count == 1)
                {
                    var t = targets.First();
                    switch (req.Scope)
                    {
                        case Scopes.Group: what = d.Groups.Where(g => g.Id == t).Select(g => g.Name).FirstOrDefault(); break;
                        case Scopes.Corporate: what = d.Corporates.Where(c => c.Id == t).Select(c => c.Name).FirstOrDefault(); break;
                        case Scopes.Department:
                        case Scopes.Level:
                        case Scopes.Combo:
                            what = new OrgIndex(d).Path(req.Scope, t); break;
                        default: what = d.Employees.Where(e => e.Id == t).Select(e => e.Name).FirstOrDefault(); break;
                    }
                }
                else what = Plural(targets.Count, req.Scope.ToLowerInvariant());

                DataStore.Log(d, "assign", policy != null
                    ? "Assigned “" + policy.Name + "” to " + what
                    : "Cleared the policy override on " + what);
                return new { ok = true, count = targets.Count };
            }));
        }

        public class FilterAssignRequest
        {
            public int? CorporateId { get; set; }
            public int? DepartmentId { get; set; }
            public int? LevelId { get; set; }
            public string Q { get; set; }
            public string Source { get; set; }
            public int? PolicyId { get; set; }
        }

        /// <summary>Bulk-assigns every employee that matches the current table filter (across all pages).</summary>
        [HttpPost]
        public ActionResult AssignEmployeesByFilter()
        {
            var req = Body<FilterAssignRequest>();
            if (req == null || !req.CorporateId.HasValue) return Fail("A corporate is required.");
            return Ok(DataStore.WriteOut(d =>
            {
                var corp = d.Corporates.FirstOrDefault(c => c.Id == req.CorporateId.Value);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                Policy policy = null;
                if (req.PolicyId.HasValue)
                {
                    policy = d.Policies.FirstOrDefault(p => p.Id == req.PolicyId.Value);
                    if (policy == null) return new ApiError("Policy not found. It may have been deleted.", 404);
                }
                var resolver = new PolicyResolver(d);
                var ids = new HashSet<int>(FilterEmployees(d, resolver, corp.Id, null, req.DepartmentId, req.LevelId, req.Q, req.Source, null).Select(e => e.Id));
                if (ids.Count == 0) return new ApiError("No employees match the current filter any more.", 409);
                d.Assignments.RemoveAll(a => a.Scope == Scopes.Employee && ids.Contains(a.TargetId));
                if (policy != null)
                    foreach (var id in ids)
                        d.Assignments.Add(new Assignment { Scope = Scopes.Employee, TargetId = id, PolicyId = policy.Id });
                DataStore.Log(d, "assign", policy != null
                    ? "Assigned “" + policy.Name + "” to " + Plural(ids.Count, "employee") + " in " + corp.Name
                    : "Cleared employee overrides for " + Plural(ids.Count, "employee") + " in " + corp.Name);
                return new { ok = true, count = ids.Count };
            }));
        }

        public class SavePolicyRequest
        {
            public Policy Policy { get; set; }
            /// <summary>Optional. When present, replaces the complete set of targets of this policy, per scope.</summary>
            public Dictionary<string, List<int>> Assignments { get; set; }
        }

        static readonly string[] Palette = { "#5b4ff5", "#0ea5a4", "#f59e0b", "#ec4899", "#3b82f6", "#10b981", "#8b5cf6", "#ef4444" };
        static readonly Regex HexColor = new Regex("^#[0-9a-fA-F]{6}$");

        [HttpPost]
        public ActionResult SavePolicy()
        {
            var req = Body<SavePolicyRequest>();
            var p = req != null ? req.Policy : null;
            if (p == null) return Fail("Policy is missing.");
            p.Name = (p.Name ?? "").Trim();
            if (p.Name.Length == 0) return Fail("Give the policy a name.");
            if (p.Name.Length > 80) return Fail("Policy name must be 80 characters or fewer.");
            p.Description = (p.Description ?? "").Trim();
            if (p.Description.Length > 500) return Fail("Description must be 500 characters or fewer.");
            p.Status = p.Status == "Draft" ? "Draft" : "Active";
            if (p.Color != null && !HexColor.IsMatch(p.Color)) p.Color = null;
            p.Products = (p.Products ?? new List<string>()).Where(Catalog.Products.Contains).Distinct().ToList();

            var ruleDefs = Catalog.Rules.ToDictionary(r => r.Key);
            foreach (var r in (p.Rules ?? new List<PolicyRule>()).Where(r => r != null))
                if (string.IsNullOrEmpty(r.Product) || !Catalog.Products.Contains(r.Product)) r.Product = "All";
            p.Rules = (p.Rules ?? new List<PolicyRule>())
                .Where(r => r != null && r.Key != null && ruleDefs.ContainsKey(r.Key))
                // A product-specific entry must be for a product the rule supports and the policy covers.
                .Where(r => r.Product == "All" ||
                    ((ruleDefs[r.Key].Products.Contains("All") || ruleDefs[r.Key].Products.Contains(r.Product)) &&
                     (p.Products.Count == 0 || p.Products.Contains(r.Product))))
                .GroupBy(r => r.Key + "@" + r.Product).Select(g => g.First()).ToList();
            foreach (var r in p.Rules)
            {
                var def = ruleDefs[r.Key];
                if (!def.HasAction) r.Action = null;
                else if (r.Action == null || !Catalog.Actions.Contains(r.Action))
                    return Fail(def.Name + ": choose what happens when the rule is breached.");
                var error = RuleValidator.Validate(def, r);
                if (error != null) return Fail(error);
            }

            if (req.Assignments != null && req.Assignments.Keys.Any(k => !Scopes.IsPolicyScope(k)))
                return Fail("Unknown assignment scope.");
            List<int> groupIds;
            if (req.Assignments != null && req.Assignments.TryGetValue(Scopes.Group, out groupIds) && groupIds != null && groupIds.Distinct().Count() > 1)
                return Fail("A policy can apply to one group only. Keep a single group ticked.");

            return Ok(DataStore.WriteOut(d =>
            {
                if (d.Policies.Any(x => x.Id != p.Id && string.Equals(x.Name, p.Name, StringComparison.OrdinalIgnoreCase)))
                    return new ApiError("Another policy is already called “" + p.Name + "”.", 409);

                var existing = p.Id > 0 ? d.Policies.FirstOrDefault(x => x.Id == p.Id) : null;
                if (p.Id > 0 && existing == null) return new ApiError("This policy no longer exists. It may have been deleted.", 404);

                if (req.Assignments != null)
                    foreach (var kv in req.Assignments)
                    {
                        var missing = MissingTargets(d, kv.Key, kv.Value ?? new List<int>());
                        if (missing != null) return missing;
                    }

                var now = DateTime.UtcNow.ToString("o");
                bool isNew = existing == null;
                if (isNew)
                {
                    p.Id = d.Policies.Count == 0 ? 1 : d.Policies.Max(x => x.Id) + 1;
                    p.CreatedOn = now;
                    if (string.IsNullOrEmpty(p.Color)) p.Color = Palette[(p.Id - 1) % Palette.Length];
                    p.UpdatedOn = now;
                    d.Policies.Add(p);
                }
                else
                {
                    existing.Name = p.Name;
                    existing.Description = p.Description;
                    existing.Status = p.Status;
                    existing.Products = p.Products;
                    existing.Rules = p.Rules;
                    if (!string.IsNullOrEmpty(p.Color)) existing.Color = p.Color;
                    existing.UpdatedOn = now;
                    p = existing;
                }

                if (req.Assignments != null)
                {
                    foreach (var kv in req.Assignments)
                    {
                        var scope = kv.Key;
                        var wanted = new HashSet<int>(kv.Value ?? new List<int>());
                        // Remove this policy from targets no longer wanted, and replace whatever the wanted targets had.
                        d.Assignments.RemoveAll(a => a.Scope == scope && (a.PolicyId == p.Id || wanted.Contains(a.TargetId)));
                        foreach (var t in wanted)
                            d.Assignments.Add(new Assignment { Scope = scope, TargetId = t, PolicyId = p.Id });
                    }
                }

                var distinctRules = p.Rules.Select(r => r.Key).Distinct().Count();
                DataStore.Log(d, "policy", (isNew ? "Created policy “" : "Updated policy “") + p.Name + "” (" + Plural(distinctRules, "rule") + ")");
                return new { ok = true, id = p.Id };
            }));
        }

        public class IdRequest
        {
            public int? Id { get; set; }
        }

        [HttpPost]
        public ActionResult DeletePolicy()
        {
            var req = Body<IdRequest>();
            if (req == null || !req.Id.HasValue) return Fail("Policy id is missing.");
            return Ok(DataStore.WriteOut(d =>
            {
                var p = d.Policies.FirstOrDefault(x => x.Id == req.Id.Value);
                if (p == null) return new ApiError("Policy not found. It may already have been deleted.", 404);
                var removed = d.Assignments.RemoveAll(a => a.PolicyId == p.Id);
                d.Policies.Remove(p);
                ApproverRules.RemovePolicy(d, p.Id);
                d.PolicyApprovals.RemoveAll(x => x.PolicyId == p.Id);
                DataStore.Log(d, "policy", "Deleted policy “" + p.Name + "” and " + Plural(removed, "assignment"));
                return new { ok = true };
            }));
        }

        // ------------------------------------------------------------------ Master Menu

        /// <summary>Every Master Menu row (inactive ones too) and what the Master Menu screen offers.</summary>
        [HttpGet]
        public ActionResult MasterMenuRows()
        {
            string source;
            var rows = MasterMenu.All(out source, reload: true);
            return Ok(new
            {
                source,
                error = MasterMenu.Error,
                rows,
                rights = MasterMenu.ScreenRightDefs().Select(r => new { r.Key, r.Name, r.Category, r.Product, options = MasterMenu.Options(r).Select(o => o.Key).ToList() }),
                // Policy rules (what a Policies submenu can list); products: the policy tabs the rule can go under.
                rules = Catalog.Rules.Select(r => new
                {
                    r.Key, r.Name, r.Category, product = string.Join(", ", r.Products ?? new List<string>()),
                    products = new[] { "ALL" }.Concat(Catalog.Products).Where(p => MasterMenu.RuleForProduct(r, p)).ToList(),
                    options = MasterMenu.Options(r).Select(o => o.Key).ToList()
                }),
                rightsProducts = MasterMenu.RightsTabs.Select(t => new { value = t[0], label = t[1] }),
                policyProducts = new[] { "ALL" }.Concat(Catalog.Products),
                screens = MasterMenu.Screens,
                trips = MasterMenu.Trips,
                icons = MasterMenu.Icons
            });
        }

        public class SaveMasterMenuRequest
        {
            public List<MenuNode> Rows { get; set; }
        }

        /// <summary>Saves the whole Master Menu tree through the CBT service (api/user/corporate-master-menu/manage). Saved rights are not touched.</summary>
        [HttpPost]
        public ActionResult SaveMasterMenu()
        {
            var req = Body<SaveMasterMenuRequest>();
            if (req == null || req.Rows == null) return Fail("The menu is missing.");
            var problem = MasterMenu.Validate(req.Rows);
            if (problem != null) return Fail(problem);
            Dictionary<string, int> counts;
            try { counts = MasterMenu.Save(req.Rows, "RightsAndPolicies"); }
            catch (ServiceException ex) { return Fail(ex.Status >= 500 ? "The menu could not be saved: " + ex.Message : ex.Message, ex.Status); }
            int ins, upd, del;
            counts.TryGetValue("Inserted", out ins); counts.TryGetValue("Updated", out upd); counts.TryGetValue("Deleted", out del);
            DataStore.WriteOut(d =>
            {
                DataStore.Log(d, "menu", "Master Menu saved: " + Plural(ins, "row") + " added, " + upd + " changed, " + del + " deleted");
                return null;
            });
            return Ok(new { inserted = ins, updated = upd, deleted = del, menu = MasterMenu.ForScreens() });
        }

        public class SaveRightsRequest
        {
            public string Scope { get; set; }
            public int? Id { get; set; }
            public Dictionary<string, bool> Set { get; set; }
            public List<string> Clear { get; set; }
            /// <summary>Settings of rights that have fields (rightKey -> field values). The right must be set at this scope.</summary>
            public Dictionary<string, Dictionary<string, object>> Settings { get; set; }
        }

        [HttpPost]
        public ActionResult SaveRights()
        {
            var req = Body<SaveRightsRequest>();
            if (req == null || !req.Id.HasValue || !Scopes.IsRightsScope(req.Scope))
                return Fail("Rights can be saved for a group, corporate, hierarchy, level or employee.");
            var settingsIn = req.Settings ?? new Dictionary<string, Dictionary<string, object>>();
            var keys = (req.Set ?? new Dictionary<string, bool>()).Keys.Concat(req.Clear ?? new List<string>()).Concat(settingsIn.Keys).ToList();
            var unknown = keys.Where(k => !Catalog.RightKeys.Contains(k)).ToList();
            if (unknown.Count > 0) return Fail("Unknown right: " + string.Join(", ", unknown.Take(3)) + ".");
            if (req.Clear != null && req.Clear.Any(settingsIn.ContainsKey))
                return Fail("A right can't be reset and given settings in the same save.");

            // Check the settings first, so nothing is saved when one is wrong.
            var cleanSettings = new Dictionary<string, Dictionary<string, object>>();
            foreach (var kv in settingsIn)
            {
                var def = Catalog.Rights.First(r => r.Key == kv.Key);
                if (def.Fields == null) return Fail("“" + def.Name + "” has no settings.");
                Dictionary<string, object> clean;
                var error = RuleValidator.ValidateRightSettings(def, kv.Value, out clean);
                if (error != null) return Fail(error);
                cleanSettings[kv.Key] = clean;
            }
            if (req.Clear != null && req.Clear.Count > 0 && req.Scope == Scopes.Group)
                return Fail("Group defaults cannot be cleared; switch them on or off instead.");
            Dictionary<string, object> approval;
            if (req.Scope != Scopes.Corporate && cleanSettings.TryGetValue("corpApprovalType", out approval) && approval["type"] as string == Catalog.PolicyApprovalType)
                return Fail("“" + Catalog.PolicyApprovalType + "” can only be chosen for a corporate.");
            var lower = req.Scope == Scopes.Department || req.Scope == Scopes.Level || req.Scope == Scopes.Employee || req.Scope == Scopes.Combo;
            if (lower)
            {
                var corpOnly = Catalog.Rights.Where(r => keys.Contains(r.Key) && !r.AllowsExceptions).Select(r => r.Name).ToList();
                if (corpOnly.Count > 0) return Fail("“" + corpOnly[0] + "” can only be set at corporate level.");
            }

            return Ok(DataStore.WriteOut(d =>
            {
                string name;
                if (req.Scope == Scopes.Group)
                    name = d.Groups.Where(g => g.Id == req.Id.Value).Select(g => g.Name + " (group defaults)").FirstOrDefault();
                else if (req.Scope == Scopes.Corporate)
                    name = d.Corporates.Where(c => c.Id == req.Id.Value).Select(c => c.Name).FirstOrDefault();
                else if (req.Scope == Scopes.Employee)
                    name = d.Employees.Where(e => e.Id == req.Id.Value).Select(e => e.Name + " (" + e.Code + ")").FirstOrDefault();
                else
                    name = new OrgIndex(d).Path(req.Scope, req.Id.Value);
                if (name == null) return new ApiError((req.Scope == Scopes.Department ? "Hierarchy" : req.Scope == Scopes.Combo ? "Hierarchy combination" : req.Scope) + " not found.", 404);

                var key = RightStore.Prefix(req.Scope) + req.Id.Value;
                var chain = ChainAbove(d, req.Scope, req.Id.Value) ?? new List<string>();
                var defs = Catalog.Rights.ToDictionary(r => r.Key);

                // Settings live with the value: below the group the right must be (or become) set at this scope.
                foreach (var k in cleanSettings.Keys)
                    if (req.Scope != Scopes.Group && !Stored(d, key, k).HasValue && (req.Set == null || !req.Set.ContainsKey(k)))
                        return new ApiError("Switch “" + defs[k].Name + "” on or off here before changing its settings.");
                int changes = 0;
                if (req.Set != null)
                    foreach (var kv in req.Set)
                    {
                        // A right with settings that becomes an override here starts from the settings it inherited.
                        var def = defs[kv.Key];
                        if (def.Fields != null && req.Scope != Scopes.Group && !Stored(d, key, kv.Key).HasValue && !cleanSettings.ContainsKey(kv.Key))
                            RightStore.SetSettings(d, key, kv.Key, new Dictionary<string, object>(InheritedSettings(d, chain, def)));
                        Store(d, key, kv.Key, kv.Value);
                        changes++;
                    }
                if (req.Clear != null)
                    foreach (var k in req.Clear)
                        if (Stored(d, key, k).HasValue) { Store(d, key, k, null); changes++; }
                foreach (var kv in cleanSettings)
                {
                    // Group defaults: settings are written with the right's on / off value, so a right still on its
                    // catalogue default gets that value stored too (otherwise its settings were never written).
                    if (req.Scope == Scopes.Group && !Stored(d, key, kv.Key).HasValue && (req.Set == null || !req.Set.ContainsKey(kv.Key)))
                        Store(d, key, kv.Key, defs[kv.Key].DefaultOn);
                    RightStore.SetSettings(d, key, kv.Key, kv.Value);
                    if (req.Set == null || !req.Set.ContainsKey(kv.Key)) changes++;
                }

                if (changes > 0) DataStore.Log(d, "rights", "Updated " + Plural(changes, "common right") + " for " + name);
                return new { ok = true, changes };
            }));
        }

        public class RightExceptionRequest
        {
            public string Scope { get; set; }
            public int? TargetId { get; set; }
            public string Key { get; set; }
            /// <summary>true / false sets the exception; null removes it (inherit from corporate / level).</summary>
            public bool? Value { get; set; }
        }

        /// <summary>Sets or clears a level / employee exception for a right that allows it.</summary>
        [HttpPost]
        public ActionResult SaveRightException()
        {
            var req = Body<RightExceptionRequest>();
            if (req == null || !req.TargetId.HasValue || (req.Scope != Scopes.Department && req.Scope != Scopes.Level && req.Scope != Scopes.Employee && req.Scope != Scopes.Combo))
                return Fail("Exceptions are set for a hierarchy combination, a level or an employee.");
            var def = Catalog.Rights.FirstOrDefault(r => r.Key == req.Key);
            if (def == null) return Fail("Unknown right.", 404);
            if (!def.AllowsExceptions) return Fail("“" + def.Name + "” is configured at corporate level only.");

            return Ok(DataStore.WriteOut(d =>
            {
                string name, prefix;
                if (req.Scope == Scopes.Department || req.Scope == Scopes.Level || req.Scope == Scopes.Combo)
                {
                    name = new OrgIndex(d).Path(req.Scope, req.TargetId.Value);
                    if (name == null) return new ApiError((req.Scope == Scopes.Combo ? "Hierarchy combination" : req.Scope) + " not found.", 404);
                    prefix = RightStore.Prefix(req.Scope);
                }
                else
                {
                    var e = d.Employees.FirstOrDefault(x => x.Id == req.TargetId.Value);
                    if (e == null) return new ApiError("Employee not found.", 404);
                    name = e.Name + " (" + e.Code + ")";
                    prefix = "E:";
                }

                var scopeKey = prefix + req.TargetId.Value;
                if (req.Value.HasValue && def.Fields != null && !Stored(d, scopeKey, def.Key).HasValue)
                    RightStore.SetSettings(d, scopeKey, def.Key, new Dictionary<string, object>(
                        InheritedSettings(d, ChainAbove(d, req.Scope, req.TargetId.Value) ?? new List<string>(), def)));
                Store(d, scopeKey, def.Key, req.Value);
                DataStore.Log(d, "rights", req.Value.HasValue
                    ? "Set “" + def.Name + "” " + (req.Value.Value ? "ON" : "OFF") + " for " + name
                    : "Removed the “" + def.Name + "” exception for " + name);
                return new { ok = true };
            }));
        }

        public class GroupRequest
        {
            public int? GroupId { get; set; }
        }

        /// <summary>
        /// Clears every corporate override in a group, so all corporates follow the group defaults.
        /// Level and employee exceptions are kept.
        /// </summary>
        [HttpPost]
        public ActionResult ResetCorporateRights()
        {
            var req = Body<GroupRequest>();
            if (req == null || !req.GroupId.HasValue) return Fail("Group id is missing.");
            return Ok(DataStore.WriteOut(d =>
            {
                var g = d.Groups.FirstOrDefault(x => x.Id == req.GroupId.Value);
                if (g == null) return new ApiError("Group not found.", 404);
                int n = 0;
                foreach (var c in d.Corporates.Where(c => c.GroupId == g.Id))
                    if (RightStore.ClearScope(d, "C:" + c.Id)) n++;
                DataStore.Log(d, "rights", "Reset " + Plural(n, "corporate") + " in " + g.Name + " to the group defaults");
                return new { ok = true, count = n };
            }));
        }

        public class ClearMappingRequest
        {
            public string Scope { get; set; }
            public List<int> TargetIds { get; set; }
            public string Key { get; set; }
        }

        /// <summary>
        /// Overview › Rights mapping › Delete: removes one right from every target of a row in a single save,
        /// so they follow the scope above again. All targets are checked first; nothing changes if one is gone.
        /// </summary>
        [HttpPost]
        public ActionResult ClearRightMapping()
        {
            var req = Body<ClearMappingRequest>();
            if (req == null || req.TargetIds == null || req.TargetIds.Count == 0 || !Scopes.IsRightsScope(req.Scope) || req.Scope == Scopes.Group)
                return Fail("A mapping is removed for corporates, hierarchies, levels or employees.");
            var def = Catalog.Rights.FirstOrDefault(r => r.Key == req.Key);
            if (def == null) return Fail("Unknown right.", 404);
            var ids = req.TargetIds.Distinct().ToList();

            return Ok(DataStore.WriteOut(d =>
            {
                HashSet<int> known;
                if (req.Scope == Scopes.Corporate) known = new HashSet<int>(d.Corporates.Select(c => c.Id));
                else if (req.Scope == Scopes.Department) known = new HashSet<int>(d.Corporates.SelectMany(c => c.Departments).Select(x => x.Id));
                else if (req.Scope == Scopes.Level) known = new HashSet<int>(d.Corporates.SelectMany(c => c.AllLevels).Select(l => l.Id));
                else if (req.Scope == Scopes.Combo) known = new HashSet<int>(d.Combos.Select(x => x.Id));
                else known = new HashSet<int>(d.Employees.Select(e => e.Id));
                var missing = ids.Where(id => !known.Contains(id)).ToList();
                if (missing.Count > 0)
                    return new ApiError("Unknown " + req.Scope.ToLowerInvariant() + " id" + (missing.Count == 1 ? " " : "s ") +
                        string.Join(", ", missing.Take(5)) + (missing.Count > 5 ? "…" : "") + ". Reload the page and try again.", 404);

                var prefix = RightStore.Prefix(req.Scope);
                int n = 0;
                foreach (var id in ids)
                    if (Stored(d, prefix + id, def.Key).HasValue) { Store(d, prefix + id, def.Key, null); n++; }
                if (n > 0)
                    DataStore.Log(d, "rights", "Removed “" + def.Name + "” for " + Plural(n, req.Scope == Scopes.Department ? "hierarchy" : req.Scope == Scopes.Combo ? "hierarchy combination" : req.Scope.ToLowerInvariant()));
                return new { ok = true, count = n };
            }));
        }

        public class ComboRequest
        {
            public int? CorporateId { get; set; }
            /// <summary>Level ids chosen in the hierarchy dropdowns; hierarchies left at ALL are not sent.</summary>
            public List<int> Values { get; set; }
            /// <summary>Combinations the caller still uses without having saved anything on them yet (kept, not pruned).</summary>
            public List<int> Keep { get; set; }
        }

        /// <summary>
        /// General Rights › Hierarchy › View: the combination for the chosen dropdown values, created the first time
        /// it is used. Every value must belong to a different hierarchy of the corporate.
        /// </summary>
        [HttpPost]
        public ActionResult Combo()
        {
            var req = Body<ComboRequest>();
            if (req == null || !req.CorporateId.HasValue || req.Values == null || req.Values.Count == 0)
                return Fail("Choose a value in at least one hierarchy.");
            var values = req.Values.Distinct().OrderBy(v => v).ToList();
            // A value the cached hierarchy does not know yet (added in Hierarchy Creation since the last read): read again once.
            var known = DataStore.Read(d =>
            {
                var c = d.Corporates.FirstOrDefault(x => x.Id == req.CorporateId.Value);
                return c == null || values.All(v => c.Departments.Any(h => h.Levels.Any(l => l.Id == v)));
            });
            if (!known) DataStore.Invalidate();
            return Ok(DataStore.WriteOut(d =>
            {
                var corp = d.Corporates.FirstOrDefault(c => c.Id == req.CorporateId.Value);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                var owner = new Dictionary<int, int>();
                foreach (var h in corp.Departments)
                    foreach (var l in h.Levels) owner[l.Id] = h.Id;
                if (values.Any(v => !owner.ContainsKey(v)))
                    return new ApiError("One of the chosen values is not in " + corp.Name + ". Reload the page and try again.", 404);
                if (values.Select(v => owner[v]).Distinct().Count() != values.Count)
                    return new ApiError("Choose one value per hierarchy.");
                var x = d.Combos.FirstOrDefault(c => c.CorporateId == corp.Id && c.Values.SequenceEqual(values));
                if (x == null)
                    d.Combos.Add(x = new HierarchyCombo { Id = d.Combos.Select(c => c.Id).DefaultIfEmpty(0).Max() + 1, CorporateId = corp.Id, Values = values });
                // Choosing values creates combinations as you go; drop this corporate's ones that nothing is set on.
                var keep = x;
                var keepIds = new HashSet<int>(req.Keep ?? new List<int>());
                var unused = d.Combos.Where(c => c.CorporateId == corp.Id && c != keep && !keepIds.Contains(c.Id) &&
                    !d.Assignments.Any(a => a.Scope == Scopes.Combo && a.TargetId == c.Id) &&
                    !d.Rights.ContainsKey("X:" + c.Id) && !(d.RightSettings != null && d.RightSettings.ContainsKey("X:" + c.Id)) &&
                    !d.Approvers.Any(a => a.Scope == Scopes.Combo && a.TargetId == c.Id)).ToList();
                foreach (var c in unused) d.Combos.Remove(c);
                var org = new OrgIndex(d);
                return new
                {
                    x.Id, x.CorporateId, x.Values, label = org.ComboLabel(x), rank = org.ComboRank(x),
                    employeeCount = d.Employees.Count(e => e.CorporateId == corp.Id && e.Values != null && values.All(e.Values.Contains)),
                    removed = unused.Select(c => c.Id).ToList()
                };
            }));
        }

        [HttpPost]
        public ActionResult ResetDemo()
        {
            DataStore.Reset();
            return Ok(new { ok = true });
        }
    }
}
