#nullable enable
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>Product Wise Approver (PW): Email ID + five product groups with Booking Type.</summary>
public sealed class ProductApproverValidator : IRecordValidator
{
    public bool Supports(UploadCategory category) => category == UploadCategory.PW;

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        Mandatory(r, ctx);
        Email(r, ctx, "EmailId", ErrorCodes.InvalidEmail, checkDomain: true);
        ExistingEmployee(r, ctx, "This email is not an existing employee of the selected corporate.");
        ApproverGroups.Validate(r, ctx, r[ctx.Schema.IndexOf("EmailId")]);
        NotSaved(r, ctx);
    }
}

/// <summary>Shared product-group rules for PW and HWA.</summary>
internal static class ApproverGroups
{
    public static void Validate(UploadRecord r, ValidationContext ctx, string? employeeEmail)
    {
        var anyGroup = false;
        var anyPrevious = false;   // the first filled group is the legacy "first approver block"
        for (var g = 1; g <= 5; g++)
        {
            var p = $"PW{g}";
            var groupCols = ctx.Schema.Columns.Where(c => c.FieldKey.StartsWith(p + ".", StringComparison.Ordinal)).ToList();
            if (groupCols.All(c => string.IsNullOrWhiteSpace(r[c.Index]))) continue;
            anyGroup = true;

            var products = ctx.Schema.Find($"{p}.Products")!;
            var a1 = ctx.Schema.Find($"{p}.A1.Email")!;
            if (string.IsNullOrWhiteSpace(r[products.Index]))
                Add(r, products, ErrorCodes.Incomplete, $"{products.Group} has approver details but no product codes.", ValidationSeverity.Warning,
                    $"Enter comma-separated product codes such as {string.Join(",", ctx.ProductCodes.Take(2))}.");
            else
                CodeList(r, ctx, $"{p}.Products", ctx.ProductCodes, products.Group!, ErrorCodes.ProductCode);

            if (string.IsNullOrWhiteSpace(r[a1.Index]))
                Add(r, a1, ErrorCodes.Incomplete, $"{products.Group} has no First Approver.", ValidationSeverity.Warning);

            Approver(r, ctx, $"{p}.A1", employeeEmail);
            Approver(r, ctx, $"{p}.A2", employeeEmail);
            CodeList(r, ctx, $"{p}.BookingType", ReferenceCodeHelper.BookingTypeSet, "Booking Type");

            // Legacy PW (STS_COMMON_CBT_SERVICE OtherApiController 1634) saved a row only when the booking type of its first approver
            // block was exactly T, D or C; any other value (blank or a list such as "T,D") made the whole row fail.
            if (!anyPrevious && ctx.Schema.Find($"{p}.BookingType") is { } booking
                && r[booking.Index]?.Trim().ToUpperInvariant() is not ("T" or "D" or "C"))
                Add(r, booking, ErrorCodes.InvalidCode, $"{products.Group} – Booking Type must be exactly one of T, D or C.", ValidationSeverity.Error,
                    "Enter a single code: T = Self Booking, D = Travel Desk, C = Travel Coordinator.");
            anyPrevious = true;
        }

        if (!anyGroup)
            Add(r, ctx.Schema.Find($"PW1.Products"), ErrorCodes.Incomplete, "No product approver groups are filled in.", ValidationSeverity.Warning);
    }
}
