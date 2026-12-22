using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.AspNetCore.Mvc;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    /// <summary>
    /// Hierarchy Master and Hierarchy Creation (Scripts/rp-hierarchy.js). Same checks as the rest of Data/ (CBT sign-in, app header on POSTs);
    /// every read and write goes through the CBT service (Models/HierarchyStore.cs), tenant and user from the sign-in.
    /// </summary>
    public partial class DataController
    {
        /// <summary>Runs a hierarchy call; a refusal becomes {error, errors} with its status (a service failure is answered by OnActionExecuted).</summary>
        ContentResult Hm(Func<object> call)
        {
            try { return JsonText(call()); }
            catch (HierarchyError ex)
            {
                var r = JsonText(new Dictionary<string, object> { { "error", ex.Message }, { "errors", ex.Errors } });
                r.StatusCode = ex.Status;
                return r;
            }
        }

        /// <summary>The corporate / group a Hierarchy Creation call is for: Corporate needs a known corporate, Group a known group.</summary>
        static void HmScope(string type, int? corporateId, int? groupId)
        {
            if (string.Equals(type, "Group", StringComparison.OrdinalIgnoreCase))
            {
                if (!groupId.HasValue) throw new HierarchyError(422, "Group is required.", new Dictionary<string, string> { { "groupId", "Group is required." } });
                var g = groupId.Value;
                if (!DataStore.Read(d => d.Groups.Any(x => x.Id == g))) throw new HierarchyError(404, "Unknown group. Reload the page and try again.");
                return;
            }
            if (!string.Equals(type, "Corporate", StringComparison.OrdinalIgnoreCase))
                throw new HierarchyError(422, "Hierarchy Type must be Group or Corporate.", new Dictionary<string, string> { { "type", "Choose Corporate or Group." } });
            if (!corporateId.HasValue) throw new HierarchyError(422, "Corporate is required.", new Dictionary<string, string> { { "corporateId", "Corporate is required." } });
            var c = corporateId.Value;
            if (!DataStore.Read(d => d.Corporates.Any(x => x.Id == c))) throw new HierarchyError(404, "Unknown corporate. Reload the page and try again.");
        }

        // ------------------------------------------------------------------ Hierarchy Master

        [HttpGet]
        public ActionResult HierarchyMasters(string search, string grouping, int page = 1, int pageSize = 10, string sortBy = null, string sortDir = null)
        {
            return Hm(() => HierarchyStore.Masters(search, grouping, page, pageSize, sortBy, sortDir));
        }

        public class HmMasterRequest
        {
            public string Id { get; set; }
            public string HierarchyName { get; set; }
            public string GroupingName { get; set; }
        }

        /// <summary>Adds a hierarchy (no id) or changes its grouping (id). DeleteHierarchyMaster removes one that is not used.</summary>
        [HttpPost]
        public ActionResult SaveHierarchyMaster()
        {
            var req = Body<HmMasterRequest>() ?? new HmMasterRequest();
            return Hm(() => string.IsNullOrWhiteSpace(req.Id)
                ? HierarchyStore.CreateMaster(req.HierarchyName, req.GroupingName)
                : HierarchyStore.UpdateMaster(req.Id.Trim(), req.HierarchyName, req.GroupingName));
        }

        /// <summary>Deletes a hierarchy that is not used (no level, no level mapping); a mapped one is refused.</summary>
        [HttpPost]
        public ActionResult DeleteHierarchyMaster()
        {
            var req = Body<HmMasterRequest>() ?? new HmMasterRequest();
            return Hm(() =>
            {
                if (string.IsNullOrWhiteSpace(req.Id)) throw new HierarchyError(400, "The hierarchy to delete is required.");
                return HierarchyStore.DeleteMaster(req.Id.Trim());
            });
        }

        public class HmBulkRequest
        {
            public List<HierarchyStore.BulkMaster> Items { get; set; }
        }

        [HttpPost]
        public ActionResult SaveHierarchyMasters()
        {
            var req = Body<HmBulkRequest>() ?? new HmBulkRequest();
            return Hm(() => HierarchyStore.CreateMasters(req.Items));
        }

        // ------------------------------------------------------------------ Hierarchy Creation

        [HttpGet]
        public ActionResult HierarchyResolve(string type, int? corporateId, int? groupId)
        {
            return Hm(() =>
            {
                HmScope(type, corporateId, groupId);
                return HierarchyStore.Resolve(type, corporateId, groupId);
            });
        }

        [HttpGet]
        public ActionResult HierarchyLevels(string type, int? corporateId, int? groupId, int sectionId, string search, string active, int page = 1, int pageSize = 10, string sortBy = null, string sortDir = null)
        {
            return Hm(() =>
            {
                HmScope(type, corporateId, groupId);
                return HierarchyStore.Levels(type, corporateId, groupId, sectionId, search, active, page, pageSize, sortBy, sortDir);
            });
        }

        /// <summary>The selection (type, corporateId, groupId) and the fields of one Hierarchy Creation call.</summary>
        public class HmScopeRequest
        {
            public string Type { get; set; }
            public int? CorporateId { get; set; }
            public int? GroupId { get; set; }
            public List<HmNewLevel> Items { get; set; }
            public int? SectionId { get; set; }
            public List<int> SectionIds { get; set; }
            public string Id { get; set; }
            public string LevelName { get; set; }
            public string LevelCode { get; set; }
            public string EmailId { get; set; }
            public bool? IsActive { get; set; }
            public string Direction { get; set; }
        }

        /// <summary>Reads the body and checks the selection; the call gets the request.</summary>
        ContentResult HmCall(Func<HmScopeRequest, object> call)
        {
            var req = Body<HmScopeRequest>() ?? new HmScopeRequest();
            return Hm(() =>
            {
                HmScope(req.Type, req.CorporateId, req.GroupId);
                var result = call(req);
                DataStore.Invalidate();   // General Rights reads the changed levels again
                return result;
            });
        }

        /// <summary>Saves the listed levels (and the form's level) of a corporate or a group in one go, all or nothing.</summary>
        [HttpPost]
        public ActionResult SaveHierarchyLevels()
        {
            return HmCall(r => HierarchyStore.SaveLevels(r.Type, r.CorporateId, r.GroupId, r.Items));
        }

        [HttpPost]
        public ActionResult HierarchyCostCenter()
        {
            return HmCall(r => HierarchyStore.SetCostCenter(r.Type, r.CorporateId, r.GroupId, r.SectionId));
        }

        [HttpPost]
        public ActionResult HierarchyReportFilters()
        {
            return HmCall(r => HierarchyStore.SetReportFilters(r.Type, r.CorporateId, r.GroupId, r.SectionIds));
        }

        [HttpPost]
        public ActionResult UpdateHierarchyLevel()
        {
            return HmCall(r => HierarchyStore.UpdateLevel(r.Type, r.CorporateId, r.GroupId, (r.Id ?? "").Trim(), r.LevelName, r.LevelCode, r.EmailId));
        }

        [HttpPost]
        public ActionResult ToggleHierarchyLevel()
        {
            return HmCall(r => HierarchyStore.ToggleLevel(r.Type, r.CorporateId, r.GroupId, (r.Id ?? "").Trim()));
        }

        [HttpPost]
        public ActionResult DeleteHierarchyLevel()
        {
            return HmCall(r => HierarchyStore.DeleteLevel(r.Type, r.CorporateId, r.GroupId, (r.Id ?? "").Trim()));
        }

        [HttpPost]
        public ActionResult UpdateHierarchySection()
        {
            return HmCall(r =>
            {
                if (!r.SectionId.HasValue || !r.IsActive.HasValue) throw new HierarchyError(400, "The hierarchy and its status are required.");
                return HierarchyStore.SetSectionActive(r.Type, r.CorporateId, r.GroupId, r.SectionId.Value, r.IsActive.Value);
            });
        }

        [HttpPost]
        public ActionResult MoveHierarchySection()
        {
            return HmCall(r =>
            {
                if (!r.SectionId.HasValue) throw new HierarchyError(400, "The hierarchy is required.");
                return HierarchyStore.MoveSection(r.Type, r.CorporateId, r.GroupId, r.SectionId.Value, string.Equals(r.Direction, "up", StringComparison.OrdinalIgnoreCase));
            });
        }

        [HttpPost]
        public ActionResult RemoveHierarchySection()
        {
            return HmCall(r =>
            {
                if (!r.SectionId.HasValue) throw new HierarchyError(400, "The hierarchy is required.");
                return HierarchyStore.RemoveSection(r.Type, r.CorporateId, r.GroupId, r.SectionId.Value);
            });
        }

        // ------------------------------------------------------------------ Upload Hierarchy / Download (Models/HierarchyUpload.cs)

        /// <summary>An uploaded file for the selection: its name and its bytes as base64 (the app's POSTs are JSON only).</summary>
        public class HmUploadRequest
        {
            public string Type { get; set; }
            public int? CorporateId { get; set; }
            public int? GroupId { get; set; }
            public string FileName { get; set; }
            public string Content { get; set; }
        }

        ContentResult HmUpload(Func<HmUploadRequest, object> call)
        {
            var req = Body<HmUploadRequest>() ?? new HmUploadRequest();
            return Hm(() =>
            {
                HmScope(req.Type, req.CorporateId, req.GroupId);
                return call(req);
            });
        }

        /// <summary>Reads and checks an upload; every row with its outcome. Nothing is saved.</summary>
        [HttpPost]
        public ActionResult HierarchyUploadPreview()
        {
            return HmUpload(r => HierarchyStore.UploadPreview(r.Type, r.CorporateId, r.GroupId, r.FileName, r.Content));
        }

        /// <summary>Saves the valid rows of an upload through the service (one call, all or nothing).</summary>
        [HttpPost]
        public ActionResult HierarchyUploadImport()
        {
            return HmUpload(r =>
            {
                var result = HierarchyStore.UploadImport(r.Type, r.CorporateId, r.GroupId, r.FileName, r.Content);
                DataStore.Invalidate();   // General Rights reads the new levels again
                return result;
            });
        }

        ActionResult HmFile(Func<HierarchyStore.FileOut> make)
        {
            try
            {
                var f = make();
                return File(f.Bytes, f.ContentType, f.Name);
            }
            catch (HierarchyError ex)
            {
                var r = JsonText(new Dictionary<string, object> { { "error", ex.Message }, { "errors", ex.Errors } });
                r.StatusCode = ex.Status;
                return r;
            }
        }

        /// <summary>The upload template (format xlsx or csv).</summary>
        [HttpGet]
        public ActionResult HierarchyTemplate(string format)
        {
            return HmFile(() => HierarchyStore.UploadTemplate(format));
        }

        /// <summary>Every level of the selection in the upload layout (format xlsx or csv).</summary>
        [HttpGet]
        public ActionResult HierarchyDownload(string type, int? corporateId, int? groupId, string format)
        {
            return HmFile(() =>
            {
                HmScope(type, corporateId, groupId);
                return HierarchyStore.DownloadLevels(type, corporateId, groupId, format);
            });
        }
    }
}
