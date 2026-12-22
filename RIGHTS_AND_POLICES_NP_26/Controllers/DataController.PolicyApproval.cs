using System;
using System.Linq;
using Microsoft.AspNetCore.Mvc;
using Rights_And_Polices.Models;

namespace Rights_And_Polices.Controllers
{
    /// <summary>Policy Based Approver: saving and removing the approver mapping of one policy in one corporate.</summary>
    public partial class DataController
    {
        public class SavePolicyApprovalRequest
        {
            public int? CorporateId { get; set; }
            public PolicyApproval Setup { get; set; }
        }

        /// <summary>Creates or replaces the approver mapping of a policy.</summary>
        [HttpPost]
        public ActionResult SavePolicyApproval()
        {
            var req = Body<SavePolicyApprovalRequest>();
            if (req == null || !req.CorporateId.HasValue || req.Setup == null) return Fail("The approver mapping is missing.");
            var s = req.Setup;
            var wrong = PolicyApprovalRules.Normalize(s);
            if (wrong != null) return Fail(wrong);
            return Ok(DataStore.WriteOut(d =>
            {
                var corp = d.Corporates.FirstOrDefault(c => c.Id == req.CorporateId.Value);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                var policy = d.Policies.FirstOrDefault(p => p.Id == s.PolicyId);
                if (policy == null) return new ApiError("The policy no longer exists. Reload the page and choose another.", 404);
                if (!PolicyBasedApprover(d, corp)) return new ApiError("The Approval Type of " + corp.Name + " is not “" + Catalog.PolicyApprovalType + "”. Choose it in General Rights › Approver Option first.");
                s.CorporateId = corp.Id;
                s.UpdatedOn = DateTime.UtcNow.ToString("o");
                d.PolicyApprovals.RemoveAll(x => x.CorporateId == corp.Id && x.PolicyId == s.PolicyId);
                d.PolicyApprovals.Add(s);
                DataStore.Log(d, "approver", "Set the approvers of policy “" + policy.Name + "” for " + corp.Name);
                return new { ok = true, setup = s };
            }));
        }

        public class DeletePolicyApprovalRequest
        {
            public int? CorporateId { get; set; }
            public int? PolicyId { get; set; }
        }

        /// <summary>Removes the approver mapping of a policy.</summary>
        [HttpPost]
        public ActionResult DeletePolicyApproval()
        {
            var req = Body<DeletePolicyApprovalRequest>();
            if (req == null || !req.CorporateId.HasValue || !req.PolicyId.HasValue) return Fail("Choose a policy.");
            return Ok(DataStore.WriteOut(d =>
            {
                var corp = d.Corporates.FirstOrDefault(c => c.Id == req.CorporateId.Value);
                if (corp == null) return new ApiError("Corporate not found.", 404);
                if (d.PolicyApprovals.RemoveAll(x => x.CorporateId == corp.Id && x.PolicyId == req.PolicyId.Value) == 0)
                    return new ApiError("There was nothing to remove. Reload the page and try again.", 409);
                var name = d.Policies.Where(p => p.Id == req.PolicyId.Value).Select(p => p.Name).FirstOrDefault() ?? "Policy " + req.PolicyId.Value;
                DataStore.Log(d, "approver", "Removed the approvers of policy “" + name + "” for " + corp.Name);
                return new { ok = true };
            }));
        }
    }
}
