#nullable enable
using System.Globalization;

namespace Employee_Management.Operations.Helpers;

/// <summary>
/// Legacy date handling: the workbook uses DD-MMM-YYYY, which the legacy code converted to dd/MM/yyyy
/// and then to yyyyMMdd where the backend requires it.
/// </summary>
public static class DateHelper
{
    public const string ExcelFormat = "dd-MMM-yyyy";
    private static readonly string[] AcceptedFormats = ["dd-MMM-yyyy", "d-MMM-yyyy"];

    public static bool TryParseExcelDate(string? value, out DateOnly date)
    {
        date = default;
        if (string.IsNullOrWhiteSpace(value)) return false;
        return DateOnly.TryParseExact(value.Trim(), AcceptedFormats, CultureInfo.InvariantCulture, DateTimeStyles.None, out date);
    }

    /// <summary>DD-MMM-YYYY → dd/MM/yyyy.</summary>
    public static string? ToSlashFormat(string? excelDate) =>
        TryParseExcelDate(excelDate, out var d) ? d.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture) : null;

    /// <summary>dd/MM/yyyy → yyyyMMdd.</summary>
    public static string? SlashToBackendFormat(string? slashDate) =>
        DateOnly.TryParseExact(slashDate?.Trim(), "dd/MM/yyyy", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)
            ? d.ToString("yyyyMMdd", CultureInfo.InvariantCulture)
            : null;

    /// <summary>DD-MMM-YYYY → yyyyMMdd through the legacy intermediate dd/MM/yyyy representation.</summary>
    public static string? ToBackendFormat(string? excelDate) => SlashToBackendFormat(ToSlashFormat(excelDate));

    public static string ToExcelText(DateTime value) => value.ToString(ExcelFormat, CultureInfo.InvariantCulture);

    /// <summary>Suggests a DD-MMM-YYYY value for common alternative inputs (never applied automatically).</summary>
    public static string? SuggestExcelDate(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        string[] candidates = ["dd/MM/yyyy", "d/M/yyyy", "dd-MM-yyyy", "d-M-yyyy", "yyyy-MM-dd", "dd.MM.yyyy", "dd MMM yyyy", "d MMM yyyy", "dd-MMM-yy", "dd/MMM/yyyy"];
        return DateTime.TryParseExact(value.Trim(), candidates, CultureInfo.InvariantCulture, DateTimeStyles.None, out var dt)
            ? ToExcelText(dt)
            : null;
    }
}
