#nullable enable
namespace Employee_Management.Operations.Models.Validation;

public enum ValidationSeverity { Information = 0, Warning = 1, Error = 2 }

/// <summary>A single validation finding. OriginalValue is masked for sensitive fields.</summary>
public sealed record ValidationIssue(
    int RowNumber,
    int? ColumnIndex,
    string? ColumnLetter,
    string? ColumnName,
    string? FieldKey,
    string? OriginalValue,
    string ErrorCode,
    string Message,
    ValidationSeverity Severity,
    string? Suggestion = null,
    string? SuggestedValue = null);

[System.Text.Json.Serialization.JsonConverter(typeof(System.Text.Json.Serialization.JsonStringEnumConverter<HeaderColumnStatus>))]
public enum HeaderColumnStatus { Match, FormatDifference, Mismatch, Missing, Unexpected, BlankExpected }

public sealed record HeaderComparison(
    int Index,
    string Letter,
    string Expected,
    string? Actual,
    HeaderColumnStatus Status,
    string? Note);

public sealed record HeaderReport(
    bool IsValid,
    string ExpectedSheet,
    string? ActualSheet,
    IReadOnlyList<string> WorkbookSheets,
    IReadOnlyList<HeaderComparison> Columns,
    IReadOnlyList<ValidationIssue> Issues,
    int? SuggestedOffset,
    string? SuggestedOffsetDescription);

public static class ErrorCodes
{
    public const string Mandatory = "MANDATORY";
    public const string InvalidEmail = "EMAIL_FORMAT";
    public const string EmailDomain = "EMAIL_DOMAIN";
    public const string InvalidDate = "DATE_FORMAT";
    public const string DateRange = "DATE_RANGE";
    public const string InvalidCode = "INVALID_CODE";
    public const string HierarchyCode = "HIERARCHY_CODE";
    public const string LevelCode = "LEVEL_CODE";
    public const string ProductCode = "PRODUCT_CODE";
    public const string PolicyCode = "POLICY_CODE";
    public const string ApproverEmail = "APPROVER_EMAIL";
    public const string ApproverUnknown = "APPROVER_UNKNOWN";
    public const string SelfApprover = "SELF_APPROVER";
    public const string EmployeeUnknown = "EMPLOYEE_UNKNOWN";
    public const string Duplicate = "DUPLICATE";
    public const string NumericIdentifier = "NUMERIC_IDENTIFIER";
    public const string IdentifierFormat = "IDENTIFIER_FORMAT";
    public const string DefaultApplied = "DEFAULT_APPLIED";
    public const string Incomplete = "INCOMPLETE_GROUP";
    public const string Title = "TITLE";
    public const string MaxLength = "MAX_LENGTH";
    public const string Header = "HEADER";
    public const string Sheet = "SHEET";
    public const string DateConverted = "DATE_CONVERTED";
    public const string ReferenceUnavailable = "REFERENCE_UNAVAILABLE";
    public const string NotSaved = "NOT_SAVED";
    public const string EmployeeCodeMismatch = "EMPLOYEE_CODE_MISMATCH";
    public const string TransferRoute = "TRANSFER_ROUTE";
    public const string TransferConflict = "TRANSFER_CONFLICT";
    public const string SampleRow = "SAMPLE_ROW";
    public const string NoChange = "NO_CHANGE";
    public const string NotApplied = "NOT_APPLIED";
}
