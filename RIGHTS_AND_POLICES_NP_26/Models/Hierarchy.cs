using System;
using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>Fast look-ups over Group › Corporate › Department › Level.</summary>
    public class OrgIndex
    {
        public class DeptInfo
        {
            public Corporate Corporate { get; set; }
            public Department Department { get; set; }
        }

        public class LevelInfo
        {
            public Corporate Corporate { get; set; }
            public Department Department { get; set; }
            public Level Level { get; set; }
        }

        public readonly Dictionary<int, Corporate> Corporates;
        public readonly Dictionary<int, DeptInfo> Departments = new Dictionary<int, DeptInfo>();
        public readonly Dictionary<int, LevelInfo> Levels = new Dictionary<int, LevelInfo>();
        public readonly Dictionary<int, HierarchyCombo> Combos = new Dictionary<int, HierarchyCombo>();

        public OrgIndex(DataRoot d)
        {
            Corporates = d.Corporates.ToDictionary(c => c.Id);
            foreach (var c in d.Corporates)
                foreach (var dept in c.Departments ?? new List<Department>())
                {
                    Departments[dept.Id] = new DeptInfo { Corporate = c, Department = dept };
                    foreach (var l in dept.Levels ?? new List<Level>())
                        Levels[l.Id] = new LevelInfo { Corporate = c, Department = dept, Level = l };
                }
            foreach (var x in d.Combos ?? new List<HierarchyCombo>()) Combos[x.Id] = x;
        }

        /// <summary>The employee's value in the hierarchy with this code (LOC, DEP, JOB, CC), or null.</summary>
        public LevelInfo ValueOf(Employee e, string hierarchyCode)
        {
            foreach (var v in e.Values ?? new List<int>())
            {
                LevelInfo li;
                if (Levels.TryGetValue(v, out li) && li.Department.Code == hierarchyCode) return li;
            }
            return null;
        }

        /// <summary>Name of the employee's department value (e.g. "Sales"), for lists that show one hierarchy.</summary>
        public string EmployeeDepartment(Employee e)
        {
            var li = ValueOf(e, HierarchyLevels.DepartmentCode);
            return li != null ? li.Level.Name : DepartmentName(e.DepartmentId);
        }

        /// <summary>Name of the employee's job band (e.g. "L3 · Manager").</summary>
        public string EmployeeBand(Employee e)
        {
            var li = ValueOf(e, HierarchyLevels.JobBandCode);
            return li != null ? li.Level.Name : LevelName(e.LevelId);
        }

        /// <summary>"Location: Chennai · Job band: L3 · Manager" — the hierarchies of a combination, in hierarchy order.</summary>
        public string ComboLabel(HierarchyCombo x)
        {
            return string.Join(" · ", x.Values.Select(v => { LevelInfo li; return Levels.TryGetValue(v, out li) ? li : null; })
                .Where(li => li != null)
                .OrderBy(li => li.Corporate.Departments.IndexOf(li.Department))
                .Select(li => li.Department.Name + ": " + li.Level.Name));
        }

        /// <summary>Combinations of the employee's corporate that the employee matches, most specific first.</summary>
        public List<HierarchyCombo> MatchingCombos(Employee e)
        {
            var mine = new HashSet<int>(e.Values ?? new List<int>());
            return Combos.Values.Where(x => x.CorporateId == e.CorporateId && x.Values.Count > 0 && x.Values.All(mine.Contains))
                .OrderByDescending(x => x.Values.Count).ThenByDescending(ComboRank).ThenByDescending(x => x.Id).ToList();
        }

        /// <summary>
        /// Tie-break between equally specific combinations: the one reaching further right in the hierarchy order wins
        /// (Cost center › Job band › Department › Location), like a level of a later hierarchy.
        /// </summary>
        public int ComboRank(HierarchyCombo x)
        {
            return x.Values.Select(v => { LevelInfo li; return Levels.TryGetValue(v, out li) ? li.Corporate.Departments.IndexOf(li.Department) : -1; }).DefaultIfEmpty(-1).Max();
        }

        /// <summary>Combinations broader than this one (a strict subset of its values), most specific first.</summary>
        public List<HierarchyCombo> BroaderCombos(HierarchyCombo combo)
        {
            var mine = new HashSet<int>(combo.Values);
            return Combos.Values.Where(x => x.Id != combo.Id && x.CorporateId == combo.CorporateId && x.Values.Count > 0 &&
                    x.Values.Count < combo.Values.Count && x.Values.All(mine.Contains))
                .OrderByDescending(x => x.Values.Count).ThenByDescending(ComboRank).ThenByDescending(x => x.Id).ToList();
        }

        public string DepartmentName(int id)
        {
            DeptInfo x;
            return Departments.TryGetValue(id, out x) ? x.Department.Name : "";
        }

        public string LevelName(int id)
        {
            LevelInfo x;
            return Levels.TryGetValue(id, out x) ? x.Level.Name : "";
        }

        /// <summary>"Corporate › Department" or "Corporate › Department › Level".</summary>
        public string Path(string scope, int id)
        {
            if (scope == Scopes.Department)
            {
                DeptInfo x;
                return Departments.TryGetValue(id, out x) ? x.Corporate.Name + " › " + x.Department.Name : null;
            }
            if (scope == Scopes.Level)
            {
                LevelInfo x;
                return Levels.TryGetValue(id, out x) ? x.Corporate.Name + " › " + x.Department.Name + " › " + x.Level.Name : null;
            }
            if (scope == Scopes.Combo)
            {
                HierarchyCombo x;
                Corporate c;
                return Combos.TryGetValue(id, out x) && Corporates.TryGetValue(x.CorporateId, out c) ? c.Name + " › " + ComboLabel(x) : null;
            }
            return null;
        }
    }

    /// <summary>
    /// Data version 11: the hierarchies of the RBT Cliq employee screen. Every corporate gets four hierarchies —
    /// Location, Department, Job band and Cost center — whose dropdown values are the levels, and every employee
    /// gets one value in each (<see cref="Employee.Values"/>). The old departments become the values of
    /// "Department" and their levels (L1, L2…) the values of "Job band". What was set on them carries over:
    /// rights on a department / level become hierarchy combinations (Department = Sales, + Job band = L3);
    /// policies and approvers on a department move to its Department value, and those on a level move to its
    /// Job band when every department had the same one there, otherwise to the level's employees.
    /// </summary>
    public static class HierarchyLevels
    {
        public const string LocationCode = "LOC", DepartmentCode = "DEP", JobBandCode = "JOB", CostCenterCode = "CC";

        static readonly string[] Cities = { "Chennai", "Mumbai", "Bengaluru", "Delhi", "Hyderabad", "Pune", "Kolkata", "Kochi", "Ahmedabad", "Coimbatore" };
        static readonly string[] CostNames = { "ADMIN", "OPS", "PROJ", "SUPPORT", "SALES" };

        public static bool IsDone(Corporate c)
        {
            return (c.Departments ?? new List<Department>()).Any(x => x.Code == LocationCode);
        }

        /// <summary>Settings of an approver set-up without its target, to compare two set-ups.</summary>
        static string Same(ApproverSetup s)
        {
            var copy = ApproverRules.CopySettings(s, "", 0, s.Product);
            copy.UpdatedOn = null;
            return DataStore.Serializer().Serialize(copy);
        }

        public static void Run(DataRoot d, bool log)
        {
            if (d.Combos == null) d.Combos = new List<HierarchyCombo>();
            if (d.Approvers == null) d.Approvers = new List<ApproverSetup>();
            var allDepts = d.Corporates.SelectMany(c => c.Departments ?? new List<Department>()).ToList();
            int deptId = allDepts.Select(x => x.Id).DefaultIfEmpty(0).Max();
            int levelId = allDepts.SelectMany(x => x.Levels ?? new List<Level>()).Select(l => l.Id).DefaultIfEmpty(1000).Max();
            int comboId = d.Combos.Select(x => x.Id).DefaultIfEmpty(0).Max();
            int corps = 0, rightScopes = 0;

            Func<int, List<int>, HierarchyCombo> combo = (corpId, values) =>
            {
                var sorted = values.Distinct().OrderBy(v => v).ToList();
                var x = d.Combos.FirstOrDefault(c => c.CorporateId == corpId && c.Values.SequenceEqual(sorted));
                if (x == null) d.Combos.Add(x = new HierarchyCombo { Id = ++comboId, CorporateId = corpId, Values = sorted });
                return x;
            };
            Action<string, int, List<int>> moveRights = (fromKey, corpId, values) =>
            {
                Dictionary<string, bool> bag;
                Dictionary<string, Dictionary<string, object>> settings = null;
                var hasBag = d.Rights.TryGetValue(fromKey, out bag);
                var hasSettings = d.RightSettings != null && d.RightSettings.TryGetValue(fromKey, out settings);
                if (!hasBag && !hasSettings) return;
                var key = "X:" + combo(corpId, values).Id;
                if (hasBag) { d.Rights[key] = new Dictionary<string, bool>(bag); d.Rights.Remove(fromKey); }
                if (hasSettings) { d.RightSettings[key] = settings; d.RightSettings.Remove(fromKey); }
                rightScopes++;
            };

            foreach (var corp in d.Corporates)
            {
                if (IsDone(corp)) continue;
                var old = corp.Departments ?? new List<Department>();
                Func<string, string, Department> hierarchy = (name, code) => new Department { Id = ++deptId, Name = name, Code = code };
                var loc = hierarchy("Location", LocationCode);
                var dep = hierarchy("Department", DepartmentCode);
                var job = hierarchy("Job band", JobBandCode);
                var cc = hierarchy("Cost center", CostCenterCode);

                // Location: the corporate's own city first, then two more.
                var start = Array.IndexOf(Cities, corp.City);
                var cities = new List<string> { string.IsNullOrEmpty(corp.City) ? Cities[corp.Id % Cities.Length] : corp.City };
                for (int i = 1; cities.Count < 3; i++)
                {
                    var city = Cities[(Math.Max(start, 0) + i * 3 + corp.Id) % Cities.Length];
                    if (!cities.Contains(city)) cities.Add(city);
                }
                foreach (var city in cities) loc.Levels.Add(new Level { Id = ++levelId, Name = city, Rank = loc.Levels.Count + 1 });

                // Department: one value per old department.
                var depVal = new Dictionary<int, int>();
                foreach (var od in old)
                {
                    var l = new Level { Id = ++levelId, Name = od.Name, Rank = dep.Levels.Count + 1 };
                    dep.Levels.Add(l);
                    depVal[od.Id] = l.Id;
                }

                // Job band: the old level names (L1, L2…), once each.
                var jobByName = new Dictionary<string, int>();
                var jobVal = new Dictionary<int, int>();
                var oldLevels = old.SelectMany(x => (x.Levels ?? new List<Level>()).Select(l => new { dept = x, level = l })).ToList();
                foreach (var ol in oldLevels.OrderBy(x => x.level.Rank).ThenBy(x => x.level.Id))
                {
                    if (!jobByName.ContainsKey(ol.level.Name))
                    {
                        var l = new Level { Id = ++levelId, Name = ol.level.Name, Rank = job.Levels.Count + 1 };
                        job.Levels.Add(l);
                        jobByName[ol.level.Name] = l.Id;
                    }
                    jobVal[ol.level.Id] = jobByName[ol.level.Name];
                }

                // Cost center: 3-4 codes in the RBT Cliq style ("2653656 OPS").
                var ccCount = 3 + corp.Id % 2;
                for (int i = 0; i < ccCount; i++)
                    cc.Levels.Add(new Level { Id = ++levelId, Name = (2600000 + corp.Id * 137 + i * 911) + " " + CostNames[(corp.Id + i) % CostNames.Length], Rank = i + 1 });

                // Employees: one value per hierarchy. Remember the old level for the policies and approvers below.
                var emps = d.Employees.Where(e => e.CorporateId == corp.Id).ToList();
                var oldLevelOf = emps.ToDictionary(e => e.Id, e => e.LevelId);
                foreach (var e in emps)
                {
                    var values = new List<int>();
                    // Most people sit in the corporate's own city.
                    values.Add(loc.Levels[e.Id % 5 < 3 ? 0 : 1 + e.Id % (loc.Levels.Count - 1)].Id);
                    int v;
                    var dv = depVal.TryGetValue(e.DepartmentId, out v) ? v : dep.Levels.Count > 0 ? dep.Levels[0].Id : 0;
                    if (dv != 0) values.Add(dv);
                    var jv = jobVal.TryGetValue(e.LevelId, out v) ? v : job.Levels.Count > 0 ? job.Levels[0].Id : 0;
                    if (jv != 0) values.Add(jv);
                    values.Add(cc.Levels[(e.Id * 13) % cc.Levels.Count].Id);
                    e.Values = values;
                    e.DepartmentId = dep.Id;
                    e.LevelId = dv;
                }

                // Rights on a department / level → combinations.
                foreach (var od in old)
                {
                    moveRights("D:" + od.Id, corp.Id, new List<int> { depVal[od.Id] });
                    foreach (var ol in od.Levels ?? new List<Level>())
                        moveRights("L:" + ol.Id, corp.Id, new List<int> { depVal[od.Id], jobVal[ol.Id] });
                }

                // Policies and approvers on a department → its Department value.
                var oldDeptIds = new HashSet<int>(old.Select(x => x.Id));
                foreach (var a in d.Assignments.Where(a => a.Scope == Scopes.Department && oldDeptIds.Contains(a.TargetId)))
                {
                    a.Scope = Scopes.Level;
                    a.TargetId = depVal[a.TargetId];
                }
                foreach (var a in d.Approvers.Where(a => a.Scope == Scopes.Department && oldDeptIds.Contains(a.TargetId)))
                {
                    a.Scope = Scopes.Level;
                    a.TargetId = depVal[a.TargetId];
                }

                // Policies and approvers on a level → the Job band when every department had the same there,
                // otherwise to each employee of that level (who has no own one).
                var oldLevelIds = new HashSet<int>(oldLevels.Select(x => x.level.Id));
                var levelAssign = d.Assignments.Where(a => a.Scope == Scopes.Level && oldLevelIds.Contains(a.TargetId)).ToList();
                var levelSetups = d.Approvers.Where(a => a.Scope == Scopes.Level && oldLevelIds.Contains(a.TargetId)).ToList();
                foreach (var band in oldLevels.GroupBy(x => jobVal[x.level.Id]))
                {
                    var ids = band.Select(x => x.level.Id).ToList();
                    var pols = ids.Select(id => levelAssign.Where(a => a.TargetId == id).Select(a => (int?)a.PolicyId).FirstOrDefault()).ToList();
                    if (pols.All(p => p.HasValue) && pols.Distinct().Count() == 1)
                        d.Assignments.Add(new Assignment { Scope = Scopes.Level, TargetId = band.Key, PolicyId = pols[0].Value });
                    else
                        for (int i = 0; i < ids.Count; i++)
                        {
                            if (!pols[i].HasValue) continue;
                            foreach (var e in emps.Where(e => oldLevelOf[e.Id] == ids[i]))
                                if (!d.Assignments.Any(a => a.Scope == Scopes.Employee && a.TargetId == e.Id))
                                    d.Assignments.Add(new Assignment { Scope = Scopes.Employee, TargetId = e.Id, PolicyId = pols[i].Value });
                        }

                    foreach (var product in levelSetups.Where(s => ids.Contains(s.TargetId)).Select(s => s.Product).Distinct().ToList())
                    {
                        var per = ids.Select(id => levelSetups.FirstOrDefault(s => s.TargetId == id && s.Product == product)).ToList();
                        if (per.All(s => s != null) && per.Select(Same).Distinct().Count() == 1)
                            d.Approvers.Add(ApproverRules.CopySettings(per[0], Scopes.Level, band.Key, product));
                        else
                            for (int i = 0; i < ids.Count; i++)
                            {
                                if (per[i] == null) continue;
                                foreach (var e in emps.Where(e => oldLevelOf[e.Id] == ids[i]))
                                    if (!d.Approvers.Any(a => a.Scope == Scopes.Employee && a.TargetId == e.Id && a.Product == product))
                                        d.Approvers.Add(ApproverRules.CopySettings(per[i], Scopes.Employee, e.Id, product));
                            }
                    }
                }
                foreach (var a in levelAssign) d.Assignments.Remove(a);
                foreach (var s in levelSetups) d.Approvers.Remove(s);

                corp.Departments = new List<Department> { loc, dep, job, cc };
                corps++;
            }
            if (log && corps > 0)
                DataStore.Log(d, "org", "Set up the Location, Department, Job band and Cost center hierarchies for " + corps + " corporate" + (corps == 1 ? "" : "s") +
                    (rightScopes > 0 ? " (" + rightScopes + " right mapping" + (rightScopes == 1 ? "" : "s") + " moved to hierarchy combinations)" : ""));
        }
    }

    /// <summary>
    /// Data version 12: approvers are set on hierarchy combinations (the dropdown row of the Approvers screen).
    /// An approver set-up on one hierarchy value (e.g. Department = Sales) becomes the combination with just that
    /// value, so the same people keep the same approvers.
    /// </summary>
    public static class ApproverCombos
    {
        public static void Run(DataRoot d, bool log)
        {
            if (d.Combos == null) d.Combos = new List<HierarchyCombo>();
            var org = new OrgIndex(d);
            int comboId = d.Combos.Select(x => x.Id).DefaultIfEmpty(0).Max(), moved = 0;
            foreach (var a in d.Approvers.Where(a => a.Scope == Scopes.Level).ToList())
            {
                OrgIndex.LevelInfo li;
                if (!org.Levels.TryGetValue(a.TargetId, out li)) continue;
                var x = d.Combos.FirstOrDefault(c => c.CorporateId == li.Corporate.Id && c.Values.Count == 1 && c.Values[0] == a.TargetId);
                if (x == null) d.Combos.Add(x = new HierarchyCombo { Id = ++comboId, CorporateId = li.Corporate.Id, Values = new List<int> { a.TargetId } });
                if (d.Approvers.Any(o => o.Scope == Scopes.Combo && o.TargetId == x.Id && o.Product == a.Product)) continue;
                a.Scope = Scopes.Combo;
                a.TargetId = x.Id;
                moved++;
            }
            if (log && moved > 0)
                DataStore.Log(d, "approver", "Moved " + moved + " approver set-up" + (moved == 1 ? "" : "s") + " onto hierarchy combinations");
        }
    }

    /// <summary>
    /// Data version 13: policies are assigned to hierarchy combinations (the dropdown row of the policy editor).
    /// A policy on one hierarchy value becomes the combination with just that value; the same people keep it.
    /// </summary>
    public static class PolicyCombos
    {
        public static void Run(DataRoot d, bool log)
        {
            if (d.Combos == null) d.Combos = new List<HierarchyCombo>();
            var org = new OrgIndex(d);
            int comboId = d.Combos.Select(x => x.Id).DefaultIfEmpty(0).Max(), moved = 0;
            foreach (var a in d.Assignments.Where(a => a.Scope == Scopes.Level).ToList())
            {
                OrgIndex.LevelInfo li;
                if (!org.Levels.TryGetValue(a.TargetId, out li)) continue;
                var x = d.Combos.FirstOrDefault(c => c.CorporateId == li.Corporate.Id && c.Values.Count == 1 && c.Values[0] == a.TargetId);
                if (x == null) d.Combos.Add(x = new HierarchyCombo { Id = ++comboId, CorporateId = li.Corporate.Id, Values = new List<int> { a.TargetId } });
                if (d.Assignments.Any(o => o.Scope == Scopes.Combo && o.TargetId == x.Id)) continue;
                a.Scope = Scopes.Combo;
                a.TargetId = x.Id;
                moved++;
            }
            if (log && moved > 0)
                DataStore.Log(d, "policy", "Moved " + moved + " policy assignment" + (moved == 1 ? "" : "s") + " onto hierarchy combinations");
        }
    }

    /// <summary>
    /// Data version 3 puts departments between corporates and levels. Older data had the levels directly
    /// under each corporate; this splits every corporate into departments that each get the same set of
    /// levels, spreads the employees over them, and copies everything set on a level (policies, approvers,
    /// right exceptions) to the matching level of every department, so nobody's effective settings change.
    /// </summary>
    public static class DepartmentMigration
    {
        static readonly string[] Names =
        {
            "Sales", "Finance", "Operations", "Human Resources", "Technology", "Marketing", "Procurement", "Legal"
        };

        static readonly string[] Codes = { "SAL", "FIN", "OPS", "HR", "TEC", "MKT", "PRC", "LGL" };

        public static void Run(DataRoot d)
        {
            var levelId = d.Corporates.SelectMany(c => (c.Levels ?? new List<Level>()).Concat(c.AllLevels)).Select(l => l.Id).DefaultIfEmpty(1000).Max();
            var deptId = d.Corporates.SelectMany(c => c.Departments ?? new List<Department>()).Select(x => x.Id).DefaultIfEmpty(0).Max();

            foreach (var corp in d.Corporates)
            {
                if (corp.Departments == null) corp.Departments = new List<Department>();
                var old = (corp.Levels ?? new List<Level>()).OrderBy(l => l.Rank).ToList();
                corp.Levels = null;
                if (old.Count == 0 || corp.Departments.Count > 0) continue;

                int n = 3 + corp.Id % 3;
                // newLevel[oldLevelId][departmentIndex] = level id in that department
                var newLevel = old.ToDictionary(l => l.Id, l => new int[n]);
                for (int i = 0; i < n; i++)
                {
                    var k = (corp.Id + i) % Names.Length;
                    var dept = new Department { Id = ++deptId, Name = Names[k], Code = Codes[k] };
                    foreach (var l in old)
                    {
                        var id = i == 0 ? l.Id : ++levelId;
                        dept.Levels.Add(new Level { Id = id, Name = l.Name, Rank = l.Rank });
                        newLevel[l.Id][i] = id;
                    }
                    corp.Departments.Add(dept);
                }

                foreach (var e in d.Employees.Where(e => e.CorporateId == corp.Id))
                {
                    int[] ids;
                    if (!newLevel.TryGetValue(e.LevelId, out ids)) ids = newLevel[old[0].Id];
                    var i = e.Id % n;
                    e.DepartmentId = corp.Departments[i].Id;
                    e.LevelId = ids[i];
                }

                // Copy level settings to the same level of the other departments.
                foreach (var l in old)
                {
                    var copies = newLevel[l.Id].Skip(1).ToList();
                    foreach (var a in d.Assignments.Where(a => a.Scope == Scopes.Level && a.TargetId == l.Id).ToList())
                        foreach (var id in copies)
                            d.Assignments.Add(new Assignment { Scope = Scopes.Level, TargetId = id, PolicyId = a.PolicyId });
                    foreach (var s in (d.Approvers ?? new List<ApproverSetup>()).Where(a => a.Scope == Scopes.Level && a.TargetId == l.Id).ToList())
                        foreach (var id in copies)
                            d.Approvers.Add(ApproverRules.CopySettings(s, Scopes.Level, id, s.Product));
                    Dictionary<string, bool> rights;
                    if (d.Rights.TryGetValue("L:" + l.Id, out rights))
                        foreach (var id in copies)
                            d.Rights["L:" + id] = new Dictionary<string, bool>(rights);
                }
            }
        }
    }
}
