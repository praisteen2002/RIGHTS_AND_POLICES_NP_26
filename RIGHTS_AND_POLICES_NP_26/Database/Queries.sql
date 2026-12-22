/* =====================================================================================================
   Rights & Policies - ready-to-use SELECT queries (readable names instead of ids)
   ===================================================================================================== */
SET QUOTED_IDENTIFIER ON;   -- SSMS has this on already; sqlcmd does not
GO

/* -----------------------------------------------------------------------------------------------------
   1. rp.RightValue - every configured right, with module, right, and who it is set for.
      Filter with the WHERE lines at the bottom (uncomment what you need).
   ----------------------------------------------------------------------------------------------------- */
SELECT
    m.ModuleId,
    m.ModuleCode                       AS Module,
    cat.CategoryName                   AS Category,
    r.RightCode,
    r.RightName,
    st.ScopeName                       AS SetFor,          -- Group / Corporate / Hierarchy / Employee
    s.TargetId,
    COALESCE(g.GroupName, c.CorporateName, hx.ComboName, e.EmployeeName) AS TargetName,
    COALESCE(c2.CorporateName, ce.CorporateName)                          AS CorporateOfTarget,
    CASE v.IsEnabled WHEN 1 THEN 'ON' ELSE 'OFF' END AS Value,
    r.DefaultOn,
    v.SettingsJson,
    v.UpdatedBy,
    v.UpdatedOn
FROM rp.RightValue v
JOIN rp.[Right]        r   ON r.RightId = v.RightId
JOIN rp.Module         m   ON m.ModuleId = v.ModuleId
JOIN rp.RightCategory  cat ON cat.CategoryId = r.CategoryId
JOIN rp.ConfigScope    s   ON s.ScopeId = v.ScopeId
JOIN rp.ScopeType      st  ON st.ScopeTypeId = s.ScopeTypeId
LEFT JOIN rp.[Group]   g   ON g.GroupId = s.GroupId
LEFT JOIN rp.Corporate c   ON c.CorporateId = s.CorporateId
LEFT JOIN rp.Employee  e   ON e.EmployeeId = s.EmployeeId
LEFT JOIN rp.Corporate ce  ON ce.CorporateId = e.CorporateId
LEFT JOIN rp.HierarchyCombo x ON x.ComboId = s.ComboId
LEFT JOIN rp.Corporate c2  ON c2.CorporateId = x.CorporateId
OUTER APPLY (   -- "Location: Bangalore - Department: HR"
    SELECT STUFF((SELECT N' ' + NCHAR(183) + N' ' + h.HierarchyName + N': ' + hv.ValueName
                  FROM rp.HierarchyComboValue cv
                  JOIN rp.HierarchyValue hv ON hv.ValueId = cv.ValueId
                  JOIN rp.Hierarchy h       ON h.HierarchyId = cv.HierarchyId
                  WHERE cv.ComboId = x.ComboId
                  ORDER BY h.SortOrder
                  FOR XML PATH(''), TYPE).value('.', 'nvarchar(max)'), 1, 3, N'') AS ComboName
) hx
-- WHERE m.ModuleCode = 'Air'                 -- one module (tab)
-- WHERE st.ScopeCode = 'Corporate' AND s.TargetId = 12
-- WHERE r.RightCode = 'airAllowRebook'       -- where one right is overridden
ORDER BY m.SortOrder, st.Precedence, TargetName, cat.SortOrder, r.SortOrder;

/* -----------------------------------------------------------------------------------------------------
   2. How many rights each scope has set, per module (quick overview).
   ----------------------------------------------------------------------------------------------------- */
SELECT st.ScopeName AS SetFor, s.TargetId, m.ModuleCode AS Module,
       COUNT(*) AS RightsSet, SUM(CASE WHEN v.IsEnabled = 1 THEN 1 ELSE 0 END) AS TurnedOn
FROM rp.RightValue v
JOIN rp.ConfigScope s ON s.ScopeId = v.ScopeId
JOIN rp.ScopeType st  ON st.ScopeTypeId = s.ScopeTypeId
JOIN rp.Module m      ON m.ModuleId = v.ModuleId
GROUP BY st.ScopeName, st.Precedence, s.TargetId, m.ModuleCode, m.SortOrder
ORDER BY st.Precedence, s.TargetId, m.SortOrder;

/* -----------------------------------------------------------------------------------------------------
   3. One employee's effective rights for one module (own > hierarchy > corporate > group > default).
   ----------------------------------------------------------------------------------------------------- */
-- EXEC rp.usp_GetRights @ScopeCode = 'Employee', @TargetId = 1, @ModuleId = 2;

/* -----------------------------------------------------------------------------------------------------
   4. Policies with their products and rules.
   ----------------------------------------------------------------------------------------------------- */
SELECT p.PolicyId, p.PolicyName, p.Status,
       STUFF((SELECT ', ' + m.ModuleCode FROM rp.PolicyModule pm JOIN rp.Module m ON m.ModuleId = pm.ModuleId
              WHERE pm.PolicyId = p.PolicyId ORDER BY m.SortOrder FOR XML PATH('')), 1, 2, '') AS Products,
       d.RuleName, ISNULL(rm.ModuleCode, 'All') AS ForProduct, a.ActionName AS WhenBreached, pr.ParamsJson
FROM rp.Policy p
LEFT JOIN rp.PolicyRule pr   ON pr.PolicyId = p.PolicyId
LEFT JOIN rp.PolicyRuleDef d ON d.RuleId = pr.RuleId
LEFT JOIN rp.Module rm       ON rm.ModuleId = pr.ModuleId
LEFT JOIN rp.PolicyAction a  ON a.ActionId = pr.ActionId
ORDER BY p.PolicyName, d.SortOrder, pr.ModuleKey;

/* -----------------------------------------------------------------------------------------------------
   5. Policy assignments: which policy is set where.
   ----------------------------------------------------------------------------------------------------- */
SELECT p.PolicyName, st.ScopeName AS AssignedTo, s.TargetId,
       COALESCE(g.GroupName, c.CorporateName, e.EmployeeName, N'Hierarchy #' + CAST(s.ComboId AS NVARCHAR(10))) AS TargetName,
       pa.AssignedOn
FROM rp.PolicyAssignment pa
JOIN rp.Policy p       ON p.PolicyId = pa.PolicyId
JOIN rp.ConfigScope s  ON s.ScopeId = pa.ScopeId
JOIN rp.ScopeType st   ON st.ScopeTypeId = s.ScopeTypeId
LEFT JOIN rp.[Group] g   ON g.GroupId = s.GroupId
LEFT JOIN rp.Corporate c ON c.CorporateId = s.CorporateId
LEFT JOIN rp.Employee e  ON e.EmployeeId = s.EmployeeId
ORDER BY p.PolicyName, st.Precedence, TargetName;

/* -----------------------------------------------------------------------------------------------------
   6. Approver set-ups, one row per approver.
   ----------------------------------------------------------------------------------------------------- */
SELECT st.ScopeName AS SetFor, s.TargetId, f.FlowName, a.ProductWise,
       g.GroupNo, g.BookTypeCode,
       STUFF((SELECT ', ' + gp.ProductCode FROM rp.ApprovalGroupProduct gp
              WHERE gp.ApprovalGroupId = g.ApprovalGroupId FOR XML PATH('')), 1, 2, '') AS Products,
       l.ApproverNo, ap.EmployeeName AS Approver, l.LineType, l.IsSerial, bh.EmployeeName AS OnBehalfOf,
       STUFF((SELECT ', ' + lp.PolicyCode FROM rp.ApproverLinePolicy lp
              WHERE lp.ApprovalGroupId = l.ApprovalGroupId AND lp.ApproverNo = l.ApproverNo FOR XML PATH('')), 1, 2, '') AS PolicyCodes,
       a.UpdatedOn
FROM rp.ApproverSetup a
JOIN rp.ConfigScope s        ON s.ScopeId = a.ScopeId
JOIN rp.ScopeType st         ON st.ScopeTypeId = s.ScopeTypeId
JOIN rp.ApprovalFlow f       ON f.FlowId = a.FlowId
LEFT JOIN rp.ApprovalGroup g ON g.SetupId = a.SetupId
LEFT JOIN rp.ApproverLine l  ON l.ApprovalGroupId = g.ApprovalGroupId
LEFT JOIN rp.Employee ap     ON ap.EmployeeId = l.EmployeeId
LEFT JOIN rp.Employee bh     ON bh.EmployeeId = l.BehalfOfEmployeeId
ORDER BY st.Precedence, s.TargetId, g.GroupNo, l.ApproverNo;
