#nullable enable
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>Hierarchy Wise Approver (HWA): identified by Level Code (no email validation on it).</summary>
public sealed class HierarchyApproverValidator : IRecordValidator
{
    public bool Supports(UploadCategory category) => category == UploadCategory.HWA;

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        Mandatory(r, ctx);
        var col = ctx.Schema.Find("LevelCode")!;
        var level = r[col.Index];
        if (!string.IsNullOrWhiteSpace(level) && ctx.ReferenceAvailable && !ctx.AllLevelCodes.Contains(level))
        {
            if (ctx.AllLevelNames.TryGetValue(level, out var code))
                Add(r, col, ErrorCodes.LevelCode, $"\"{level}\" is a hierarchy name; the Level Code is required.", ValidationSeverity.Error, $"Use the code {code}.", code);
            else
                Add(r, col, ErrorCodes.LevelCode, $"Level Code \"{level}\" is not available for this corporate.", ValidationSeverity.Error,
                    "Use a code from the Hierarchy Master sheet.");
        }
        ApproverGroups.Validate(r, ctx, employeeEmail: null);
        NumericIdentifiers(r, ctx);
        NotSaved(r, ctx);
    }
}
