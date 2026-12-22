using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace Rights_And_Polices.Models
{
    // ======================================================================
    // Hierarchy and Attribute Grouping (Scripts/rp-grouping.js, ported from the Hierarchy Config web app's Grouping screen).
    // The tenant-wide grouping names (T_M_HIERARCHY_ATTRIBUTE_GROUPING, group 'ALL') are read and written only through the CBT service
    // (api/user/corporate-groupings/manage, dbo.usp_RP_ManageGroupings): the Update button of the grid is ONE service call, so it is
    // all or nothing. The JSON returned has the shape of the source's REST API (GET /api/groupings, POST /api/groupings/save).
    // ======================================================================

    /// <summary>One added or edited grid row (the source's GroupingRowDto). Key is the grid's row key; Id is null for a new row.</summary>
    public class GroupingRowDto
    {
        public string Key { get; set; }
        public int? Id { get; set; }
        public string GroupingName { get; set; }
        public string GroupingType { get; set; }
        public bool? IsActive { get; set; }
    }

    /// <summary>The Update button: everything changed in the grid (the source's GroupingSaveDto).</summary>
    public class GroupingSaveDto
    {
        public List<GroupingRowDto> Rows { get; set; }
        public List<int> Deleted { get; set; }
        public List<string> HierarchyOrder { get; set; }
        public List<string> AttributeOrder { get; set; }
    }

    public static class GroupingStore
    {
        public const int MaxName = 50, MaxSave = 1000;

        static string Iso(DateTime? d) { return d.HasValue ? DateTime.SpecifyKind(d.Value, DateTimeKind.Utc).ToString("o", CultureInfo.InvariantCulture) : null; }

        static Dictionary<string, object> Item(CbtService.GroupingRow g)
        {
            var edited = g.UpdatedDate.HasValue;
            return new Dictionary<string, object>
            {
                { "id", g.Id }, { "groupingName", g.Name }, { "groupingType", g.Type == "H" ? "Hierarchy" : "Attribute" }, { "sortOrder", g.Position },
                { "isActive", g.Active }, { "createdAt", Iso(g.CreatedDate) }, { "createdBy", g.CreatedBy },
                { "updatedAt", edited ? Iso(g.UpdatedDate) : null }, { "updatedBy", edited ? g.UpdatedBy : null }, { "usageCount", g.UsageCount }
            };
        }

        static List<Dictionary<string, object>> Items(IEnumerable<CbtService.GroupingRow> rows)
        {
            return rows.OrderBy(g => g.Position).ThenBy(g => g.Id).Select(Item).ToList();
        }

        /// <summary>The page of groupings (the screen asks for pages of 1000 until it has them all): {items, total, page, pageSize}.</summary>
        public static object List(int page, int pageSize)
        {
            var all = Items(CbtService.GroupingFetch());
            if (page < 1) page = 1;
            if (pageSize < 1 || pageSize > 5000) pageSize = 1000;
            return new Dictionary<string, object>
            {
                { "items", all.Skip((page - 1) * pageSize).Take(pageSize).ToList() }, { "total", all.Count }, { "page", page }, { "pageSize", pageSize }
            };
        }

        /// <summary>Saves the grid in one call; answers {created, updated, deleted, items} with every grouping as saved.</summary>
        public static object Save(GroupingSaveDto dto)
        {
            dto = dto ?? new GroupingSaveDto();
            var rows = (dto.Rows ?? new List<GroupingRowDto>()).Where(r => r != null).ToList();
            var deleted = (dto.Deleted ?? new List<int>()).Distinct().ToList();
            if (rows.Count + deleted.Count > MaxSave) throw new AttributeError(422, "At most " + MaxSave + " changes can be saved at once.");

            // the key stays the grid's own: the service reports errors under it
            var payload = rows.Select(r => new
            {
                key = string.IsNullOrWhiteSpace(r.Key) ? (r.Id.HasValue ? r.Id.Value.ToString(CultureInfo.InvariantCulture) : null) : r.Key.Trim(),
                id = r.Id, name = r.GroupingName, type = r.GroupingType, active = r.IsActive
            }).ToList();

            CbtService.GroupingSaved saved;
            try
            {
                saved = CbtService.GroupingSave(payload, deleted, dto.HierarchyOrder ?? new List<string>(), dto.AttributeOrder ?? new List<string>());
            }
            catch (ServiceException ex) when (ex.Status == 400 || ex.Status == 404 || ex.Status == 409)
            {
                throw Refusal(ex);
            }
            return new Dictionary<string, object>
            {
                { "created", saved.Created }, { "updated", saved.Updated }, { "deleted", saved.Deleted }, { "items", Items(saved.Items) }
            };
        }

        /// <summary>data.rows.{key}.groupingName → rows.{key}.groupingName; the status is the source's (422 for a format error, 409 for a duplicate or linked records).</summary>
        static AttributeError Refusal(ServiceException ex)
        {
            var errors = new Dictionary<string, object>();
            foreach (var kv in ex.Fields)
            {
                var k = kv.Key ?? "";
                if (k.StartsWith("data.", StringComparison.Ordinal)) k = k.Substring(5);
                if (k.Length > 0 && !errors.ContainsKey(k)) errors[k] = kv.Value;
            }
            var message = ex.Message;
            if (errors.Count > 0)
                message = ex.Status == 409 ? "Duplicate record found: a grouping name can be used only once. Nothing was saved." : "Please correct the highlighted rows. Nothing was saved.";
            return new AttributeError(ex.Status == 400 ? 422 : ex.Status, message, errors);
        }

        /// <summary>The tenant-wide Attribute groupings (active), for the Create Attribute screen: names offered besides the corporate's own.</summary>
        public static List<CbtService.GroupingRow> ActiveOfType(string type)
        {
            return CbtService.GroupingFetch().Where(g => g.Active && g.Type == type).OrderBy(g => g.Position).ThenBy(g => g.Id).ToList();
        }
    }
}
