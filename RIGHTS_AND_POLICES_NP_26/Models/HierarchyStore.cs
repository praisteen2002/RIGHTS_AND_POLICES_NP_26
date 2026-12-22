using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace Rights_And_Polices.Models
{
    // ======================================================================
    // Hierarchy Master and Hierarchy Creation (migrated from HIERARCHY_CONFIG_NP6, without the Approver logic).
    // Every read and write goes through the CBT service (Models/CbtService.cs) to TENANT_APP_DEV, tenant and user from the CBT sign-in:
    //   Hierarchy Master   = T_M_HIERARCHY_MASTER   (api/user/corporate-hierarchy-master/manage)
    //   Hierarchy Creation = T_M_LEVEL + T_M_LEVEL_MAPPING of one corporate, or of every active corporate of a group (api/user/corporate-hierarchy/manage)
    // A "section" of the screen is one hierarchy of the selection; its id is the hierarchy's HIR_RCODE. Its order is LVL_LEVEL_NO,
    // its Cost Center / Report Filter / active flags are LVP_IS_COST_CENTER / LVP_IS_REPORT_FILTER / LVP_IS_ACTIVE of its mapping rows.
    // ======================================================================

    /// <summary>A refused request: Status is the HTTP status, Errors the field messages (e.g. "items[2].levelCode").</summary>
    public class HierarchyError : Exception
    {
        public HierarchyError(int status, string message, Dictionary<string, string> errors = null) : base(message)
        {
            Status = status;
            Errors = errors ?? new Dictionary<string, string>();
        }
        public int Status { get; private set; }
        public Dictionary<string, string> Errors { get; private set; }
    }

    /// <summary>One level to save from the Hierarchy Creation screen.</summary>
    public class HmNewLevel
    {
        public string HierarchyId { get; set; }
        public string HierarchyName { get; set; }
        public string LevelName { get; set; }
        public string LevelCode { get; set; }
        public string EmailId { get; set; }
    }

    /// <summary>A T_M_HIERARCHY_MASTER row as the service returns it.</summary>
    public class HmMaster
    {
        public string Id { get; set; }
        public int Rcode { get; set; }
        public string Name { get; set; }
        public string GroupName { get; set; }
        public bool IsActive { get; set; } = true;
        public string CreatedBy { get; set; }
        public DateTime? CreatedDate { get; set; }
        public string UpdatedBy { get; set; }
        public DateTime? UpdatedDate { get; set; }
        public int Levels { get; set; }
    }

    /// <summary>A T_M_LEVEL row of the selection with its mapping flags.</summary>
    public class HmLevel
    {
        public string Id { get; set; }
        public int Rcode { get; set; }
        public string ClientId { get; set; }
        public string MasterId { get; set; }
        public string Code { get; set; }
        public string Name { get; set; }
        public string Email { get; set; }
        public bool IsActive { get; set; }
        public int? LevelNo { get; set; }
        public string CreatedBy { get; set; }
        public DateTime? CreatedDate { get; set; }
        public string UpdatedBy { get; set; }
        public DateTime? UpdatedDate { get; set; }
        public bool CostCenter { get; set; }
        public bool ReportFilter { get; set; }
        public bool MappingActive { get; set; }
    }

    /// <summary>The selection of Hierarchy Creation: a corporate or a group, its clients and the levels shown.</summary>
    public class HmScope
    {
        public bool IsGroup { get; set; }
        public int? CorporateId { get; set; }
        public int? GroupId { get; set; }
        public List<string> Clients { get; set; } = new List<string>();
        /// <summary>For a group: one row per level that every corporate of the group has (what a group save adds).</summary>
        public List<HmLevel> Levels { get; set; } = new List<HmLevel>();
        /// <summary>Every row of every client (duplicate checks).</summary>
        public List<HmLevel> AllRows { get; set; } = new List<HmLevel>();
    }

    /// <summary>Hierarchy Master and Hierarchy Creation; the bulk upload and the downloads are in HierarchyUpload.cs.</summary>
    public static partial class HierarchyStore
    {
        // Column sizes of the CBT tables (a level code is kept to 3 characters, as in the original screen).
        public const int MasterNameMax = 75, GroupNameMax = 50, LevelNameMax = 100, LevelCodeMax = 3, EmailMax = 1000, MaxBulk = 500, MaxSave = 2000;

        static readonly Regex CodeRx = new Regex(@"^[A-Za-z0-9_\-./]+$");
        static readonly Regex EmailRx = new Regex(@"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$");

        // ------------------------------------------------------------------ helpers

        public static string CleanName(string s)
        {
            s = Regex.Replace((s ?? "").Trim(), @"\s+", " ");
            return s.Length == 0 ? null : s;
        }

        static bool Same(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }

        static string Iso(DateTime? d) { return d.HasValue ? DateTime.SpecifyKind(d.Value, DateTimeKind.Utc).ToString("o", CultureInfo.InvariantCulture) : null; }

        /// <summary>"a@x.com, b@y.com; c@z.com" → "a@x.com; b@y.com; c@z.com" (null when empty); error filled when invalid.</summary>
        public static string Emails(string raw, out string error)
        {
            error = null;
            var list = new List<string>();
            foreach (var p in Regex.Split(raw ?? "", @"[\s,;]+"))
                if (p.Length > 0 && !list.Any(x => Same(x, p))) list.Add(p);
            if (list.Count == 0) return null;
            var bad = list.FirstOrDefault(p => p.Length > 254 || !EmailRx.IsMatch(p));
            if (bad != null) { error = "'" + (bad.Length > 60 ? bad.Substring(0, 60) + "…" : bad) + "' is not a valid email address."; return null; }
            if (list.Count > 20) { error = "Enter at most 20 email addresses."; return null; }
            var value = string.Join("; ", list);
            if (value.Length > EmailMax) { error = "Email ID must not exceed " + EmailMax + " characters."; return null; }
            return value;
        }

        /// <summary>Level Name / Level Code / Email ID rules (same as the screen). Errors keyed by prefix + field.</summary>
        static void CheckLevel(string prefix, ref string name, ref string code, ref string email, Dictionary<string, string> errors)
        {
            name = CleanName(name);
            code = (code ?? "").Trim();
            if (name == null) errors[prefix + "levelName"] = "Level Name is required.";
            else if (name.Length > LevelNameMax) errors[prefix + "levelName"] = "Level Name must not exceed " + LevelNameMax + " characters.";
            if (code.Length == 0) errors[prefix + "levelCode"] = "Level Code is required.";
            else if (code.Length > LevelCodeMax) errors[prefix + "levelCode"] = "Level Code must not exceed " + LevelCodeMax + " characters.";
            else if (!CodeRx.IsMatch(code)) errors[prefix + "levelCode"] = "Use letters, digits and - _ . / only.";
            string err;
            email = Emails(email, out err);
            if (err != null) errors[prefix + "emailId"] = err;
        }

        static HierarchyError BatchError(Dictionary<string, string> errors)
        {
            var bad = errors.Keys.Where(k => k.StartsWith("items[")).Select(k => k.Substring(0, k.IndexOf(']'))).Distinct().Count();
            return new HierarchyError(422, (bad > 0 ? bad + " record(s) need attention" : "The records could not be saved") +
                ". Nothing was saved; correct them and try again.", errors);
        }

        /// <summary>
        /// Runs a service write; a refusal of the data (400, 404, 409 with fields) becomes a <see cref="HierarchyError"/> with the screen's field names
        /// (data.items[0].levelCode → items[0].levelCode, levelCode stays). Sign-in, right and service failures pass on unchanged.
        /// </summary>
        static T Service<T>(Func<T> call, Func<string, string> field = null)
        {
            try { return call(); }
            catch (ServiceException ex) when (ex.Status == 400 || ex.Status == 404 || ex.Status == 409)
            {
                var errors = new Dictionary<string, string>();
                foreach (var kv in ex.Fields)
                {
                    var k = kv.Key ?? "";
                    if (k.StartsWith("data.", StringComparison.Ordinal)) k = k.Substring(5);
                    k = field != null ? field(k) : k;
                    if (k.Length > 0 && !errors.ContainsKey(k)) errors[k] = kv.Value;
                }
                throw new HierarchyError(ex.Status == 400 ? 422 : ex.Status, ex.Message, errors);
            }
        }

        // ================================================================== Hierarchy Master

        static List<HmMaster> LoadMasters() { return CbtService.LevelMasters(); }

        static Dictionary<string, object> MasterRow(HmMaster m)
        {
            return new Dictionary<string, object>
            {
                { "id", m.Id }, { "name", m.Name }, { "groupingName", m.GroupName }, { "isActive", m.IsActive }, { "usageCount", m.Levels },
                { "createdAt", Iso(m.CreatedDate) }, { "createdBy", m.CreatedBy }, { "updatedAt", Iso(m.UpdatedDate) }, { "updatedBy", m.UpdatedBy }
            };
        }

        /// <summary>A page of Hierarchy Master, newest first by default; search matches the name or the grouping.</summary>
        public static object Masters(string search, string grouping, int page, int pageSize, string sortBy, string sortDir)
        {
            var all = LoadMasters();
            IEnumerable<HmMaster> q = all;
            var s = CleanName(search);
            if (s != null) q = q.Where(m => (m.Name ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0 || (m.GroupName ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0);
            var g = CleanName(grouping);
            if (g == "(none)") q = q.Where(m => string.IsNullOrEmpty(m.GroupName));
            else if (g != null) q = q.Where(m => Same(m.GroupName, g));
            var desc = !Same(sortDir, "asc");
            Func<HmMaster, object> key;
            switch ((sortBy ?? "").ToLowerInvariant())
            {
                case "name": key = m => (m.Name ?? "").ToLowerInvariant(); break;
                case "groupingname": key = m => (m.GroupName ?? "").ToLowerInvariant(); break;
                case "updatedat": key = m => m.UpdatedDate ?? m.CreatedDate; break;
                default: key = m => m.CreatedDate; break;
            }
            var list = (desc ? q.OrderByDescending(key).ThenByDescending(m => m.Rcode) : q.OrderBy(key).ThenBy(m => m.Rcode)).ToList();
            var used = all.Where(m => !string.IsNullOrWhiteSpace(m.GroupName)).Select(m => m.GroupName)
                .GroupBy(x => x, StringComparer.OrdinalIgnoreCase).Select(x => x.First()).OrderBy(x => x, StringComparer.OrdinalIgnoreCase).ToList();
            // The Grouping field offers the active Hierarchy groupings of the Hierarchy and Attribute Grouping screen (in their order),
            // then any other grouping a hierarchy already uses.
            List<string> master;
            try { master = GroupingStore.ActiveOfType("H").Select(x => x.Name).Where(x => !string.IsNullOrWhiteSpace(x)).ToList(); }
            catch (ServiceException ex) when (ex.Status != 401 && ex.Status != 403) { master = new List<string>(); }
            var options = master.Concat(used).GroupBy(x => x.Trim(), StringComparer.OrdinalIgnoreCase).Select(x => x.First().Trim()).ToList();
            pageSize = pageSize < 1 ? 10 : Math.Min(pageSize, 100);
            var pages = Math.Max(1, (list.Count + pageSize - 1) / pageSize);
            page = Math.Max(1, Math.Min(page, pages));
            return new
            {
                items = list.Skip((page - 1) * pageSize).Take(pageSize).Select(MasterRow).ToList(),
                total = list.Count, page, pageSize, pages,
                groupings = used,
                groupingOptions = options,
                // the Grouping dropdown: the active Hierarchy groupings of the Hierarchy and Attribute Grouping screen, in its order
                hierarchyGroupings = master
            };
        }

        /// <summary>Every hierarchy, active and inactive (the Hierarchy Creation dropdown).</summary>
        static List<Dictionary<string, object>> MasterOptions(List<HmMaster> masters)
        {
            return masters.OrderBy(m => m.Name, StringComparer.OrdinalIgnoreCase)
                .Select(m => new Dictionary<string, object> { { "id", m.Id }, { "name", m.Name }, { "groupingName", m.GroupName }, { "isActive", m.IsActive } }).ToList();
        }

        static void CheckMaster(string prefix, ref string name, ref string grouping, Dictionary<string, string> errors)
        {
            name = CleanName(name);
            grouping = CleanName(grouping);
            if (name == null) errors[prefix + "name"] = "Hierarchy Name is required.";
            else if (name.Length > MasterNameMax) errors[prefix + "name"] = "Hierarchy Name must not exceed " + MasterNameMax + " characters.";
            if (grouping != null && grouping.Length > GroupNameMax) errors[prefix + "groupingName"] = "Grouping must not exceed " + GroupNameMax + " characters.";
        }

        /// <summary>Adds one hierarchy. The name must be new for the tenant (case ignored).</summary>
        public static object CreateMaster(string name, string grouping)
        {
            var errors = new Dictionary<string, string>();
            CheckMaster("", ref name, ref grouping, errors);
            if (errors.Count > 0) throw new HierarchyError(422, "Please correct the highlighted fields.", errors);
            var n = name;
            if (LoadMasters().Any(m => Same(m.Name, n)))
                throw new HierarchyError(409, "Duplicate record found: hierarchy '" + n + "' already exists.", new Dictionary<string, string> { { "name", "This hierarchy already exists." } });
            var ids = Service(() => CbtService.SaveLevelMasters(false, new[] { new { id = (string)null, name = n, groupName = grouping } }),
                                k => k.EndsWith(".name") ? "name" : k.EndsWith(".groupName") ? "groupingName" : k);
            var row = LoadMasters().FirstOrDefault(m => ids.Contains(m.Id)) ?? LoadMasters().FirstOrDefault(m => Same(m.Name, n));
            if (row == null) throw new HierarchyError(500, "The hierarchy was saved but could not be read back. Reload the page.");
            return MasterRow(row);
        }

        /// <summary>Changes the grouping of a hierarchy. The name is locked once created (levels are linked to it).</summary>
        public static object UpdateMaster(string id, string name, string grouping)
        {
            var errors = new Dictionary<string, string>();
            CheckMaster("", ref name, ref grouping, errors);
            if (errors.Count > 0) throw new HierarchyError(422, "Please correct the highlighted fields.", errors);
            var m = LoadMasters().FirstOrDefault(x => x.Id == id);
            if (m == null) throw new HierarchyError(404, "Hierarchy not found. Reload the page and try again.");
            if (!string.Equals(m.Name, name, StringComparison.Ordinal))
                throw new HierarchyError(422, "The Hierarchy Name cannot be changed once it is created.", new Dictionary<string, string> { { "name", "The name is locked." } });
            var g = grouping;
            Service(() => CbtService.SaveLevelMasters(true, new[] { new { id = m.Id, name = (string)null, groupName = g } }), k => k.EndsWith(".groupName") ? "groupingName" : k);
            var row = LoadMasters().FirstOrDefault(x => x.Id == id);
            return MasterRow(row ?? m);
        }

        /// <summary>Deletes a hierarchy that is not used: no level of it and no level mapping (the service checks, and refuses a mapped one).</summary>
        public static object DeleteMaster(string id)
        {
            var m = LoadMasters().FirstOrDefault(x => x.Id == id);
            if (m == null) throw new HierarchyError(404, "Hierarchy not found. Reload the page and try again.");
            if (m.Levels > 0) throw new HierarchyError(409, "This hierarchy level is already mapped and cannot be deleted.");
            Service(() => { CbtService.DeleteLevelMaster(m.Id); return true; });
            return new { deleted = m.Id, name = m.Name };
        }

        public class BulkMaster
        {
            public string HierarchyName { get; set; }
            public string GroupingName { get; set; }
        }

        /// <summary>Adds several hierarchies, all or nothing. Errors come back as items[i].hierarchyName / items[i].groupingName.</summary>
        public static object CreateMasters(List<BulkMaster> items)
        {
            items = items ?? new List<BulkMaster>();
            if (items.Count == 0) throw new HierarchyError(422, "There are no records to save.");
            if (items.Count > MaxBulk) throw new HierarchyError(400, "Save at most " + MaxBulk + " records at a time.");
            var masters = LoadMasters();
            var errors = new Dictionary<string, string>();
            var seen = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            var clean = new List<string[]>();
            for (var i = 0; i < items.Count; i++)
            {
                var it = items[i] ?? new BulkMaster();
                var n = it.HierarchyName; var g = it.GroupingName;
                var e = new Dictionary<string, string>();
                CheckMaster("", ref n, ref g, e);
                if (e.ContainsKey("name")) errors["items[" + i + "].hierarchyName"] = e["name"];
                if (e.ContainsKey("groupingName")) errors["items[" + i + "].groupingName"] = e["groupingName"];
                int first;
                if (n != null && !e.ContainsKey("name"))
                {
                    if (seen.TryGetValue(n, out first)) errors["items[" + i + "].hierarchyName"] = "Duplicate of row " + (first + 1) + " in this list.";
                    else if (masters.Any(m => Same(m.Name, n))) errors["items[" + i + "].hierarchyName"] = "'" + n + "' already exists.";
                    else seen[n] = i;
                }
                clean.Add(new[] { n, g });
            }
            if (errors.Count > 0) throw BatchError(errors);
            var ids = Service(() => CbtService.SaveLevelMasters(false, clean.Select(c => new { id = (string)null, name = c[0], groupName = c[1] }).ToArray()),
                                k => Regex.Replace(Regex.Replace(k, @"\.name$", ".hierarchyName"), @"\.groupName$", ".groupingName"));
            var rows = LoadMasters().Where(m => ids.Contains(m.Id)).Select(MasterRow).ToList();
            return new { insertedCount = ids.Count, items = rows };
        }

        // ================================================================== Hierarchy Creation

        /// <summary>The selection and its levels, read through the service. For a group a level shows once, when every corporate of the group has it.</summary>
        public static HmScope Scope(string type, int? corporateId, int? groupId)
        {
            var isGroup = Same(type, "Group");
            var sc = new HmScope { IsGroup = isGroup, CorporateId = isGroup ? null : corporateId, GroupId = isGroup ? groupId : null };
            List<HmLevel> rows;
            sc.Clients = CbtService.HierarchyScope(sc.CorporateId, sc.GroupId, out rows);
            sc.AllRows = rows;
            if (!isGroup || sc.Clients.Count <= 1) sc.Levels = rows;
            else
                sc.Levels = rows.GroupBy(l => l.MasterId + "\u0001" + (l.Code ?? "").ToUpperInvariant())
                    .Where(x => x.Select(l => l.ClientId).Distinct(StringComparer.OrdinalIgnoreCase).Count() >= sc.Clients.Count)
                    .Select(x =>
                    {
                        var first = x.OrderBy(l => l.Rcode).First();
                        first.CostCenter = x.Any(l => l.CostCenter); first.ReportFilter = x.Any(l => l.ReportFilter); first.MappingActive = x.Any(l => l.MappingActive);
                        return first;
                    }).ToList();
            return sc;
        }

        /// <summary>The section id of a hierarchy: its HIR_RCODE (a hierarchy no longer in Hierarchy Master gets a negative stand-in).</summary>
        static int SectionId(string masterId, Dictionary<string, HmMaster> masters)
        {
            HmMaster m;
            return masters.TryGetValue(masterId, out m) ? m.Rcode : -(Math.Abs(StringComparer.Ordinal.GetHashCode(masterId)) % 1000000000) - 1;
        }

        static List<Dictionary<string, object>> SectionRows(HmScope sc, Dictionary<string, HmMaster> masters)
        {
            return sc.Levels.GroupBy(l => l.MasterId)
                .Select(x => new { x, no = x.Min(l => l.LevelNo ?? 1000), first = x.Min(l => l.Rcode) })
                .OrderBy(a => a.no).ThenBy(a => a.first)
                .Select((a, i) =>
                {
                    HmMaster m;
                    masters.TryGetValue(a.x.Key, out m);
                    return new Dictionary<string, object>
                    {
                        { "id", SectionId(a.x.Key, masters) }, { "hierarchyId", a.x.Key }, { "hierarchyName", m == null ? a.x.Key : m.Name },
                        { "groupingName", m == null ? null : m.GroupName }, { "masterActive", m != null && m.IsActive },
                        { "sortOrder", i + 1 }, { "isActive", a.x.Any(l => l.MappingActive) },
                        { "actAsCostCenter", a.x.Any(l => l.CostCenter) }, { "setReportFilter", a.x.Any(l => l.ReportFilter) },
                        { "levelCount", a.x.Count() }, { "activeLevelCount", a.x.Count(l => l.IsActive) }
                    };
                }).ToList();
        }

        static Dictionary<string, HmMaster> MasterMap(List<HmMaster> masters)
        {
            return masters.GroupBy(m => m.Id).ToDictionary(g => g.Key, g => g.First());
        }

        /// <summary>What to show for a corporate or a group: mode corporate | group | none, its hierarchies, and the masters for the Add Level dropdown.</summary>
        public static object Resolve(string type, int? corporateId, int? groupId)
        {
            var masters = LoadMasters();
            var sc = Scope(type, corporateId, groupId);
            if (sc.IsGroup && sc.Clients.Count == 0)
                throw new HierarchyError(422, "The group has no active corporate. Choose a corporate to add hierarchies.", new Dictionary<string, string> { { "groupId", "The group has no active corporate." } });
            var sections = SectionRows(sc, MasterMap(masters));
            var mode = sections.Count > 0 ? (sc.IsGroup ? "group" : "corporate") : "none";
            return new { mode, readOnly = false, sections, masters = MasterOptions(masters) };
        }

        static readonly Dictionary<string, Func<HmLevel, object>> LevelSort = new Dictionary<string, Func<HmLevel, object>>(StringComparer.OrdinalIgnoreCase)
        {
            { "levelName", l => (l.Name ?? "").ToLowerInvariant() }, { "levelCode", l => (l.Code ?? "").ToLowerInvariant() },
            { "emailId", l => (l.Email ?? "").ToLowerInvariant() }, { "isActive", l => l.IsActive }, { "createdAt", l => l.Rcode }
        };

        static Dictionary<string, object> LevelRow(HmLevel l, int sectionId)
        {
            return new Dictionary<string, object>
            {
                { "id", l.Id }, { "sectionId", sectionId }, { "levelName", l.Name }, { "levelCode", l.Code }, { "emailId", l.Email }, { "isActive", l.IsActive },
                { "createdAt", Iso(l.CreatedDate) }, { "createdBy", l.CreatedBy }, { "updatedAt", Iso(l.UpdatedDate) }, { "updatedBy", l.UpdatedBy }
            };
        }

        /// <summary>The hierarchy (HIR_ID) of a section id of the selection.</summary>
        static string MasterOfSection(HmScope sc, Dictionary<string, HmMaster> masters, int sectionId)
        {
            var id = sc.Levels.Select(l => l.MasterId).Distinct().FirstOrDefault(m => SectionId(m, masters) == sectionId);
            if (id == null) throw new HierarchyError(404, "Hierarchy not found in this selection. Click Get to reload.");
            return id;
        }

        /// <summary>A page of the levels of one hierarchy of the selection, in the order they were added unless sorted.</summary>
        public static object Levels(string type, int? corporateId, int? groupId, int sectionId, string search, string active, int page, int pageSize, string sortBy, string sortDir)
        {
            var masters = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var masterId = sc.Levels.Select(l => l.MasterId).Distinct().FirstOrDefault(m => SectionId(m, masters) == sectionId);
            IEnumerable<HmLevel> q = masterId == null ? Enumerable.Empty<HmLevel>() : sc.Levels.Where(l => l.MasterId == masterId);
            var s = (search ?? "").Trim();
            if (s.Length > 0) q = q.Where(l => (l.Name ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0 || (l.Code ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0 ||
                                               (l.Email ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0);
            if (active == "1") q = q.Where(l => l.IsActive); else if (active == "0") q = q.Where(l => !l.IsActive);
            Func<HmLevel, object> key;
            if (sortBy != null && LevelSort.TryGetValue(sortBy, out key))
                q = Same(sortDir, "desc") ? q.OrderByDescending(key).ThenByDescending(l => l.Rcode) : q.OrderBy(key).ThenBy(l => l.Rcode);
            else q = q.OrderBy(l => l.Rcode);
            var list = q.ToList();
            pageSize = pageSize < 1 ? 10 : Math.Min(pageSize, 100);
            var pages = Math.Max(1, (list.Count + pageSize - 1) / pageSize);
            page = Math.Max(1, Math.Min(page, pages));
            return new { items = list.Skip((page - 1) * pageSize).Take(pageSize).Select(l => LevelRow(l, sectionId)).ToList(), total = list.Count, page, pageSize, pages };
        }

        /// <summary>
        /// Save from Hierarchy Creation: every listed level in one go, all or nothing, for every corporate of the selection. A hierarchy is taken by id,
        /// or by name (reused when it exists, created in Hierarchy Master when it does not). A level code is used once per corporate (any hierarchy),
        /// a level name once per hierarchy. Errors come back keyed items[i].field.
        /// </summary>
        public static object SaveLevels(string type, int? corporateId, int? groupId, List<HmNewLevel> items)
        {
            items = items ?? new List<HmNewLevel>();
            if (items.Count == 0) throw new HierarchyError(422, "There are no records to save. Enter a level and click Save.");
            if (items.Count > MaxSave) throw new HierarchyError(400, "Save at most " + MaxSave.ToString("N0") + " records at a time.");
            var errors = new Dictionary<string, string>();
            for (var i = 0; i < items.Count; i++)
            {
                var it = items[i] = items[i] ?? new HmNewLevel();
                var p = "items[" + i + "].";
                it.HierarchyId = (it.HierarchyId ?? "").Trim();
                it.HierarchyName = CleanName(it.HierarchyName);
                if (it.HierarchyId.Length == 0 && it.HierarchyName == null) errors[p + "hierarchy"] = "Select a hierarchy or enter a new hierarchy name.";
                else if (it.HierarchyName != null && it.HierarchyName.Length > MasterNameMax) errors[p + "hierarchy"] = "Hierarchy Name must not exceed " + MasterNameMax + " characters.";
                string n = it.LevelName, c = it.LevelCode, e = it.EmailId;
                CheckLevel(p, ref n, ref c, ref e, errors);
                it.LevelName = n; it.LevelCode = c; it.EmailId = e;
            }
            if (errors.Count > 0) throw BatchError(errors);

            var masterList = LoadMasters();
            var masters = MasterMap(masterList);
            var sc = Scope(type, corporateId, groupId);
            if (sc.Clients.Count == 0)
                throw new HierarchyError(422, sc.IsGroup ? "The group has no active corporate. Choose a corporate to add hierarchies." : "Unknown corporate. Reload the page and try again.");

            // 1. the hierarchy of each item
            var masterOf = new HmMaster[items.Count];
            for (var i = 0; i < items.Count; i++)
            {
                var it = items[i];
                HmMaster m = it.HierarchyId.Length > 0 ? masterList.FirstOrDefault(x => x.Id == it.HierarchyId) : masterList.FirstOrDefault(x => Same(x.Name, it.HierarchyName));
                if (m == null && it.HierarchyId.Length > 0) { errors["items[" + i + "].hierarchy"] = "The selected hierarchy no longer exists. Click Get to reload."; continue; }
                if (m != null && !m.IsActive) { errors["items[" + i + "].hierarchy"] = "'" + m.Name + "' is inactive in Hierarchy Master."; continue; }
                masterOf[i] = m;
            }
            if (errors.Count > 0) throw BatchError(errors);

            // 2. duplicates against the saved levels of every corporate and inside the list
            var many = sc.Clients.Count > 1;
            var batch = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            for (var i = 0; i < items.Count; i++)
            {
                var it = items[i];
                var hk = masterOf[i] != null ? "#" + masterOf[i].Id : "n:" + it.HierarchyName.ToLowerInvariant();
                var hName = masterOf[i] != null ? masterOf[i].Name : it.HierarchyName;
                var byCode = sc.AllRows.FirstOrDefault(l => Same(l.Code, it.LevelCode));
                if (byCode != null)
                {
                    HmMaster bm;
                    var where = masters.TryGetValue(byCode.MasterId, out bm) ? bm.Name : byCode.MasterId;
                    errors["items[" + i + "].levelCode"] = byCode.MasterId == (masterOf[i] == null ? null : masterOf[i].Id) && Same(byCode.Name, it.LevelName)
                        ? "Level '" + it.LevelName + "' (" + it.LevelCode + ") already exists in " + hName + (many ? " for corporate " + byCode.ClientId : "") + "."
                        : "Level code '" + it.LevelCode + "' is already used" + (many ? " for corporate " + byCode.ClientId : "") + " by '" + byCode.Name + "' in " + where + ".";
                    continue;
                }
                if (masterOf[i] != null)
                {
                    var byName = sc.AllRows.FirstOrDefault(l => l.MasterId == masterOf[i].Id && Same(l.Name, it.LevelName));
                    if (byName != null) { errors["items[" + i + "].levelName"] = "Level name '" + it.LevelName + "' already exists in " + hName + (many ? " for corporate " + byName.ClientId : "") + " (code '" + byName.Code + "')."; continue; }
                }
                int first;
                if (batch.TryGetValue("c|" + it.LevelCode, out first)) { errors["items[" + i + "].levelCode"] = "Duplicate of record " + (first + 1) + " in this list (level code '" + it.LevelCode + "')."; continue; }
                if (batch.TryGetValue(hk + "|n|" + it.LevelName, out first)) { errors["items[" + i + "].levelName"] = "Duplicate of record " + (first + 1) + " in this list (" + hName + ")."; continue; }
                batch["c|" + it.LevelCode] = i;
                batch[hk + "|n|" + it.LevelName] = i;
            }
            if (errors.Count > 0) throw BatchError(errors);

            // 3. one service call; the procedure checks it all again inside its transaction
            var before = new HashSet<string>(sc.Levels.Select(l => l.MasterId));
            List<string> created = null;   // set by the call below (a lambda: the compiler cannot see it is always assigned)
            var send = items.Select((it, i) => new
            {
                masterId = masterOf[i] == null ? null : masterOf[i].Id,
                masterName = masterOf[i] == null ? it.HierarchyName : null,
                code = it.LevelCode, name = it.LevelName, email = it.EmailId
            }).ToArray();
            var ids = Service(() => CbtService.SaveHierarchyLevels(sc.CorporateId, sc.GroupId, send, out created));

            var after = LoadMasters();
            var map = MasterMap(after);
            var sc2 = Scope(type, corporateId, groupId);
            var shownIds = sc2.Levels.Where(l => ids.Contains(l.Id)).ToList();
            return new
            {
                insertedCount = items.Count,
                createdHierarchies = created,
                createdSections = shownIds.Select(l => l.MasterId).Distinct().Where(m => !before.Contains(m)).Select(m => SectionId(m, map)).ToList(),
                saved = shownIds.GroupBy(l => l.MasterId).Select(g => new { sectionId = SectionId(g.Key, map), hierarchyName = map.ContainsKey(g.Key) ? map[g.Key].Name : g.Key, count = g.Count() }).ToList(),
                sections = SectionRows(sc2, map),
                masters = MasterOptions(after),
                ids = shownIds.Select(l => l.Id).ToList()
            };
        }

        /// <summary>The level as shown after a change (for a group: the row of the first corporate).</summary>
        static object LevelAfter(string type, int? corporateId, int? groupId, string masterId, string code, string id)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var l = sc.Levels.FirstOrDefault(x => x.Id == id) ?? sc.Levels.FirstOrDefault(x => x.MasterId == masterId && Same(x.Code, code));
            if (l == null) throw new HierarchyError(404, "Level not found. Reload the page and try again.");
            return LevelRow(l, SectionId(l.MasterId, map));
        }

        /// <summary>Inline edit of a level: name, code and emails (for a group: the same level of every corporate).</summary>
        public static object UpdateLevel(string type, int? corporateId, int? groupId, string id, string name, string code, string email)
        {
            var errors = new Dictionary<string, string>();
            CheckLevel("", ref name, ref code, ref email, errors);
            if (errors.Count > 0) throw new HierarchyError(422, "Please correct the highlighted fields.", errors);
            var sc = Scope(type, corporateId, groupId);
            var l = sc.Levels.FirstOrDefault(x => x.Id == id);
            if (l == null) throw new HierarchyError(404, "Level not found. Reload the page and try again.");
            string c = code, n = name;
            var codeClash = sc.AllRows.FirstOrDefault(x => Same(x.Code, c) && !(x.MasterId == l.MasterId && Same(x.Code, l.Code)));
            if (codeClash != null)
                throw new HierarchyError(409, "Duplicate record found: level code '" + c + "' is already used by '" + codeClash.Name + "'.", new Dictionary<string, string> { { "levelCode", "This level code is already used." } });
            if (sc.AllRows.Any(x => x.MasterId == l.MasterId && !Same(x.Code, l.Code) && Same(x.Name, n)))
                throw new HierarchyError(409, "Duplicate record found: level name '" + n + "' already exists in this hierarchy.", new Dictionary<string, string> { { "levelName", "This level name already exists." } });
            var e = email;
            Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "LEVEL", new { levelId = id, name = n, code = c, email = e })), k => k == "name" ? "levelName" : k == "code" ? "levelCode" : k == "email" ? "emailId" : k);
            return LevelAfter(type, corporateId, groupId, l.MasterId, c, id);
        }

        public static object ToggleLevel(string type, int? corporateId, int? groupId, string id)
        {
            var sc = Scope(type, corporateId, groupId);
            var l = sc.Levels.FirstOrDefault(x => x.Id == id);
            if (l == null) throw new HierarchyError(404, "Level not found. Reload the page and try again.");
            Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "TOGGLE", new { levelId = id })));
            return LevelAfter(type, corporateId, groupId, l.MasterId, l.Code, id);
        }

        /// <summary>Deletes a level (for a group: the same level of every corporate); its mapping row goes with it.</summary>
        public static object DeleteLevel(string type, int? corporateId, int? groupId, string id)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var l = sc.Levels.FirstOrDefault(x => x.Id == id);
            if (l == null) throw new HierarchyError(404, "Level not found. Reload the page and try again.");
            var n = Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "DELETE_LEVEL", new { levelId = id })));
            return new { id, deleted = n > 0, levelName = l.Name, sections = SectionRows(Scope(type, corporateId, groupId), map) };
        }

        /// <summary>The data of a Hierarchy Creation action: the selection plus the action's own fields.</summary>
        static Dictionary<string, object> Act(HmScope sc, string action, object fields)
        {
            var d = new Dictionary<string, object> { { "corporateId", sc.CorporateId }, { "groupId", sc.GroupId }, { "action", action } };
            if (fields != null) foreach (var p in fields.GetType().GetProperties()) d[p.Name] = p.GetValue(fields);
            return d;
        }

        /// <summary>Act as Cost Center: one hierarchy (or none) per corporate / group; choosing another moves it.</summary>
        public static object SetCostCenter(string type, int? corporateId, int? groupId, int? sectionId)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var target = sectionId.HasValue ? MasterOfSection(sc, map, sectionId.Value) : null;
            var cur = sc.Levels.Where(l => l.CostCenter).Select(l => l.MasterId).FirstOrDefault();
            Func<string, string> nm = m => m == null ? null : map.ContainsKey(m) ? map[m].Name : m;
            Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "COST_CENTER", new { masterId = target })));
            var sc2 = Scope(type, corporateId, groupId);
            return new { previous = cur == target ? null : nm(cur), current = nm(target), sections = SectionRows(sc2, map) };
        }

        /// <summary>Set Report Filter: any number of hierarchies of the corporate / group (replaces the selection).</summary>
        public static object SetReportFilters(string type, int? corporateId, int? groupId, List<int> sectionIds)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var ids = (sectionIds ?? new List<int>()).Distinct().Select(i => MasterOfSection(sc, map, i)).ToList();
            var r = Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "REPORT_FILTER", new { masterIds = ids })));
            var sc2 = Scope(type, corporateId, groupId);
            return new { changed = r, sections = SectionRows(sc2, map) };
        }

        public static object SetSectionActive(string type, int? corporateId, int? groupId, int sectionId, bool active)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var m = MasterOfSection(sc, map, sectionId);
            Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "ACTIVE", new { masterId = m, flag = active ? "Y" : "N" })));
            var row = SectionRows(Scope(type, corporateId, groupId), map).FirstOrDefault(s => (int)s["id"] == sectionId);
            if (row == null) throw new HierarchyError(404, "Hierarchy not found in this selection. Click Get to reload.");
            return row;
        }

        public static object MoveSection(string type, int? corporateId, int? groupId, int sectionId, bool up)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var m = MasterOfSection(sc, map, sectionId);
            var n = Service(() => CbtService.HierarchyAction("UPDATE", Act(sc, "MOVE", new { masterId = m, flag = up ? "U" : "D" })));
            return new { moved = n > 0 };
        }

        /// <summary>Removes a hierarchy's levels from the corporate / group (LVL_IS_DELETED / LVP_IS_DELETED). Hierarchy Master is not affected.</summary>
        public static object RemoveSection(string type, int? corporateId, int? groupId, int sectionId)
        {
            var map = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var m = MasterOfSection(sc, map, sectionId);
            var shown = sc.Levels.Count(l => l.MasterId == m);
            Service(() => CbtService.HierarchyAction("DELETE", Act(sc, null, new { masterId = m })));
            return new { id = sectionId, deleted = true, deletedLevels = shown };
        }
    }
}
