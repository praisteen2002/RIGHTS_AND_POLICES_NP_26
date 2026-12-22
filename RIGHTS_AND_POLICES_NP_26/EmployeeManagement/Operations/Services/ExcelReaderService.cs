#nullable enable
using System.Globalization;
using System.IO.Compression;
using ExcelDataReader;
using Microsoft.Extensions.Options;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using Employee_Management.Operations.Services.Interfaces;

namespace Employee_Management.Operations.Services;

/// <summary>
/// Forward-only workbook reader built on ExcelDataReader. Only the worksheet for the selected category is read;
/// formulas are never evaluated (cached values only) and values are stored positionally.
/// </summary>
public sealed class ExcelReaderService(IOptions<UploadOptions> options, ILogger<ExcelReaderService> logger) : IExcelReaderService
{
    private static readonly byte[] ZipSignature = [0x50, 0x4B, 0x03, 0x04];
    private static readonly byte[] OleSignature = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];
    private const int MaxZipEntries = 5000;

    public ValidationIssue? ValidateFile(string fileName, long length, Stream content)
    {
        var ext = Path.GetExtension(fileName).ToLowerInvariant();
        if (ext is not (".xls" or ".xlsx"))
            return FileIssue("Only Excel workbooks (.xls or .xlsx) can be uploaded.", "Save the file as an Excel workbook and try again.");

        var max = options.Value.MaxUploadSizeMB * 1024L * 1024L;
        if (length <= 0) return FileIssue("The selected file is empty.", null);
        if (length > max) return FileIssue($"The file is larger than {options.Value.MaxUploadSizeMB} MB.", "Split the employees into smaller workbooks.");

        Span<byte> header = stackalloc byte[8];
        content.Position = 0;
        var read = content.ReadAtLeast(header, header.Length, throwOnEndOfStream: false);
        content.Position = 0;
        if (read < 4) return FileIssue("The file is not a valid Excel workbook.", null);

        var isZip = header[..4].SequenceEqual(ZipSignature);
        var isOle = read >= 8 && header.SequenceEqual(OleSignature);

        if (ext == ".xlsx" && !isZip || ext == ".xls" && !isOle && !isZip)
            return FileIssue("The file content does not match its extension or the workbook is corrupt.", "Open the file in Excel and save it again as .xlsx.");

        if (isZip) return InspectPackage(content);
        return null;
    }

    /// <summary>Workbook expansion limits: rejects zip bombs and unexpected package structures.</summary>
    private ValidationIssue? InspectPackage(Stream content)
    {
        try
        {
            using var zip = new ZipArchive(content, ZipArchiveMode.Read, leaveOpen: true);
            if (zip.Entries.Count > MaxZipEntries)
                return FileIssue("The workbook structure is too complex to process safely.", null);

            long total = 0;
            var maxBytes = options.Value.MaxUncompressedWorkbookMB * 1024L * 1024L;
            var hasWorkbook = false;
            foreach (var entry in zip.Entries)
            {
                total += entry.Length;
                if (total > maxBytes)
                    return FileIssue("The workbook expands to more data than is allowed.", "Remove unused sheets, images or formatting and try again.");
                if (entry.FullName.Equals("xl/workbook.xml", StringComparison.OrdinalIgnoreCase)) hasWorkbook = true;
                if (entry.FullName.Contains("vbaProject", StringComparison.OrdinalIgnoreCase))
                    return FileIssue("Workbooks containing macros are not accepted.", "Save the workbook as a macro-free .xlsx file.");
            }
            return hasWorkbook ? null : FileIssue("The file is not a valid Excel workbook.", null);
        }
        catch (InvalidDataException)
        {
            return FileIssue("The workbook is corrupt and cannot be opened.", "Open the file in Excel and save it again.");
        }
        finally
        {
            content.Position = 0;
        }
    }

    public WorkbookReadResult Read(Stream workbook, string fileName, TemplateSchema schema, int columnOffset, CancellationToken ct)
    {
        var issues = new List<ValidationIssue>();
        workbook.Position = 0;
        IExcelDataReader reader;
        try
        {
            reader = ExcelReaderFactory.CreateReader(workbook, new ExcelReaderConfiguration { LeaveOpen = true });
        }
        catch (Exception ex) when (ex is ExcelDataReader.Exceptions.ExcelReaderException or InvalidDataException or NotSupportedException or ArgumentException)
        {
            logger.LogInformation(ex, "Workbook could not be opened");
            issues.Add(FileIssue("The workbook is corrupt or uses an unsupported format.", "Open it in Excel and save it again as .xlsx."));
            return Failed([], issues);
        }

        using (reader)
        {
            var sheetNames = new List<string>();
            do { sheetNames.Add(reader.Name ?? ""); } while (reader.NextResult());

            // Update / Transfer have their own sheet rule (legacy first-sheet fallback); Employee Bulk Upload keeps SelectSheet.
            var (sheetIndex, usedFallback, sheetIssue) = schema.Category.IsOperation()
                ? SelectOperationSheet(sheetNames, schema.SheetName)
                : SelectSheet(sheetNames, schema.SheetName);
            if (sheetIssue is not null) issues.Add(sheetIssue);
            if (sheetIndex < 0) return Failed(sheetNames, issues);

            reader.Reset();
            for (var i = 0; i < sheetIndex; i++) reader.NextResult();

            if (!reader.Read())
            {
                issues.Add(new(0, null, null, null, null, null, ErrorCodes.Header, $"The worksheet \"{sheetNames[sheetIndex]}\" is empty.", ValidationSeverity.Error,
                    "Copy the header row from the sample workbook."));
                return Failed(sheetNames, issues) with { SheetName = sheetNames[sheetIndex] };
            }

            var headers = new string?[reader.FieldCount];
            for (var c = 0; c < reader.FieldCount; c++) headers[c] = ConvertCell(reader.GetValue(c), out _);

            var records = new List<UploadRecord>(Math.Min(reader.RowCount, options.Value.MaxRecords));
            var columnCount = schema.Columns.Count;
            var rowNumber = 1;
            var pendingBlank = 0;
            var skippedBlank = 0;
            var tooMany = false;

            while (reader.Read())
            {
                rowNumber++;
                if ((rowNumber & 511) == 0) ct.ThrowIfCancellationRequested();

                var values = new string?[columnCount];
                HashSet<int>? numeric = null;
                HashSet<int>? dates = null;
                var hasData = false;

                foreach (var column in schema.Columns)
                {
                    var source = column.Index + columnOffset;
                    if (source < 0 || source >= reader.FieldCount) continue;
                    var raw = reader.GetValue(source);
                    var text = ConvertCell(raw, out var kind);
                    if (string.IsNullOrEmpty(text)) continue;

                    values[column.Index] = text;
                    if (!column.IsBlank) hasData = true;
                    if (kind == CellKind.Number && column.IsIdentifier) (numeric ??= []).Add(column.Index);
                    if (kind == CellKind.Date) (dates ??= []).Add(column.Index);
                }

                if (!hasData) { pendingBlank++; continue; }

                skippedBlank += pendingBlank; // blank rows between data rows; trailing blank rows are ignored
                pendingBlank = 0;

                if (records.Count >= options.Value.MaxRecords) { tooMany = true; break; }
                records.Add(new UploadRecord(rowNumber, values) { NumericCells = numeric, DateCells = dates });
            }

            if (tooMany)
                issues.Add(FileIssue($"The worksheet contains more than {options.Value.MaxRecords:N0} records.", "Split the data into several workbooks."));
            if (records.Count == 0 && !tooMany)
                issues.Add(new(0, null, null, null, null, null, "NO_DATA", "No employee records were found below the header row.", ValidationSeverity.Error,
                    "Remove the example rows and add your records starting from row 2."));

            return new WorkbookReadResult(!tooMany, sheetNames[sheetIndex], usedFallback, sheetNames, headers, records, skippedBlank, issues, tooMany);
        }
    }

    /// <summary>
    /// Exact sheet name first; then the same name with different spacing/case (warning); then the verified
    /// Sheet1 fallback (warning). Any other worksheet is never processed silently.
    /// </summary>
    public static (int Index, bool UsedFallback, ValidationIssue? Issue) SelectSheet(IReadOnlyList<string> sheetNames, string expected)
    {
        var exact = sheetNames.ToList().IndexOf(expected);
        if (exact >= 0) return (exact, false, null);

        var normalized = ExcelColumnMapper.NormalizeHeader(expected);
        for (var i = 0; i < sheetNames.Count; i++)
        {
            if (ExcelColumnMapper.NormalizeHeader(sheetNames[i]) == normalized)
                return (i, false, new(0, null, null, null, null, sheetNames[i], ErrorCodes.Sheet,
                    $"The worksheet is named \"{sheetNames[i]}\" instead of \"{expected}\". It was read because only spacing or capitalisation differs.",
                    ValidationSeverity.Warning, $"Rename the worksheet to \"{expected}\"."));
        }

        for (var i = 0; i < sheetNames.Count; i++)
        {
            if (string.Equals(sheetNames[i].Trim(), TemplateSchemaFactory.FallbackSheet, StringComparison.OrdinalIgnoreCase))
                return (i, true, new(0, null, null, null, null, sheetNames[i], ErrorCodes.Sheet,
                    $"Worksheet \"{expected}\" was not found, so \"{sheetNames[i]}\" was read instead. Please check the headers carefully.",
                    ValidationSeverity.Warning, $"Rename the worksheet to \"{expected}\"."));
        }

        return (-1, false, new(0, null, null, null, null, null, ErrorCodes.Sheet,
            $"The workbook does not contain a worksheet named \"{expected}\". Found: {string.Join(", ", sheetNames.Select(s => $"\"{s}\""))}.",
            ValidationSeverity.Error, $"Use the \"{expected}\" sheet from the sample workbook, or choose the matching upload category."));
    }

    /// <summary>
    /// Update / Transfer: the sheet that would be read and its header row, before the column layout is built from those headers.
    /// Null SheetName = no readable sheet (the following Read reports why).
    /// </summary>
    public (string? SheetName, IReadOnlyList<string> SheetNames, IReadOnlyList<string?> Headers) PeekHeaders(Stream workbook, string expectedSheet)
    {
        workbook.Position = 0;
        try
        {
            using var reader = ExcelReaderFactory.CreateReader(workbook, new ExcelReaderConfiguration { LeaveOpen = true });
            var names = new List<string>();
            do { names.Add(reader.Name ?? ""); } while (reader.NextResult());
            var (index, _, _) = SelectOperationSheet(names, expectedSheet);
            if (index < 0) return (null, names, []);
            reader.Reset();
            for (var i = 0; i < index; i++) reader.NextResult();
            if (!reader.Read()) return (names[index], names, []);
            var headers = new string?[reader.FieldCount];
            for (var c = 0; c < reader.FieldCount; c++) headers[c] = ConvertCell(reader.GetValue(c), out _);
            return (names[index], names, headers);
        }
        catch (Exception ex) when (ex is ExcelDataReader.Exceptions.ExcelReaderException or InvalidDataException or NotSupportedException or ArgumentException)
        {
            return (null, [], []);
        }
        finally { workbook.Position = 0; }
    }

    /// <summary>
    /// Update / Transfer sheet rule: the exact sheet name; then the same name with other spacing / capitalisation (warning); then, as
    /// legacy Importexcel1 did (it read Tables[0]), the FIRST worksheet (warning) — but only when that sheet is not one of the known
    /// sample sheets, so a supporting sheet (Hierarchy Master, AllCorporateCode, …) is never read as employee data.
    /// </summary>
    public static (int Index, bool UsedFallback, ValidationIssue? Issue) SelectOperationSheet(IReadOnlyList<string> sheetNames, string expected)
    {
        var exact = sheetNames.ToList().IndexOf(expected);
        if (exact >= 0) return (exact, false, null);

        var normalized = ExcelColumnMapper.NormalizeHeader(expected);
        for (var i = 0; i < sheetNames.Count; i++)
            if (ExcelColumnMapper.NormalizeHeader(sheetNames[i]) == normalized)
                return (i, false, new(0, null, null, null, null, sheetNames[i], ErrorCodes.Sheet,
                    $"The worksheet is named \"{sheetNames[i]}\" instead of \"{expected}\". It was read because only spacing or capitalisation differs.",
                    ValidationSeverity.Warning, $"Rename the worksheet to \"{expected}\"."));

        if (sheetNames.Count > 0 && !TemplateSchemaFactory.KnownSheetNames.Contains(sheetNames[0].Trim()))
            return (0, true, new(0, null, null, null, null, sheetNames[0], ErrorCodes.Sheet,
                $"Worksheet \"{expected}\" was not found, so the first worksheet \"{sheetNames[0]}\" was read (as the old application did). Please check the headers.",
                ValidationSeverity.Warning, $"Rename the worksheet to \"{expected}\"."));

        return (-1, false, new(0, null, null, null, null, null, ErrorCodes.Sheet,
            $"The workbook does not contain a worksheet named \"{expected}\". Found: {string.Join(", ", sheetNames.Select(s => $"\"{s}\""))}.",
            ValidationSeverity.Error, $"Use the \"{expected}\" sheet of the sample workbook, or choose the matching upload type."));
    }

    private enum CellKind { Empty, Text, Number, Date, Other }

    private static string? ConvertCell(object? value, out CellKind kind)
    {
        switch (value)
        {
            case null:
                kind = CellKind.Empty;
                return null;
            case string s:
                kind = CellKind.Text;
                var trimmed = s.Trim();
                return trimmed.Length == 0 ? null : trimmed;
            case double d:
                kind = CellKind.Number;
                return FormatNumber(d);
            case int or long or decimal or float:
                kind = CellKind.Number;
                return Convert.ToString(value, CultureInfo.InvariantCulture);
            case DateTime dt:
                kind = CellKind.Date;
                return DateHelper.ToExcelText(dt);
            case bool b:
                kind = CellKind.Other;
                return b ? "TRUE" : "FALSE";
            default:
                kind = CellKind.Other;
                return Convert.ToString(value, CultureInfo.InvariantCulture)?.Trim();
        }
    }

    /// <summary>Formats numbers without scientific notation so long identifiers keep all digits that Excel stored.</summary>
    public static string FormatNumber(double d)
    {
        if (Math.Abs(d) < 7.9e27 && d == Math.Floor(d))
            return ((decimal)d).ToString("0", CultureInfo.InvariantCulture);
        return d.ToString("R", CultureInfo.InvariantCulture);
    }

    private static WorkbookReadResult Failed(IReadOnlyList<string> sheets, List<ValidationIssue> issues) =>
        new(false, null, false, sheets, [], [], 0, issues, false);

    private static ValidationIssue FileIssue(string message, string? suggestion) =>
        new(0, null, null, null, null, null, "FILE", message, ValidationSeverity.Error, suggestion);
}
