using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Thread-safe store backed only by the CBT service (Models/SqlSource.cs, Models/CbtService.cs): every group, corporate,
    /// hierarchy, employee, right, policy, approver and activity entry is read through the service, and every change is
    /// written back through it. Each CBT sign-in has its own workspace (the service decides the tenant from the token), read
    /// again after AppSettings:CacheMinutes (default 10). No local file is read or written. The controller only relies on Read/Write.
    /// </summary>
    public static class DataStore
    {
        static readonly object Sync = new object();

        /// <summary>What is held for one sign-in: its data and what SqlSource last read / wrote for it.</summary>
        sealed class Workspace
        {
            public DataRoot Data;
            public readonly SqlSource.State State = new SqlSource.State();
            public DateTime LoadedAt, UsedAt;
        }

        static readonly Dictionary<string, Workspace> Spaces = new Dictionary<string, Workspace>();
        static Workspace _ws = new Workspace();
        static DataRoot _data { get { return _ws.Data; } set { _ws.Data = value; } }
        const int MaxSpaces = 50;

        static TimeSpan CacheTime
        {
            get { int m; return TimeSpan.FromMinutes(int.TryParse(AppConfig.Get("CacheMinutes"), out m) && m > 0 ? m : 10); }
        }

        public static JavaScriptSerializer Serializer()
        {
            return new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 256 };
        }

        /// <summary>Picks the caller's workspace (by its CBT token) and fills it through the service when needed.</summary>
        static void Ensure()
        {
            var key = CbtService.SessionKey();   // 401 when the request carries no CBT token
            var now = DateTime.UtcNow;
            Workspace ws;
            if (!Spaces.TryGetValue(key, out ws))
            {
                foreach (var old in Spaces.Where(kv => now - kv.Value.UsedAt > TimeSpan.FromMinutes(30)).Select(kv => kv.Key).ToList()) Spaces.Remove(old);
                if (Spaces.Count >= MaxSpaces) Spaces.Remove(Spaces.OrderBy(kv => kv.Value.UsedAt).First().Key);
                ws = new Workspace();
                Spaces[key] = ws;
            }
            ws.UsedAt = now;
            _ws = ws;
            SqlSource.Use(ws.State);
            if (_data != null && now - ws.LoadedAt < CacheTime) return;
            // An empty workspace, filled through the service. If the service cannot be read the request fails with its
            // error; nothing falls back to a file or to demo data.
            var d = new DataRoot { Version = SeedData.CurrentVersion };
            SqlSource.Load(d, null);
            _data = d;
            ws.LoadedAt = now;
        }

        /// <summary>
        /// Brings older data up to date:
        /// version 4 moves the approval options from policies to Common Rights;
        /// version 3 adds departments between corporates and levels;
        /// version 2 moved the approval rules out of policies into Approvers.
        /// </summary>
        public static void Upgrade(DataRoot d)
        {
            if (d.Version < 3) DepartmentMigration.Run(d);
            if (d.Version < 2) ApproverRules.MigrateFromPolicies(d);
            else if (d.Version < 3) ApproverRules.ConsolidateIntoDepartments(d);
            if (d.Version < 4) ApprovalOptionsMigration.Run(d);
            if (d.Version < 5) TravelRequestFormMigration.Run(d);
            if (d.Version < 6) TravelRequestApprovalMigration.Run(d);
            if (d.Version < 7) AllProductRightsMigration.Run(d);
            if (d.Version < 8) OrphanRightsCleanup.Run(d);
            if (d.Version < 9) ApproverRules.MigrateToDetails(d);
            if (d.Version < 10) OrgNames.Run(d, true);
            if (d.Version < 11) HierarchyLevels.Run(d, true);
            if (d.Version < 12) ApproverCombos.Run(d, true);
            if (d.Version < 13) PolicyCombos.Run(d, true);
            d.Version = SeedData.CurrentVersion;
        }

        /// <summary>Writes what changed through the CBT service. On failure the in-memory copy is dropped and read
        /// again on the next request, so nothing unsaved is shown as saved.</summary>
        static void Persist()
        {
            try { SqlSource.Save(_data); }
            catch
            {
                _data = null;
                throw;
            }
        }

        public static T Read<T>(Func<DataRoot, T> reader)
        {
            lock (Sync)
            {
                Ensure();
                return reader(_data);
            }
        }

        public static T Write<T>(Func<DataRoot, T> writer)
        {
            lock (Sync)
            {
                Ensure();
                var result = writer(_data);
                // Writers return an ApiError before touching any data, so there is nothing to save.
                if (!(result is ApiError)) Persist();
                return result;
            }
        }

        /// <summary>
        /// Like Read, but turns the result into plain dictionaries and arrays while the lock is held, so lazy
        /// LINQ queries and live collections are never enumerated after another request starts changing the data.
        /// </summary>
        public static object ReadOut(Func<DataRoot, object> reader)
        {
            lock (Sync)
            {
                Ensure();
                return Detach(reader(_data));
            }
        }

        /// <summary>Like Write, but detaches the result inside the lock (see ReadOut).</summary>
        public static object WriteOut(Func<DataRoot, object> writer)
        {
            lock (Sync)
            {
                Ensure();
                var result = writer(_data);
                if (!(result is ApiError)) Persist();
                return Detach(result);
            }
        }

        static object Detach(object value)
        {
            if (value == null || value is ApiError || value is string || value.GetType().IsPrimitive) return value;
            var ser = Serializer();
            return ser.DeserializeObject(ser.Serialize(value));
        }

        /// <summary>Marks the caller's workspace stale: the next Read / Write reads it again through the service (e.g. after a hierarchy change).</summary>
        public static void Invalidate()
        {
            lock (Sync)
            {
                Workspace ws;
                if (Spaces.TryGetValue(CbtService.SessionKey(), out ws)) ws.LoadedAt = DateTime.MinValue;
            }
        }

        /// <summary>Drops all data and re-seeds the demo workspace.</summary>
        public static void Reset()
        {
            lock (Sync)
            {
                // Nothing to re-seed: read everything through the service again.
                Spaces.Remove(CbtService.SessionKey());
                Ensure();
            }
        }

        public static void Log(DataRoot d, string kind, string text)
        {
            d.Activity.Insert(0, new ActivityEntry { At = DateTime.UtcNow.ToString("o"), Kind = kind, Text = text });
            if (d.Activity.Count > 60) d.Activity.RemoveRange(60, d.Activity.Count - 60);
        }
    }

    /// <summary>
    /// Returned by a Read/Write callback to reject a request. Write does not persist when it gets one,
    /// and the controller turns it into an HTTP error status.
    /// </summary>
    public class ApiError
    {
        public ApiError(string message, int status = 400)
        {
            Message = message;
            Status = status;
        }

        public string Message { get; private set; }
        public int Status { get; private set; }
    }

    public class Effective
    {
        public int? PolicyId { get; set; }
        /// <summary>Employee | Level | Corporate | Group | None</summary>
        public string Source { get; set; }
    }

    /// <summary>Resolves the effective policy: Employee &gt; Level &gt; Department &gt; Corporate &gt; Group.</summary>
    public class PolicyResolver
    {
        readonly Dictionary<string, Dictionary<int, int>> _byScope;
        readonly Dictionary<int, Corporate> _corps;

        public PolicyResolver(DataRoot d)
        {
            _byScope = new Dictionary<string, Dictionary<int, int>>
            {
                { Scopes.Group, new Dictionary<int, int>() },
                { Scopes.Corporate, new Dictionary<int, int>() },
                { Scopes.Department, new Dictionary<int, int>() },
                { Scopes.Level, new Dictionary<int, int>() },
                { Scopes.Employee, new Dictionary<int, int>() },
            };
            foreach (var a in d.Assignments)
                if (_byScope.ContainsKey(a.Scope)) _byScope[a.Scope][a.TargetId] = a.PolicyId;
            _corps = d.Corporates.ToDictionary(c => c.Id);
            _org = new OrgIndex(d);
            _byScope[Scopes.Combo] = new Dictionary<int, int>();
            foreach (var a in d.Assignments)
                if (a.Scope == Scopes.Combo) _byScope[Scopes.Combo][a.TargetId] = a.PolicyId;
        }

        readonly OrgIndex _org;

        public int? Direct(string scope, int id)
        {
            int p;
            return _byScope[scope].TryGetValue(id, out p) ? p : (int?)null;
        }

        public Effective ForCorporate(int corporateId)
        {
            var p = Direct(Scopes.Corporate, corporateId);
            if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Corporate };
            Corporate c;
            if (_corps.TryGetValue(corporateId, out c))
            {
                p = Direct(Scopes.Group, c.GroupId);
                if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Group };
            }
            return new Effective { PolicyId = null, Source = "None" };
        }

        public Effective ForDepartment(int departmentId, int corporateId)
        {
            var p = Direct(Scopes.Department, departmentId);
            if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Department };
            return ForCorporate(corporateId);
        }

        public Effective ForLevel(int levelId, int departmentId, int corporateId)
        {
            var p = Direct(Scopes.Level, levelId);
            if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Level };
            return ForDepartment(departmentId, corporateId);
        }

        public Effective ForEmployee(Employee e)
        {
            var p = Direct(Scopes.Employee, e.Id);
            if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Employee };
            return Inherited(e);
        }

        /// <summary>
        /// What an employee gets without their own policy: the value of the right-most hierarchy that has one
        /// (Cost center › Job band › Department › Location), then a whole hierarchy, then the corporate and group.
        /// </summary>
        public Effective Inherited(Employee e)
        {
            // The most specific hierarchy combination the employee matches (most values, then right-most hierarchy).
            foreach (var x in _org.MatchingCombos(e))
            {
                var p = Direct(Scopes.Combo, x.Id);
                if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Combo };
            }
            var values = e.Values ?? new List<int>();
            for (int i = values.Count - 1; i >= 0; i--)
            {
                var p = Direct(Scopes.Level, values[i]);
                if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Level };
            }
            Corporate c;
            if (_corps.TryGetValue(e.CorporateId, out c))
                foreach (var h in Enumerable.Reverse(c.Departments ?? new List<Department>()))
                {
                    var p = Direct(Scopes.Department, h.Id);
                    if (p.HasValue) return new Effective { PolicyId = p, Source = Scopes.Department };
                }
            return ForCorporate(e.CorporateId);
        }
    }
}
