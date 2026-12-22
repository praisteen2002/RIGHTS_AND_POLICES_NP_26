using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace Rights_And_Polices.Models
{
    // ======================================================================
    // Attribute Mapping tab (api/user/corporate-attribute-mapping/manage -> T_M_ATTRIBUTE_MAPPING_V1), the second half of AttributeStore.
    // One mapping = one corporate + one attribute row of that corporate (ATT_DATA_ID), with its scope (App Type, Booking Type, Products, Airport Type)
    // and its capture rules. Fields map 1:1 to the ATM_* columns: non-compliance = ATM_COMPLIANCE, outside policy = ATM_POLICY, billable /
    // non billable = ATM_BILLABLE "Y|N", RM element = ATM_RM_ELEMENT. A mapping always stores its attribute's own grouping name.
    // The screen shows product names and airport names (ALL / Domestic / International); the procedure takes PRD_ID codes and ALL / D / I.
    // The procedure keeps no row version: the screen's "version" is a hash of the row as loaded, compared again before a change is applied.
    // ======================================================================

    public static partial class AttributeStore
    {
        public const int MaxMapRowsPerCorporate = 500, MaxMapListRows = 2000, MaxMapInsertRows = 200;

        const string DuplicateMessage = "This attribute is already mapped. Please select a different attribute.";
        const string StaleRow = "This mapping was changed by another user. Undo your change to it, then save the rest or click Get to see the latest record.";

        static readonly string[] AppTypes = { "ALL", "CBT", "INDESK" };

        static readonly string[] BookingTypes =
        {
            "ALL", "Accounting", "Ticketing", "Trip", "Manualticket", "Cancellation", "Reschedule",
            "Booking/XXNL", "Booking/Reissue", "Book/XXNL/Reissue"
        };

        static readonly Regex KeyRx = new Regex(@"^[A-Za-z0-9_\-]{1,40}$");

        static string Pick(string[] list, string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return null;
            return list.FirstOrDefault(x => string.Equals(x, value.Trim(), StringComparison.OrdinalIgnoreCase));
        }

        // ------------------------------------------------------------------ products and airports (names for the screen, codes for the procedure)

        class MapMeta
        {
            public List<string> ProductIds = new List<string> { "ALL" }, ProductNames = new List<string> { "ALL" };
            public List<string> AirportIds = new List<string> { "ALL" }, AirportNames = new List<string> { "ALL" };
            public Dictionary<string, string> ProductIdByName = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "ALL", "ALL" } };
            public Dictionary<string, string> ProductNameById = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "ALL", "ALL" } };
            public Dictionary<string, string> AirportIdByName = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "ALL", "ALL" } };
            public Dictionary<string, string> AirportNameById = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "ALL", "ALL" } };
            public DateTime At;
        }

        static readonly ConcurrentDictionary<string, MapMeta> MetaCache = new ConcurrentDictionary<string, MapMeta>();
        static readonly TimeSpan MetaTtl = TimeSpan.FromMinutes(5);

        static MapMeta LoadMapMeta()
        {
            var key = CbtService.SessionKey();
            MapMeta m;
            if (MetaCache.TryGetValue(key, out m) && DateTime.UtcNow - m.At < MetaTtl) return m;
            m = new MapMeta { At = DateTime.UtcNow };
            foreach (var p in MapOptionsRecent("PRODUCT").Where(p => !Same(p.Id, "ALL")))
            {
                var name = Trim(p.Name) ?? p.Id;
                if (m.ProductIdByName.ContainsKey(name)) name = name + " (" + p.Id + ")";
                m.ProductIds.Add(p.Id); m.ProductNames.Add(name);
                m.ProductIdByName[name] = p.Id; m.ProductNameById[p.Id] = name;
            }
            foreach (var a in MapOptionsRecent("AIRPORT").Where(a => !Same(a.Id, "ALL")))
            {
                var name = Trim(a.Name) ?? a.Id;
                if (m.AirportIdByName.ContainsKey(name)) name = name + " (" + a.Id + ")";
                m.AirportIds.Add(a.Id); m.AirportNames.Add(name);
                m.AirportIdByName[name] = a.Id; m.AirportNameById[a.Id] = name;
            }
            if (MetaCache.Count > 200) MetaCache.Clear();
            MetaCache[key] = m;
            return m;
        }

        /// <summary>The product names / codes the user picked as the procedure's text: "ALL" or PRD_IDs in the product list's order; null = an unknown product, "" = none.</summary>
        static string NormaliseProducts(MapMeta meta, IEnumerable<string> values)
        {
            var picked = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var raw in values ?? Enumerable.Empty<string>())
            {
                var x = Trim(raw);
                if (x == null) continue;
                string id;
                if (!meta.ProductIdByName.TryGetValue(x, out id))
                {
                    if (!meta.ProductNameById.ContainsKey(x)) return null;
                    id = x;
                }
                picked.Add(id);
            }
            if (picked.Contains("ALL")) return "ALL";
            return string.Join(",", meta.ProductIds.Where(picked.Contains));
        }

        static string PickAirport(MapMeta meta, string text)
        {
            var x = Trim(text);
            if (x == null) return null;
            string id;
            if (meta.AirportIdByName.TryGetValue(x, out id)) return id;
            return meta.AirportIds.FirstOrDefault(a => Same(a, x));
        }

        /// <summary>The booking types picked as the procedure's text: "ALL" or the types in list order, comma-separated; null = one not in the list, "" = none.</summary>
        static string NormaliseBookingTypes(IEnumerable<string> values)
        {
            var picked = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var raw in values ?? Enumerable.Empty<string>())
            {
                var x = Trim(raw);
                if (x == null) continue;
                var name = Pick(BookingTypes, x);
                if (name == null) return null;
                picked.Add(name);
            }
            if (picked.Contains("ALL") || BookingTypes.Skip(1).All(picked.Contains)) return picked.Count == 0 ? "" : "ALL";
            return string.Join(",", BookingTypes.Where(picked.Contains));
        }

        /// <summary>The booking types of a stored mapping, for the screen: "ALL" or the names.</summary>
        static List<string> BookingTypeList(string stored)
        {
            var list = (stored ?? "").Split(',').Select(Trim).Where(x => x != null).Select(x => Pick(BookingTypes, x) ?? x).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
            return list.Count == 0 || list.Any(x => Same(x, "ALL")) ? new List<string> { "ALL" } : list;
        }

        static string ProductSetKey(string products)
        {
            var parts = (products ?? "").Split(',').Select(Trim).Where(x => x != null).Select(x => x.ToUpperInvariant()).Distinct().OrderBy(x => x, StringComparer.Ordinal).ToList();
            return parts.Contains("ALL") ? "ALL" : string.Join(",", parts);
        }

        /// <summary>The fixed option lists of the Mapping grid (source: AttributeMappingCatalog.Describe), with products and airports of the service.</summary>
        public static object MappingMeta()
        {
            var m = LoadMapMeta();
            return new Dictionary<string, object>
            {
                { "appTypes", AppTypes }, { "bookingTypes", BookingTypes }, { "products", m.ProductNames }, { "airportTypes", m.AirportNames },
                { "customInfo", Enumerable.Range(1, 10).ToArray() }, { "maxRows", MaxMapRowsPerCorporate },
                { "exclusive", Array.Empty<string[]>() },
                { "productOptions", m.ProductIds.Select((id, i) => new Dictionary<string, object> { { "id", id }, { "name", m.ProductNames[i] } }).ToList() },
                { "airportOptions", m.AirportIds.Select((id, i) => new Dictionary<string, object> { { "id", id }, { "name", m.AirportNames[i] } }).ToList() }
            };
        }

        // ------------------------------------------------------------------ rows and attributes of a corporate

        class ApplAttr
        {
            public int Id;
            public string Name, Type, Grouping, GroupId;
            public bool Own;   // the corporate's own attribute (not the group's)
            public List<string> Values = new List<string>();
        }

        /// <summary>
        /// The attributes a corporate may map: its own attribute rows (every one is active), with their dropdown values.
        /// Without a corporate (a group mapping): one attribute per name, the group's own first, so the group maps e.g. COST CENTER
        /// once as a Text Box while one corporate overrides it with its own COST CENTER as a Drop Down.
        /// </summary>
        static List<ApplAttr> LoadApplicable(string groupId, string corporateId)
        {
            var all = Service(() => CbtService.AttrFetch(groupId, corporateId)).Where(r => groupId == null || Same(r.GroupId, groupId)).ToList();
            if (groupId != null && !IsAllGroup(groupId))
            {
                var mine = new HashSet<string>(all.Where(r => CbtService.IsWholeGroup(r.CorporateId)).Select(r => NameKey(r.Name)));
                all.AddRange(Service(() => CbtService.AttrFetch(AllGroup)).Where(r => IsAllGroup(r.GroupId) && CbtService.IsWholeGroup(r.CorporateId) && !mine.Contains(NameKey(r.Name))));
            }
            IEnumerable<CbtService.AttrRow> found;
            if (corporateId != null)
            {
                // a corporate: its own attributes, and the group's attributes of the names it has none of
                var own = all.Where(r => Same(r.CorporateId, corporateId)).ToList();
                var names = new HashSet<string>(own.Select(r => NameKey(r.Name)));
                found = own.Concat(all.Where(r => CbtService.IsWholeGroup(r.CorporateId) && !names.Contains(NameKey(r.Name))));
            }
            else
            {
                // a group: each attribute name once. The group's own attribute (Create Attribute, Attribute For: Group) when it has one,
                // else the oldest of its corporates' attributes of that name. A corporate whose own attribute of the name differs
                // (e.g. a Drop Down where the group has a Text Box) gets its own type through its corporate override, not a second entry here.
                found = all.Where(r => !string.IsNullOrEmpty(r.CorporateId))
                    .GroupBy(r => NameKey(r.Name))
                    .Select(g => g.OrderBy(r => CbtService.IsWholeGroup(r.CorporateId) ? 0 : 1).ThenBy(r => r.Id).First());
            }
            return found.Select(r =>
            {
                var rule = Decode(r);
                return new ApplAttr
                {
                    Id = r.Id, Name = r.Name, Type = rule.Type, Grouping = r.GroupingName ?? "", GroupId = r.GroupId, Own = corporateId != null && Same(r.CorporateId, corporateId),
                    Values = rule.Def == null || rule.Def.UsesValues ? rule.Values.Select(v => v.Text).ToList() : new List<string>()
                };
            }).OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase).ThenBy(a => a.Id).ToList();
        }

        static List<Dictionary<string, object>> ApplicableJson(List<ApplAttr> list)
        {
            return list.Select(a => new Dictionary<string, object>
            {
                { "id", a.Id }, { "name", a.Name }, { "attributeType", a.Type }, { "allGroups", false },
                { "groupingId", a.Grouping.Length > 0 ? a.Grouping : null }, { "groupingName", a.Grouping.Length > 0 ? a.Grouping : null }, { "values", a.Values }
            }).ToList();
        }

        static Dictionary<string, object> CorporateJson(CorpInfo c, DirInfo dir)
        {
            return new Dictionary<string, object>
            {
                { "id", c.Id }, { "name", c.Name }, { "code", c.Code }, { "groupId", c.GroupId }, { "groupName", dir.GroupName(c.GroupId) }, { "isActive", true }
            };
        }

        static CorpInfo FindCorporate(DirInfo dir, string id)
        {
            CorpInfo c;
            if (id == null || !dir.CorpById.TryGetValue(id, out c)) throw new AttributeError(404, "Corporate was not found.");
            return c;
        }

        /// <summary>A number that changes when the row (or its update time) does: the screen sends it back to show the row was not changed meanwhile.</summary>
        static int MapVersion(CbtService.AttrMapRow m)
        {
            var s = string.Join("|", m.Id, m.AttributeId, m.AppType, m.BookingType, m.Products, m.Airport, m.Mandatory, m.Compliance, m.Policy, m.PnrWise, m.PaxWise,
                m.Billable, m.CustomInfo, m.RmElement, m.GroupingName, m.Order, m.UpdatedDate.HasValue ? m.UpdatedDate.Value.Ticks : 0);
            unchecked
            {
                uint h = 2166136261;
                foreach (var ch in s) { h ^= ch; h *= 16777619; }
                return (int)(h & 0x7FFFFFFF);
            }
        }

        static bool Y(string s) { return string.Equals((s ?? "").Trim(), "Y", StringComparison.OrdinalIgnoreCase); }
        static string YN(bool b) { return b ? "Y" : "N"; }

        static Dictionary<string, object> MapRowJson(CbtService.AttrMapRow m, MapMeta meta, DirInfo dir, bool applicable)
        {
            var corp = dir.CorpById.ContainsKey(m.CorporateId ?? "") ? dir.CorpById[m.CorporateId] : null;
            var parts = (m.Billable ?? "").Split('|');
            var prods = (m.Products ?? "").Split(',').Select(Trim).Where(x => x != null).ToList();
            var products = prods.Count == 0 || prods.Any(p => Same(p, "ALL")) ? new List<string> { "ALL" }
                : prods.Select(p => { string n; return meta.ProductNameById.TryGetValue(p, out n) ? n : p; }).ToList();
            string airport;
            if (!meta.AirportNameById.TryGetValue(m.Airport ?? "ALL", out airport)) airport = m.AirportName ?? m.Airport ?? "ALL";
            int info;
            return new Dictionary<string, object>
            {
                { "id", m.Id }, { "version", MapVersion(m) }, { "sortOrder", m.Order },
                { "corporateId", m.CorporateId }, { "corporateName", m.CorporateName ?? (corp == null ? m.CorporateId : corp.Name) },
                { "corporateCode", corp == null ? null : corp.Code }, { "corporateGroupName", m.GroupName ?? dir.GroupName(m.GroupId) },
                { "attributeId", m.AttributeId }, { "attributeName", m.AttributeName }, { "attributeType", m.AttributeType }, { "applicable", applicable },
                { "appType", m.AppType }, { "bookingType", BookingTypeList(m.BookingType) }, { "products", products }, { "airportType", airport },
                { "customInfo", int.TryParse(m.CustomInfo, NumberStyles.None, CultureInfo.InvariantCulture, out info) ? (int?)info : null },
                { "nonCompliance", Y(m.Compliance) }, { "outsidePolicy", Y(m.Policy) }, { "billable", parts.Length > 0 && Y(parts[0]) }, { "nonBillable", parts.Length > 1 && Y(parts[1]) },
                { "mandatory", Y(m.Mandatory) }, { "pnrWise", Y(m.PnrWise) }, { "paxWise", Y(m.PaxWise) }, { "rmElement", Y(m.RmElement) },
                { "groupingId", Trim(m.GroupingName) }, { "groupingName", Trim(m.GroupingName) },
                { "createdAt", Iso(m.CreatedDate) }, { "createdBy", m.CreatedBy }, { "updatedAt", Iso(m.UpdatedDate) }, { "updatedBy", m.UpdatedBy }
            };
        }

        static List<CbtService.AttrMapRow> LoadMappings(CorpInfo corp)
        {
            return Service(() => CbtService.AttrMapFetch(corp.GroupId, corp.Id)).Where(m => Same(m.CorporateId, corp.Id)).OrderBy(m => m.Order).ThenBy(m => m.Id).ToList();
        }

        /// <summary>The group's own mappings (no corporate): every corporate of the group inherits them, unless it maps the same attribute itself.</summary>
        static List<CbtService.AttrMapRow> LoadGroupMappings(string groupId)
        {
            return Service(() => CbtService.AttrMapFetch(groupId, null, true)).Where(m => string.IsNullOrEmpty(m.CorporateId) && Same(m.GroupId, groupId))
                .OrderBy(m => m.Order).ThenBy(m => m.Id).ToList();
        }

        static bool IsGroupScope(string scope) { return Same(Trim(scope), "GROUP"); }

        /// <summary>Whose mappings a call reads or saves: one corporate, or a whole group (Scope GROUP).</summary>
        class MapTarget
        {
            public bool IsGroup;
            public string GroupId, CorporateId;
            public CorpInfo Corp;
            public GroupInfo Group;
        }

        static MapTarget ResolveTarget(DirInfo dir, string scope, string corporateId, string groupId, string errorKey)
        {
            if (IsGroupScope(scope))
            {
                var gid = Trim(groupId);
                if (gid == null) throw new AttributeError(422, "Validation failed.", new Dictionary<string, object> { { errorKey, "Select a Group." } });
                GroupInfo g;
                if (!dir.GroupById.TryGetValue(gid, out g)) throw new AttributeError(404, "Group was not found.");
                return new MapTarget { IsGroup = true, GroupId = g.Id, Group = g };
            }
            var cid = Trim(corporateId);
            if (cid == null) throw new AttributeError(422, "Validation failed.", new Dictionary<string, object> { { errorKey, "Select a Corporate." } });
            var corp = FindCorporate(dir, cid);
            return new MapTarget { GroupId = corp.GroupId, CorporateId = corp.Id, Corp = corp };
        }

        /// <summary>The screen's "corporate" of a Get: the corporate, or for a group its name with "Whole group".</summary>
        static Dictionary<string, object> TargetJson(MapTarget t, DirInfo dir)
        {
            if (!t.IsGroup) { var j = CorporateJson(t.Corp, dir); j["scope"] = "CORPORATE"; return j; }
            return new Dictionary<string, object>
            {
                { "id", null }, { "name", t.Group.Name }, { "code", "Whole group" }, { "groupId", t.Group.Id }, { "groupName", t.Group.Name }, { "isActive", true }, { "scope", "GROUP" }
            };
        }

        static List<CbtService.AttrMapRow> LoadMappings(MapTarget t) { return t.IsGroup ? LoadGroupMappings(t.GroupId) : LoadMappings(t.Corp); }

        // NameKey (AttributeStore.cs): names match without their spaces, case ignored

        // ------------------------------------------------------------------ reading

        /// <summary>
        /// The mappings of a corporate (or, with scope GROUP, of a whole group) with its attribute list (source: GET api/attribute-mapping-rules).
        /// A corporate also gets "inherited": the group's mappings of attributes it has but does not map itself (its own mapping overrides the group's).
        /// </summary>
        public static object MappingRules(string corporateId, string groupId, string scope = null)
        {
            var dir = LoadDir();
            var t = ResolveTarget(dir, scope, corporateId, groupId, "filter");
            var meta = LoadMapMeta();
            var appl = LoadApplicable(t.GroupId, t.CorporateId);
            var applIds = new HashSet<int>(appl.Select(a => a.Id));
            var rows = !t.IsGroup && Trim(groupId) != null && t.GroupId != null && !Same(groupId, t.GroupId) ? new List<CbtService.AttrMapRow>() : LoadMappings(t);
            var truncated = rows.Count > MaxMapListRows;
            // A corporate uses its own mapping of an attribute name first; every other mapping of its group applies to it as well (inherited).
            var inherited = new List<Dictionary<string, object>>();
            var groupByName = new Dictionary<string, CbtService.AttrMapRow>();
            if (!t.IsGroup && t.GroupId != null)
            {
                var own = new HashSet<string>(rows.Select(m => NameKey(m.AttributeName)));
                // the corporate's own attribute of a name: an inherited group mapping of that name captures it with the corporate's type
                var ownAttr = appl.Where(a => a.Own).GroupBy(a => NameKey(a.Name)).ToDictionary(g => g.Key, g => g.OrderBy(a => a.Id).First());
                try
                {
                    foreach (var m in LoadGroupMappings(t.GroupId))
                    {
                        var key = NameKey(m.AttributeName);
                        if (!groupByName.ContainsKey(key)) groupByName[key] = m;
                        if (own.Contains(key)) continue;
                        var j = MapRowJson(m, meta, dir, true);
                        j["inherited"] = true;
                        ApplAttr mine;
                        if (ownAttr.TryGetValue(key, out mine))
                        {
                            j["groupAttributeType"] = m.AttributeType;
                            j["attributeType"] = mine.Type;   // the corporate's own attribute (e.g. Drop Down) is used, not the group's (Text Box)
                        }
                        inherited.Add(j);
                    }
                }
                catch (AttributeError) { /* a service without group mappings: nothing is inherited */ }
            }
            return new Dictionary<string, object>
            {
                { "corporate", TargetJson(t, dir) }, { "grouping", null }, { "scope", t.IsGroup ? "GROUP" : "CORPORATE" },
                { "rows", rows.Take(MaxMapListRows).Select(m =>
                    {
                        var j = MapRowJson(m, meta, dir, applIds.Contains(m.AttributeId));
                        CbtService.AttrMapRow g;
                        if (groupByName.TryGetValue(NameKey(m.AttributeName), out g)) j["overridesGroupType"] = g.AttributeType;   // this corporate's own mapping wins
                        return j;
                    }).ToList() },
                { "groupMappings", groupByName.Values.Select(m => new Dictionary<string, object> { { "attributeName", m.AttributeName }, { "attributeType", m.AttributeType } }).ToList() },
                { "inherited", inherited },
                { "truncated", truncated }, { "maxRows", MaxMapListRows }, { "attributes", ApplicableJson(appl) }
            };
        }

        /// <summary>For one corporate (or, with scope GROUP, a whole group): the attributes it may map (with their values) and its default grouping (the one most of its attributes use).</summary>
        public static object MappingCorporateOptions(string corporateId, string groupId = null, string scope = null)
        {
            var dir = LoadDir();
            var t = ResolveTarget(dir, scope, corporateId, groupId, "corporateId");
            var appl = LoadApplicable(t.GroupId, t.CorporateId);
            var top = appl.Where(a => a.Grouping.Length > 0).GroupBy(a => a.Grouping.ToUpperInvariant()).OrderByDescending(g => g.Count()).ThenBy(g => g.Key, StringComparer.Ordinal).FirstOrDefault();
            return new Dictionary<string, object>
            {
                { "corporate", TargetJson(t, dir) }, { "attributes", ApplicableJson(appl) },
                { "defaultGrouping", top == null ? null : new Dictionary<string, object> { { "id", top.First().Grouping }, { "name", top.First().Grouping }, { "source", "attributes" } } }
            };
        }

        // ------------------------------------------------------------------ Save Changes

        class MapClean
        {
            public string Key, AppType, BookingType, Products, Airport;
            public int Id, AttributeId;
            public int? CustomInfo;
            public bool NonCompliance, OutsidePolicy, Billable, NonBillable, Mandatory, PnrWise, PaxWise, RmElement;
        }

        /// <summary>Field rules and mutually exclusive flags of one row (no service call). Error keys are prefix + field.</summary>
        static MapClean ValidateMapRow(AttrMapRowDto d, Problems v, string prefix, MapMeta meta)
        {
            var c = new MapClean
            {
                AppType = Pick(AppTypes, d.AppType), BookingType = NormaliseBookingTypes(d.BookingType), Airport = PickAirport(meta, d.AirportType), CustomInfo = d.CustomInfo,
                NonCompliance = d.NonCompliance, OutsidePolicy = d.OutsidePolicy, Billable = d.Billable, NonBillable = d.NonBillable,
                Mandatory = d.Mandatory, PnrWise = d.PnrWise, PaxWise = d.PaxWise, RmElement = d.RmElement
            };
            if (!d.AttributeId.HasValue || d.AttributeId.Value <= 0) v.Add(prefix + "attributeId", "Attribute Name is required.");
            else c.AttributeId = d.AttributeId.Value;
            if (c.AppType == null) v.Add(prefix + "appType", string.IsNullOrWhiteSpace(d.AppType) ? "App Type is required." : "Select a valid App Type.");
            if (c.BookingType == null) v.Add(prefix + "bookingType", "Select a valid Booking Type.");
            else if (c.BookingType.Length == 0) { v.Add(prefix + "bookingType", "Booking Type is required."); c.BookingType = null; }
            if (c.Airport == null) v.Add(prefix + "airportType", string.IsNullOrWhiteSpace(d.AirportType) ? "Airport Type is required." : "Select a valid Airport Type.");
            var products = NormaliseProducts(meta, d.Products);
            if (products == null) v.Add(prefix + "products", "Select valid products.");
            else if (products.Length == 0) v.Add(prefix + "products", "Select at least one product.");
            else if (products.Length > 50) v.Add(prefix + "products", "Too many products for the column (50 characters). Use ALL.");
            else c.Products = products;
            // Billing and Level are either-or (the screen locks one group while the other is on)
            if ((d.Billable || d.NonBillable) && (d.PnrWise || d.PaxWise))
                v.Add(prefix + (d.PnrWise ? "pnrWise" : "paxWise"), "Billing and Level cannot be combined: choose Billable / Non Billable, or PNR Wise / Pax Wise.");
            if (d.CustomInfo.HasValue && (d.CustomInfo.Value < 1 || d.CustomInfo.Value > 10)) v.Add(prefix + "customInfo", "Custom Info must be between 1 and 10.");
            return c;
        }

        static bool IsKey(string key) { return key != null && KeyRx.IsMatch(key); }

        static MapClean CleanFor(AttrMapRowDto d, string fallbackKey, Problems v, MapMeta meta)
        {
            var key = IsKey(d.Key) ? d.Key : fallbackKey;
            var c = ValidateMapRow(d, v, "rows." + key + ".", meta);
            c.Key = key;
            c.Id = d.Id ?? 0;
            return c;
        }

        static bool Differs(MapClean r, CbtService.AttrMapRow e, MapMeta meta)
        {
            var parts = (e.Billable ?? "").Split('|');
            int info;
            int? cur = int.TryParse(e.CustomInfo, NumberStyles.None, CultureInfo.InvariantCulture, out info) ? (int?)info : null;
            return r.AttributeId != e.AttributeId || !Same(r.AppType, e.AppType) || NormaliseBookingTypes(BookingTypeList(r.BookingType)) != NormaliseBookingTypes(BookingTypeList(e.BookingType))
                || ProductSetKey(r.Products) != ProductSetKey(e.Products) || !Same(r.Airport, e.Airport) || r.CustomInfo != cur
                || r.NonCompliance != Y(e.Compliance) || r.OutsidePolicy != Y(e.Policy) || r.Billable != (parts.Length > 0 && Y(parts[0]))
                || r.NonBillable != (parts.Length > 1 && Y(parts[1])) || r.Mandatory != Y(e.Mandatory) || r.PnrWise != Y(e.PnrWise)
                || r.PaxWise != Y(e.PaxWise) || r.RmElement != Y(e.RmElement);
        }

        static CbtService.AttrMapData MapData(MapClean c, string groupId, string corporateId, string grouping)
        {
            return new CbtService.AttrMapData
            {
                GroupId = groupId, CorporateId = corporateId, Scope = corporateId == null ? "GROUP" : null, AttributeId = c.AttributeId, GroupingName = Trim(grouping),
                AppType = c.AppType, BookingType = c.BookingType, Products = c.Products, Airport = c.Airport,
                Mandatory = YN(c.Mandatory), Compliance = YN(c.NonCompliance), Policy = YN(c.OutsidePolicy), PnrWise = YN(c.PnrWise), PaxWise = YN(c.PaxWise),
                Billable = YN(c.Billable) + "|" + YN(c.NonBillable), CustomInfo = c.CustomInfo.HasValue ? c.CustomInfo.Value.ToString(CultureInfo.InvariantCulture) : "",
                RmElement = YN(c.RmElement)
            };
        }

        /// <summary>The field of a mapping row a procedure message belongs to.</summary>
        static string GuessMapField(string message)
        {
            var m = message ?? "";
            if (m.IndexOf("App Type", StringComparison.OrdinalIgnoreCase) >= 0) return "appType";
            if (m.IndexOf("Booking Type", StringComparison.OrdinalIgnoreCase) >= 0) return "bookingType";
            if (m.IndexOf("Product", StringComparison.OrdinalIgnoreCase) >= 0) return "products";
            if (m.IndexOf("Airport", StringComparison.OrdinalIgnoreCase) >= 0) return "airportType";
            if (m.IndexOf("Custom Info", StringComparison.OrdinalIgnoreCase) >= 0) return "customInfo";
            if (m.IndexOf("Billable", StringComparison.OrdinalIgnoreCase) >= 0) return "billable";
            if (m.IndexOf("Attribute", StringComparison.OrdinalIgnoreCase) >= 0 || m.IndexOf("mapped", StringComparison.OrdinalIgnoreCase) >= 0) return "attributeId";
            return null;
        }

        /// <summary>
        /// Save Changes of one corporate: the whole set is validated first (required fields, exclusive flags, duplicate attribute, attribute of the
        /// corporate, rows unchanged since loaded), then deletes, updates and inserts are applied one by one. A failure in the middle says how many
        /// were already saved. Errors are keyed "rows.{key}.{field}". Answers {created, updated, deleted, total, rows} as the source did.
        /// </summary>
        public static object MappingChanges(AttrMapChangesDto dto)
        {
            if (dto == null) throw new AttributeError(400, "Request body is required.");
            var inserts = dto.Inserts ?? new List<AttrMapRowDto>();
            var updates = dto.Updates ?? new List<AttrMapRowDto>();
            var deletes = dto.Deletes ?? new List<AttrMapRowDto>();
            if (inserts.Count + updates.Count + deletes.Count == 0) throw new AttributeError(422, "There are no changes to save.");
            if (inserts.Concat(updates).Concat(deletes).Any(r => r == null)) throw new AttributeError(400, "Rows must not be empty.");
            if (!IsGroupScope(dto.Scope) && Trim(dto.CorporateId) == null)
                throw new AttributeError(422, "Validation failed.", new Dictionary<string, object> { { "corporateId", "Corporate is required." } });
            if (inserts.Count > MaxMapInsertRows) throw new AttributeError(422, "At most " + MaxMapInsertRows + " new mappings can be saved at once.");
            if (updates.Count + deletes.Count > MaxMapListRows) throw new AttributeError(422, "At most " + MaxMapListRows + " mappings can be changed at once.");
            var saved = updates.Concat(deletes).ToList();
            if (saved.Any(r => !r.Id.HasValue || !r.Version.HasValue)) throw new AttributeError(400, "The id and version of every changed mapping are required.");
            if (saved.Select(r => r.Id.Value).Distinct().Count() != saved.Count) throw new AttributeError(400, "A mapping can be changed only once per save.");
            if (inserts.Any(r => r.Id.HasValue)) throw new AttributeError(400, "A new mapping must not have an id.");

            var dir = LoadDir();
            var t = ResolveTarget(dir, dto.Scope, dto.CorporateId, dto.GroupId, "corporateId");
            var meta = LoadMapMeta();
            var v = new Problems();
            var toInsert = inserts.Select((d, i) => CleanFor(d, "n" + i, v, meta)).ToList();
            var toUpdate = updates.Select((d, i) => CleanFor(d, "u" + i, v, meta)).ToList();
            v.ThrowIfAny();

            var appl = LoadApplicable(t.GroupId, t.CorporateId);
            var applById = appl.ToDictionary(a => a.Id);
            var groupId = t.GroupId ?? appl.Select(a => a.GroupId).FirstOrDefault();
            var corpId = t.CorporateId;   // null: a mapping of the whole group
            var current = LoadMappings(t).ToDictionary(m => m.Id);

            // ---- the saved rows must still be what the user saw
            var stale = new Problems();
            for (var i = 0; i < updates.Count; i++)
            {
                CbtService.AttrMapRow e;
                var key = toUpdate[i].Key;
                if (!current.TryGetValue(toUpdate[i].Id, out e)) stale.Add("rows." + key + ".version", "This mapping no longer exists for this corporate. Undo your change to it, then save the rest or click Get.");
                else if (MapVersion(e) != updates[i].Version.Value) stale.Add("rows." + key + ".version", StaleRow);
            }
            var toDelete = new List<int>();
            foreach (var d in deletes)
            {
                CbtService.AttrMapRow e;
                if (!current.TryGetValue(d.Id.Value, out e)) continue;   // already deleted by someone else: nothing left to do
                if (MapVersion(e) != d.Version.Value) stale.Add("rows." + (IsKey(d.Key) ? d.Key : "d" + d.Id) + ".version", StaleRow);
                toDelete.Add(d.Id.Value);
            }
            if (stale.Any)
                throw new AttributeError(409, "Nothing was saved: " + stale.Map.Count + " mapping(s) were changed by another user after you loaded them.", stale.Map);

            // ---- rules, checked against the state after all changes
            var changed = toUpdate.Where(u => current.ContainsKey(u.Id) && Differs(u, current[u.Id], meta)).ToList();
            var untouched = current.Values.Where(e => !toDelete.Contains(e.Id) && changed.All(u => u.Id != e.Id)).ToList();
            var combos = new HashSet<int>(untouched.Select(e => e.AttributeId));
            var groupNames = new HashSet<string>(untouched.Select(e => NameKey(e.AttributeName)));   // a group maps each attribute name once
            foreach (var r in changed.Concat(toInsert))
            {
                var prefix = "rows." + r.Key + ".";
                CbtService.AttrMapRow cur;
                // a saved row may keep an attribute that stopped applying; a new choice must be allowed now
                var keeps = r.Id > 0 && current.TryGetValue(r.Id, out cur) && cur.AttributeId == r.AttributeId;
                if (!keeps && !applById.ContainsKey(r.AttributeId)) v.Add(prefix + "attributeId", "This attribute is inactive or not configured for the selected corporate.");
                if (!combos.Add(r.AttributeId)) v.Add(prefix + "attributeId", DuplicateMessage);
                else if (t.IsGroup && !groupNames.Add(NameKey(applById.ContainsKey(r.AttributeId) ? applById[r.AttributeId].Name : current.Values.Where(e => e.AttributeId == r.AttributeId).Select(e => e.AttributeName).FirstOrDefault())))
                    v.Add(prefix + "attributeId", "The group already maps an attribute with this name. A group maps each attribute name once; a corporate can override it with its own mapping.");
            }
            if (toInsert.Count > 0 && current.Count - toDelete.Count + toInsert.Count > MaxMapRowsPerCorporate)
                throw new AttributeError(422, "A corporate can have at most " + MaxMapRowsPerCorporate + " attribute mappings.");
            v.ThrowIfAny();
            if (string.IsNullOrEmpty(groupId)) throw new AttributeError(422, "The group of the selected corporate is not known.");

            // ---- write: deletes, updates, inserts
            var steps = new Steps { Total = toDelete.Count + changed.Count + toInsert.Count };
            foreach (var id in toDelete)
            {
                var mid = id;
                var e = current[mid];
                var key = deletes.Where(d => d.Id == mid).Select(d => IsKey(d.Key) ? d.Key : "d" + mid).First();
                steps.Field = k => "rows." + key + "." + k;
                steps.Guess = msg => "rows." + key + "." + (GuessMapField(msg) ?? "attributeId");
                steps.Run("Deleting the mapping of '" + e.AttributeName + "'", () => CbtService.AttrMapDelete(mid));
            }
            foreach (var r in changed)
            {
                var row = r;
                var cur = current[row.Id];
                ApplAttr a;
                var grouping = applById.TryGetValue(row.AttributeId, out a) ? a.Grouping : cur.GroupingName;
                var title = a != null ? a.Name : cur.AttributeName;
                steps.Field = k => "rows." + row.Key + "." + k;
                steps.Guess = msg => "rows." + row.Key + "." + (GuessMapField(msg) ?? "attributeId");
                steps.Run("Updating the mapping of '" + title + "'", () => CbtService.AttrMapUpdate(row.Id, MapData(row, groupId, corpId, grouping)));
            }
            foreach (var r in toInsert)
            {
                var row = r;
                var a = applById[row.AttributeId];
                steps.Field = k => "rows." + row.Key + "." + k;
                steps.Guess = msg => "rows." + row.Key + "." + (GuessMapField(msg) ?? "attributeId");
                steps.Run("Adding the mapping of '" + a.Name + "'", () => CbtService.AttrMapInsert(MapData(row, groupId, corpId, a.Grouping)));
            }

            var applIds = new HashSet<int>(appl.Select(a => a.Id));
            var rows = LoadMappings(t);
            return new Dictionary<string, object>
            {
                { "created", toInsert.Count }, { "updated", changed.Count }, { "deleted", toDelete.Count }, { "total", rows.Count },
                { "rows", rows.Select(m => MapRowJson(m, meta, dir, applIds.Contains(m.AttributeId))).ToList() }
            };
        }
    }
}
