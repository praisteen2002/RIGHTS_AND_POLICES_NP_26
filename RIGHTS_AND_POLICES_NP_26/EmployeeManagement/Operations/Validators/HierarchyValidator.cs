#nullable enable
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>Hierarchy only (H): existing employee email + dynamic hierarchy codes.</summary>
public sealed class HierarchyValidator : IRecordValidator
{
    public bool Supports(UploadCategory category) => category == UploadCategory.H;

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        Mandatory(r, ctx);
        Email(r, ctx, "EmailId", ErrorCodes.InvalidEmail, checkDomain: true);
        ExistingEmployee(r, ctx, "This email is not an existing employee of the selected corporate.");

        HierarchyColumns(r, ctx);
        NumericIdentifiers(r, ctx);
        NotSaved(r, ctx);
    }
}
