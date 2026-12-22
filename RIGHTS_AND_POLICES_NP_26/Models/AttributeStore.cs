using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Rights_And_Polices.Models
{
    // ======================================================================
    // Attribute Creation and Attribute Mapping (migrated from HIERARCHY_CONFIG_NP6 "Dynamic Attribute Management").
    // Every read and write goes through the CBT service (Models/CbtService.cs, Attr* wrappers) to dbo.usp_Manage_Attribute_Configuration:
    //   attribute rows   T_M_ATTRIBUTES_MASTER_V1: one row per (attribute name, group, corporate); group = CGR_ID, corporate = CLI_ID (texts)
    //   groupings        T_M_ATTRIBUTE_HEIRARCHY_GROUPING
    //   mappings         T_M_ATTRIBUTE_MAPPING_V1: one row per corporate and attribute
    // The screen shows LOGICAL attributes: the rows of one (name, group, grouping) - case-insensitive name, grouping optional. Its public id is the
    // smallest ATT_DATA_ID of the set. Rows with the same type and values form one configuration row ("rule") with their corporates.
    // Values (ATT_DATA_TYPES = the type's display name), one JSON array; min 0 and max 4000 = no limit:
    //   Text Box (1)                      [{"value":"","header":"","format","min","max"}]
    //   Dropdown, Radio, Check Box,
    //   Dropdown with Others (2-5)        ["v1", ...]   (the automatic "Others" is not stored)
    //   Calendar (6)                      NULL
    //   Dropdown with Predefined Values   [{"value","format","min","max"}, ...]
    //   Dropdown with TextBox Header (8)  [{"value","header","format","min","max"}, ...]
    // The procedure is called several times for one save (it takes one change at a time): everything is validated first, then executed;
    // a failure in the middle says what was already saved.
    // The JSON returned has the same shape as the original screen's REST API, so the original UI modules run on it unchanged.
    // ======================================================================

    /// <summary>A refused request: Status is the HTTP status, Errors the field messages (e.g. "mappings[0].corporateIds") or other data (dependencies).</summary>
    public class AttributeError : Exception
    {
        public AttributeError(int status, string message, Dictionary<string, object> errors = null) : base(message)
        {
            Status = status;
            Errors = errors ?? new Dictionary<string, object>();
        }
        public int Status { get; private set; }
        public Dictionary<string, object> Errors { get; private set; }
    }

    // ---------------------------------------------------------------------- request bodies

    /// <summary>Create (no Id) / update (Id) request of the Create Attribute screen (the source's AttributeDto).</summary>
    public class AttrDto
    {
        /// <summary>The public id of the attribute being edited (smallest ATT_DATA_ID of its rows); empty = create.</summary>
        public string Id { get; set; }
        public string AttributeName { get; set; }
        /// <summary>CGR_ID of the group. Required: the ALL group is not supported.</summary>
        public string GroupId { get; set; }
        public bool? AllGroups { get; set; }
        /// <summary>An existing grouping's id, which is its name (used when GroupingName is empty).</summary>
        public string GroupingId { get; set; }
        public string GroupingName { get; set; }
        public bool? IsActive { get; set; }
        public List<AttrRuleDto> Mappings { get; set; }
        /// <summary>
        /// Create Attribute only (SaveMany): one entry per configuration, each with its own AttributeName, GroupingId / GroupingName and its
        /// Mappings (one row: the corporates chosen at the top of the form, its type and rules). The group comes from this object.
        /// </summary>
        public List<AttrDto> Attributes { get; set; }
    }

    public class AttrRuleDto
    {
        /// <summary>CLI_ID texts.</summary>
        public List<string> CorporateIds { get; set; }
        public string AttributeType { get; set; }
        public string DataType { get; set; }
        public int? MinLength { get; set; }
        public int? MaxLength { get; set; }
        public int? NumberOfValues { get; set; }
        public List<AttrValueDto> Values { get; set; }
    }

    public class AttrValueDto
    {
        public string Value { get; set; }
        public string Format { get; set; }
        public int? MinLength { get; set; }
        public int? MaxLength { get; set; }
        public string Header { get; set; }
    }

    /// <summary>One mapping row as sent by the Mapping tab (insert or update).</summary>
    public class AttrMapRowDto
    {
        public string Key { get; set; }
        /// <summary>ATM_RCODE of a saved mapping (updates and deletes).</summary>
        public int? Id { get; set; }
        /// <summary>The version the screen loaded (see MapVersion).</summary>
        public int? Version { get; set; }
        public string CorporateId { get; set; }
        /// <summary>ATT_DATA_ID of the attribute (of this corporate).</summary>
        public int? AttributeId { get; set; }
        public string AppType { get; set; }
        /// <summary>The booking types picked ("ALL", or one or more of the list); stored comma-separated in ATM_BOOKING_TYPES.</summary>
        public List<string> BookingType { get; set; }
        /// <summary>Product names as Data/AttributeMappingMeta lists them ("ALL" or names).</summary>
        public List<string> Products { get; set; }
        /// <summary>ALL, Domestic or International (or the codes ALL, D, I).</summary>
        public string AirportType { get; set; }
        public int? CustomInfo { get; set; }
        public bool NonCompliance { get; set; }
        public bool OutsidePolicy { get; set; }
        public bool Billable { get; set; }
        public bool NonBillable { get; set; }
        public bool Mandatory { get; set; }
        public bool PnrWise { get; set; }
        public bool PaxWise { get; set; }
        public bool RmElement { get; set; }
        /// <summary>Ignored: a mapping always carries its attribute's own grouping.</summary>
        public string GroupingId { get; set; }
    }

    public class AttrMapChangesDto
    {
        public string CorporateId { get; set; }
        /// <summary>"GROUP": the changes are to the group's own mappings (GroupId), which its corporates inherit.</summary>
        public string Scope { get; set; }
        public string GroupId { get; set; }
        public List<AttrMapRowDto> Inserts { get; set; }
        public List<AttrMapRowDto> Updates { get; set; }
        public List<AttrMapRowDto> Deletes { get; set; }
    }

    /// <summary>The filters, sort and page of the attribute list / export.</summary>
    public class AttrListArgs
    {
        public int Page = 1, PageSize = 10;
        public string Search, SortBy, SortDir, GroupId, CorporateId, GroupingId, AttributeType, Status, Name;
    }

    // ======================================================================

    public static partial class AttributeStore
    {
        // Limits: the source screen's (name 150, value 200, header 150, 100 values, 50 rows, text length 4000), capped to the procedure's columns
        // (name 250, grouping 50: a missing grouping is created with GROUPING_INSERT, whose name column holds 50).
        public const int MaxNameLength = 150, MaxValueLength = 200, MaxHeaderLength = 150, MaxValues = 100, MaxRows = 50, MaxTextLength = 4000, MaxGroupingLength = 50;
        public const string OthersLabel = "Others";
        const string NoRestriction = "No Restriction";

        /// <summary>One attribute control type and the configuration it uses (the source's AttributeTypeDef).</summary>
        public class TypeDef
        {
            public int Id;
            public string Name;
            public bool UsesDataType, UsesLength, UsesValues, HasOthersOption, HasValueRules, HasValueHeader;
            public int MinValues;
        }

        public static readonly TypeDef[] Types =
        {
            new TypeDef { Id = 1, Name = "Text Box", UsesDataType = true, UsesLength = true },
            new TypeDef { Id = 2, Name = "Dropdown", UsesValues = true, MinValues = 1 },
            new TypeDef { Id = 3, Name = "Radio", UsesValues = true, MinValues = 2 },
            new TypeDef { Id = 4, Name = "Check Box", UsesValues = true, MinValues = 1 },
            new TypeDef { Id = 5, Name = "Dropdown with Others", UsesValues = true, HasOthersOption = true, MinValues = 1 },
            new TypeDef { Id = 6, Name = "Calendar" },
            new TypeDef { Id = 7, Name = "Dropdown with Predefined Values", UsesValues = true, HasValueRules = true, MinValues = 1 },
            new TypeDef { Id = 8, Name = "Dropdown with TextBox Header", UsesValues = true, HasValueRules = true, HasValueHeader = true, MinValues = 1 }
        };

        public static readonly string[] DataTypes =
        {
            "Numeric", "AlphaNumeric", "Alphabet", "Email", "No Restriction",
            "Numeric With Special Character", "AlphaNumeric With Special Character", "Alphabet With Special Character"
        };

        static readonly Regex Spaces = new Regex(@"\s+");
        static readonly Regex NameRx = new Regex(@"^[\p{L}\p{N}][\p{L}\p{N} _\-.&()/']*$");

        public static TypeDef FindType(string name)
        {
            if (string.IsNullOrWhiteSpace(name)) return null;
            return Types.FirstOrDefault(t => string.Equals(t.Name, name.Trim(), StringComparison.OrdinalIgnoreCase));
        }

        public static string FindDataType(string name)
        {
            if (string.IsNullOrWhiteSpace(name)) return null;
            return DataTypes.FirstOrDefault(d => string.Equals(d, name.Trim(), StringComparison.OrdinalIgnoreCase));
        }

        /// <summary>Attribute-name policy of the source: trimmed, inner whitespace collapsed (null when empty). Uniqueness is case-insensitive.</summary>
        public static string CleanText(string raw)
        {
            if (raw == null) return null;
            var s = Spaces.Replace(raw, " ").Trim();
            return s.Length == 0 ? null : s;
        }

        public static bool IsValidName(string name) { return name != null && NameRx.IsMatch(name); }

        static bool Same(string a, string b) { return string.Equals(a ?? "", b ?? "", StringComparison.OrdinalIgnoreCase); }
        /// <summary>Group ALL: an attribute of every group, stored once (ATT_CLIENT_GROUP_ID = 'ALL', no corporate).</summary>
        public const string AllGroup = "ALL";
        static bool IsAllGroup(string groupId) { return groupId != null && string.Equals(groupId.Trim(), AllGroup, StringComparison.OrdinalIgnoreCase); }
        /// <summary>Attribute names are the same when they match without their spaces, case ignored ("Job Width" = "JobWidth" = "job width").</summary>
        internal static string NameKey(string name) { return System.Text.RegularExpressions.Regex.Replace(name ?? "", @"\s+", "").ToUpperInvariant(); }
        static bool SameName(string a, string b) { return NameKey(a) == NameKey(b); }

        static string Trim(string s)
        {
            s = s == null ? null : s.Trim();
            return string.IsNullOrEmpty(s) ? null : s;
        }

        static string Iso(DateTime? d) { return d.HasValue ? DateTime.SpecifyKind(d.Value, DateTimeKind.Utc).ToString("o", CultureInfo.InvariantCulture) : null; }

        static string Short(string s) { return s.Length > 30 ? s.Substring(0, 30) + "â€¦" : s; }

        static string Plural(int n, string word) { return n + " " + word + (n == 1 ? "" : "s"); }

        /// <summary>Collects field messages (the first one of a field wins) and throws them as a 422.</summary>
        class Problems
        {
            public readonly Dictionary<string, object> Map = new Dictionary<string, object>();
            public void Add(string field, string message) { if (!Map.ContainsKey(field)) Map[field] = message; }
            public bool Any { get { return Map.Count > 0; } }
            public void ThrowIfAny(int status = 422, string message = "Validation failed.")
            {
                if (Map.Count > 0) throw new AttributeError(status, message, Map);
            }
        }

        // ------------------------------------------------------------------ service calls

        /// <summary>The field of the screen a service message belongs to (the procedure answers with a message only).</summary>
        static string GuessField(string message)
        {
            var m = message ?? "";
            if (m.IndexOf("Grouping", StringComparison.OrdinalIgnoreCase) >= 0) return "groupingId";
            if (m.IndexOf("Attribute Name", StringComparison.OrdinalIgnoreCase) >= 0 || m.StartsWith("Attribute already exists", StringComparison.OrdinalIgnoreCase)) return "attributeName";
            if (m.IndexOf("Group", StringComparison.OrdinalIgnoreCase) >= 0) return "groupId";
            if (m.IndexOf("Corporate", StringComparison.OrdinalIgnoreCase) >= 0) return "mappings";
            return null;
        }

        static string AttrField(string key)
        {
            switch (key)
            {
                case "name": return "attributeName";
                case "groupingName": return "groupingId";
                case "corporateIds": case "corporateId": case "type": case "values": return "mappings";
                default: return key;
            }
        }

        /// <summary>
        /// Runs a service call; a refusal of the data (400, 404, 409) becomes an <see cref="AttributeError"/> with the screen's field names
        /// (data.name â†’ attributeName; a message without a field goes to the field <paramref name="guess"/> names). Sign-in, right and service
        /// failures pass on unchanged.
        /// </summary>
        static T Service<T>(Func<T> call, Func<string, string> field = null, Func<string, string> guess = null)
        {
            try { return call(); }
            catch (ServiceException ex) when (ex.Status == 400 || ex.Status == 404 || ex.Status == 409)
            {
                throw Refusal(ex, field, guess);
            }
        }

        static void Service(Action call, Func<string, string> field = null, Func<string, string> guess = null)
        {
            Service<object>(() => { call(); return null; }, field, guess);
        }

        static AttributeError Refusal(ServiceException ex, Func<string, string> field, Func<string, string> guess)
        {
            var errors = new Dictionary<string, object>();
            foreach (var kv in ex.Fields)
            {
                var k = kv.Key ?? "";
                if (k.StartsWith("data.", StringComparison.Ordinal)) k = k.Substring(5);
                k = (field ?? AttrField)(k);
                if (k.Length > 0 && !errors.ContainsKey(k)) errors[k] = kv.Value;
            }
            if (errors.Count == 0)
            {
                var g = (guess ?? GuessField)(ex.Message);
                if (g != null) errors[g] = ex.Message;
            }
            return new AttributeError(ex.Status == 400 ? 422 : ex.Status, ex.Message, errors);
        }

        // ------------------------------------------------------------------ groups and corporates (kept for a minute per sign-in)

        public class GroupInfo { public string Id, Name; public int CorporateCount; }
        public class CorpInfo { public string Id, Name, Code, GroupId; }

        class DirInfo
        {
            public DateTime At;
            public List<GroupInfo> Groups;
            public List<CorpInfo> Corporates;
            public Dictionary<string, GroupInfo> GroupById;
            public Dictionary<string, CorpInfo> CorpById;
            public string GroupName(string id)
            {
                GroupInfo g;
                if (IsAllGroup(id)) return "All groups";
                return id != null && GroupById.TryGetValue(id, out g) ? g.Name : id;
            }
            public string CorpName(string id)
            {
                CorpInfo c;
                if (CbtService.IsWholeGroup(id)) return "Whole group";
                return id != null && CorpById.TryGetValue(id, out c) ? c.Name : id;
            }
        }

        static readonly ConcurrentDictionary<string, DirInfo> DirCache = new ConcurrentDictionary<string, DirInfo>();
        static readonly TimeSpan DirTtl = TimeSpan.FromSeconds(60);

        // ------------------------------------------------------------------ recent reads (lookups and typing checks)
        // The CBT service limits each user to a number of requests a minute (429 "Too many requests"). The name suggestions and the live
        // duplicate check run after every pause in typing, for every configuration of the form, and the screen's lookups run on every open;
        // each one read through the service. These read-only lookups now reuse what was read in the last few seconds (per sign-in);
        // every save or delete made here (Steps.Run) forgets it. Saves and their checks always read fresh data.
        static readonly ConcurrentDictionary<string, Tuple<DateTime, object>> Recent = new ConcurrentDictionary<string, Tuple<DateTime, object>>();
        static readonly TimeSpan RecentTtl = TimeSpan.FromSeconds(20);

        static T ReadRecent<T>(string what, Func<T> read) where T : class
        {
            var key = CbtService.SessionKey() + "|" + what;
            Tuple<DateTime, object> hit;
            if (Recent.TryGetValue(key, out hit) && DateTime.UtcNow - hit.Item1 < RecentTtl && hit.Item2 is T) return (T)hit.Item2;
            var value = Service(read);
            if (Recent.Count > 1000) Recent.Clear();
            Recent[key] = Tuple.Create(DateTime.UtcNow, (object)value);
            return value;
        }

        /// <summary>The attribute rows of a group (null = all) for the typing checks and lookups.</summary>
        static List<CbtService.AttrRow> RowsForTyping(string groupId)
        {
            return ReadRecent("rows:" + (groupId ?? "*").ToUpperInvariant(), () => CbtService.AttrFetch(groupId));
        }

        /// <summary>The mapping screen's option lists (GROUPS, CORPORATES of a group, PRODUCT, AIRPORT).</summary>
        static List<CbtService.AttrOption> MapOptionsRecent(string kind, string groupId = null)
        {
            return ReadRecent("map:" + kind + ":" + (groupId ?? "*").ToUpperInvariant(), () => CbtService.AttrMapOptions(kind, groupId));
        }

        /// <summary>Forgets the recent reads of the caller's sign-in (after a save or delete).</summary>
        static void ForgetTypingRows()
        {
            var prefix = CbtService.SessionKey() + "|";
            foreach (var k in Recent.Keys)
                if (k.StartsWith(prefix, StringComparison.Ordinal)) { Tuple<DateTime, object> gone; Recent.TryRemove(k, out gone); }
        }

        static DirInfo LoadDir()
        {
            var key = CbtService.SessionKey();
            DirInfo d;
            if (DirCache.TryGetValue(key, out d) && DateTime.UtcNow - d.At < DirTtl) return d;
            d = new DirInfo { At = DateTime.UtcNow, Groups = LoadGroups() };
            d.GroupById = new Dictionary<string, GroupInfo>(StringComparer.OrdinalIgnoreCase);
            foreach (var g in d.Groups) if (!d.GroupById.ContainsKey(g.Id)) d.GroupById[g.Id] = g;
            d.Corporates = CbtService.AttrFetchCorporates(null)
                .Select(c => new CorpInfo { Id = c.Id, Name = c.Name ?? c.Id, Code = c.Code ?? c.Id, GroupId = c.GroupId })
                .OrderBy(c => c.Name, StringComparer.OrdinalIgnoreCase).ToList();
            d.CorpById = new Dictionary<string, CorpInfo>(StringComparer.OrdinalIgnoreCase);
            foreach (var c in d.Corporates) if (!d.CorpById.ContainsKey(c.Id)) d.CorpById[c.Id] = c;
            if (DirCache.Count > 200) DirCache.Clear();
            DirCache[key] = d;
            return d;
        }

        /// <summary>Every group of the directory (api/user/corporate-directory, kind GROUPS: Code = CGR_ID), a page of 499 at a time.</summary>
        static List<GroupInfo> LoadGroups()
        {
            var list = new List<GroupInfo>();
            string afterName = null;
            int? afterId = null;
            for (var guard = 0; guard < 200; guard++)
            {
                var page = OrgDirectory.Groups(null, afterName, afterId, 499);
                foreach (var g in page.Items)
                {
                    var code = Trim(g["code"] as string) ?? Convert.ToString(g["id"], CultureInfo.InvariantCulture);
                    list.Add(new GroupInfo { Id = code, Name = Trim(g["name"] as string) ?? code, CorporateCount = Convert.ToInt32(g["corporateCount"], CultureInfo.InvariantCulture) });
                }
                if (page.Next == null) break;
                afterName = page.Next["afterName"] as string;
                afterId = Convert.ToInt32(page.Next["afterId"], CultureInfo.InvariantCulture);
            }
            return list.OrderBy(g => g.Name, StringComparer.OrdinalIgnoreCase).ToList();
        }

        // ================================================================== reference data

        /// <summary>The attribute catalogue for the UI (source: AttributeCatalog.Describe, without "compatible").</summary>
        public static object Meta()
        {
            return new
            {
                types = Types.Select(t => new
                {
                    id = t.Id, name = t.Name, usesDataType = t.UsesDataType, usesLength = t.UsesLength, usesValues = t.UsesValues,
                    hasOthersOption = t.HasOthersOption, hasValueHeader = t.HasValueHeader, hasValueRules = t.HasValueRules, minValues = t.MinValues
                }).ToList(),
                dataTypes = DataTypes,
                limits = new
                {
                    maxNameLength = MaxNameLength, maxValueLength = MaxValueLength, maxHeaderLength = MaxHeaderLength, maxValues = MaxValues,
                    maxRows = MaxRows, maxTextLength = MaxTextLength, maxGroupingLength = MaxGroupingLength
                },
                othersLabel = OthersLabel,
                attributeTypes = Types.Select(t => t.Name).ToList(),
                listTypes = Types.Where(t => t.UsesValues).Select(t => t.Name).ToList(),
                allGroupsSupported = true,   // Create, Group-wise: "All groups" creates the attribute for every group (SaveMany)
                statusSupported = false
            };
        }

        /// <summary>Lookups of the screen. kind: groups (scope "mapping": the mapping screen's groups), corporates (groupId optional), groupings (type Attribute / Hierarchy), attributes.</summary>
        public static object Lookups(string kind, string groupId, string type, string scope)
        {
            var dir = LoadDir();
            var mapping = Same(scope, "mapping");
            groupId = Trim(groupId);
            switch ((kind ?? "").ToLowerInvariant())
            {
                case "groups":
                    if (mapping)
                    {
                        return MapOptionsRecent("GROUPS").Select(g =>
                        {
                            GroupInfo gi;
                            var found = dir.GroupById.TryGetValue(g.Id, out gi);
                            return new Dictionary<string, object>
                            {
                                { "id", g.Id }, { "name", g.Name ?? (found ? gi.Name : g.Id) }, { "code", g.Id }, { "corporateCount", found ? gi.CorporateCount : g.Count ?? 0 }
                            };
                        }).OrderBy(g => (string)g["name"], StringComparer.OrdinalIgnoreCase).ToList();
                    }
                    return dir.Groups.Select(g => new Dictionary<string, object>
                    {
                        { "id", g.Id }, { "name", g.Name }, { "code", g.Id }, { "corporateCount", g.CorporateCount }
                    }).ToList();
                case "corporates":
                    {
                        IEnumerable<CorpInfo> cs = dir.Corporates;
                        if (mapping)
                        {
                            var ids = new HashSet<string>(MapOptionsRecent("CORPORATES", groupId).Select(c => c.Id), StringComparer.OrdinalIgnoreCase);
                            cs = cs.Where(c => ids.Contains(c.Id));
                        }
                        if (groupId != null) cs = cs.Where(c => Same(c.GroupId, groupId));
                        return cs.Select(c => new Dictionary<string, object>
                        {
                            { "id", c.Id }, { "name", c.Name }, { "code", c.Code }, { "groupId", c.GroupId }, { "groupName", dir.GroupName(c.GroupId) }
                        }).ToList();
                    }
                case "groupings":
                    {
                        var t = Same(type, "Hierarchy") ? "H" : Same(type, "Attribute") || type == null ? "A" : null;
                        var list = Service(() => CbtService.AttrFetchGroupings(groupId, null, t));
                        // + the tenant-wide groupings of the Hierarchy and Attribute Grouping screen (active ones), offered to every corporate
                        if (t != null) list = list.Concat(Service(() => GroupingStore.ActiveOfType(t)).Select(g => new CbtService.AttrGrouping { Id = g.Id, Name = g.Name, Type = g.Type, Position = g.Position })).ToList();
                        return list.GroupBy(g => (g.Name ?? "").ToUpperInvariant() + "\u0001" + g.Type).Select(g => g.First()).OrderBy(g => g.Name, StringComparer.OrdinalIgnoreCase)
                            .Select(g => new Dictionary<string, object>
                            {
                                { "id", g.Name }, { "name", g.Name }, { "type", g.Type == "H" ? "Hierarchy" : "Attribute" }, { "isActive", true }
                            }).ToList();
                    }
                case "attributes":
                    return BuildLogicals(RowsForTyping(groupId)).OrderBy(l => l.Name, StringComparer.OrdinalIgnoreCase).ThenBy(l => l.Id)
                        .Select(l => new Dictionary<string, object>
                        {
                            { "id", l.Id }, { "name", l.Name }, { "attributeType", FirstRule(l) == null ? null : FirstRule(l).Type }, { "dataType", FirstRule(l) == null ? null : FirstRule(l).DataType },
                            { "groupId", l.GroupId }, { "groupName", dir.GroupName(l.GroupId) }, { "isActive", true }
                        }).ToList();
                default:
                    throw new AttributeError(400, "Unknown lookup. Use groups, corporates, groupings or attributes.");
            }
        }

        // ================================================================== logical attributes (rows -> screen)

        class CVal { public string Text, Header, Format; public int? Min, Max; }

        /// <summary>A configuration: the type with its data type / lengths / values. Used for decoded rows (with the corporates that share it) and for validated input.</summary>
        class Rule
        {
            public TypeDef Def;
            public string Type, DataType, Key;
            public int? Min, Max;
            public List<CVal> Values = new List<CVal>();
            public List<string> CorporateIds = new List<string>();
        }

        class Logical
        {
            public int Id;
            public string Name, GroupId, Grouping;
            public List<CbtService.AttrRow> Rows;
            public List<Rule> Rules;
        }

        static Rule FirstRule(Logical l) { return l.Rules.Count > 0 ? l.Rules[0] : null; }

        static string LogicalKey(string name, string groupId, string grouping)
        {
            return (name ?? "").ToUpperInvariant() + "\u0001" + (groupId ?? "").ToUpperInvariant() + "\u0001" + (grouping ?? "").ToUpperInvariant();
        }

        /// <summary>The entries of a stored values text: each is a text (the plain list types) or an object.</summary>
        static List<CbtService.AttrValue> ParseValues(string text)
        {
            var list = new List<CbtService.AttrValue>();
            if (string.IsNullOrWhiteSpace(text)) return list;
            try
            {
                using (var d = JsonDocument.Parse(text))
                    if (d.RootElement.ValueKind == JsonValueKind.Array)
                        foreach (var e in d.RootElement.EnumerateArray())
                            list.Add(e.ValueKind == JsonValueKind.Object
                                ? new CbtService.AttrValue { Value = TextOf(e, "value"), Header = TextOf(e, "header"), Format = TextOf(e, "format"), Min = NumberOf(e, "min"), Max = NumberOf(e, "max") }
                                : new CbtService.AttrValue { Value = e.ValueKind == JsonValueKind.String ? e.GetString() : e.GetRawText() });
            }
            catch (JsonException) { }
            return list;
        }

        static string TextOf(JsonElement e, string name)
        {
            JsonElement v;
            if (!e.TryGetProperty(name, out v) || v.ValueKind == JsonValueKind.Null) return null;
            return v.ValueKind == JsonValueKind.String ? v.GetString() : v.GetRawText();
        }

        static int? NumberOf(JsonElement e, string name)
        {
            int n;
            return int.TryParse(TextOf(e, name), NumberStyles.None, CultureInfo.InvariantCulture, out n) ? n : (int?)null;
        }

        static string RuleKey(Rule r)
        {
            return string.Join("\u0001", r.Type, r.DataType, r.Min, r.Max,
                string.Join("\u0002", r.Values.Select(v => string.Join("\u0003", v.Header, v.Text, v.Format, v.Min, v.Max))));
        }

        /// <summary>The configuration stored in a row (the reverse of <see cref="Encode"/>).</summary>
        static Rule Decode(CbtService.AttrRow r)
        {
            var def = FindType(r.Type);
            var rule = new Rule { Def = def, Type = def != null ? def.Name : (r.Type ?? "") };
            var vals = ParseValues(r.Values);
            if (def != null && def.UsesDataType)
            {
                if (vals.Count > 0)
                {
                    rule.DataType = FindDataType(vals[0].Format) ?? Trim(vals[0].Format);
                    rule.Min = vals[0].Min == 0 ? null : vals[0].Min;
                    rule.Max = vals[0].Max == MaxTextLength ? null : vals[0].Max;
                }
            }
            else if (def == null || def.UsesValues)
            {
                foreach (var x in vals)
                {
                    var v = new CVal { Text = x.Value ?? "" };
                    if (def != null && def.HasValueHeader) v.Header = x.Header;
                    if (def != null && def.HasValueRules)
                    {
                        var fmt = FindDataType(x.Format) ?? Trim(x.Format);
                        v.Format = !def.HasValueHeader && Same(fmt, NoRestriction) ? null : fmt;   // type 7 has an optional format; type 8 needs one
                        v.Min = x.Min == 0 ? null : x.Min;
                        v.Max = x.Max == MaxTextLength ? null : x.Max;
                    }
                    rule.Values.Add(v);
                }
            }
            rule.Key = RuleKey(rule);
            return rule;
        }

        /// <summary>The values of a validated configuration as the service takes them (null = none, a Calendar).</summary>
        static List<CbtService.AttrValue> Encode(Rule r)
        {
            var t = r.Def;
            if (t.UsesDataType) return new List<CbtService.AttrValue> { new CbtService.AttrValue { Format = r.DataType, Min = r.Min ?? 0, Max = r.Max ?? MaxTextLength } };
            if (!t.UsesValues) return null;
            return r.Values.Select(v => !t.HasValueRules
                ? new CbtService.AttrValue { Value = v.Text }
                : new CbtService.AttrValue { Value = v.Text, Header = t.HasValueHeader ? v.Header : null, Format = v.Format ?? NoRestriction, Min = v.Min ?? 0, Max = v.Max ?? MaxTextLength }).ToList();
        }

        /// <summary>Whether a stored row already holds this configuration. Blank and missing texts are the same (a Text Box stores "" for value and header).</summary>
        static bool SameValues(string stored, Rule r)
        {
            var a = ParseValues(stored); var b = Encode(r) ?? new List<CbtService.AttrValue>();
            return a.Count == b.Count && a.Zip(b, (x, y) => (x.Value ?? "") == (y.Value ?? "") && (x.Header ?? "") == (y.Header ?? "") && (x.Format ?? "") == (y.Format ?? "") &&
                x.Min == y.Min && x.Max == y.Max).All(x => x);
        }

        /// <summary>Groups attribute rows into logical attributes (name + group + grouping) with their configuration rows.</summary>
        static List<Logical> BuildLogicals(IEnumerable<CbtService.AttrRow> rows)
        {
            var result = new List<Logical>();
            foreach (var g in rows.GroupBy(r => LogicalKey(r.Name, r.GroupId, r.GroupingName)))
            {
                var rs = g.OrderBy(x => x.Id).ToList();
                var l = new Logical { Id = rs[0].Id, Name = rs[0].Name, GroupId = rs[0].GroupId, Grouping = rs[0].GroupingName ?? "", Rows = rs, Rules = new List<Rule>() };
                var byKey = new Dictionary<string, Rule>();
                foreach (var r in rs)
                {
                    var rule = Decode(r);
                    Rule known;
                    if (!byKey.TryGetValue(rule.Key, out known)) { byKey[rule.Key] = rule; l.Rules.Add(rule); known = rule; }
                    known.CorporateIds.Add(r.CorporateId);
                }
                result.Add(l);
            }
            return result;
        }

        static Dictionary<string, object> ValueJson(CVal v, int index)
        {
            return new Dictionary<string, object>
            {
                { "id", index + 1 }, { "value", v.Text }, { "text", v.Text }, { "header", v.Header }, { "format", v.Format },
                { "minLength", v.Min }, { "maxLength", v.Max }, { "sortOrder", index + 1 }, { "isActive", true }
            };
        }

        static List<Dictionary<string, object>> ValuesJson(Rule r)
        {
            var uses = r.Def == null || r.Def.UsesValues;
            return uses ? r.Values.Select(ValueJson).ToList() : new List<Dictionary<string, object>>();
        }

        static List<string> CorporateNames(Logical l, DirInfo dir)
        {
            return l.Rows.Select(r => dir.CorpName(r.CorporateId)).OrderBy(x => x, StringComparer.OrdinalIgnoreCase).ToList();
        }

        /// <summary>The list row of the source's /api/attributes (and the base of the single attribute).</summary>
        static Dictionary<string, object> Summary(Logical l, DirInfo dir)
        {
            var first = FirstRule(l);
            var created = l.Rows.OrderBy(r => r.CreatedDate ?? DateTime.MaxValue).First();
            var updated = l.Rows.OrderByDescending(r => r.UpdatedDate ?? r.CreatedDate ?? DateTime.MinValue).First();
            var edited = updated.UpdatedDate.HasValue && created.CreatedDate.HasValue && updated.UpdatedDate.Value > created.CreatedDate.Value;
            var def = first == null ? null : first.Def;
            return new Dictionary<string, object>
            {
                { "id", l.Id }, { "attributeName", l.Name }, { "groupId", l.GroupId }, { "groupName", dir.GroupName(l.GroupId) },
                { "groupingId", l.Grouping.Length > 0 ? l.Grouping : null }, { "groupingName", l.Grouping.Length > 0 ? l.Grouping : null },
                { "attributeTypeId", def == null ? (int?)null : def.Id }, { "attributeType", first == null ? null : first.Type },
                { "dataType", first == null ? null : first.DataType }, { "minLength", first == null ? null : first.Min }, { "maxLength", first == null ? null : first.Max },
                { "isActive", true }, { "mappingCount", l.Rows.Count },
                { "valueCount", l.Rules.SelectMany(r => r.Values.Select(v => v.Text)).Distinct(StringComparer.OrdinalIgnoreCase).Count() },
                { "createdAt", Iso(created.CreatedDate) }, { "createdBy", created.CreatedBy },
                { "updatedAt", edited ? Iso(updated.UpdatedDate) : null }, { "updatedBy", edited ? updated.UpdatedBy : null },
                { "corporates", CorporateNames(l, dir) },
                { "attributeTypes", l.Rules.Select(r => r.Type).Distinct().ToList() }
            };
        }

        /// <summary>The single attribute of the source's Load(): the summary plus values, per-corporate mappings and the configuration rows.</summary>
        static Dictionary<string, object> LoadJson(Logical l, DirInfo dir)
        {
            var row = Summary(l, dir);
            row.Remove("corporates");
            row.Remove("attributeTypes");
            var pool = new List<CVal>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var r in l.Rules) foreach (var v in r.Values) if (seen.Add(v.Text ?? "")) pool.Add(v);
            row["values"] = pool.Select(ValueJson).ToList();
            row["mappings"] = l.Rows.Select(r =>
            {
                var rule = l.Rules.First(x => x.CorporateIds.Contains(r.CorporateId));
                return new Dictionary<string, object>
                {
                    { "id", r.Id }, { "corporateId", r.CorporateId }, { "corporateName", dir.CorpName(r.CorporateId) }, { "groupId", r.GroupId },
                    { "attributeType", rule.Type }, { "dataType", rule.DataType }, { "minLength", rule.Min }, { "maxLength", rule.Max }, { "isActive", true },
                    { "valueIds", new List<int>() }
                };
            }).ToList();
            row["rules"] = l.Rules.Select(r =>
            {
                var vals = ValuesJson(r);
                return new Dictionary<string, object>
                {
                    { "corporateIds", r.CorporateIds }, { "attributeType", r.Type }, { "dataType", r.DataType }, { "minLength", r.Min }, { "maxLength", r.Max },
                    { "numberOfValues", vals.Count }, { "values", vals }
                };
            }).ToList();
            return row;
        }

        static int? ParseId(string id)
        {
            int n;
            return int.TryParse((id ?? "").Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out n) && n > 0 ? n : (int?)null;
        }

        static AttributeError NotFound() { return new AttributeError(404, "Attribute was not found."); }

        /// <summary>The logical attribute that holds this row id (its public id or the id of any of its rows) and the rows of its group.</summary>
        static Logical ResolveSet(int id, out List<CbtService.AttrRow> groupRows)
        {
            var one = Service(() => CbtService.AttrFetch(null, null, id)).FirstOrDefault(r => r.Id == id);
            if (one == null) throw NotFound();
            groupRows = Service(() => CbtService.AttrFetch(one.GroupId));
            var set = BuildLogicals(groupRows).FirstOrDefault(l => l.Rows.Any(r => r.Id == id));
            if (set == null) throw NotFound();
            return set;
        }

        // ================================================================== reading

        public static object Get(string id)
        {
            var n = ParseId(id);
            if (!n.HasValue) throw NotFound();
            List<CbtService.AttrRow> rows;
            var set = ResolveSet(n.Value, out rows);
            return LoadJson(set, LoadDir());
        }

        static List<Logical> Filtered(AttrListArgs a, DirInfo dir)
        {
            var groupId = Trim(a.GroupId);
            if (IsAllGroup(groupId)) groupId = AllGroup;   // the attributes of every group (group ALL)
            if (Same(Trim(a.Status), "inactive")) return new List<Logical>();           // no attribute is inactive
            // the group filter goes to the service (a logical attribute lives in one group); the others are applied here, on whole attributes
            IEnumerable<Logical> q = BuildLogicals(Service(() => CbtService.AttrFetch(groupId)));
            var s = CleanText(a.Search);
            if (s != null) q = q.Where(l => (l.Name ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0);
            var name = CleanText(a.Name);
            if (name != null) q = q.Where(l => (l.Name ?? "").IndexOf(name, StringComparison.OrdinalIgnoreCase) >= 0);
            var corp = Trim(a.CorporateId);
            if (corp != null) q = q.Where(l => l.Rows.Any(r => Same(r.CorporateId, corp)));
            var grouping = Trim(a.GroupingId);
            if (grouping != null) q = q.Where(l => Same(l.Grouping, grouping));
            var type = FindType(a.AttributeType);
            if (type != null) q = q.Where(l => l.Rules.Any(r => r.Type == type.Name));
            var desc = Same(a.SortDir, "desc");
            var by = (a.SortBy ?? "").ToLowerInvariant();
            if (by.Length == 0) { by = "createdat"; desc = true; }
            Func<Logical, object> key;
            switch (by)
            {
                case "id": key = l => l.Id; break;
                case "attributename": key = l => (l.Name ?? "").ToLowerInvariant(); break;
                case "groupname": key = l => (dir.GroupName(l.GroupId) ?? "").ToLowerInvariant(); break;
                case "groupingname": key = l => l.Grouping.ToLowerInvariant(); break;
                case "attributetype": key = l => (FirstRule(l) == null ? "" : FirstRule(l).Type).ToLowerInvariant(); break;
                case "createdby": key = l => (l.Rows.OrderBy(r => r.Id).First().CreatedBy ?? "").ToLowerInvariant(); break;
                case "updatedby": key = l => (l.Rows.OrderByDescending(r => r.UpdatedDate ?? DateTime.MinValue).First().UpdatedBy ?? "").ToLowerInvariant(); break;
                case "updatedat": key = l => l.Rows.Max(r => r.UpdatedDate ?? r.CreatedDate ?? DateTime.MinValue); break;
                case "isactive": key = l => 1; break;
                default: key = l => l.Rows.Min(r => r.CreatedDate ?? DateTime.MaxValue); break;
            }
            var ordered = desc ? q.OrderByDescending(key) : q.OrderBy(key);
            return ordered.ThenByDescending(l => l.Id).ToList();
        }

        /// <summary>A page of attributes: {items, total, page, pageSize}.</summary>
        public static object ListPage(AttrListArgs a)
        {
            var dir = LoadDir();
            var all = Filtered(a, dir);
            var size = a.PageSize < 1 ? 10 : Math.Min(a.PageSize, 1000);
            var page = a.Page < 1 ? 1 : a.Page;
            var items = all.Skip((page - 1) * size).Take(size).Select(l => Summary(l, dir)).ToList();
            return new Dictionary<string, object> { { "items", items }, { "total", all.Count }, { "page", page }, { "pageSize", size } };
        }

        /// <summary>Autocomplete for Attribute Name: prefix matches first, at most <paramref name="take"/> (1..50).</summary>
        /// <summary>
        /// Attribute Name suggestions: only once a group is chosen, and only that group's names. corporateIds (comma separated) narrows them to
        /// the names those corporates have, plus the group's own ones (*GROUP), which they inherit; "*GROUP" alone = every name of the group.
        /// </summary>
        public static object Names(string search, int take, string groupId = null, string corporateIds = null)
        {
            var g = Trim(groupId);
            if (g == null) return new List<Dictionary<string, object>>();
            if (IsAllGroup(g)) g = AllGroup;
            var dir = LoadDir();
            var s = CleanText(search);
            take = Math.Max(1, Math.Min(take <= 0 ? 15 : take, 50));
            var corps = new HashSet<string>((corporateIds ?? "").Split(',').Select(x => x.Trim()).Where(x => x.Length > 0), StringComparer.OrdinalIgnoreCase);
            var wholeGroup = corps.Count == 0 || corps.Any(CbtService.IsWholeGroup);
            var rows = RowsForTyping(g).Where(r => Same(r.GroupId, g))
                .Where(r => wholeGroup || corps.Contains(r.CorporateId) || CbtService.IsWholeGroup(r.CorporateId));
            IEnumerable<Logical> q = BuildLogicals(rows);
            if (s != null) q = q.Where(l => (l.Name ?? "").IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0);
            return q.OrderBy(l => s != null && (l.Name ?? "").StartsWith(s, StringComparison.OrdinalIgnoreCase) ? 0 : 1)
                .ThenBy(l => l.Name, StringComparer.OrdinalIgnoreCase)
                .Take(take).Select(l => new Dictionary<string, object>
                {
                    { "id", l.Id }, { "name", l.Name }, { "groupId", l.GroupId }, { "groupName", dir.GroupName(l.GroupId) },
                    { "attributeType", FirstRule(l) == null ? null : FirstRule(l).Type }, { "isActive", true },
                    // where it exists: "Whole group" and / or the corporates (first few)
                    { "corporates", l.Rows.Select(r => dir.CorpName(r.CorporateId)).Distinct().OrderBy(x => x == "Whole group" ? 0 : 1).ThenBy(x => x, StringComparer.OrdinalIgnoreCase).ToList() }
                }).ToList();
        }

        static string ConflictMessage(string name, IEnumerable<Dictionary<string, object>> conflicts)
        {
            return "Attribute '" + name + "' already exists for " + string.Join("; ", conflicts.Select(c =>
                "group " + c["groupName"] + ", corporate " + string.Join(", ", (List<string>)c["corporates"])).Distinct()) + ".";
        }

        /// <summary>
        /// Duplicate check while typing. The combination name + group + corporate is unique (case-insensitive); with a groupingName the
        /// check also compares the grouping (the procedure's own rule), without it any grouping counts. corporateIds: comma separated.
        /// </summary>
        public static object CheckName(string name, string groupId, string corporateIds, string excludeId, string groupingName)
        {
            var n = CleanText(name);
            if (n == null) return new { available = false, message = "Attribute Name is required.", conflicts = new object[0] };
            if (n.Length > MaxNameLength) return new { available = false, message = "Attribute Name must not exceed " + MaxNameLength + " characters.", conflicts = new object[0] };
            var g = Trim(groupId);
            if (IsAllGroup(g)) g = AllGroup;
            var corps = (corporateIds ?? "").Split(',').Select(x => x.Trim()).Where(x => x.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
            if (g == AllGroup && corps.Count == 0) corps.Add(CbtService.WholeGroup);   // group ALL has only the group's own attribute
            var known = g != null && corps.Count > 0;
            var excl = ParseId(excludeId);
            var grouping = CleanText(groupingName);
            var dir = LoadDir();
            var conflicts = new List<Dictionary<string, object>>();
            foreach (var l in BuildLogicals(RowsForTyping(g)).Where(l => SameName(l.Name, n)).OrderBy(l => dir.GroupName(l.GroupId), StringComparer.OrdinalIgnoreCase))
            {
                if (excl.HasValue && l.Rows.Any(r => r.Id == excl.Value)) continue;
                IEnumerable<CbtService.AttrRow> mine = l.Rows;
                if (known)
                {
                    if (!Same(l.GroupId, g)) continue;
                    if (grouping != null && !Same(l.Grouping, grouping)) continue;
                    mine = l.Rows.Where(r => corps.Contains(r.CorporateId, StringComparer.OrdinalIgnoreCase));   // only the corporates that clash
                    if (!mine.Any()) continue;
                }
                conflicts.Add(new Dictionary<string, object>
                {
                    { "id", l.Id }, { "attributeName", l.Name }, { "groupId", l.GroupId }, { "groupName", dir.GroupName(l.GroupId) },
                    { "corporates", mine.Select(r => dir.CorpName(r.CorporateId)).OrderBy(x => x, StringComparer.OrdinalIgnoreCase).ToList() }
                });
                if (conflicts.Count == 10) break;
            }
            return new Dictionary<string, object>
            {
                { "available", conflicts.Count == 0 }, { "message", conflicts.Count == 0 ? null : ConflictMessage(n, conflicts) }, { "conflicts", conflicts }
            };
        }

        // ================================================================== export

        /// <summary>The attributes of the filters as a workbook (format xlsx) or CSV file; the writer of the Hierarchy downloads (Spreadsheet).</summary>
        public static HierarchyStore.FileOut Export(AttrListArgs a, string format)
        {
            var dir = LoadDir();
            var all = Filtered(a, dir);
            var headers = new[] { "Attribute ID", "Attribute Name", "Group Name", "Corporate Name", "Grouping Name", "Attribute Type", "Data Type",
                                  "Min Length", "Max Length", "Values", "Status", "Created By", "Created Date (UTC)", "Updated By", "Updated Date (UTC)" };
            var rows = all.Select(l =>
            {
                var r = Summary(l, dir);
                return new object[]
                {
                    r["id"], r["attributeName"], r["groupName"], string.Join(", ", (List<string>)r["corporates"]), r["groupingName"],
                    string.Join(", ", (List<string>)r["attributeTypes"]), r["dataType"], r["minLength"], r["maxLength"], r["valueCount"], "Active",
                    r["createdBy"], FmtDate(r["createdAt"]), r["updatedBy"], FmtDate(r["updatedAt"])
                };
            }).ToList();
            var stamp = DateTime.UtcNow.ToString("yyyyMMdd-HHmm", CultureInfo.InvariantCulture);
            if (Same(format, "csv")) return new HierarchyStore.FileOut { Name = "Attributes-" + stamp + ".csv", ContentType = "text/csv", Bytes = Spreadsheet.WriteCsv(headers, rows) };
            return new HierarchyStore.FileOut
            {
                Name = "Attributes-" + stamp + ".xlsx", ContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                Bytes = Spreadsheet.WriteXlsx("Attributes", headers, rows, new[] { 12, 30, 26, 40, 22, 30, 24, 11, 11, 9, 10, 16, 20, 16, 20 })
            };
        }

        static string FmtDate(object iso)
        {
            DateTime d;
            return iso is string && DateTime.TryParse((string)iso, CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out d)
                ? d.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture) : null;
        }

        // ================================================================== validation (no service calls)

        class CleanAttribute
        {
            public string Name, GroupId, GroupingName;
            public List<Rule> Rules = new List<Rule>();
        }

        static void ValidateLengths(Problems v, string p, int? min, int? max)
        {
            var limit = MaxTextLength;
            if (min.HasValue && (min < 0 || min > limit)) v.Add(p + "minLength", "Minimum Length must be between 0 and " + limit + ".");
            if (max.HasValue && (max < 1 || max > limit)) v.Add(p + "maxLength", "Maximum Length must be between 1 and " + limit + ".");
            if (min.HasValue && max.HasValue && min >= 0 && max >= 1 && min > max) v.Add(p + "maxLength", "Maximum Length must be greater than or equal to Minimum Length.");
        }

        /// <summary>Field-level rules of the source's Validate(). Returns the normalised attribute or throws 422 with every error.</summary>
        static CleanAttribute Validate(AttrDto dto)
        {
            var v = new Problems();
            var c = new CleanAttribute();

            c.Name = CleanText(dto.AttributeName);
            if (c.Name == null) v.Add("attributeName", "Attribute Name is required.");
            else if (c.Name.Length > MaxNameLength) v.Add("attributeName", "Attribute Name must not exceed " + MaxNameLength + " characters.");
            else if (!IsValidName(c.Name)) v.Add("attributeName", "Attribute Name must start with a letter or digit and may contain letters, digits, spaces and _ - . & ( ) / '");

            var group = Trim(dto.GroupId);
            if (dto.AllGroups == true) group = AllGroup;   // All groups: one attribute of group ALL
            if (group == null) v.Add("groupId", "Group Name is required. Select a group.");
            else c.GroupId = IsAllGroup(group) ? AllGroup : group;

            c.GroupingName = CleanText(Trim(dto.GroupingName) ?? dto.GroupingId);
            if (c.GroupingName != null && c.GroupingName.Length > MaxGroupingLength) v.Add("groupingId", "Grouping Name must not exceed " + MaxGroupingLength + " characters.");

            var rows = dto.Mappings ?? new List<AttrRuleDto>();
            if (rows.Count == 0) v.Add("mappings", "Add at least one attribute configuration row.");
            else if (rows.Count > MaxRows) v.Add("mappings", "A maximum of " + MaxRows + " configuration rows is allowed.");

            var seenCorporates = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            for (var i = 0; i < rows.Count && i < MaxRows; i++)
            {
                var m = rows[i] ?? new AttrRuleDto();
                var p = "mappings[" + i + "].";
                var rule = new Rule();

                var corps = (m.CorporateIds ?? new List<string>()).Select(Trim).Where(x => x != null && !Same(x, "ALL")).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                if (corps.Count == 0) v.Add(p + "corporateIds", "Select at least one corporate.");
                foreach (var corp in corps)
                {
                    int other;
                    if (seenCorporates.TryGetValue(corp, out other)) { v.Add(p + "corporateIds", "A corporate can appear in only one row (already in row " + (other + 1) + ")."); break; }
                    seenCorporates[corp] = i;
                }
                rule.CorporateIds = corps;

                rule.Def = FindType(m.AttributeType);
                if (string.IsNullOrWhiteSpace(m.AttributeType)) v.Add(p + "attributeType", "Attribute Type is required.");
                else if (rule.Def == null) v.Add(p + "attributeType", "Unknown attribute type.");

                if (rule.Def != null)
                {
                    rule.Type = rule.Def.Name;
                    if (rule.Def.UsesDataType)
                    {
                        rule.DataType = FindDataType(m.DataType);
                        if (string.IsNullOrWhiteSpace(m.DataType)) v.Add(p + "dataType", "Data Type is required.");
                        else if (rule.DataType == null) v.Add(p + "dataType", "Unknown data type.");
                    }
                    if (rule.Def.UsesLength)
                    {
                        ValidateLengths(v, p, m.MinLength, m.MaxLength);
                        rule.Min = m.MinLength; rule.Max = m.MaxLength;
                    }
                    if (rule.Def.UsesValues) ValidateValues(v, p, rule, m);
                }
                c.Rules.Add(rule);
            }
            v.ThrowIfAny();
            return c;
        }

        static void ValidateValues(Problems v, string p, Rule rule, AttrRuleDto m)
        {
            var type = rule.Def;
            var raw = m.Values ?? new List<AttrValueDto>();
            if (m.NumberOfValues.HasValue && m.NumberOfValues.Value != raw.Count)
                v.Add(p + "numberOfValues", "Number of Values (" + m.NumberOfValues + ") does not match the " + raw.Count + " value(s) entered.");
            if (raw.Count < type.MinValues)
                v.Add(p + "numberOfValues", type.Name + " needs at least " + type.MinValues + " value" + (type.MinValues == 1 ? "" : "s") + ".");
            if (raw.Count > MaxValues)
            {
                v.Add(p + "numberOfValues", "A maximum of " + MaxValues + " values is allowed.");
                return;
            }
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            for (var j = 0; j < raw.Count; j++)
            {
                var item = raw[j] ?? new AttrValueDto();
                var vp = p + "values[" + j + "].";
                var val = new CVal { Text = CleanText(item.Value) };
                if (val.Text == null) v.Add(vp + "value", "Value " + (j + 1) + " is required.");
                else if (val.Text.Length > MaxValueLength) v.Add(vp + "value", "Must not exceed " + MaxValueLength + " characters.");
                else if (!seen.Add(val.Text)) v.Add(vp + "value", "Duplicate value '" + Short(val.Text) + "'.");
                else if (type.HasOthersOption && string.Equals(val.Text, OthersLabel, StringComparison.OrdinalIgnoreCase))
                    v.Add(vp + "value", "'" + OthersLabel + "' is added automatically for this type.");
                else if (type.HasValueHeader && val.Text.Contains("||")) v.Add(vp + "value", "A value must not contain '||'.");

                if (type.HasValueHeader)
                {
                    val.Header = CleanText(item.Header);
                    if (val.Header == null) v.Add(vp + "header", "Attribute Header is required.");
                    else if (val.Header.Length > MaxHeaderLength) v.Add(vp + "header", "Must not exceed " + MaxHeaderLength + " characters.");
                    else if (val.Header.Contains("||")) v.Add(vp + "header", "An attribute header must not contain '||'.");
                }
                if (type.HasValueRules)
                {
                    val.Format = FindDataType(item.Format);
                    if (string.IsNullOrWhiteSpace(item.Format)) { if (type.HasValueHeader) v.Add(vp + "format", "Textbox Format is required."); }
                    else if (val.Format == null) v.Add(vp + "format", "Unknown format.");
                    ValidateLengths(v, vp, item.MinLength, item.MaxLength);
                    val.Min = item.MinLength; val.Max = item.MaxLength;
                }
                if (val.Text != null) rule.Values.Add(val);
            }
        }

        // ================================================================== checks against the service's data

        /// <summary>The group and the corporates must exist and the corporates belong to the group; replaces the ids by the directory's spelling.</summary>
        static void CheckScope(CleanAttribute c, DirInfo dir)
        {
            var v = new Problems();
            GroupInfo g;
            if (IsAllGroup(c.GroupId))
            {
                // group ALL: the attribute of every group, no corporates
                if (c.Rules.Any(r => r.CorporateIds.Any(x => !CbtService.IsWholeGroup(x))))
                    v.Add("groupId", "All groups is only for a Group-wise attribute. For corporates, select one group.");
                v.ThrowIfAny();
                return;
            }
            if (!dir.GroupById.TryGetValue(c.GroupId, out g)) v.Add("groupId", "Selected group does not exist.");
            else
            {
                c.GroupId = g.Id;
                for (var i = 0; i < c.Rules.Count; i++)
                {
                    var ids = new List<string>();
                    foreach (var corp in c.Rules[i].CorporateIds)
                    {
                        CorpInfo ci;
                        if (CbtService.IsWholeGroup(corp)) { ids.Add(corp); continue; }   // the group's own attribute
                        if (!dir.CorpById.TryGetValue(corp, out ci)) v.Add("mappings[" + i + "].corporateIds", "One or more selected corporates do not exist.");
                        else if (ci.GroupId != null && !Same(ci.GroupId, g.Id)) v.Add("mappings[" + i + "].corporateIds", "All corporates must belong to the selected group.");
                        else ids.Add(ci.Id);
                    }
                    c.Rules[i].CorporateIds = ids;
                }
            }
            v.ThrowIfAny();
        }

        /// <summary>409 when another attribute row has the same name, group, grouping and corporate (the procedure's rule).</summary>
        static void CheckDuplicates(CleanAttribute c, List<CbtService.AttrRow> groupRows, HashSet<int> own, DirInfo dir)
        {
            var corps = new HashSet<string>(c.Rules.SelectMany(r => r.CorporateIds), StringComparer.OrdinalIgnoreCase);
            var clashes = groupRows.Where(r => !own.Contains(r.Id) && SameName(r.Name, c.Name) && Same(r.GroupingName, c.GroupingName) && corps.Contains(r.CorporateId)).ToList();
            if (clashes.Count == 0) return;
            var message = "Attribute '" + c.Name + "' already exists for group " + dir.GroupName(c.GroupId) + ", corporate " +
                string.Join(", ", clashes.Select(r => dir.CorpName(r.CorporateId)).Distinct().OrderBy(x => x, StringComparer.OrdinalIgnoreCase)) + ".";
            throw new AttributeError(409, "Duplicate record found: " + message, new Dictionary<string, object> { { "attributeName", message } });
        }

        /// <summary>
        /// The attribute grouping the save needs for every corporate: spelling of an existing one is kept; a name used as a hierarchy grouping of
        /// a corporate is refused. Returns the groupings still to be created (corporate id, name, position).
        /// </summary>
        static List<Tuple<string, string, int>> PlanGroupings(CleanAttribute c, IEnumerable<string> corporates, DirInfo dir)
        {
            var todo = new List<Tuple<string, string, int>>();
            if (c.GroupingName == null) return todo;
            // T_M_HIERARCHY_ATTRIBUTE_GROUPING is a master table: one Attribute grouping of the tenant serves every group and corporate.
            // An existing one of that name is used as it is; otherwise it is created once (the corporate sent along is not stored).
            var all = Service(() => CbtService.AttrFetchGroupings(c.GroupId)).Where(g => g.Type == "A").ToList();
            var canon = all.Where(g => Same(g.Name, c.GroupingName)).Select(g => g.Name).FirstOrDefault();
            if (canon != null) { c.GroupingName = canon; return todo; }
            var first = corporates.Where(x => !CbtService.IsWholeGroup(x)).Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(x => x, StringComparer.Ordinal).FirstOrDefault();
            if (first != null) todo.Add(Tuple.Create(first, c.GroupingName, all.Select(g => g.Position).DefaultIfEmpty(0).Max() + 1));
            return todo;
        }

        /// <summary>The ids of the rows of the group that a mapping points at.</summary>
        static HashSet<int> MappedIds(string groupId)
        {
            return new HashSet<int>(Service(() => CbtService.AttrMapFetch(groupId)).Select(m => m.AttributeId));
        }

        // ================================================================== create / update (Save)

        /// <summary>The steps of a save in the order they are executed; a failure says how many were already saved.</summary>
        class Steps
        {
            public int Total, Done;
            public readonly List<string> Saved = new List<string>();
            /// <summary>How the service's field names and field-less messages are keyed for the step that runs next (null = the Create Attribute screen's).</summary>
            public Func<string, string> Field, Guess;

            public void Run(string what, Action act)
            {
                try { Service(act, Field, Guess); }
                catch (AttributeError ex) { throw Failed(what, ex.Status, ex.Message, ex.Errors); }
                catch (ServiceException ex) { throw Failed(what, ex.Status, ex.Message, null); }
                finally { ForgetTypingRows(); }   // the rows changed (or may have): the typing checks read them again
                Done++;
                Saved.Add(what);
            }

            AttributeError Failed(string what, int status, string message, Dictionary<string, object> errors)
            {
                var note = Done == 0 ? " Nothing was saved."
                    : " " + Done + " of " + Total + " change(s) were already saved (" + string.Join("; ", Saved.Take(5)) + (Saved.Count > 5 ? "; ..." : "") + "). Open the attribute again to see its current state.";
                return new AttributeError(status, what + " failed: " + message + note, errors);
            }
        }

        /// <summary>Creates the attribute (no id) or changes it (id): every row of its set is added, updated or deleted. Answers the attribute as Get does.</summary>
        public static object Save(AttrDto dto)
        {
            if (dto == null) throw new AttributeError(400, "Request body is required.");
            var editId = ParseId(dto.Id);
            if (!string.IsNullOrWhiteSpace(dto.Id) && !editId.HasValue) throw NotFound();

            var clean = Validate(dto);
            var dir = LoadDir();
            CheckScope(clean, dir);

            Logical old = null;
            List<CbtService.AttrRow> oldGroupRows = null;
            if (editId.HasValue) old = ResolveSet(editId.Value, out oldGroupRows);

            var groupRows = old != null && Same(old.GroupId, clean.GroupId) ? oldGroupRows : Service(() => CbtService.AttrFetch(clean.GroupId));
            var allCorps = clean.Rules.SelectMany(r => r.CorporateIds).ToList();
            var groupings = PlanGroupings(clean, allCorps, dir);
            CheckDuplicates(clean, groupRows, old == null ? new HashSet<int>() : new HashSet<int>(old.Rows.Select(r => r.Id)), dir);

            var steps = new Steps();
            var updates = new List<Tuple<CbtService.AttrRow, Rule>>();
            var inserts = new List<Tuple<Rule, List<string>>>();   // rule and the corporates still to be added
            var deletes = new List<CbtService.AttrRow>();

            if (old == null)
            {
                foreach (var r in clean.Rules) inserts.Add(Tuple.Create(r, r.CorporateIds.ToList()));
            }
            else
            {
                var mapped = MappedIds(old.GroupId);
                var problems = new Problems();
                var oldByCorp = old.Rows.ToDictionary(r => r.CorporateId, StringComparer.OrdinalIgnoreCase);
                var targetCorps = new HashSet<string>(allCorps, StringComparer.OrdinalIgnoreCase);
                foreach (var r in clean.Rules)
                {
                    var add = new List<string>();
                    foreach (var corp in r.CorporateIds)
                    {
                        CbtService.AttrRow row;
                        if (!oldByCorp.TryGetValue(corp, out row)) { add.Add(corp); continue; }
                        var same = string.Equals(row.Name, clean.Name, StringComparison.Ordinal) && string.Equals(row.GroupingName ?? "", clean.GroupingName ?? "", StringComparison.Ordinal) &&
                            string.Equals(row.Type, r.Type, StringComparison.Ordinal) && SameValues(row.Values, r);
                        if (same) continue;
                        if (mapped.Contains(row.Id) && !Same(row.GroupingName, clean.GroupingName))
                            problems.Add("groupingId", "This attribute is mapped. Delete its mapping before changing its Group, Corporate or Grouping Name.");
                        updates.Add(Tuple.Create(row, r));
                    }
                    if (add.Count > 0) inserts.Add(Tuple.Create(r, add));
                }
                foreach (var row in old.Rows.Where(r => !targetCorps.Contains(r.CorporateId)))
                {
                    if (mapped.Contains(row.Id))
                        problems.Add("mappings", "Corporate " + dir.CorpName(row.CorporateId) + " cannot be removed: this attribute is mapped for it. Delete its mapping first.");
                    deletes.Add(row);
                }
                problems.ThrowIfAny(409, "This attribute is mapped. Delete its mapping first.");
            }

            steps.Total = groupings.Count + updates.Count + inserts.Sum(i => 1) + deletes.Count;
            // 1. groupings the save needs   2. changed rows   3. added corporates (one call per configuration row)   4. removed corporates last
            foreach (var g in groupings)
            {
                var gt = g;
                steps.Run("Creating grouping '" + gt.Item2 + "'", () => CbtService.AttrGroupingInsert(gt.Item2, "A", clean.GroupId, gt.Item1, gt.Item3));
            }
            foreach (var u in updates)
            {
                var row = u.Item1; var rule = u.Item2;
                steps.Run("Updating the attribute for " + dir.CorpName(row.CorporateId),
                    () => CbtService.AttrUpdate(row.Id, clean.Name, clean.GroupId, row.CorporateId, clean.GroupingName, rule.Type, Encode(rule)));
            }
            foreach (var ins in inserts)
            {
                var rule = ins.Item1; var corps = ins.Item2;
                steps.Run("Adding the attribute for " + string.Join(", ", corps.Select(dir.CorpName).Take(3)) + (corps.Count > 3 ? " and " + (corps.Count - 3) + " more" : ""),
                    () => CbtService.AttrInsert(clean.Name, clean.GroupId, corps, clean.GroupingName, rule.Type, Encode(rule)));
            }
            foreach (var row in deletes)
                steps.Run("Removing the attribute from " + dir.CorpName(row.CorporateId), () => CbtService.AttrDelete(row.Id));

            var rows = Service(() => CbtService.AttrFetch(clean.GroupId));
            var key = LogicalKey(clean.Name, clean.GroupId, clean.GroupingName);
            var saved = BuildLogicals(rows).FirstOrDefault(l => LogicalKey(l.Name, l.GroupId, l.Grouping) == key);
            if (saved == null) throw new AttributeError(500, "The attribute was saved but could not be read back. Reload the list.");
            return LoadJson(saved, dir);
        }

        /// <summary>
        /// Create Attribute: every configuration is an attribute of its own (its name, type and rules) for the same group, corporates and grouping.
        /// All of them are checked first (fields, a name entered twice, the group and corporates, the grouping, names that already exist); nothing
        /// is saved while any is refused. Then they are created one after another through the CBT service, as Save does.
        /// Error keys: mappings[i].attributeName, mappings[i].attributeType, ... for configuration i; corporateIds for the shared corporates.
        /// Answers { created: [attribute, ...], count }.
        /// </summary>
        public static object SaveMany(AttrDto dto)
        {
            if (dto == null) throw new AttributeError(400, "Request body is required.");
            if (!string.IsNullOrWhiteSpace(dto.Id)) throw new AttributeError(400, "Several attributes can only be created together, not edited.");
            var items = (dto.Attributes ?? new List<AttrDto>()).Select(a => a ?? new AttrDto()).ToList();
            if (items.Count == 0)
                throw new AttributeError(422, "Validation failed.", new Dictionary<string, object> { { "mappings", "Add at least one attribute configuration." } });
            if (items.Count > MaxRows)
                throw new AttributeError(422, "Validation failed.", new Dictionary<string, object> { { "mappings", "A maximum of " + MaxRows + " configurations is allowed." } });

            // All groups (Group-wise only): each configuration is saved once, as an attribute of group ALL (every group).
            var dir = LoadDir();
            var all = dto.AllGroups == true || IsAllGroup(dto.GroupId);
            if (all && items.Any(it => (it.Mappings ?? new List<AttrRuleDto>()).Any(m => m == null || (m.CorporateIds ?? new List<string>()).Any(c => !CbtService.IsWholeGroup(c)))))
                throw new AttributeError(422, "Validation failed.", new Dictionary<string, object> { { "groupId", "All groups is only for a Group-wise attribute. For corporates, select one group." } });
            var targets = new List<string> { all ? AllGroup : dto.GroupId };

            // ---- 1. check every configuration (of every group) before saving any
            var problems = new Problems();
            var copies = new List<KeyValuePair<int, AttrDto>>();   // configuration index, the attribute to create
            foreach (var groupId in targets)
            {
                var prefix = "";
                var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                List<CbtService.AttrRow> groupRows = null;
                var groupingsChecked = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                for (var i = 0; i < items.Count; i++)
                {
                    // each configuration has its own grouping name (none given: the form's, if any)
                    var own = !string.IsNullOrWhiteSpace(items[i].GroupingName) || !string.IsNullOrWhiteSpace(items[i].GroupingId);
                    var one = new AttrDto
                    {
                        AttributeName = items[i].AttributeName, GroupId = groupId, AllGroups = false,
                        GroupingId = own ? items[i].GroupingId : dto.GroupingId, GroupingName = own ? items[i].GroupingName : dto.GroupingName,
                        IsActive = dto.IsActive, Mappings = items[i].Mappings
                    };
                    copies.Add(new KeyValuePair<int, AttrDto>(i, one));
                    try
                    {
                        var clean = Validate(one);
                        // the same name may be used again under another grouping name (the procedure's duplicate rule)
                        if (!seen.Add(clean.Name + "|" + (clean.GroupingName ?? "")))
                        { problems.Add(ItemKey(i, "attributeName"), "This name is entered more than once for the same grouping name."); continue; }
                        CheckScope(clean, dir);
                        if (groupRows == null) groupRows = Service(() => CbtService.AttrFetch(clean.GroupId));
                        if (groupingsChecked.Add(clean.GroupingName ?? "")) PlanGroupings(clean, clean.Rules.SelectMany(r => r.CorporateIds), dir);
                        CheckDuplicates(clean, groupRows, new HashSet<int>(), dir);
                    }
                    catch (AttributeError ex)
                    {
                        if (ex.Errors.Count == 0) problems.Add(ItemKey(i, "attributeName"), prefix + ex.Message);
                        foreach (var e in ex.Errors) problems.Add(ItemKey(i, e.Key), prefix + Convert.ToString(e.Value));
                    }
                }
            }
            var clash = problems.Map.Values.Any(v => Convert.ToString(v).Contains("already exists"));
            problems.ThrowIfAny(clash ? 409 : 422, clash ? "An attribute name already exists. Nothing was saved." : "Validation failed. Nothing was saved.");

            // ---- 2. create them one after another
            var created = new List<object>();
            var savedNames = new List<string>();
            foreach (var c in copies)
            {
                var i = c.Key; var one = c.Value;
                var label = CleanText(one.AttributeName);
                try { created.Add(Save(one)); savedNames.Add(label); }
                catch (AttributeError ex)
                {
                    var done = savedNames.Count == 0 ? "" : savedNames.Count + " of " + copies.Count + " attributes were already created (" + string.Join(", ", savedNames.Take(10)) + (savedNames.Count > 10 ? ", ..." : "") + "). ";
                    var errors = new Dictionary<string, object>();
                    foreach (var e in ex.Errors) { var k = ItemKey(i, e.Key); if (!errors.ContainsKey(k)) errors[k] = e.Value; }
                    throw new AttributeError(ex.Status, done + "Configuration " + (i + 1) + " ('" + label + "'): " + ex.Message, errors);
                }
            }
            return new Dictionary<string, object> { { "created", created }, { "count", created.Count }, { "allGroups", all } };
        }

        /// <summary>The form's key of an error of configuration i (that configuration was checked as a one-row attribute).</summary>
        static string ItemKey(int i, string key)
        {
            const string first = "mappings[0].";
            if (key == "attributeName" || key == "groupingId") return "mappings[" + i + "]." + key;
            if (key.StartsWith(first + "corporateIds", StringComparison.Ordinal)) return "corporateIds";
            if (key.StartsWith(first, StringComparison.Ordinal)) return "mappings[" + i + "]." + key.Substring(first.Length);
            return key;
        }

        // ================================================================== delete / dependencies

        static List<object> Dependencies(Logical l, HashSet<int> mapped)
        {
            var n = l.Rows.Count(r => mapped.Contains(r.Id));
            var list = new List<object>();
            if (n > 0) list.Add(new Dictionary<string, object>
            {
                { "table", "T_M_ATTRIBUTE_MAPPING_V1" }, { "column", "ATM_DATA_ID" }, { "count", n }, { "label", "Attribute Mapping (corporate mappings)" }
            });
            return list;
        }

        /// <summary>What a delete would remove, and whether a mapping still points at the attribute.</summary>
        public static object DependenciesOf(string id)
        {
            var n = ParseId(id);
            if (!n.HasValue) throw NotFound();
            List<CbtService.AttrRow> rows;
            var set = ResolveSet(n.Value, out rows);
            var refs = Dependencies(set, MappedIds(set.GroupId));
            return new Dictionary<string, object>
            {
                { "id", set.Id }, { "attributeName", set.Name }, { "isActive", true }, { "mappingCount", set.Rows.Count },
                { "valueCount", set.Rules.SelectMany(r => r.Values.Select(v => v.Text)).Distinct(StringComparer.OrdinalIgnoreCase).Count() },
                { "referenced", refs.Count > 0 }, { "dependencies", refs }
            };
        }

        /// <summary>Deletes every row of the attribute (soft delete). A mapped attribute is refused with its dependencies, nothing is deleted.</summary>
        public static object Delete(string id)
        {
            var n = ParseId(id);
            if (!n.HasValue) throw NotFound();
            List<CbtService.AttrRow> groupRows;
            var set = ResolveSet(n.Value, out groupRows);
            var refs = Dependencies(set, MappedIds(set.GroupId));
            if (refs.Count > 0)
                throw new AttributeError(409, "Attribute '" + set.Name + "' is mapped. Delete its mapping first.",
                    new Dictionary<string, object> { { "dependencies", refs }, { "canDeactivate", false } });
            var steps = new Steps { Total = set.Rows.Count };
            var dir = LoadDir();
            foreach (var row in set.Rows)
            {
                var r = row;
                steps.Run("Deleting the attribute of " + dir.CorpName(r.CorporateId), () => CbtService.AttrDelete(r.Id));
            }
            return new Dictionary<string, object> { { "id", set.Id }, { "deleted", true } };
        }
    }
}

