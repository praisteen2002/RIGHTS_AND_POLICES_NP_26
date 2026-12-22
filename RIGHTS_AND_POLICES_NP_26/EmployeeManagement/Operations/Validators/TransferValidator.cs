#nullable enable
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>
/// Transfer Employee (TE / TEH) rows. <see cref="ValidationContext.Reference"/> is the destination corporate's reference data.
/// Preview checks only: P_EBU_EMPLOYEE_TRANSFER_PROCESS checks everything again (and the approver block) when saving.
/// </summary>
public sealed class TransferValidator : IRecordValidator
{
    public bool Supports(UploadCategory category) => category.IsTransfer();

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        var s = ctx.Schema;
        Mandatory(r, ctx);
        // From Corporate / To Corporate (legacy A / B): when the file has them they must be the corporates selected on the screen.
        OperationRules.CorporateCode(r, ctx, "CompanyId", ctx.SourceClientCode, "source");
        OperationRules.CorporateCode(r, ctx, "NewCompanyId", ctx.DestinationClientCode, "destination");

        Email(r, ctx, "EmailId", ErrorCodes.InvalidEmail, checkDomain: false);
        if (OperationRules.SampleRow(r, ctx)) return;
        var email = r[s.IndexOf("EmailId")]?.Trim();
        if (IsValidEmail(email)) Employee(r, ctx, email!);

        DestinationCode(r, ctx, "OrgUnitCode", ctx.Reference.OrgUnits, "org unit", 50);
        DestinationCode(r, ctx, "GradeCode", ctx.Reference.Grades, "grade", 50);
        for (var i = 1; i <= 3; i++) Approver(r, ctx, $"Approver{i}", email);
        OperationRules.ApproversKnown(r, ctx, ctx.DestinationEmployees, "destination");
        if (s.Category.HasHierarchyColumns()) HierarchyColumns(r, ctx);
        // Serial is read but not saved (as in the employee upload).
        foreach (var col in s.Columns.Where(c => c.FieldKey.EndsWith(".Serial", StringComparison.Ordinal) && !string.IsNullOrWhiteSpace(r[c.Index])))
            Add(r, col, ErrorCodes.NotSaved, $"{Label(col)}: {Helpers.TemplateSchemaFactory.NotSavedReason(col.FieldKey)}", ValidationSeverity.Warning);
        NotApplied(r, ctx);
    }

    /// <summary>
    /// Personal columns of the legacy Employee layout (D..AH except the approvers): a transfer keeps the employee's personal data, so a
    /// filled cell is reported and not applied (Update Employee changes them). Nothing is dropped silently.
    /// </summary>
    private static readonly string[] PersonalKeys =
        ["Title", "FirstName", "MiddleName", "LastName", "MobileNo", "DOB", "DOJ", "Address", "BookingType", "UserType", "PassengerType",
         "AadharId", "VoterId", "DrivingLicense", "PanCard"];

    private static void NotApplied(UploadRecord r, ValidationContext ctx)
    {
        foreach (var key in PersonalKeys)
            if (ctx.Schema.Find(key) is { } col && !string.IsNullOrWhiteSpace(r[col.Index]))
                Add(r, col, ErrorCodes.NotApplied, $"{Label(col)} is not changed by a transfer (the employee's personal details are kept). Use Update Employee to change it.",
                    ValidationSeverity.Warning);
    }

    private static void Employee(UploadRecord r, ValidationContext ctx, string email)
    {
        var col = ctx.Schema.Find("EmailId");
        if (ctx.DestinationEmployees?.ContainsKey(email) == true)
        {
            Add(r, col, ErrorCodes.TransferConflict, "The employee already belongs to the destination corporate.", ValidationSeverity.Error);
            return;
        }
        if (ctx.SourceEmployees is not { } source) return;
        if (!source.TryGetValue(email, out var employee))
        {
            Add(r, col, ErrorCodes.EmployeeUnknown, "No employee with this Email ID exists in the source corporate.", ValidationSeverity.Error,
                "Check the email address and the selected source corporate.");
            return;
        }
        if (!employee.IsActive)
            Add(r, col, ErrorCodes.TransferConflict, $"Only active employees can be transferred (employee status {employee.Status}).", ValidationSeverity.Error);
        // Employee Code (legacy column I) identifies the employee and is kept: a different code is a different employee.
        if (ctx.Schema.Find("EmployeeCode") is { } codeCol && r[codeCol.Index]?.Trim() is { Length: > 0 } code
            && !string.Equals(code, employee.EmployeeCode?.Trim(), StringComparison.OrdinalIgnoreCase))
            Add(r, codeCol, ErrorCodes.EmployeeCodeMismatch, $"Employee Code \"{code}\" is not this employee's code. A transfer keeps the employee code.",
                ValidationSeverity.Error, string.IsNullOrWhiteSpace(employee.EmployeeCode) ? "Leave Employee Code blank." : $"Use {employee.EmployeeCode}.",
                employee.EmployeeCode);
        if (!string.IsNullOrWhiteSpace(employee.EmployeeCode) && ctx.DestinationEmployeeCodes.Contains(employee.EmployeeCode.Trim()))
            Add(r, col, ErrorCodes.TransferConflict,
                $"Employee code \"{employee.EmployeeCode}\" is already used in the destination corporate.", ValidationSeverity.Error);
    }

    /// <summary>A filled org unit / grade must be an active code of the destination (the destination has none: error too).</summary>
    private static void DestinationCode(UploadRecord r, ValidationContext ctx, string key, IReadOnlyList<Models.Corporate.HierarchyItem> valid, string label, int max)
    {
        var col = ctx.Schema.Find(key);
        var value = col is null ? null : r[col.Index]?.Trim();
        if (col is null) return;
        if (string.IsNullOrEmpty(value))
        {
            if (ctx.ReferenceAvailable && valid.Count == 0)
                Add(r, col, ErrorCodes.InvalidCode,
                    $"The destination corporate has no active {label}s: employees with an assigned {label} cannot be transferred until the destination's {label}s are set up.",
                    ValidationSeverity.Warning);
            return;
        }
        if (value.Length > max)
        {
            Add(r, col, ErrorCodes.MaxLength, $"{col.Header} is longer than {max} characters.", ValidationSeverity.Error);
            return;
        }
        if (!ctx.ReferenceAvailable) return;
        if (valid.Count == 0)
            Add(r, col, ErrorCodes.InvalidCode, $"The destination corporate has no active {label}s (destination master data is missing).", ValidationSeverity.Error);
        else if (!valid.Any(v => string.Equals(v.Code, value, StringComparison.OrdinalIgnoreCase)))
            Add(r, col, ErrorCodes.InvalidCode, $"\"{value}\" is not an active {label} of the destination corporate.", ValidationSeverity.Error,
                "Use: " + string.Join(", ", valid.Select(v => v.Code)));
    }
}
