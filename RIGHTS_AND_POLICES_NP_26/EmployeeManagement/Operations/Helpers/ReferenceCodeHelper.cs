#nullable enable
using Employee_Management.Operations.Models.Upload;

namespace Employee_Management.Operations.Helpers;

public sealed record CodeDescription(string Code, string Description);

public sealed record CategoryInfo(
    UploadCategory Category,
    string Code,
    string Title,
    string Description,
    string Icon,
    string SheetName,
    string IdentifierLabel,
    IReadOnlyList<string> Instructions,
    bool ResetsApprovers);

/// <summary>Reference code lists from the legacy ProductwiseApproverDescriptions sheet and help text.</summary>
public static class ReferenceCodeHelper
{
    public static readonly IReadOnlyList<CodeDescription> DomesticProducts =
    [
        new("AIRD", "Airline Domestic"),
        new("GCRD", "Corporate Contracted Rates GDS Domestic"),
        new("CHOD", "Corporate Contracted Rates Hotel Domestic"),
        new("CGHD", "Corporate Contracted Rates Guest House Domestic"),
        new("CSAD", "Corporate Contracted Rates Service Apartments Domestic"),
        new("ONLINED", "Riya Contracted Rates Online Domestic"),
        new("GRRD", "Riya Contracted Rates GDS Domestic"),
        new("GRED", "Riya Contracted Rates GDS Retail Domestic"),
        new("RHOD", "Riya Contracted Rates Hotel Domestic"),
        new("RGHD", "Riya Contracted Rates Guest House Domestic"),
        new("RSAD", "Riya Contracted Rates Service Apartments Domestic")
    ];

    public static readonly IReadOnlyList<CodeDescription> InternationalProducts =
    [
        new("AIRI", "Airline International"),
        new("GCRI", "Corporate Contracted Rates GDS International"),
        new("CHOI", "Corporate Contracted Rates Hotel International"),
        new("CGHI", "Corporate Contracted Rates Guest House International"),
        new("CSAI", "Corporate Contracted Rates Service Apartments International"),
        new("ONLINEI", "Riya Contracted Rates Online International"),
        new("GRRI", "Riya Contracted Rates GDS International"),
        new("GREI", "Riya Contracted Rates GDS Retail International"),
        new("RHOI", "Riya Contracted Rates Hotel International"),
        new("RGHI", "Riya Contracted Rates Guest House International"),
        new("RSAI", "Riya Contracted Rates Service Apartments International")
    ];

    public static readonly IReadOnlyList<CodeDescription> OtherProducts =
    [
        new("ANCI", "Ancillary Services"),
        new("RES", "Reschedule"),
        new("BUSD", "Bus"),
        new("INSD", "Insurance"),
        new("TRND", "Train"),
        new("CARD", "Car"),
        new("VISAD", "Visa"),
        new("FOREXD", "Forex"),
        new("OFFH", "Offline Hotel")
    ];

    public static readonly IReadOnlyList<CodeDescription> Policies =
    [
        new("OP", "Outside Policy"),
        new("WP", "Within Policy"),
        new("CF", "Compliant"),
        new("NC", "Non-Compliant"),
        new("EA", "Exceptional / Deviation"),
        new("ALL", "All")
    ];

    public static readonly IReadOnlyList<CodeDescription> BookingTypes =
    [
        new("EB", "Self Booking"),
        new("TD", "Travel Desk"),
        new("TC", "Travel Coordinator")
    ];

    public static readonly IReadOnlyList<CodeDescription> UserTypes =
    [
        new("C", "Travel Coordinator"),
        new("A", "Travel Approver"),
        new("F", "Finance Approver"),
        new("S", "Secretary")
    ];

    public static readonly IReadOnlyList<CodeDescription> ApprovalTypes =
    [
        new("A", "Approval"),
        new("I", "Intimation")
    ];

    public static readonly IReadOnlyList<CodeDescription> SerialValues =
    [
        new("Y", "Yes"),
        new("N", "No")
    ];

    private static HashSet<string> ToSet(params IEnumerable<CodeDescription>[] lists) =>
        lists.SelectMany(l => l).Select(c => c.Code).ToHashSet(StringComparer.OrdinalIgnoreCase);

    public static readonly IReadOnlySet<string> ProductCodeSet = ToSet(DomesticProducts, InternationalProducts, OtherProducts);
    public static readonly IReadOnlySet<string> PolicyCodeSet = ToSet(Policies);
    public static readonly IReadOnlySet<string> BookingTypeSet = ToSet(BookingTypes);
    public static readonly IReadOnlySet<string> UserTypeSet = ToSet(UserTypes);
    public static readonly IReadOnlySet<string> ApprovalTypeSet = ToSet(ApprovalTypes);
    public static readonly IReadOnlySet<string> SerialSet = ToSet(SerialValues);

    /// <summary>Splits a comma-separated code list (e.g. "C,A"), trimming blanks.</summary>
    public static string[] SplitCodes(string? value) =>
        string.IsNullOrWhiteSpace(value)
            ? []
            : value.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    public static readonly IReadOnlyList<CategoryInfo> Categories =
    [
        new(UploadCategory.EH, "EH", "Employee With Hierarchy",
            "Create or update employees together with their hierarchy assignments.",
            "diagram", "Employee with Hierarchy", "Email ID",
            [
                "Use the \"Employee with Hierarchy\" sheet of the sample workbook.",
                "Fill employee details in columns C to AH and the hierarchy codes in the columns after PAN Card.",
                "Hierarchy values must be codes from the Hierarchy Master sheet of the selected corporate.",
                "Dates must use DD-MMM-YYYY, for example 05-Jan-1990."
            ], true),
        new(UploadCategory.E, "E", "Employee Only",
            "Create or update employee information without hierarchy changes.",
            "person", "Email ID", "Email ID",
            [
                "Use the \"Employee\" sheet of the sample workbook (34 columns, A and B stay blank).",
                "Approver columns are grouped: First, Second and Third approver each have Serial, On Behalf, Approval Type and Policies.",
                "Keep leading zeros by formatting identifier columns as Text before typing."
            ], true),
        new(UploadCategory.H, "H", "Hierarchy Only",
            "Update hierarchy information for existing employees.",
            "sitemap", "Hierarchy", "Email ID",
            [
                "Use the \"Hierarchy\" sheet: Email ID in column C and one column per hierarchy level from column D.",
                "Employees should already exist for the selected corporate.",
                "Use codes from the Hierarchy Master sheet."
            ], false),
        new(UploadCategory.PW, "PW", "Product Wise Approver",
            "Configure approvers based on travel products.",
            "box", "ProductwiseApprover", "Email ID",
            [
                "Use the \"ProductwiseApprover\" sheet: Email ID in column B and up to five product groups.",
                "Enter comma-separated product codes (e.g. AIRD,CHOD) in each \"Product Wise\" column.",
                "Existing approver assignments may be reset by the backend when this upload is submitted."
            ], true),
        new(UploadCategory.HWA, "HWA", "Hierarchy Wise Approver",
            "Configure approvers based on corporate hierarchy level codes.",
            "layers", "Hierarchywiseapprover", "Level Code",
            [
                "Use the \"Hierarchywiseapprover\" sheet: Level Code (not Email ID) in column B.",
                "Level Codes must exist in the selected corporate's hierarchy master.",
                "Up to five product groups; this sheet has no Booking Type column."
            ], true),
        new(UploadCategory.HM, "HM", "Hierarchy Master",
            "Create hierarchy values (levels) for the corporate or its whole group.",
            "sitemap", "Hierarchy Master", "Code",
            [
                "Use the \"Hierarchy Master\" sheet of the Hierarchy Master sample: Hierarchy | Name | Code | Email Id.",
                "A new hierarchy name is added to the hierarchy master; an existing one is reused.",
                "All rows are saved together: if one row fails, nothing is saved. Employees are not changed."
            ], false),
        // Employee Update and Transfer Employee (their own tabs; not shown on the bulk upload type cards).
        new(UploadCategory.UE, "UE", "Update Employee",
            "Update existing employees of the selected corporate. Employees are never created.",
            "person", "Employee", "Email ID",
            [
                "Use the \"Employee\" sheet (legacy layout A..AH): the employee is found by Email ID.",
                "Blank cells keep the saved value; only filled cells are changed. Rows with nothing different are reported \"No changes\".",
                "Employee Code identifies the employee and cannot be changed by upload.",
                "Optional Org Unit Code, Grade Code and Products columns come after PAN Card; without them the saved values stay."
            ], false),
        new(UploadCategory.UEH, "UEH", "Update Employee With Hierarchy",
            "Update existing employees and their hierarchy values. Employees are never created.",
            "diagram", "Employee with Hierarchy", "Email ID",
            [
                "Use the \"Employee with Hierarchy\" sheet: hierarchy columns start at AI, directly after PAN Card.",
                "Blank cells keep the saved value; a filled hierarchy column replaces only that hierarchy's value.",
                "Employee Code identifies the employee and cannot be changed by upload."
            ], false),
        new(UploadCategory.UES, "UES", "Active/Inactive, Allow Login",
            "Change the employee status and login access of existing employees.",
            "shield", "Active Inactive AllowLogin", "Email ID",
            [
                "Use the \"Active Inactive AllowLogin\" sheet: Email ID (C), Employee Status (D), Allow Login (E).",
                "Employee Status is an employee status code or name (e.g. A / Active); Allow Login is Y or N.",
                "Only the status and login access change; passwords, usernames, roles and MFA are never changed."
            ], false),
        new(UploadCategory.TE, "TE", "Transfer Employee",
            "Move active employees from the source corporate to the destination corporate of the same tenant.",
            "person", "Employee", "Email ID",
            [
                "Use the \"Employee\" sheet (legacy layout): From Corporate (A), To Corporate (B), Email ID (C).",
                "Optional destination Org Unit Code and Grade Code come after PAN Card; blank keeps the current code only when the destination has it.",
                "The employee's approvers of the source corporate are set inactive; destination approvers come from this file.",
                "An employee who is still an approver of others in the source corporate is not transferred."
            ], false),
        new(UploadCategory.TEH, "TEH", "Transfer Employee With Hierarchy",
            "Transfer employees and set their hierarchy values of the destination corporate.",
            "diagram", "Employee with Hierarchy", "Email ID",
            [
                "Use the \"Employee with Hierarchy\" sheet: From Corporate (A), To Corporate (B), Email ID (C), destination hierarchy from AI.",
                "Hierarchy columns are the destination corporate's. Saved values the destination does not have are removed.",
                "An employee who is still an approver of others in the source corporate is not transferred."
            ], false),
        new(UploadCategory.TH, "TH", "Transfer Employee, Hierarchy Only",
            "Transfer employees and give only their hierarchy values of the destination corporate.",
            "sitemap", "Hierarchy", "Email ID",
            [
                "Use the \"Hierarchy\" sheet: From Corporate (A), To Corporate (B), Email ID (C), destination hierarchy from D.",
                "At least one destination hierarchy value is required. Optional destination Org Unit Code and Grade Code follow the hierarchy.",
                "Personal details are kept. The employee's approvers of the source corporate are set inactive (no destination approvers are given).",
                "An employee who is still an approver of others in the source corporate is not transferred."
            ], false)
    ];

    /// <summary>Categories of the Employee Bulk Upload type cards (Update / Transfer / Status and Hierarchy Master have their own entry points).</summary>
    public static bool IsBulkUploadCard(UploadCategory c) => c is not UploadCategory.HM && !c.IsOperation();

    public static CategoryInfo GetCategory(UploadCategory category) => Categories.First(c => c.Category == category);

    public static bool TryParseCategory(string? value, out UploadCategory category) =>
        Enum.TryParse(value?.Trim(), ignoreCase: true, out category) && Enum.IsDefined(category);
}
