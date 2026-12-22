using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Json;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Groups, corporates, hierarchies and employees read through the CBT service (api/user/corporate-directory/manage),
    /// one small page at a time. Nothing is held in memory, so the cost of a call does not grow with the number of
    /// groups, corporates or employees. Ids are the ones the rest of the app uses: group, corporate and employee record
    /// ids, hierarchy = corporate id * 100 + level number, hierarchy value = its record id.
    /// </summary>
    public static class OrgDirectory
    {
        /// <summary>One page and, when there is more, what to pass to get the next one.</summary>
        public class Page
        {
            public List<Dictionary<string, object>> Items = new List<Dictionary<string, object>>();
            public Dictionary<string, object> Next;
            public int? Total;
        }

        static string S(JsonElement e, string name) { return CbtService.Str(e, name); }
        static int I(JsonElement e, string name) { return CbtService.Int(e, name) ?? 0; }
        static int? NI(JsonElement e, string name) { return CbtService.Int(e, name); }

        static string Clean(string s, int max)
        {
            s = (s ?? "").Trim();
            if (s.Length > max) s = s.Substring(0, max);
            return s.Length == 0 ? null : s;
        }

        static string Csv(IEnumerable<int> values)
        {
            var s = values == null ? "" : string.Join(",", values.Where(v => v > 0));
            return s.Length == 0 ? null : s;
        }

        /// <summary>Asks for one row more than <paramref name="top"/> to know whether a next page exists.</summary>
        static Page Read(Dictionary<string, object> filter, int top, Func<JsonElement, Dictionary<string, object>> map,
            Func<Dictionary<string, object>, Dictionary<string, object>> nextOf)
        {
            filter["pageSize"] = top + 1;
            var answer = CbtService.Directory(filter);
            var page = new Page { Items = CbtService.DirectoryItems(answer).Select(map).ToList() };
            page.Total = CbtService.Int(answer, "total");
            if (page.Items.Count > top)
            {
                page.Items.RemoveRange(top, page.Items.Count - top);
                page.Next = nextOf(page.Items[top - 1]);
            }
            return page;
        }

        static int Top(int top, int max) { return top < 1 ? 50 : Math.Min(top, max); }

        // ------------------------------------------------------------------ groups
        public static Page Groups(string q, string afterName, int? afterId, int top)
        {
            top = Top(top, 499);
            return Read(new Dictionary<string, object> { { "kind", "GROUPS" }, { "search", Clean(q, 100) }, { "afterName", afterName }, { "afterId", afterId } }, top,
                r => new Dictionary<string, object>
                {
                    { "id", I(r, "id") }, { "code", S(r, "code") }, { "name", S(r, "name") ?? S(r, "code") },
                    { "region", S(r, "region") }, { "corporateCount", I(r, "corporates") }
                }, last => new Dictionary<string, object> { { "afterName", last["name"] }, { "afterId", last["id"] } });
        }

        // ------------------------------------------------------------------ corporates
        public static Page Corporates(int? groupId, string q, string afterName, int? afterId, int top)
        {
            top = Top(top, 499);
            return Read(new Dictionary<string, object> { { "kind", "CORPORATES" }, { "groupId", groupId }, { "search", Clean(q, 100) }, { "afterName", afterName }, { "afterId", afterId } }, top,
                r => new Dictionary<string, object>
                {
                    { "id", I(r, "id") }, { "code", S(r, "code") }, { "name", S(r, "name") ?? S(r, "code") },
                    { "groupId", I(r, "groupId") }, { "city", S(r, "city") }, { "employeeCount", I(r, "employees") }
                }, last => new Dictionary<string, object> { { "afterName", last["name"] }, { "afterId", last["id"] } });
        }

        // ------------------------------------------------------------------ hierarchies
        /// <summary>
        /// A corporate's hierarchies (Location, Department, ...) in order, each with its values. With
        /// <paramref name="counts"/>, every value carries how many employees hold it among those holding all of
        /// <paramref name="values"/> (the choices made in the dropdowns before).
        /// </summary>
        public static List<Dictionary<string, object>> Hierarchy(int corporateId, IEnumerable<int> values, bool counts)
        {
            var names = new Dictionary<int, string>();
            var byNo = new SortedDictionary<int, List<Dictionary<string, object>>>();
            var display = new Dictionary<int, Dictionary<string, int>>();
            var answer = CbtService.Directory(new Dictionary<string, object>
            {
                { "kind", "HIERARCHY" }, { "corporateId", corporateId }, { "values", Csv(values) }, { "counts", counts }
            });
            JsonElement list;
            if (answer.ValueKind == JsonValueKind.Object && answer.TryGetProperty("levels", out list) && list.ValueKind == JsonValueKind.Array)
                foreach (var r in list.EnumerateArray()) { var no = NI(r, "levelNo"); if (no.HasValue) names[no.Value] = S(r, "name"); }
            if (answer.ValueKind == JsonValueKind.Object && answer.TryGetProperty("values", out list) && list.ValueKind == JsonValueKind.Array)
                foreach (var r in list.EnumerateArray())
                {
                    var no = NI(r, "levelNo");
                    if (!no.HasValue || no.Value < 0 || no.Value > 99) continue;
                    List<Dictionary<string, object>> items;
                    if (!byNo.TryGetValue(no.Value, out items)) { items = new List<Dictionary<string, object>>(); byNo[no.Value] = items; display[no.Value] = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase); }
                    var dn = S(r, "displayName") ?? "";
                    int c;
                    display[no.Value].TryGetValue(dn, out c);
                    display[no.Value][dn] = c + 1;
                    // The service gives no employee count when the database cannot link employees to hierarchy values.
                    var employees = NI(r, "employees");
                    items.Add(new Dictionary<string, object>
                    {
                        { "id", I(r, "id") }, { "name", S(r, "name") ?? "" }, { "rank", items.Count + 1 },
                        { "employeeCount", counts && employees.HasValue ? (object)employees.Value : null }
                    });
                }
            var text = CultureInfo.InvariantCulture.TextInfo;
            var codes = new HashSet<string>();
            var result = new List<Dictionary<string, object>>();
            foreach (var kv in byNo)
            {
                // Same naming as the start-up load (SqlSource.LoadMasters): the hierarchy's own name, else the most used display name.
                string n;
                if (!names.TryGetValue(kv.Key, out n) || string.IsNullOrWhiteSpace(n))
                    n = display[kv.Key].OrderByDescending(x => x.Value).Select(x => x.Key).FirstOrDefault();
                if (string.IsNullOrWhiteSpace(n)) n = "Level " + kv.Key;
                var name = text.ToTitleCase(n.Trim().ToLowerInvariant());
                var u = name.ToUpperInvariant();
                var code = u.Contains("LOCATION") ? HierarchyLevels.LocationCode
                    : u.Contains("DEPART") ? HierarchyLevels.DepartmentCode
                    : u.Contains("BAND") || u.Contains("GRADE") ? HierarchyLevels.JobBandCode
                    : u.Contains("COST") ? HierarchyLevels.CostCenterCode
                    : "H" + kv.Key;
                if (!codes.Add(code)) { code = code + kv.Key; codes.Add(code); }
                result.Add(new Dictionary<string, object>
                {
                    { "id", corporateId * 100 + kv.Key }, { "no", kv.Key }, { "name", name }, { "code", code },
                    { "levels", kv.Value.Where(l => !counts || l["employeeCount"] == null || (int)l["employeeCount"] > 0 || values == null || !values.Any()).ToList() }
                });
            }
            return result;
        }

        // ------------------------------------------------------------------ employees
        /// <summary>
        /// Employees by name: of a corporate (search matches any part of name / code / email; narrowed by hierarchy
        /// values), of a group or of everyone (search: start of the name or code, at least 2 characters).
        /// </summary>
        public static Page Employees(int? corporateId, int? groupId, IEnumerable<int> values, string q, string afterName, int? afterId, int top, bool withTotal,
            IEnumerable<int> ids = null)
        {
            top = Top(top, 200);
            var idList = ids == null ? "" : string.Join(",", ids.Where(v => v > 0).Distinct().Take(200));
            if (idList.Length > 0) top = 200;
            var filter = new Dictionary<string, object>
            {
                { "kind", "EMPLOYEES" }, { "corporateId", corporateId }, { "groupId", groupId }, { "values", Csv(values) }, { "search", Clean(q, 100) },
                { "afterName", afterName }, { "afterId", afterId }, { "withTotal", withTotal && corporateId.HasValue && afterName == null },
                { "ids", idList.Length > 0 ? idList : null }
            };
            return Read(filter, top, r =>
            {
                var first = S(r, "firstName") ?? "";
                var name = (first + " " + (S(r, "lastName") ?? "")).Trim();
                var vals = new List<int>();
                foreach (var part in (S(r, "levelValues") ?? "").Split(','))
                {
                    int v;
                    if (int.TryParse(part.Trim(), out v) && v > 0 && !vals.Contains(v)) vals.Add(v);
                }
                return new Dictionary<string, object>
                {
                    { "id", I(r, "id") }, { "code", S(r, "code") }, { "name", name.Length > 0 ? name : (S(r, "userName") ?? S(r, "code")) },
                    { "email", S(r, "email") }, { "designation", S(r, "designation") }, { "values", vals },
                    { "corporateId", NI(r, "corporateId") }, { "corporateName", S(r, "corporateName") },
                    // Keyset of this row (the service orders by first name, then id).
                    { "sortName", first }
                };
            }, last => new Dictionary<string, object> { { "afterName", last["sortName"] }, { "afterId", last["id"] } });
        }
    }
}
