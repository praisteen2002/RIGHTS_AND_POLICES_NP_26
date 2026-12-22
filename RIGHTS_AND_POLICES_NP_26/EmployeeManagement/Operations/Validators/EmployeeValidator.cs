#nullable enable
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using static Employee_Management.Operations.Validators.FieldRules;

namespace Employee_Management.Operations.Validators;

/// <summary>Employee (E) and Employee with Hierarchy (EH) rows; Employee Update (UE / UEH) rows of existing employees.</summary>
public sealed class EmployeeValidator : IRecordValidator
{
    public bool Supports(UploadCategory category) => category.IsEmployeeSheet();

    public void Validate(UploadRecord r, ValidationContext ctx)
    {
        var s = ctx.Schema;
        var isUpdate = s.Category.IsEmployeeUpdate();
        Mandatory(r, ctx);
        Email(r, ctx, "EmailId", ErrorCodes.InvalidEmail, checkDomain: !isUpdate);
        var email = r[s.IndexOf("EmailId")];
        if (isUpdate)
        {
            OperationRules.CorporateCode(r, ctx, "CompanyId", ctx.SourceClientCode, "");
            if (!OperationRules.SampleRow(r, ctx)) ExistingForUpdate(r, ctx, email);
        }

        // Legacy preview used a select with Mr./Mrs./Ms.; any other title stayed unselected and blocked submission.
        var title = r[s.IndexOf("Title")];
        if (!string.IsNullOrWhiteSpace(title) && Services.LegacyPayloadBuilder.NormalizeTitle(title) == "")
            Add(r, s.Find("Title"), ErrorCodes.Title, $"Title \"{title}\" is not allowed.", ValidationSeverity.Error, "Use Mr., Mrs. or Ms.");

        var mobile = r[s.IndexOf("MobileNo")];
        if (!string.IsNullOrWhiteSpace(mobile) && !mobile.TrimStart('+').All(char.IsDigit))
            Add(r, s.Find("MobileNo"), ErrorCodes.IdentifierFormat, "Mobile No. should contain digits only.", ValidationSeverity.Warning);

        Date(r, ctx, "DOB", mustBePast: true);
        Date(r, ctx, "DOJ", mustBePast: false);

        var booking = s.Find("BookingType")!;
        if (string.IsNullOrWhiteSpace(r[booking.Index]))
        {
            // Update: a blank cell keeps the saved value, no default is applied.
            if (!isUpdate && !string.IsNullOrWhiteSpace(ctx.Options.DefaultBookingType))
                Add(r, booking, ErrorCodes.DefaultApplied, $"Booking Type is empty; the backend default \"{ctx.Options.DefaultBookingType}\" (Travel Desk) applies.", ValidationSeverity.Information);
        }
        else Code(r, ctx, "BookingType", ReferenceCodeHelper.BookingTypeSet, "Booking Type");

        CodeList(r, ctx, "UserType", ReferenceCodeHelper.UserTypeSet, "User Type");
        for (var i = 1; i <= 3; i++) Approver(r, ctx, $"Approver{i}", email);
        if (isUpdate) OperationRules.ApproversKnown(r, ctx, ctx.SourceEmployees, "selected");

        if (!isUpdate && string.IsNullOrWhiteSpace(r[s.IndexOf("PassengerType")]) && !string.IsNullOrWhiteSpace(ctx.Options.DefaultPassengerType))
            Add(r, s.Find("PassengerType"), ErrorCodes.DefaultApplied, $"Passenger Type is empty; \"{ctx.Options.DefaultPassengerType}\" applies.", ValidationSeverity.Information);

        var pan = r[s.IndexOf("PanCard")];
        if (!string.IsNullOrWhiteSpace(pan) && !IsPan(pan.ToUpperInvariant()))
            Add(r, s.Find("PanCard"), ErrorCodes.IdentifierFormat, "PAN Card number format looks unusual (expected AAAAA9999A).", ValidationSeverity.Warning);
        var aadhar = r[s.IndexOf("AadharId")];
        if (!string.IsNullOrWhiteSpace(aadhar) && !(aadhar.Replace(" ", "").Length == 12 && aadhar.Replace(" ", "").All(char.IsDigit)))
            Add(r, s.Find("AadharId"), ErrorCodes.IdentifierFormat, "Aadhar ID should contain 12 digits.", ValidationSeverity.Warning);

        NumericIdentifiers(r, ctx);
        if (s.Category.HasHierarchyColumns()) HierarchyColumns(r, ctx);
        EmployeeMaster(r, ctx);
        NotSaved(r, ctx);
    }

    /// <summary>
    /// Employee Update: the email must be an employee of the selected corporate (never created), and a filled Employee Code must be
    /// that employee's code (it identifies the employee and is not changed). The procedure checks the same again when saving.
    /// </summary>
    private static void ExistingForUpdate(UploadRecord r, ValidationContext ctx, string? email)
    {
        if (OperationRules.ExistingEmployee(r, ctx, email) is not { } employee) return;
        var s = ctx.Schema;
        var code = r[s.IndexOf("EmployeeCode")]?.Trim();
        if (!string.IsNullOrEmpty(code) && !string.Equals(code, employee.EmployeeCode?.Trim(), StringComparison.OrdinalIgnoreCase))
            Add(r, s.Find("EmployeeCode"), ErrorCodes.EmployeeCodeMismatch,
                $"Employee Code \"{code}\" is not this employee's code. An employee code cannot be changed by upload.", ValidationSeverity.Error,
                string.IsNullOrWhiteSpace(employee.EmployeeCode) ? "Leave Employee Code blank." : $"Use {employee.EmployeeCode}.",
                employee.EmployeeCode);
    }

    /// <summary>T_M_EMPLOYEE column lengths and the product list format (codes are checked against the tenant on save).</summary>
    private static readonly (string Key, int Max)[] MasterLengths =
    [
        ("Title", 10), ("FirstName", 100), ("MiddleName", 100), ("LastName", 100), ("EmailId", 150),
        ("MobileNo", 20), ("EmployeeCode", 30), ("OrgUnitCode", 30), ("GradeCode", 20), ("Products", 100)
    ];

    private static void EmployeeMaster(UploadRecord r, ValidationContext ctx)
    {
        var s = ctx.Schema;
        foreach (var (key, max) in MasterLengths)
        {
            var value = r[s.IndexOf(key)];
            if (value is not null && value.Trim().Length > max)
                Add(r, s.Find(key), ErrorCodes.MaxLength, $"{s.Find(key)!.Header} is longer than {max} characters.", ValidationSeverity.Error);
        }
        // The selected corporate's codes (loaded once per corporate). An inactive org unit / grade is still accepted on save when it is
        // the employee's current one, which the preview cannot know: a warning, not an error.
        var reference = ctx.Reference;
        KnownCode(r, ctx, "OrgUnitCode", reference.OrgUnits, "org unit");
        KnownCode(r, ctx, "GradeCode", reference.Grades, "grade");

        var products = r[s.IndexOf("Products")];
        if (string.IsNullOrWhiteSpace(products)) return;
        var codes = products.Split(',', StringSplitOptions.TrimEntries);
        if (codes.Any(c => c.Length != 3 || !c.All(char.IsAsciiLetterOrDigit)) || codes.Distinct(StringComparer.OrdinalIgnoreCase).Count() != codes.Length)
            Add(r, s.Find("Products"), ErrorCodes.ProductCode, "Products must be 3-letter product codes, each once (e.g. AIR,HTL).", ValidationSeverity.Error);
        else if (reference.Products.Count > 0 && codes.FirstOrDefault(c => !reference.Products.Any(p => string.Equals(p.Code, c, StringComparison.OrdinalIgnoreCase))) is { } bad)
            Add(r, s.Find("Products"), ErrorCodes.ProductCode, $"Product \"{bad}\" is not active for this tenant.", ValidationSeverity.Error,
                "Use: " + string.Join(", ", reference.Products.Select(p => p.Code)));
    }

    private static void KnownCode(UploadRecord r, ValidationContext ctx, string key, IReadOnlyList<Models.Corporate.HierarchyItem> valid, string label)
    {
        var value = r[ctx.Schema.IndexOf(key)]?.Trim();
        if (string.IsNullOrEmpty(value) || valid.Count == 0 || valid.Any(v => string.Equals(v.Code, value, StringComparison.OrdinalIgnoreCase))) return;
        Add(r, ctx.Schema.Find(key), ErrorCodes.InvalidCode, $"\"{value}\" is not an active {label} of the selected corporate.", ValidationSeverity.Warning,
            "Use: " + string.Join(", ", valid.Select(v => v.Code)));
    }
}
