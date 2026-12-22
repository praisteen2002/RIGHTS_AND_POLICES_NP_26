using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>Everything the app holds in memory, loaded from and saved to SQL Server (Models/SqlSource.cs).</summary>
    public class DataRoot
    {
        public int Version { get; set; }
        public List<Group> Groups { get; set; } = new List<Group>();
        public List<Corporate> Corporates { get; set; } = new List<Corporate>();
        public List<Employee> Employees { get; set; } = new List<Employee>();
        public List<Policy> Policies { get; set; } = new List<Policy>();
        public List<Assignment> Assignments { get; set; } = new List<Assignment>();

        /// <summary>
        /// Common-right switches. Key = scope key ("G:{groupId}" for group defaults,
        /// "C:{corporateId}" for corporate overrides); value = rightKey -> on/off.
        /// A right missing from a corporate dictionary inherits the group default.
        /// </summary>
        public Dictionary<string, Dictionary<string, bool>> Rights { get; set; } = new Dictionary<string, Dictionary<string, bool>>();

        /// <summary>
        /// Settings of rights that have fields (e.g. Escalation hours). Same scope keys as <see cref="Rights"/>;
        /// value = rightKey -> field values. Kept only where the right itself is stored at that scope.
        /// </summary>
        public Dictionary<string, Dictionary<string, Dictionary<string, object>>> RightSettings { get; set; } = new Dictionary<string, Dictionary<string, Dictionary<string, object>>>();

        /// <summary>Approver set-ups, kept apart from policies. Set per level or employee, for all products or one product.</summary>
        public List<ApproverSetup> Approvers { get; set; } = new List<ApproverSetup>();

        /// <summary>Policy Based Approver: the approver mapping per corporate and policy.</summary>
        public List<PolicyApproval> PolicyApprovals { get; set; } = new List<PolicyApproval>();

        /// <summary>
        /// Hierarchy combinations rights are set for (General Rights › Hierarchy): one value (level) per chosen
        /// hierarchy, e.g. Location = Chennai + Job band = L3. Rights key "X:{id}".
        /// </summary>
        public List<HierarchyCombo> Combos { get; set; } = new List<HierarchyCombo>();

        public List<ActivityEntry> Activity { get; set; } = new List<ActivityEntry>();
    }

    /// <summary>
    /// A combination of hierarchy values inside one corporate. Hierarchies left at "ALL" are simply not in
    /// <see cref="Values"/>. An employee matches when they hold every value; the most specific match wins.
    /// </summary>
    public class HierarchyCombo
    {
        public int Id { get; set; }
        public int CorporateId { get; set; }
        /// <summary>Level ids, at most one per hierarchy, sorted ascending.</summary>
        public List<int> Values { get; set; } = new List<int>();
    }

    public class Group
    {
        public int Id { get; set; }
        public string Name { get; set; }
        public string Code { get; set; }
        public string Region { get; set; }
    }

    public class Corporate
    {
        public int Id { get; set; }
        public int GroupId { get; set; }
        public string Name { get; set; }
        public string Code { get; set; }
        public string City { get; set; }
        public List<Department> Departments { get; set; } = new List<Department>();

        /// <summary>Only in data version 1-2, where levels sat directly under the corporate. Moved into departments on load.</summary>
        public List<Level> Levels { get; set; }

        /// <summary>Every level of every department in this corporate.</summary>
        [ScriptIgnore]
        public IEnumerable<Level> AllLevels
        {
            get { return (Departments ?? new List<Department>()).SelectMany(d => d.Levels ?? new List<Level>()); }
        }
    }

    /// <summary>A department inside a corporate (e.g. "Sales"). Each department has its own levels.</summary>
    public class Department
    {
        public int Id { get; set; }
        public string Name { get; set; }
        public string Code { get; set; }
        public List<Level> Levels { get; set; } = new List<Level>();
    }

    /// <summary>A grade / band inside a department (e.g. "L3 · Manager").</summary>
    public class Level
    {
        public int Id { get; set; }
        public string Name { get; set; }
        public int Rank { get; set; }
    }

    public class Employee
    {
        public int Id { get; set; }
        public int CorporateId { get; set; }
        public int DepartmentId { get; set; }
        /// <summary>The employee's value in the "Department" hierarchy (kept for older screens and filters).</summary>
        public int LevelId { get; set; }
        /// <summary>
        /// One value (level id) per hierarchy of the corporate, in hierarchy order (Location, Department, Job band,
        /// Cost center). Policies, approvers and rights match an employee through any of these.
        /// </summary>
        public List<int> Values { get; set; } = new List<int>();
        public string Name { get; set; }
        public string Code { get; set; }
        public string Email { get; set; }
        public string Designation { get; set; }
    }

    public class Policy
    {
        public int Id { get; set; }
        public string Name { get; set; }
        public string Description { get; set; }
        public string Color { get; set; }
        /// <summary>"Active" or "Draft".</summary>
        public string Status { get; set; }
        public List<string> Products { get; set; } = new List<string>();
        public List<PolicyRule> Rules { get; set; } = new List<PolicyRule>();
        public string CreatedOn { get; set; }
        public string UpdatedOn { get; set; }
    }

    /// <summary>An enabled rule inside a policy. Rule keys come from <see cref="Catalog.Rules"/>.</summary>
    public class PolicyRule
    {
        public string Key { get; set; }
        /// <summary>"All" (every product the rule supports) or one product, e.g. "Air". A product-specific
        /// entry overrides the "All" entry of the same rule for that product.</summary>
        public string Product { get; set; }
        public string Action { get; set; }
        public Dictionary<string, object> Params { get; set; } = new Dictionary<string, object>();
    }

    public static class Scopes
    {
        public const string Group = "Group";
        public const string Corporate = "Corporate";
        public const string Department = "Department";
        public const string Level = "Level";
        public const string Employee = "Employee";
        /// <summary>A hierarchy combination (rights only; see <see cref="HierarchyCombo"/>).</summary>
        public const string Combo = "Combo";

        public static bool IsValid(string scope)
        {
            return scope == Group || scope == Corporate || scope == Department || scope == Level || scope == Employee;
        }

        /// <summary>Scopes a policy can be assigned to: the usual ones plus a hierarchy combination.</summary>
        public static bool IsPolicyScope(string scope)
        {
            return IsValid(scope) || scope == Combo;
        }

        /// <summary>Scopes rights can be read and saved for.</summary>
        public static bool IsRightsScope(string scope)
        {
            return IsValid(scope) || scope == Combo;
        }
    }

    /// <summary>
    /// One policy per (Scope, TargetId).
    /// Most specific wins: Employee &gt; Level &gt; Department &gt; Corporate &gt; Group.
    /// </summary>
    public class Assignment
    {
        public string Scope { get; set; }
        public int TargetId { get; set; }
        public int PolicyId { get; set; }
    }

    /// <summary>
    /// Who approves trips, and how. One per (Scope, TargetId, Product).
    /// Scope is "Level" or "Employee"; Product is "All" or one product.
    /// Most specific wins: Employee + product › Employee + All › Level + product › Level + All.
    /// </summary>
    public class ApproverSetup
    {
        public string Scope { get; set; }
        public int TargetId { get; set; }
        public string Product { get; set; }

        /// <summary>"Normal approver" or "Serial approval" (<see cref="ApproverRules.Flows"/>); older set-ups may hold a legacy flow.</summary>
        public string Flow { get; set; }
        /// <summary>Ordered approver employee ids: [0] is the first approver; serial approval adds the second, third…</summary>
        public List<int> Level1 { get; set; } = new List<int>();
        /// <summary>Only used by the legacy "Two-level approval" flow.</summary>
        public List<int> Level2 { get; set; } = new List<int>();
        /// <summary>Optional: employees who can approve on behalf of the approver(s). One person unless <see cref="BehalfMultiple"/>.</summary>
        public List<int> BehalfOf { get; set; } = new List<int>();
        /// <summary>The "Multiple" tick box of the Behalf of section: several behalf-of people are allowed.</summary>
        public bool BehalfMultiple { get; set; }

        /// <summary>Escalate a pending request after this many hours (0 = never).</summary>
        public int EscalateHours { get; set; }
        public int? EscalateTo { get; set; }

        public bool ApproveAndBook { get; set; }
        /// <summary>Skip approval when departure is within this many hours (0 = off).</summary>
        public int BypassHours { get; set; }
        /// <summary>Book without waiting for approval when departure is within this many hours (0 = off).</summary>
        public int PreApprovalHours { get; set; }
        public bool HidePnr { get; set; }
        public bool RerouteOnCostCenter { get; set; }

        /// <summary>
        /// Actions &amp; approvals (data version 9). Off: one group of approvers for every product.
        /// On: several product groups, each with its own products (no product in two groups), book type and approvers.
        /// Flow, Level1 and BehalfOf are worked out from the groups when saving (summaries and reports read them).
        /// </summary>
        public bool ProductWise { get; set; }
        public List<ApprovalGroup> Groups { get; set; } = new List<ApprovalGroup>();

        /// <summary>
        /// Policy Based Approver (corporate only): approvers of chosen policies. Groups above are then for every other policy, and may be
        /// empty. Null in a save request: keep what is stored.
        /// </summary>
        public List<PolicyApproverSet> PolicySets { get; set; }

        public string UpdatedOn { get; set; }
    }

    /// <summary>The approver details of one or more policies (no policy is in two sets).</summary>
    public class PolicyApproverSet
    {
        public List<int> PolicyIds { get; set; } = new List<int>();
        public bool ProductWise { get; set; }
        public List<ApprovalGroup> Groups { get; set; } = new List<ApprovalGroup>();
    }

    /// <summary>One product group of the approver details: its products, book type and approvers in order.</summary>
    public class ApprovalGroup
    {
        /// <summary>Product codes (<see cref="ApproverRules.ProductCodes"/>); empty when not product-wise.</summary>
        public List<string> Products { get; set; } = new List<string>();
        /// <summary>EB = Self booking, TD = Travel desk, TC = Travel co-ordinator. Required when product-wise.</summary>
        public string BookType { get; set; }
        public List<ApproverLine> Approvers { get; set; } = new List<ApproverLine>();
    }

    /// <summary>One approver of a group (first, second, … up to <see cref="ApproverRules.MaxLines"/>).</summary>
    public class ApproverLine
    {
        public int EmployeeId { get; set; }
        /// <summary>Serial approver: approves in order, one after another (not for an intimation).</summary>
        public bool Serial { get; set; }
        /// <summary>Optional: the employee this approver approves on behalf of.</summary>
        public int? BehalfOf { get; set; }
        /// <summary>"Approval" or "Intimation" (informed only).</summary>
        public string Type { get; set; }
        /// <summary>Policy codes the approver handles: OP, WP, CF, NC, EA, CS.</summary>
        public List<string> Policies { get; set; } = new List<string>();
    }

    public class ActivityEntry
    {
        public string At { get; set; }
        public string Kind { get; set; }
        public string Text { get; set; }
    }
}
