#nullable enable
using Employee_Management.Operations.Helpers;

namespace Employee_Management.Operations.Models.Upload;

/// <summary>
/// The supported upload categories (five employee flows + Hierarchy Master; Employee Update UE / UEH / UES; Transfer Employee TE / TEH).
/// The enum names are the backend Uploadtype codes. Employee Update H / HWA reuse the H / HWA categories.
/// UES = Update Employee Status (legacy "Active/Inactive, Allow Login", FLAG S): employee status and login access only.
/// TH = Transfer Employee, Hierarchy Only (legacy Transfer mode, Hierarchy sheet, FLAG T): the employee is transferred and only the
/// destination hierarchy (and optional org unit / grade) is given; it is saved by the transfer procedure as a TEH batch.
/// </summary>
public enum UploadCategory { EH, E, H, PW, HWA, HM, UE, UEH, TE, TEH, UES, TH }

public static class UploadCategoryExtensions
{
    /// <summary>Employee Update of existing employees (never creates one).</summary>
    public static bool IsEmployeeUpdate(this UploadCategory c) => c is UploadCategory.UE or UploadCategory.UEH;

    /// <summary>Transfer Employee (source corporate → destination corporate).</summary>
    public static bool IsTransfer(this UploadCategory c) => c is UploadCategory.TE or UploadCategory.TEH or UploadCategory.TH;

    /// <summary>Active/Inactive, Allow Login (legacy FLAG S) of existing employees.</summary>
    public static bool IsStatusUpdate(this UploadCategory c) => c is UploadCategory.UES;

    /// <summary>Update / Transfer Employee categories with their own templates and procedures (never Employee Bulk Upload's).</summary>
    public static bool IsOperation(this UploadCategory c) => c.IsEmployeeUpdate() || c.IsTransfer() || c.IsStatusUpdate();

    /// <summary>Categories whose sheet has hierarchy columns of the (destination) corporate.</summary>
    public static bool HasHierarchyColumns(this UploadCategory c) => c is UploadCategory.EH or UploadCategory.UEH or UploadCategory.TEH or UploadCategory.TH;

    /// <summary>Employee rows with the full employee sheet (create: E / EH, update: UE / UEH).</summary>
    public static bool IsEmployeeSheet(this UploadCategory c) => c is UploadCategory.E or UploadCategory.EH or UploadCategory.UE or UploadCategory.UEH;
}

public enum FieldKind
{
    Blank,
    Text,
    Email,
    Date,
    Code,
    CodeList,
    Identifier,
    Hierarchy,
    ProductCodes,
    LevelCode
}

/// <summary>
/// One positional column of a template. Columns are addressed by zero-based position, never by header text,
/// because the legacy templates repeat headers (Serial, Policies, ...).
/// </summary>
public sealed record ColumnDefinition(int Index, string Header, string FieldKey, FieldKind Kind = FieldKind.Text)
{
    public string Letter => ExcelColumnMapper.ToLetter(Index);
    public string? Group { get; init; }
    public bool IsSensitive { get; init; }
    public bool IsIdentifier { get; init; }
    public string? HierarchyLevel { get; init; }
    public string? Note { get; init; }

    /// <summary>
    /// Update / Transfer only. The header cell may be blank (legacy hid column A/B without a header when the corporate had no
    /// company records) or hold one of <see cref="AlternateHeaders"/>. Never set for Employee Bulk Upload columns.
    /// </summary>
    public bool HeaderOptional { get; init; }

    /// <summary>Update / Transfer only: other legacy header texts accepted at this position (e.g. "Company ID" for "From Corporate").</summary>
    public IReadOnlyList<string>? AlternateHeaders { get; init; }

    /// <summary>
    /// Update / Transfer only: a column of the uploaded file after PAN Card whose header is not a hierarchy of the corporate nor an
    /// extension column. It keeps its position (columns are positional) but is never read.
    /// </summary>
    public bool IsUnrecognised { get; init; }

    /// <summary>
    /// Update / Transfer only: a backward-compatible extension column placed after every legacy column (after the hierarchy).
    /// Old workbooks do not have it: a blank header means the column is absent and every value is kept.
    /// </summary>
    public bool IsExtension { get; init; }

    public bool IsBlank => Kind == FieldKind.Blank;
    public bool IsEditable => !IsBlank && !IsSensitive;
}

public sealed class TemplateSchema
{
    private readonly Dictionary<string, int> _indexByKey;

    public TemplateSchema(UploadCategory category, string sheetName, IReadOnlyList<ColumnDefinition> columns, string identifierKey)
    {
        Category = category;
        SheetName = sheetName;
        Columns = columns;
        IdentifierKey = identifierKey;
        _indexByKey = columns.Where(c => !c.IsBlank).ToDictionary(c => c.FieldKey, c => c.Index, StringComparer.Ordinal);
    }

    public UploadCategory Category { get; }
    public string SheetName { get; }
    public IReadOnlyList<ColumnDefinition> Columns { get; }

    /// <summary>Field key of the record identifier: EmailId for employee categories, LevelCode for HWA.</summary>
    public string IdentifierKey { get; }
    public int IdentifierIndex => _indexByKey[IdentifierKey];

    public int IndexOf(string fieldKey) => _indexByKey.TryGetValue(fieldKey, out var i) ? i : -1;
    public bool Has(string fieldKey) => _indexByKey.ContainsKey(fieldKey);
    public ColumnDefinition? Find(string fieldKey) => _indexByKey.TryGetValue(fieldKey, out var i) ? Columns[i] : null;
}
