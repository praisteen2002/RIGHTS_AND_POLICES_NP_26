using System;
using System.Collections.Generic;
using Microsoft.AspNetCore.Mvc;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    /// <summary>
    /// Attribute Creation and Attribute Mapping (Scripts/rp-attribute*.js, ported from the Dynamic Attribute Management screen). Same checks as
    /// the rest of Data/ (CBT sign-in, app header on POSTs); every read and write goes through the CBT service (Models/AttributeStore.cs),
    /// tenant and user from the sign-in. Nothing here changes what the rights or hierarchy screens read, so DataStore is not invalidated.
    /// </summary>
    public partial class DataController
    {
        /// <summary>Runs an attribute call; a refusal becomes {error, errors} with its status (a service failure is answered by OnActionExecuted).</summary>
        ContentResult At(Func<object> call)
        {
            try { return JsonText(call()); }
            catch (AttributeError ex) { return AtError(ex); }
        }

        ContentResult AtError(AttributeError ex)
        {
            var r = JsonText(new Dictionary<string, object> { { "error", ex.Message }, { "errors", ex.Errors } });
            r.StatusCode = ex.Status;
            return r;
        }

        // ------------------------------------------------------------------ Create Attribute

        /// <summary>Attribute types, data types and limits.</summary>
        [HttpGet]
        public ActionResult AttributeMeta()
        {
            return At(() => AttributeStore.Meta());
        }

        /// <summary>A page of attributes with the screen's filters: {items, total, page, pageSize}.</summary>
        [HttpGet]
        public ActionResult Attributes(int page = 1, int pageSize = 10, string search = null, string sortBy = null, string sortDir = null, string groupId = null,
            string corporateId = null, string groupingId = null, string attributeType = null, string status = null, string name = null)
        {
            return At(() => AttributeStore.ListPage(new AttrListArgs
            {
                Page = page, PageSize = pageSize, Search = search, SortBy = sortBy, SortDir = sortDir, GroupId = groupId, CorporateId = corporateId,
                GroupingId = groupingId, AttributeType = attributeType, Status = status, Name = name
            }));
        }

        /// <summary>The attributes of the same filters as a file (format xlsx or csv).</summary>
        [HttpGet]
        public ActionResult AttributesExport(string format = "xlsx", string search = null, string sortBy = null, string sortDir = null, string groupId = null,
            string corporateId = null, string groupingId = null, string attributeType = null, string status = null, string name = null)
        {
            try
            {
                var f = AttributeStore.Export(new AttrListArgs
                {
                    Page = 1, PageSize = 50000, Search = search, SortBy = sortBy, SortDir = sortDir, GroupId = groupId, CorporateId = corporateId,
                    GroupingId = groupingId, AttributeType = attributeType, Status = status, Name = name
                }, format);
                return File(f.Bytes, f.ContentType, f.Name);
            }
            catch (AttributeError ex) { return AtError(ex); }
        }

        /// <summary>Autocomplete for Attribute Name.</summary>
        [HttpGet]
        public ActionResult AttributeNames(string search = null, int take = 15, string groupId = null, string corporateIds = null)
        {
            return At(() => AttributeStore.Names(search, take, groupId, corporateIds));
        }

        /// <summary>Duplicate check of a name for a group and corporates (comma separated); excludeId = the attribute being edited.</summary>
        [HttpGet]
        public ActionResult AttributeCheckName(string name = null, string groupId = null, string corporateIds = null, string excludeId = null, string groupingName = null)
        {
            return At(() => AttributeStore.CheckName(name, groupId, corporateIds, excludeId, groupingName));
        }

        [HttpGet]
        public ActionResult AttributeGet(string id = null)
        {
            return At(() => AttributeStore.Get(id));
        }

        /// <summary>
        /// Creates the attribute (no id) or changes it (id); answers the attribute as AttributeGet does. The Create Attribute screen sends its
        /// configurations as attributes (each with its own name and type): every one is created in this one submission, answer {created, count}.
        /// </summary>
        [HttpPost]
        public ActionResult AttributeSave()
        {
            var dto = Body<AttrDto>();
            if (dto != null && string.IsNullOrWhiteSpace(dto.Id) && dto.Attributes != null && dto.Attributes.Count > 0)
                return At(() => AttributeStore.SaveMany(dto));
            return At(() => AttributeStore.Save(dto));
        }

        public class AttrIdRequest
        {
            public string Id { get; set; }
        }

        [HttpPost]
        public ActionResult AttributeDelete()
        {
            var req = Body<AttrIdRequest>() ?? new AttrIdRequest();
            return At(() => AttributeStore.Delete(req.Id));
        }

        [HttpGet]
        public ActionResult AttributeDependencies(string id = null)
        {
            return At(() => AttributeStore.DependenciesOf(id));
        }

        /// <summary>kind groups | corporates | groupings | attributes (scope "mapping": the Mapping tab's groups and corporates).</summary>
        [HttpGet]
        public ActionResult AttributeLookups(string kind = null, string groupId = null, string type = null, string scope = null)
        {
            return At(() => AttributeStore.Lookups(kind, groupId, type, scope));
        }

        // ------------------------------------------------------------------ Attribute Mapping

        [HttpGet]
        public ActionResult AttributeMappingMeta()
        {
            return At(() => AttributeStore.MappingMeta());
        }

        /// <summary>The mappings of a corporate with the attributes it can map (the source's GET api/attribute-mapping-rules).</summary>
        [HttpGet]
        public ActionResult AttributeMappings(string corporateId = null, string groupId = null, string scope = null)
        {
            return At(() => AttributeStore.MappingRules(corporateId, groupId, scope));
        }

        /// <summary>Save Changes: the added, edited and deleted rows of one corporate.</summary>
        [HttpPost]
        public ActionResult AttributeMappingChanges()
        {
            var dto = Body<AttrMapChangesDto>();
            return At(() => AttributeStore.MappingChanges(dto));
        }

        [HttpGet]
        public ActionResult AttributeMappingCorporateOptions(string corporateId = null, string groupId = null, string scope = null)
        {
            return At(() => AttributeStore.MappingCorporateOptions(corporateId, groupId, scope));
        }
    }
}
