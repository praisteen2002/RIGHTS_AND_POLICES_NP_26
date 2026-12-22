#nullable enable
using Microsoft.Extensions.Options;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using Employee_Management.Operations.Services.Interfaces;
using Employee_Management.Operations.Validators;

namespace Employee_Management.Operations.Services;

/// <summary>Runs the category validator over all rows (in PreviewBatchSize chunks) and the advisory duplicate check.</summary>
public sealed class EmployeeValidationService(IEnumerable<IRecordValidator> validators, IOptions<UploadOptions> options) : IEmployeeValidationService
{
    public void ValidateAll(UploadSession session, CorporateReferenceData reference, CancellationToken ct)
    {
        var schema = session.Schema ?? throw new InvalidOperationException("Schema not set.");
        var validator = Resolve(schema.Category);
        var ctx = Context(session, reference);
        var batch = options.Value.PreviewBatchSize;

        for (var i = 0; i < session.Records.Count; i++)
        {
            if (i % batch == 0) ct.ThrowIfCancellationRequested();
            var record = session.Records[i];
            record.Issues.Clear();
            validator.Validate(record, ctx);
        }
        DetectDuplicates(session);
    }

    public void ValidateRecord(UploadSession session, UploadRecord record, CorporateReferenceData reference)
    {
        var ctx = Context(session, reference);
        record.Issues.Clear();
        Resolve(session.Schema!.Category).Validate(record, ctx);
        DetectDuplicates(session);
    }

    private ValidationContext Context(UploadSession s, CorporateReferenceData reference) =>
        new(s.Schema!, reference, options.Value, s.Records)
        {
            SourceClientCode = s.ClientCode,
            SourceEmployees = s.SourceEmployees,
            DestinationClientCode = s.DestinationClientCode,
            DestinationClientName = s.DestinationClientName,
            DestinationEmployees = s.DestinationEmployees,
            AbsentColumns = s.AbsentColumns,
            EmployeeStatuses = s.EmployeeStatuses ?? []
        };

    /// <summary>
    /// Advisory duplicate detection using a dictionary of keys → row numbers (O(n)).
    /// E/EH/H: Email ID. PW/HWA: identifier + product/approver signature, because several entries for the same
    /// identifier can be legitimate. Also flags employee codes shared by different rows (E/EH).
    /// </summary>
    public void DetectDuplicates(UploadSession session)
    {
        var schema = session.Schema!;
        foreach (var r in session.Records)
        {
            r.Issues.RemoveAll(i => i.ErrorCode == ErrorCodes.Duplicate);
            r.DuplicateRows = null;
        }

        // Employee Update / Transfer: one row per employee (a second row for the same employee would be rejected on save).
        var severity = options.Value.RejectDuplicates || schema.Category.IsOperation()
            ? ValidationSeverity.Error : ValidationSeverity.Warning;
        var idCol = schema.Columns[schema.IdentifierIndex];
        var signatureCols = schema.Category is UploadCategory.PW or UploadCategory.HWA
            ? schema.Columns.Where(c => c.FieldKey.EndsWith(".Products") || c.FieldKey.EndsWith(".Email")).Select(c => c.Index).ToArray()
            : [];

        Flag(session.Records, r =>
        {
            var id = r[idCol.Index];
            if (string.IsNullOrWhiteSpace(id)) return null;
            return signatureCols.Length == 0
                ? id.Trim().ToUpperInvariant()
                : id.Trim().ToUpperInvariant() + "|" + string.Join("|", signatureCols.Select(i => r[i]?.Trim().ToUpperInvariant()));
        }, idCol, severity, $"Possible duplicate {idCol.Header}");

        var codeCol = schema.Find("EmployeeCode");
        if (codeCol is not null)
            Flag(session.Records, r => string.IsNullOrWhiteSpace(r[codeCol.Index]) ? null : r[codeCol.Index]!.Trim().ToUpperInvariant(),
                codeCol, ValidationSeverity.Warning, "Employee Code is also used");
    }

    private static void Flag(List<UploadRecord> records, Func<UploadRecord, string?> keyOf, ColumnDefinition col, ValidationSeverity severity, string label)
    {
        var map = new Dictionary<string, List<UploadRecord>>(StringComparer.Ordinal);
        foreach (var r in records)
        {
            var key = keyOf(r);
            if (key is null) continue;
            if (!map.TryGetValue(key, out var list)) map[key] = list = [];
            list.Add(r);
        }

        foreach (var group in map.Values.Where(g => g.Count > 1))
        {
            foreach (var r in group)
            {
                var others = group.Where(o => o != r).Select(o => o.RowNumber).ToArray();
                r.DuplicateRows = (r.DuplicateRows ?? []).Concat(others).Distinct().Order().ToArray();
                FieldRules.Add(r, col, ErrorCodes.Duplicate, $"{label} in row(s) {string.Join(", ", others.Take(10))}{(others.Length > 10 ? "…" : "")}.",
                    severity, "Review the rows; duplicates are not removed automatically.");
            }
        }
    }

    private IRecordValidator Resolve(UploadCategory category) =>
        validators.FirstOrDefault(v => v.Supports(category)) ?? throw new NotSupportedException($"No validator for {category}.");
}
