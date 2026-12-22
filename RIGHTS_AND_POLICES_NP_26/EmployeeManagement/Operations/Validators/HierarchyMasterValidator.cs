#nullable enable
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>
/// Hierarchy Master (HM): Hierarchy | Name | Code | Email Id, saved by usp_RP_SaveHierarchyLevels. The preview checks what that procedure
/// checks against the selected corporate (sizes, a code / name already used by the corporate); in-file duplicate codes are flagged by the
/// duplicate check. Group-wise, the other corporates of the group are checked by the procedure on save.
/// </summary>
public sealed class HierarchyMasterValidator : IRecordValidator
{
    // T_M_HIERARCHY_MASTER.HIR_NAME, T_M_LEVEL.LVL_NAME / LVL_CODE / LVL_COST_CENTER_HEAD_EMAIL (procedure parameter sizes).
    private static readonly (string Key, int Max)[] Lengths = [("Hierarchy", 75), ("Name", 100), ("Code", 15), ("EmailIds", 1000)];

    public bool Supports(UploadCategory category) => category == UploadCategory.HM;

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        var s = ctx.Schema;
        Mandatory(r, ctx);
        foreach (var (key, max) in Lengths)
            if (r[s.IndexOf(key)] is { } v && v.Trim().Length > max)
                Add(r, s.Find(key), ErrorCodes.MaxLength, $"{s.Find(key)!.Header} is longer than {max} characters.", ValidationSeverity.Error);

        var code = r[s.IndexOf("Code")]?.Trim();
        if (!string.IsNullOrEmpty(code) && !code.All(c => c is > ' ' and <= '~'))
            Add(r, s.Find("Code"), ErrorCodes.LevelCode, "Code may contain only letters, digits and symbols (no spaces).", ValidationSeverity.Error);

        var emails = r[s.IndexOf("EmailIds")];
        if (!string.IsNullOrWhiteSpace(emails) && emails.Split([',', ';'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                .FirstOrDefault(e => !IsValidEmail(e)) is { } bad)
            Add(r, s.Find("EmailIds"), ErrorCodes.InvalidEmail, $"\"{bad}\" is not a valid e-mail address.", ValidationSeverity.Error,
                "Separate several e-mail addresses with a comma.");

        // The selected corporate's saved hierarchies (P_FETCH_EMP_CORPORATE_LEVELS).
        var hierarchy = r[s.IndexOf("Hierarchy")]?.Trim();
        var name = r[s.IndexOf("Name")]?.Trim();
        if (string.IsNullOrEmpty(hierarchy) || !ctx.ReferenceAvailable) return;
        if (!string.IsNullOrEmpty(code) && ctx.AllLevelCodes.Contains(code))
            // Not ErrorCodes.Duplicate: the in-file duplicate check clears every issue with that code.
            Add(r, s.Find("Code"), ErrorCodes.LevelCode, $"Code \"{code}\" already exists for the selected corporate.", ValidationSeverity.Error);
        var level = ctx.Reference.HierarchyLevels.FirstOrDefault(l => string.Equals(l.Name, hierarchy, StringComparison.OrdinalIgnoreCase));
        if (level is null)
            Add(r, s.Find("Hierarchy"), ErrorCodes.DefaultApplied, $"\"{hierarchy}\" is not a hierarchy of the selected corporate: it is added to it on save.",
                ValidationSeverity.Information);
        else if (!string.IsNullOrEmpty(name) && level.Items.Any(i => string.Equals(i.Name, name, StringComparison.OrdinalIgnoreCase)))
            Add(r, s.Find("Name"), ErrorCodes.InvalidCode, $"\"{name}\" already exists in {level.Name} for the selected corporate.", ValidationSeverity.Error);
    }
}
