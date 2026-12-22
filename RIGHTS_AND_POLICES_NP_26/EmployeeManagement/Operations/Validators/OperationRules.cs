#nullable enable
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>Rules used only by Update Employee, Transfer Employee and Active/Inactive, Allow Login (never by Employee Bulk Upload).</summary>
public static class OperationRules
{
    /// <summary>
    /// A filled Company ID / From Corporate / To Corporate must be the corporate selected on the screen: a file prepared for another
    /// corporate is never applied to this one (legacy resolved the code from the file, which could update the wrong corporate).
    /// </summary>
    public static void CorporateCode(UploadRecord r, ValidationContext ctx, string key, string? expected, string which)
    {
        var col = ctx.Schema.Find(key);
        var value = col is null ? null : r[col.Index]?.Trim();
        if (col is null || string.IsNullOrEmpty(value) || expected is null) return;
        if (!string.Equals(value, expected, StringComparison.OrdinalIgnoreCase))
            Add(r, col, ErrorCodes.TransferRoute, $"{col.Header} \"{value}\" is not the selected {(which.Length > 0 ? which + " " : "")}corporate ({expected}).", ValidationSeverity.Error,
                $"Use {expected}, or select that corporate on the screen.", expected);
    }

    /// <summary>The example row of a generated sample (placeholder e-mail) is never submitted as a real employee.</summary>
    public static bool SampleRow(UploadRecord r, ValidationContext ctx)
    {
        var col = ctx.Schema.Find("EmailId");
        if (col is null || !TemplateSchemaFactory.IsSampleEmail(r[col.Index])) return false;
        Add(r, col, ErrorCodes.SampleRow, "This is the synthetic example row of the sample workbook, not a real employee.", ValidationSeverity.Error,
            "Delete the example row, or replace it with an existing employee's details.");
        return true;
    }

    /// <summary>
    /// Approvers / on-behalf persons that are not employees of the corporate the approver rows are saved for (Update: the selected
    /// corporate, Transfer: the destination). A warning: the procedure checks them against the tenant's active employees when saving.
    /// </summary>
    public static void ApproversKnown(UploadRecord r, ValidationContext ctx, IReadOnlyDictionary<string, Models.Corporate.CorporateEmployee>? employees, string which)
    {
        if (employees is null) return;
        for (var n = 1; n <= 3; n++)
            foreach (var key in new[] { $"Approver{n}.Email", $"Approver{n}.OnBehalf" })
            {
                var col = ctx.Schema.Find(key);
                var value = col is null ? null : r[col.Index]?.Trim();
                if (col is null || !IsValidEmail(value) || employees.ContainsKey(value!)) continue;
                Add(r, col, ErrorCodes.ApproverUnknown,
                    $"{Label(col)} {value} is not an employee of the {which} corporate; it is checked against the tenant's active employees when saving.",
                    ValidationSeverity.Warning, "Use an existing active employee as approver.");
            }
    }

    /// <summary>The existing employee of the selected corporate, or an error (Update / Status never create employees).</summary>
    public static Models.Corporate.CorporateEmployee? ExistingEmployee(UploadRecord r, ValidationContext ctx, string? email)
    {
        if (ctx.SourceEmployees is not { } employees || !IsValidEmail(email)) return null;
        if (employees.TryGetValue(email!.Trim(), out var employee)) return employee;
        Add(r, ctx.Schema.Find("EmailId"), ErrorCodes.EmployeeUnknown,
            "No employee with this Email ID exists in the selected corporate. Update Employee never creates employees.", ValidationSeverity.Error,
            "Check the email address, or use Employee Bulk Upload to create the employee.");
        return null;
    }
}

/// <summary>
/// Active/Inactive, Allow Login (UES, legacy FLAG S) rows: Email ID of an existing employee of the selected corporate, Employee Status
/// (an active EMPLOYEE_STATUS lookup code or label, legacy "Active") and Allow Login (Y / N). P_EBU_EMPLOYEE_STATUS_PROCESS checks the
/// same again when saving.
/// </summary>
public sealed class EmployeeStatusValidator : IRecordValidator
{
    public bool Supports(UploadCategory category) => category.IsStatusUpdate();

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        var s = ctx.Schema;
        Mandatory(r, ctx);
        OperationRules.CorporateCode(r, ctx, "CompanyId", ctx.SourceClientCode, "");
        Email(r, ctx, "EmailId", ErrorCodes.InvalidEmail, checkDomain: false);
        if (OperationRules.SampleRow(r, ctx)) return;
        var employee = OperationRules.ExistingEmployee(r, ctx, r[s.IndexOf("EmailId")]);

        var statusCol = s.Find("EmployeeStatus")!;
        var status = r[statusCol.Index]?.Trim();
        string? code = null;
        if (!string.IsNullOrEmpty(status))
        {
            if (ctx.EmployeeStatuses.Count == 0)
                Add(r, statusCol, ErrorCodes.ReferenceUnavailable, "The employee status codes could not be loaded; the status is checked when saving.",
                    ValidationSeverity.Information);
            else if (ResolveStatus(status, ctx.EmployeeStatuses) is { } match) code = match;
            else
                Add(r, statusCol, ErrorCodes.InvalidCode, $"Employee Status \"{status}\" is not an active employee status.", ValidationSeverity.Error,
                    "Use: " + string.Join(", ", ctx.EmployeeStatuses.Select(x => $"{x.Name} ({x.Code})")));
        }

        var loginCol = s.Find("AllowLogin")!;
        var login = r[loginCol.Index]?.Trim();
        bool? allow = null;
        if (!string.IsNullOrEmpty(login) && (allow = TemplateSchemaFactory.ParseAllowLogin(login)) is null)
            Add(r, loginCol, ErrorCodes.InvalidCode, $"Allow Login \"{login}\" must be Y or N.", ValidationSeverity.Error, "Use Y (allow) or N (block).");

        // Nothing to change: still a valid row (reported "No changes" after saving).
        if (employee is not null && code is not null && allow is not null && employee.LoginAllowed is { } current
            && string.Equals(employee.Status, code, StringComparison.OrdinalIgnoreCase) && current == allow)
            Add(r, statusCol, ErrorCodes.NoChange, "The employee already has this status and login access: nothing will change.", ValidationSeverity.Information);
    }

    /// <summary>A lookup code (A) or label (Active), case-insensitive; null when neither matches.</summary>
    public static string? ResolveStatus(string value, IReadOnlyList<Models.Corporate.HierarchyItem> statuses) =>
        statuses.FirstOrDefault(x => string.Equals(x.Code, value, StringComparison.OrdinalIgnoreCase))?.Code
        ?? statuses.FirstOrDefault(x => string.Equals(x.Name.Trim(), value, StringComparison.OrdinalIgnoreCase))?.Code;
}
