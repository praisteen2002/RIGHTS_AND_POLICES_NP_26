#nullable enable
using System.Net.Mail;
using System.Text.RegularExpressions;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;

namespace Employee_Management.Operations.Validators;

/// <summary>Category-specific record validator.</summary>
public interface IRecordValidator
{
    bool Supports(UploadCategory category);
    void Validate(UploadRecord record, ValidationContext context);
}

/// <summary>Per-run lookup structures (built once, then O(1) lookups per row).</summary>
public sealed class ValidationContext
{
    public ValidationContext(TemplateSchema schema, CorporateReferenceData reference, UploadOptions options, IEnumerable<UploadRecord> records)
    {
        Schema = schema;
        Reference = reference;
        Options = options;
        Mandatory = options.MandatoryFields.TryGetValue(schema.Category.ToString(), out var fields)
            ? fields.ToHashSet(StringComparer.Ordinal)
            : [];

        var emailIndex = schema.IndexOf("EmailId");
        UploadEmails = emailIndex < 0
            ? new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            : records.Select(r => r[emailIndex]).Where(e => !string.IsNullOrWhiteSpace(e)).Select(e => e!.Trim())
                .ToHashSet(StringComparer.OrdinalIgnoreCase);

        foreach (var level in reference.HierarchyLevels)
        {
            var lookup = new HierarchyLookup(
                level.Items.Select(i => i.Code.Trim()).ToHashSet(StringComparer.OrdinalIgnoreCase),
                level.Items.GroupBy(i => i.Name.Trim(), StringComparer.OrdinalIgnoreCase)
                    .ToDictionary(g => g.Key, g => g.First().Code, StringComparer.OrdinalIgnoreCase));
            Levels[ExcelColumnMapper.NormalizeHeader(level.Name)] = lookup;
            foreach (var code in lookup.Codes) AllLevelCodes.Add(code);
            foreach (var (name, code) in lookup.NameToCode) AllLevelNames.TryAdd(name, code);
        }
    }

    public TemplateSchema Schema { get; }
    public CorporateReferenceData Reference { get; }
    public UploadOptions Options { get; }
    public IReadOnlySet<string> Mandatory { get; }
    public IReadOnlySet<string> UploadEmails { get; }
    public Dictionary<string, HierarchyLookup> Levels { get; } = [];
    public HashSet<string> AllLevelCodes { get; } = new(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, string> AllLevelNames { get; } = new(StringComparer.OrdinalIgnoreCase);
    public bool ReferenceAvailable => Reference.IsAvailable;

    /// <summary>Approver product codes: the tenant's active products from the product master when known, else the legacy code list.</summary>
    public IReadOnlySet<string> ProductCodes => field ??= Reference.Products.Count > 0
        ? Reference.Products.Select(p => p.Code).ToHashSet(StringComparer.OrdinalIgnoreCase)
        : ReferenceCodeHelper.ProductCodeSet;

    /// <summary>Whether the corporate's existing employee emails are known (an empty list means not loaded).</summary>
    public bool EmployeesKnown => ReferenceAvailable && Reference.ExistingEmployeeEmails.Count > 0;

    /// <summary>Employee Update / Transfer: the selected (source) corporate and its employees by email (null = not loaded).</summary>
    public string? SourceClientCode { get; init; }
    public IReadOnlyDictionary<string, CorporateEmployee>? SourceEmployees { get; init; }

    /// <summary>Transfer: the destination corporate and its employees. <see cref="Reference"/> is then the destination's reference data.</summary>
    public string? DestinationClientCode { get; init; }
    public string? DestinationClientName { get; init; }
    public IReadOnlyDictionary<string, CorporateEmployee>? DestinationEmployees { get; init; }

    /// <summary>Update / Transfer: optional columns not present in the file (blank header). Never set for Employee Bulk Upload.</summary>
    public IReadOnlySet<int> AbsentColumns { get; init; } = new HashSet<int>();

    /// <summary>Active/Inactive, Allow Login: active EMPLOYEE_STATUS codes (Code, Name = label). Empty = not known (checked on save).</summary>
    public IReadOnlyList<HierarchyItem> EmployeeStatuses { get; init; } = [];

    /// <summary>Destination employee codes (case-insensitive), for the transfer code-conflict check.</summary>
    public IReadOnlySet<string> DestinationEmployeeCodes => field ??= (DestinationEmployees?.Values ?? [])
        .Where(e => !string.IsNullOrWhiteSpace(e.EmployeeCode)).Select(e => e.EmployeeCode!.Trim()).ToHashSet(StringComparer.OrdinalIgnoreCase);

    public sealed record HierarchyLookup(HashSet<string> Codes, Dictionary<string, string> NameToCode);
}

/// <summary>Reusable field rules shared by the category validators.</summary>
public static partial class FieldRules
{
    [GeneratedRegex(@"^[^@\s,;]+@[^@\s,;]+\.[^@\s,;]{2,}$", RegexOptions.CultureInvariant)]
    private static partial Regex EmailPattern();

    [GeneratedRegex(@"^[A-Z]{5}[0-9]{4}[A-Z]$", RegexOptions.CultureInvariant)]
    private static partial Regex PanPattern();

    public static bool IsValidEmail(string? value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Length > 254 || !EmailPattern().IsMatch(value)) return false;
        return MailAddress.TryCreate(value, out var addr) && string.Equals(addr.Address, value, StringComparison.OrdinalIgnoreCase);
    }

    public static string Mask(string? value)
    {
        if (string.IsNullOrEmpty(value)) return "";
        return value.Length <= 4 ? new string('*', value.Length) : new string('*', value.Length - 4) + value[^4..];
    }

    public static void Add(UploadRecord record, ColumnDefinition? column, string code, string message, ValidationSeverity severity,
        string? suggestion = null, string? suggestedValue = null)
    {
        var raw = column is null ? null : record[column.Index];
        var shown = column?.IsSensitive == true ? Mask(raw) : raw;
        record.Issues.Add(new ValidationIssue(record.RowNumber, column?.Index, column?.Letter, column?.Header.Trim(), column?.FieldKey,
            shown, code, message, severity, suggestion, column?.IsSensitive == true ? null : suggestedValue));
    }

    /// <summary>A warning on every filled cell whose value is validated but not saved (see TemplateSchemaFactory.NotSavedReason): nothing is dropped silently.</summary>
    public static void NotSaved(UploadRecord r, ValidationContext ctx)
    {
        foreach (var col in ctx.Schema.Columns)
        {
            var value = r[col.Index];
            if (string.IsNullOrWhiteSpace(value)) continue;
            // Update / Transfer check Company ID against the selected corporate (OperationRules.CorporateCode) instead.
            if (col.FieldKey == "CompanyId" && ctx.Schema.Category.IsOperation()) continue;
            if (Helpers.TemplateSchemaFactory.NotSavedReason(col.FieldKey) is { } reason)
                Add(r, col, ErrorCodes.NotSaved, $"{Label(col)}: {reason}", ValidationSeverity.Warning);
            else if (col.FieldKey == "UserType" && value.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                         .Where(Helpers.TemplateSchemaFactory.UserTypeNotSaved.Contains).ToList() is { Count: > 0 } codes)
                Add(r, col, ErrorCodes.NotSaved, $"User Type {string.Join(", ", codes)} is not saved yet (no employee role flag for it); C and A are saved.",
                    ValidationSeverity.Warning);
        }
    }

    public static string Label(ColumnDefinition c) => c.Group is { } g && g != c.Header.Trim() && c.Group != "Identity Proof"
        ? $"{g} – {c.Header.Trim()}"
        : c.Header.Trim();

    public static void Mandatory(UploadRecord r, ValidationContext ctx)
    {
        foreach (var key in ctx.Mandatory)
        {
            var col = ctx.Schema.Find(key);
            // A column the file does not have (legacy hidden column without header) cannot be mandatory (Update / Transfer only).
            if (col is not null && !ctx.AbsentColumns.Contains(col.Index) && string.IsNullOrWhiteSpace(r[col.Index]))
                Add(r, col, ErrorCodes.Mandatory, $"{Label(col)} is missing.", ValidationSeverity.Error, $"Enter a value in column {col.Letter}.");
        }
    }

    public static void Email(UploadRecord r, ValidationContext ctx, string key, string code, bool checkDomain)
    {
        var col = ctx.Schema.Find(key);
        if (col is null) return;
        var value = r[col.Index];
        if (string.IsNullOrWhiteSpace(value)) return;

        if (!IsValidEmail(value))
        {
            var cleaned = new string(value.Where(ch => !char.IsWhiteSpace(ch)).ToArray()).TrimEnd('.', ',', ';');
            var suggestion = cleaned != value && IsValidEmail(cleaned) ? cleaned : null;
            Add(r, col, code, code == ErrorCodes.ApproverEmail ? $"{Label(col)} email address looks invalid." : "Email address looks invalid.",
                ValidationSeverity.Warning,
                suggestion is null ? "Use the format name@company.com without spaces." : $"Did you mean \"{suggestion}\"?", suggestion);
            return;
        }

        if (checkDomain && ctx.Reference.AllowedEmailDomains.Count > 0)
        {
            var domain = value[(value.LastIndexOf('@') + 1)..];
            if (!ctx.Reference.AllowedEmailDomains.Contains(domain))
                Add(r, col, ErrorCodes.EmailDomain,
                    $"The email domain \"{domain}\" is not one of this corporate's known domains.",
                    ctx.Options.EnforceEmailDomains ? ValidationSeverity.Error : ValidationSeverity.Warning,
                    $"Known domains: {string.Join(", ", ctx.Reference.AllowedEmailDomains)}.");
        }
    }

    public static void Code(UploadRecord r, ValidationContext ctx, string key, IReadOnlySet<string> allowed, string label)
    {
        var col = ctx.Schema.Find(key);
        if (col is null) return;
        var value = r[col.Index];
        if (string.IsNullOrWhiteSpace(value)) return;
        if (!allowed.Contains(value))
            Add(r, col, ErrorCodes.InvalidCode, $"{label} \"{value}\" is not a known code.", ValidationSeverity.Warning,
                $"Use one of: {string.Join(", ", allowed)}.");
    }

    public static void CodeList(UploadRecord r, ValidationContext ctx, string key, IReadOnlySet<string> allowed, string label, string errorCode = ErrorCodes.InvalidCode)
    {
        var col = ctx.Schema.Find(key);
        if (col is null) return;
        var invalid = ReferenceCodeHelper.SplitCodes(r[col.Index]).Where(c => !allowed.Contains(c)).ToList();
        if (invalid.Count > 0)
            Add(r, col, errorCode, $"{label} contains unknown code(s): {string.Join(", ", invalid)}.", ValidationSeverity.Warning,
                allowed.Count <= 12 ? $"Use comma-separated codes from: {string.Join(", ", allowed)}." : "See the ProductwiseApproverDescriptions sheet for valid codes.");
    }

    public static void Date(UploadRecord r, ValidationContext ctx, string key, bool mustBePast)
    {
        var col = ctx.Schema.Find(key);
        if (col is null) return;
        var value = r[col.Index];
        if (string.IsNullOrWhiteSpace(value)) return;

        if (!DateHelper.TryParseExcelDate(value, out var date))
        {
            var suggestion = DateHelper.SuggestExcelDate(value);
            Add(r, col, ErrorCodes.InvalidDate, $"{col.Header} is not a valid DD-MMM-YYYY date; the server will reject this record.", ValidationSeverity.Warning,
                suggestion is null ? "Type the date as text, e.g. 05-Jan-1990." : $"Did you mean {suggestion}?", suggestion);
            return;
        }
        if (r.DateCells?.Contains(col.Index) == true)
            Add(r, col, ErrorCodes.DateConverted, $"{col.Header} was an Excel date and was read as {value}.", ValidationSeverity.Information);
        if (mustBePast && date > DateOnly.FromDateTime(DateTime.Today))
            Add(r, col, ErrorCodes.DateRange, $"{col.Header} is in the future.", ValidationSeverity.Warning);
        if (date.Year < 1900)
            Add(r, col, ErrorCodes.DateRange, $"{col.Header} looks too old to be correct.", ValidationSeverity.Warning);
    }

    /// <summary>Warns when Excel already converted an identifier into a number (leading zeros or digits may be lost).</summary>
    public static void NumericIdentifiers(UploadRecord r, ValidationContext ctx)
    {
        if (r.NumericCells is null) return;
        foreach (var index in r.NumericCells)
        {
            var col = ctx.Schema.Columns[index];
            var value = r[index] ?? "";
            if (value.Length >= 16)
                Add(r, col, ErrorCodes.NumericIdentifier, $"{Label(col)} was stored by Excel as a number and digits beyond the 15th were lost.",
                    ValidationSeverity.Warning, "Format the column as Text in Excel and re-enter the value.");
            else if (col.FieldKey == "MobileNo" && value.Length >= 10)
                Add(r, col, ErrorCodes.NumericIdentifier, "Mobile No. was stored as a number in Excel.", ValidationSeverity.Information,
                    "Format the column as Text to keep any leading zero.");
            else
                Add(r, col, ErrorCodes.NumericIdentifier, $"{Label(col)} was stored as a number in Excel; any leading zeros may have been lost.",
                    ValidationSeverity.Warning, "Check the value. Format the column as Text in Excel and re-enter it if a leading zero is missing.");
        }
    }

    /// <summary>Validates one approver block (email, serial, approval type, policies) and its completeness.</summary>
    public static void Approver(UploadRecord r, ValidationContext ctx, string prefix, string? employeeEmail)
    {
        var emailCol = ctx.Schema.Find($"{prefix}.Email");
        if (emailCol is null) return;
        var approver = r[emailCol.Index];

        Email(r, ctx, $"{prefix}.Email", ErrorCodes.ApproverEmail, checkDomain: false);
        // Legacy: On Behalf is the email of the person the approver acts for (class Emailidcls in EmployeeBulkUpload.js), not Y/N.
        Email(r, ctx, $"{prefix}.OnBehalf", ErrorCodes.ApproverEmail, checkDomain: false);
        Code(r, ctx, $"{prefix}.Serial", ReferenceCodeHelper.SerialSet, "Serial");
        Code(r, ctx, $"{prefix}.ApprovalType", ReferenceCodeHelper.ApprovalTypeSet, "Approval Type");
        CodeList(r, ctx, $"{prefix}.Policies", ReferenceCodeHelper.PolicyCodeSet, "Policies", ErrorCodes.PolicyCode);

        if (string.IsNullOrWhiteSpace(approver))
        {
            var detailFilled = new[] { "Serial", "OnBehalf", "ApprovalType", "Policies" }
                .Select(s => ctx.Schema.Find($"{prefix}.{s}"))
                .Any(c => c is not null && !string.IsNullOrWhiteSpace(r[c.Index]));
            if (detailFilled)
                Add(r, emailCol, ErrorCodes.Incomplete, $"{Label(emailCol)} is empty but its approval details are filled in.", ValidationSeverity.Warning,
                    "Enter the approver email address or clear the approval details.");
            return;
        }

        if (!IsValidEmail(approver)) return;

        if (employeeEmail is not null && string.Equals(approver, employeeEmail, StringComparison.OrdinalIgnoreCase))
            Add(r, emailCol, ErrorCodes.SelfApprover, "The employee is set as their own approver.", ValidationSeverity.Warning,
                "Check that a different approver was intended.");

        if (ctx.EmployeesKnown && !ctx.Reference.ExistingEmployeeEmails.Contains(approver) && !ctx.UploadEmails.Contains(approver))
            Add(r, emailCol, ErrorCodes.ApproverUnknown,
                $"Approver {approver} is not an existing employee of this corporate and is not in this upload.", ValidationSeverity.Warning,
                "Make sure the approver exists or is created before (or in) this upload.");
    }

    /// <summary>
    /// Validates dynamic hierarchy columns against the corporate hierarchy master. A blank cell keeps the employee's stored value
    /// (nothing for a new employee); Hierarchy only (H) needs at least one value.
    /// </summary>
    public static void HierarchyColumns(UploadRecord r, ValidationContext ctx)
    {
        var columns = ctx.Schema.Columns.Where(c => c.Kind == FieldKind.Hierarchy).ToList();
        if (ctx.Schema.Category is UploadCategory.H or UploadCategory.TH && columns.Count > 0 && columns.All(c => string.IsNullOrWhiteSpace(r[c.Index])))
            Add(r, columns[0], ErrorCodes.Mandatory, "No hierarchy values are filled in.", ValidationSeverity.Error, "Enter at least one hierarchy code.");
        foreach (var col in columns)
        {
            var value = r[col.Index];
            if (string.IsNullOrWhiteSpace(value)) continue;
            if (!ctx.ReferenceAvailable) continue;

            if (!ctx.Levels.TryGetValue(ExcelColumnMapper.NormalizeHeader(col.HierarchyLevel), out var lookup))
            {
                Add(r, col, ErrorCodes.HierarchyCode, $"\"{col.HierarchyLevel}\" is not a hierarchy level of this corporate.", ValidationSeverity.Warning);
                continue;
            }
            if (lookup.Codes.Contains(value)) continue;

            if (lookup.NameToCode.TryGetValue(value, out var code))
                Add(r, col, ErrorCodes.HierarchyCode, $"\"{value}\" is a {col.HierarchyLevel} name; the code is required.", ValidationSeverity.Error,
                    $"Use the code {code}.", code);
            else if (ctx.Schema.Category is UploadCategory.EH or UploadCategory.H
                     && System.Text.RegularExpressions.Regex.IsMatch(value.Trim(), "^[A-Za-z0-9._-]{1,15}$"))
                // Employee with Hierarchy / Hierarchy only: a well-formed code that is not yet a value of this hierarchy is created when the
                // upload is saved (P_EBU_EMPLOYEE_BULKUPLOAD_PROCESS v7: T_M_LEVEL + T_M_LEVEL_MAPPING, name = code). The database refuses it
                // with the exact reason when the code is taken by another hierarchy or equals the name of an existing value.
                Add(r, col, ErrorCodes.HierarchyCode, $"{col.HierarchyLevel} code \"{value}\" is not an existing value; it will be created for this corporate when the upload is saved.",
                    ValidationSeverity.Warning, "The new value is named after its code; edit the name later in Hierarchy Creation.");
            else
                Add(r, col, ErrorCodes.HierarchyCode, $"{col.HierarchyLevel} code \"{value}\" is not available for this corporate.", ValidationSeverity.Error,
                    "Use a code from the Hierarchy Master sheet of the sample workbook.");
        }
    }

    public static void ExistingEmployee(UploadRecord r, ValidationContext ctx, string message)
    {
        var col = ctx.Schema.Find("EmailId");
        var email = col is null ? null : r[col.Index];
        if (col is null || !ctx.EmployeesKnown || !IsValidEmail(email)) return;
        if (!ctx.Reference.ExistingEmployeeEmails.Contains(email!))
            Add(r, col, ErrorCodes.EmployeeUnknown, message, ValidationSeverity.Warning, "Check the email address or create the employee first.");
    }

    public static bool IsPan(string value) => PanPattern().IsMatch(value);
}
