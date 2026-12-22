#nullable enable
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;

namespace Employee_Management.Operations.Validators;

/// <summary>
/// Smart header detection. Compares actual headers with the expected template by position, reports formatting
/// differences, missing / unexpected / duplicate columns and suggests (never applies) a column shift.
/// </summary>
public static class HeaderValidator
{
    public static HeaderReport Analyze(
        TemplateSchema schema,
        IReadOnlyList<string?> headers,
        string? actualSheet,
        IReadOnlyList<string> workbookSheets,
        int appliedOffset = 0)
    {
        var comparisons = new List<HeaderComparison>();
        var issues = new List<ValidationIssue>();
        var expected = schema.Columns;
        var total = Math.Max(expected.Count, headers.Count);

        for (var i = 0; i < total; i++)
        {
            var letter = ExcelColumnMapper.ToLetter(i);
            var actualIndex = i + appliedOffset;
            var actual = actualIndex >= 0 && actualIndex < headers.Count ? headers[actualIndex] : null;

            if (i >= expected.Count)
            {
                if (!string.IsNullOrWhiteSpace(actual))
                {
                    comparisons.Add(new(i, letter, "", actual, HeaderColumnStatus.Unexpected, "Not part of the template; ignored."));
                    issues.Add(Issue(i, letter, actual, $"Column {letter} \"{actual}\" is not part of the template and will be ignored.",
                        ValidationSeverity.Warning, "Remove the extra column or check that the correct category is selected."));
                }
                continue;
            }

            var col = expected[i];
            // Update / Transfer only (these flags are never set on Employee Bulk Upload columns).
            if (col.IsUnrecognised)
            {
                comparisons.Add(new(i, letter, "", actual, HeaderColumnStatus.Unexpected, "Not a hierarchy of this corporate; ignored."));
                issues.Add(Issue(i, letter, actual, $"Column {letter} \"{actual}\" is not a hierarchy of the corporate nor a template column, so it is ignored.",
                    ValidationSeverity.Warning, "Check the hierarchy name against the sample workbook, or remove the column."));
                continue;
            }
            if (col.HeaderOptional && string.IsNullOrWhiteSpace(actual))
            {
                comparisons.Add(new(i, letter, col.Header, actual, HeaderColumnStatus.BlankExpected,
                    col.IsExtension ? "Optional column not in this file: the saved values are kept." : "Optional header (legacy hidden column)."));
                if (col.IsExtension)
                    issues.Add(Issue(i, letter, actual, $"\"{col.Header}\" is not in this file, so the employees' saved {col.Header.Replace(" Code", "").ToLowerInvariant()} values are used.",
                        ValidationSeverity.Information, null));
                continue;
            }
            if (col.AlternateHeaders is { } alternates && !string.IsNullOrWhiteSpace(actual)
                && alternates.Any(a => ExcelColumnMapper.NormalizeHeader(a) == ExcelColumnMapper.NormalizeHeader(actual)))
            {
                comparisons.Add(new(i, letter, col.Header, actual, HeaderColumnStatus.Match, $"Legacy header \"{actual}\" accepted."));
                continue;
            }
            if (col.IsBlank)
            {
                if (string.IsNullOrWhiteSpace(actual))
                {
                    comparisons.Add(new(i, letter, "(blank)", actual, HeaderColumnStatus.BlankExpected, null));
                }
                else
                {
                    comparisons.Add(new(i, letter, "(blank)", actual, HeaderColumnStatus.Mismatch, "This leading column must stay blank."));
                    issues.Add(Issue(i, letter, actual, $"Column {letter} should be blank but contains \"{actual}\".", ValidationSeverity.Warning,
                        "Keep the blank leading columns of the sample format; values in them are ignored."));
                }
                continue;
            }

            if (string.IsNullOrWhiteSpace(actual))
            {
                comparisons.Add(new(i, letter, col.Header, actual, HeaderColumnStatus.Missing, "Header is missing."));
                issues.Add(Issue(i, letter, actual, $"Column {letter} should be \"{col.Header}\" but the header is missing.", ValidationSeverity.Error,
                    $"Type \"{col.Header}\" in cell {letter}1 or copy the header row from the sample workbook."));
            }
            else if (actual == col.Header)
            {
                comparisons.Add(new(i, letter, col.Header, actual, HeaderColumnStatus.Match, null));
            }
            else if (ExcelColumnMapper.NormalizeHeader(actual) == ExcelColumnMapper.NormalizeHeader(col.Header))
            {
                comparisons.Add(new(i, letter, col.Header, actual, HeaderColumnStatus.FormatDifference, "Spacing or capitalisation differs."));
                issues.Add(Issue(i, letter, actual, $"Column {letter} header \"{actual}\" differs from \"{col.Header}\" only in spacing or capitalisation.",
                    ValidationSeverity.Information, $"The column is read by position. You may rename it to \"{col.Header}\"."));
            }
            else
            {
                var elsewhere = FindExpectedPosition(expected, actual);
                var note = elsewhere is { } pos ? $"\"{actual}\" belongs in column {ExcelColumnMapper.ToLetter(pos)}." : null;
                comparisons.Add(new(i, letter, col.Header, actual, HeaderColumnStatus.Mismatch, note));
                issues.Add(Issue(i, letter, actual, $"Column {letter} should be \"{col.Header}\" but is \"{actual}\".", ValidationSeverity.Error,
                    note ?? "Columns must stay in the order of the sample workbook."));
            }
        }

        AddDuplicateHeaderIssues(expected, headers, issues);

        int? suggestedOffset = null;
        string? description = null;
        if (appliedOffset == 0 && issues.Any(i => i.Severity == ValidationSeverity.Error))
        {
            suggestedOffset = DetectOffset(expected, headers);
            if (suggestedOffset is { } off)
            {
                description = off > 0
                    ? $"Your sheet seems to have {off} extra column(s) before the first template column. We can read it shifted {off} column(s) to the right."
                    : $"Your sheet seems to be missing {-off} blank leading column(s). We can read it shifted {-off} column(s) to the left.";
            }
        }

        if (appliedOffset != 0)
        {
            issues.Add(new(0, null, null, null, null, null, ErrorCodes.Header,
                $"Columns were read with a confirmed shift of {appliedOffset} column(s). Downloaded corrected files use the standard layout.",
                ValidationSeverity.Information));
        }

        return new HeaderReport(
            IsValid: issues.All(i => i.Severity != ValidationSeverity.Error),
            ExpectedSheet: schema.SheetName,
            ActualSheet: actualSheet,
            WorkbookSheets: workbookSheets,
            Columns: comparisons,
            Issues: issues,
            SuggestedOffset: suggestedOffset,
            SuggestedOffsetDescription: description);
    }

    /// <summary>
    /// Finds a consistent column shift (actual position − expected position) that makes at least 80 % of the
    /// non-blank template headers match. Returns null when no unambiguous shift exists.
    /// </summary>
    public static int? DetectOffset(IReadOnlyList<ColumnDefinition> expected, IReadOnlyList<string?> headers)
    {
        var named = expected.Where(c => !c.IsBlank).ToList();
        if (named.Count == 0) return null;

        int Score(int offset) => named.Count(c =>
        {
            var idx = c.Index + offset;
            return idx >= 0 && idx < headers.Count &&
                   ExcelColumnMapper.NormalizeHeader(headers[idx]) == ExcelColumnMapper.NormalizeHeader(c.Header);
        });

        var baseline = Score(0);
        var best = Enumerable.Range(-3, 7).Where(o => o != 0)
            .Select(o => (Offset: o, Score: Score(o)))
            .OrderByDescending(x => x.Score)
            .ToList();

        var top = best[0];
        var ambiguous = best.Count > 1 && best[1].Score == top.Score;
        return !ambiguous && top.Score > baseline && top.Score >= Math.Ceiling(named.Count * 0.8) ? top.Offset : null;
    }

    private static int? FindExpectedPosition(IReadOnlyList<ColumnDefinition> expected, string actual)
    {
        var norm = ExcelColumnMapper.NormalizeHeader(actual);
        var matches = expected.Where(c => !c.IsBlank && ExcelColumnMapper.NormalizeHeader(c.Header) == norm).ToList();
        return matches.Count == 1 ? matches[0].Index : null; // repeated headers (Serial, Policies) are ambiguous by design
    }

    private static void AddDuplicateHeaderIssues(IReadOnlyList<ColumnDefinition> expected, IReadOnlyList<string?> headers, List<ValidationIssue> issues)
    {
        var expectedCounts = expected.Where(c => !c.IsBlank)
            .GroupBy(c => ExcelColumnMapper.NormalizeHeader(c.Header))
            .ToDictionary(g => g.Key, g => g.Count());

        var actualGroups = headers
            .Select((h, i) => (Norm: ExcelColumnMapper.NormalizeHeader(h), Index: i, Text: h))
            .Where(x => x.Norm.Length > 0)
            .GroupBy(x => x.Norm);

        foreach (var g in actualGroups)
        {
            var expectedCount = expectedCounts.GetValueOrDefault(g.Key);
            if (g.Count() > Math.Max(1, expectedCount))
            {
                var letters = string.Join(", ", g.Select(x => ExcelColumnMapper.ToLetter(x.Index)));
                issues.Add(new(0, null, null, g.First().Text, null, g.First().Text, ErrorCodes.Header,
                    $"Header \"{g.First().Text}\" appears {g.Count()} times (columns {letters}).",
                    ValidationSeverity.Warning, "Remove the duplicated column unless the template repeats it."));
            }
        }
    }

    private static ValidationIssue Issue(int index, string letter, string? actual, string message, ValidationSeverity severity, string? suggestion) =>
        new(1, index, letter, actual, null, actual, ErrorCodes.Header, message, severity, suggestion);
}
