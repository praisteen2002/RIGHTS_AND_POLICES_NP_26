#nullable enable
using System.Diagnostics;
using System.Text.Json;
using Microsoft.Extensions.Options;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Api;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using Employee_Management.Operations.Services.Interfaces;
using Employee_Management.Operations.Validators;

namespace Employee_Management.Operations.Services;

/// <summary>Upload orchestration: read → header check → validate → preview / edit. Preview never writes to the database.</summary>
public sealed class EmployeeBulkUploadService(
    ICorporateService corporates,
    IExcelReaderService reader,
    IEmployeeValidationService validation,
    IUploadSessionStore store,
    IUserContextService userContext,
    IOptions<UploadOptions> options,
    ILogger<EmployeeBulkUploadService> logger)
{
    public async Task<ServiceResult<UploadSessionDto>> UploadAsync(IFormFile file, string clientCode, string category, CancellationToken ct,
        string? destinationClientCode = null)
    {
        var user = userContext.Current;
        if (user is null) return Fail<UploadSessionDto>(ServiceErrors.Forbidden, "Your session has expired. Please sign in again.");
        if (!ReferenceCodeHelper.TryParseCategory(category, out var cat)) return Fail<UploadSessionDto>(ServiceErrors.Validation, "Please select a valid upload category.");

        var corp = await corporates.GetAuthorizedCorporateAsync(clientCode, ct);
        if (!corp.Success) return Fail<UploadSessionDto>(corp.ErrorCode!, corp.ErrorMessage!);

        // Transfer: an authorized destination of the same tenant, not the source.
        Models.Corporate.CorporateRecord? destination = null;
        if (cat.IsTransfer())
        {
            var dest = await AuthorizedDestinationAsync(corp.Value!, destinationClientCode, ct);
            if (!dest.Success) return Fail<UploadSessionDto>(dest.ErrorCode!, dest.ErrorMessage!);
            destination = dest.Value;
        }
        else if (!string.IsNullOrWhiteSpace(destinationClientCode))
            return Fail<UploadSessionDto>(ServiceErrors.Validation, "A destination corporate is only used by Transfer Employee.");

        // Employee Update / Transfer / Status: the employees as they are now (preview checks; the procedures check again on save).
        IReadOnlyDictionary<string, Models.Corporate.CorporateEmployee>? sourceEmployees = null, destinationEmployees = null;
        IReadOnlyList<Models.Corporate.HierarchyItem>? employeeStatuses = null;
        if (cat.IsOperation())
        {
            if (cat.IsStatusUpdate())
                employeeStatuses = await corporates.GetEmployeeStatusesAsync(ct);
            var source = await corporates.GetEmployeesAsync(corp.Value!, ct);
            if (!source.Success) return Fail<UploadSessionDto>(source.ErrorCode!, source.ErrorMessage!);
            sourceEmployees = source.Value;
            if (destination is not null)
            {
                var dest = await corporates.GetEmployeesAsync(destination, ct);
                if (!dest.Success) return Fail<UploadSessionDto>(dest.ErrorCode!, dest.ErrorMessage!);
                destinationEmployees = dest.Value;
            }
        }

        // One copy of the workbook in memory (≤ MaxUploadSizeMB); never written to wwwroot or disk.
        await using var buffer = new MemoryStream((int)Math.Min(file.Length, int.MaxValue));
        await file.CopyToAsync(buffer, ct);

        var fileIssue = reader.ValidateFile(file.FileName, buffer.Length, buffer);
        if (fileIssue is not null) return Fail<UploadSessionDto>(ServiceErrors.Validation, fileIssue.Message);

        var session = new UploadSession
        {
            Id = Guid.NewGuid(),
            UserId = user.UserId,
            ClientCode = corp.Value!.ClientCode,
            ClientName = corp.Value.ClientName,
            GroupId = corp.Value.GroupId,
            TenantId = corp.Value.TenantId,
            GroupName = corp.Value.GroupName,
            Category = cat,
            FileName = Path.GetFileName(file.FileName),
            FileSize = file.Length,
            FileType = Path.GetExtension(file.FileName).TrimStart('.').ToUpperInvariant(),
            IsMockCorporate = corp.Value.IsMock,
            DestinationClientCode = destination?.ClientCode,
            DestinationClientName = destination?.ClientName,
            SourceEmployees = sourceEmployees,
            DestinationEmployees = destinationEmployees,
            EmployeeStatuses = employeeStatuses
        };
        TrimUserSessions(user.UserId);
        store.Add(session);

        // Transfer rows are checked against the destination's org units, grades and hierarchies.
        var reference = await corporates.GetReferenceDataAsync(destination ?? corp.Value, ct);
        await ProcessAsync(session, buffer, reference, 0, ct);
        if (session.HeaderReport is { IsValid: false, SuggestedOffset: not null })
            session.PendingWorkbook = buffer.ToArray(); // kept only until the user confirms or rejects the suggestion

        return ServiceResult<UploadSessionDto>.Ok(ToDto(session));
    }

    /// <summary>Re-reads the pending workbook with the user-confirmed column shift.</summary>
    public async Task<ServiceResult<UploadSessionDto>> ApplyHeaderOffsetAsync(Guid uploadId, CancellationToken ct)
    {
        var (session, error) = Find(uploadId);
        if (session is null) return Fail<UploadSessionDto>(ServiceErrors.NotFound, error!);
        if (session.PendingWorkbook is null || session.HeaderReport?.SuggestedOffset is not { } offset)
            return Fail<UploadSessionDto>(ServiceErrors.Conflict, "There is no header correction to apply.");

        var corp = await corporates.GetAuthorizedCorporateAsync(session.ClientCode, ct);
        if (!corp.Success) return Fail<UploadSessionDto>(corp.ErrorCode!, corp.ErrorMessage!);
        var reference = await ReferenceFor(session, ct);

        await session.Gate.WaitAsync(ct);
        try
        {
            using var ms = new MemoryStream(session.PendingWorkbook, writable: false);
            session.Records = [];
            session.FileIssues.Clear();
            session.ForceState(UploadState.Created);
            await ProcessAsync(session, ms, reference, offset, ct);
            session.PendingWorkbook = null;
        }
        finally { session.Gate.Release(); }
        return ServiceResult<UploadSessionDto>.Ok(ToDto(session));
    }

    private Task ProcessAsync(UploadSession session, Stream workbook, Models.Corporate.CorporateReferenceData reference, int offset, CancellationToken ct)
    {
        session.TryTransition(UploadState.Reading);
        var levels = reference.IsAvailable ? reference.HierarchyLevels.Select(l => l.Name).ToList() : null;
        var sw = Stopwatch.StartNew();
        // Update / Transfer: the layout comes from the file's own headers after PAN Card (legacy: hierarchy columns by name).
        var schema = session.Category.IsOperation() ? OperationSchema(session, workbook, levels, offset)
            : TemplateSchemaFactory.Create(session.Category, levels);

        var read = reader.Read(workbook, session.FileName, schema, offset, ct);
        if (session.Category.IsOperation() && levels is null && schema.Columns.Any(c => c.Kind == FieldKind.Hierarchy))
            session.FileIssues.Add(new(0, null, null, null, null, null, ErrorCodes.ReferenceUnavailable,
                "Hierarchy columns were taken from your file because the corporate hierarchy could not be verified.", ValidationSeverity.Information));

        // Without verified reference data, dynamic hierarchy columns are taken from the uploaded headers.
        if (!session.Category.IsOperation() && levels is null && (session.Category.HasHierarchyColumns() || session.Category == UploadCategory.H) && read.Headers.Count > 0)
        {
            var start = session.Category switch
            {
                UploadCategory.H => 3,
                UploadCategory.TEH => TemplateSchemaFactory.TransferColumnCount,
                _ => TemplateSchemaFactory.EmployeeColumnCount + 3
            };
            var dynamicLevels = read.Headers.Skip(start + offset).Where(h => !string.IsNullOrWhiteSpace(h)).Select(h => h!).ToList();
            if (dynamicLevels.Count > 0)
            {
                schema = TemplateSchemaFactory.Create(session.Category, dynamicLevels);
                workbook.Position = 0;
                read = reader.Read(workbook, session.FileName, schema, offset, ct);
            }
            session.FileIssues.Add(new(0, null, null, null, null, null, ErrorCodes.ReferenceUnavailable,
                "Hierarchy columns were taken from your file because the corporate hierarchy could not be verified.", ValidationSeverity.Information));
        }
        session.ParseDuration = sw.Elapsed;
        session.Schema = schema;
        session.SheetName = read.SheetName;
        session.FileIssues.AddRange(read.Issues);
        session.SkippedEmptyRows = read.SkippedEmptyRows;

        if (read.SheetName is null)
        {
            session.HeaderReport = null;
            session.TryTransition(UploadState.Failed);
            session.StateMessage = read.Issues.FirstOrDefault()?.Message ?? "The workbook could not be read.";
            return Task.CompletedTask;
        }

        session.HeaderReport = HeaderValidator.Analyze(schema, read.Headers, read.SheetName, read.SheetNames, offset);
        // Update / Transfer: optional columns whose header is blank are not in the file (legacy hidden Company ID, extension columns).
        session.AbsentColumns = schema.Columns
            .Where(c => c.HeaderOptional && !c.IsBlank && string.IsNullOrWhiteSpace(c.Index + offset >= 0 && c.Index + offset < read.Headers.Count ? read.Headers[c.Index + offset] : null))
            .Select(c => c.Index).ToHashSet();
        if (!session.HeaderReport.IsValid || !read.Success || read.Records.Count == 0)
        {
            session.TryTransition(UploadState.Failed);
            session.StateMessage = !session.HeaderReport.IsValid
                ? "The column headers do not match the sample format."
                : read.Issues.FirstOrDefault()?.Message ?? "The workbook could not be read.";
            return Task.CompletedTask;
        }

        session.Records = read.Records;
        session.TryTransition(UploadState.Validating);
        sw.Restart();
        if (!reference.IsAvailable)
            session.FileIssues.Add(new(0, null, null, null, null, null, ErrorCodes.ReferenceUnavailable,
                reference.Message ?? "Corporate reference checks are unavailable.", ValidationSeverity.Information));
        validation.ValidateAll(session, reference, ct);
        session.ValidationDuration = sw.Elapsed;
        session.TryTransition(UploadState.Ready);
        session.StateMessage = null;
        logger.LogInformation("Upload {UploadId} parsed {Rows} rows in {ParseMs} ms, validated in {ValidateMs} ms",
            session.Id, session.Records.Count, session.ParseDuration?.TotalMilliseconds, session.ValidationDuration?.TotalMilliseconds);
        return Task.CompletedTask;
    }

    /// <summary>
    /// Update / Transfer / Status layout. Status: the fixed legacy sheet. Transfer: the compact "Transfer Employee" sheet of the first
    /// release when the file has it and no legacy Employee sheet; otherwise the legacy Employee layout, read from the file's headers.
    /// </summary>
    private TemplateSchema OperationSchema(UploadSession session, Stream workbook, IReadOnlyList<string>? levels, int offset)
    {
        var cat = session.Category;
        if (cat.IsStatusUpdate()) return TemplateSchemaFactory.Create(cat);
        var expected = TemplateSchemaFactory.SheetNameFor(cat);
        var peek = reader.PeekHeaders(workbook, expected);
        workbook.Position = 0;
        var hasExpected = peek.SheetNames.Any(n => ExcelColumnMapper.NormalizeHeader(n) == ExcelColumnMapper.NormalizeHeader(expected));
        if (cat is UploadCategory.TE or UploadCategory.TEH && !hasExpected && peek.SheetNames.Any(n => string.Equals(n.Trim(), TemplateSchemaFactory.SheetTransferEmployee, StringComparison.OrdinalIgnoreCase)))
        {
            var compactLevels = levels;
            if (compactLevels is null && cat == UploadCategory.TEH)
            {
                var compact = reader.PeekHeaders(workbook, TemplateSchemaFactory.SheetTransferEmployee);
                workbook.Position = 0;
                compactLevels = [.. compact.Headers.Skip(TemplateSchemaFactory.TransferColumnCount + offset).Where(h => !string.IsNullOrWhiteSpace(h)).Select(h => h!)];
            }
            return TemplateSchemaFactory.CreateCompactTransfer(cat, compactLevels);
        }
        return TemplateSchemaFactory.CreateForUpload(cat, levels, peek.Headers, offset);
    }

    public ServiceResult<UploadSessionDto> GetSession(Guid uploadId)
    {
        var (session, error) = Find(uploadId);
        return session is null ? Fail<UploadSessionDto>(ServiceErrors.NotFound, error!) : ServiceResult<UploadSessionDto>.Ok(ToDto(session));
    }

    public ServiceResult<PreviewPageDto> GetPreview(PreviewQuery q)
    {
        var (session, error) = Find(q.UploadId);
        if (session is null) return Fail<PreviewPageDto>(ServiceErrors.NotFound, error!);

        var records = session.Records;
        var counts = new Dictionary<string, int>
        {
            ["all"] = records.Count,
            ["valid"] = records.Count(r => r.Status == RecordStatus.Valid),
            ["errors"] = records.Count(r => r.Status == RecordStatus.Error),
            ["warnings"] = records.Count(r => r.Status == RecordStatus.Warning),
            ["edited"] = records.Count(r => r.IsEdited),
            ["duplicates"] = records.Count(r => r.DuplicateRows is { Length: > 0 })
        };

        IEnumerable<UploadRecord> query = ApplyFilter(records, q.Filter);
        var schema = session.Schema!;

        if (!string.IsNullOrWhiteSpace(q.Search))
        {
            var term = q.Search.Trim();
            var searchable = schema.Columns.Where(c => !c.IsBlank && !c.IsSensitive).Select(c => c.Index).ToArray();
            query = query.Where(r => r.RowNumber.ToString() == term || searchable.Any(i => r[i]?.Contains(term, StringComparison.OrdinalIgnoreCase) == true));
        }

        foreach (var (index, text) in ParseColumnFilters(q.ColumnFilters))
        {
            if (index < 0 || index >= schema.Columns.Count || schema.Columns[index].IsSensitive) continue;
            query = query.Where(r => r[index]?.Contains(text, StringComparison.OrdinalIgnoreCase) == true);
        }

        if (q.SortColumn is { } sc && sc >= 0 && sc < schema.Columns.Count && !schema.Columns[sc].IsSensitive)
            query = q.SortDesc ? query.OrderByDescending(r => r[sc], StringComparer.OrdinalIgnoreCase) : query.OrderBy(r => r[sc], StringComparer.OrdinalIgnoreCase);
        else if (q.SortDesc)
            query = query.OrderByDescending(r => r.RowNumber);

        var filtered = query.ToList();
        var pageSize = q.PageSize is 25 or 50 or 100 or 250 ? q.PageSize : 25;
        var totalPages = Math.Max(1, (int)Math.Ceiling(filtered.Count / (double)pageSize));
        var page = Math.Clamp(q.Page, 1, totalPages);

        var rows = filtered.Skip((page - 1) * pageSize).Take(pageSize).Select(r => ToRow(r, schema)).ToList();
        return ServiceResult<PreviewPageDto>.Ok(new PreviewPageDto(page, pageSize, filtered.Count, totalPages, counts, rows));
    }

    /// <summary>Next / previous record with an error, in row order; returns its row number and page within the Errors filter.</summary>
    public ServiceResult<object> LocateError(Guid uploadId, int currentRow, bool forward, int pageSize)
    {
        var (session, error) = Find(uploadId);
        if (session is null) return Fail<object>(ServiceErrors.NotFound, error!);
        var errors = session.Records.Where(r => r.Status == RecordStatus.Error).Select(r => r.RowNumber).ToList();
        if (errors.Count == 0) return ServiceResult<object>.Ok(new { found = false });

        var idx = forward ? errors.FindIndex(n => n > currentRow) : errors.FindLastIndex(n => n < currentRow);
        if (idx < 0) idx = forward ? 0 : errors.Count - 1; // wrap around
        pageSize = pageSize is 25 or 50 or 100 or 250 ? pageSize : 25;
        return ServiceResult<object>.Ok(new { found = true, rowNumber = errors[idx], page = idx / pageSize + 1, position = idx + 1, total = errors.Count });
    }

    public async Task<ServiceResult<PreviewRowDto>> UpdateCellAsync(UpdateCellRequest req, CancellationToken ct)
    {
        var (session, error) = Find(req.UploadId);
        if (session is null) return Fail<PreviewRowDto>(ServiceErrors.NotFound, error!);
        if (!CanEdit(session)) return Fail<PreviewRowDto>(ServiceErrors.Conflict, "Records cannot be edited while an upload is running or after it completed.");

        var schema = session.Schema!;
        if (req.ColumnIndex < 0 || req.ColumnIndex >= schema.Columns.Count || !schema.Columns[req.ColumnIndex].IsEditable)
            return Fail<PreviewRowDto>(ServiceErrors.Validation, "This column cannot be edited in the preview.");

        var value = req.Value?.Trim();
        if (value?.Length > 500) return Fail<PreviewRowDto>(ServiceErrors.Validation, "The value is too long.");
        if (string.IsNullOrEmpty(value)) value = null;

        var reference = await ReferenceFor(session, ct);
        await session.Gate.WaitAsync(ct);
        try
        {
            var record = session.Records.FirstOrDefault(r => r.RowNumber == req.RowNumber);
            if (record is null) return Fail<PreviewRowDto>(ServiceErrors.NotFound, "Row not found.");
            var previous = record[req.ColumnIndex];
            if (previous == value) return ServiceResult<PreviewRowDto>.Ok(ToRow(record, schema));

            SetCell(record, req.ColumnIndex, value);
            session.EditHistory.Push(new CellEdit(record.RowNumber, req.ColumnIndex, previous, value, DateTimeOffset.UtcNow));
            validation.ValidateRecord(session, record, reference);
            return ServiceResult<PreviewRowDto>.Ok(ToRow(record, schema));
        }
        finally { session.Gate.Release(); }
    }

    public async Task<ServiceResult<PreviewRowDto>> UndoAsync(Guid uploadId, CancellationToken ct)
    {
        var (session, error) = Find(uploadId);
        if (session is null) return Fail<PreviewRowDto>(ServiceErrors.NotFound, error!);
        if (!CanEdit(session)) return Fail<PreviewRowDto>(ServiceErrors.Conflict, "Edits cannot be undone now.");

        var reference = await ReferenceFor(session, ct);
        await session.Gate.WaitAsync(ct);
        try
        {
            if (!session.EditHistory.TryPop(out var edit)) return Fail<PreviewRowDto>(ServiceErrors.Conflict, "There is nothing to undo.");
            var record = session.Records.First(r => r.RowNumber == edit.RowNumber);
            SetCell(record, edit.ColumnIndex, edit.PreviousValue);
            validation.ValidateRecord(session, record, reference);
            return ServiceResult<PreviewRowDto>.Ok(ToRow(record, session.Schema!));
        }
        finally { session.Gate.Release(); }
    }

    public async Task<ServiceResult<UploadSessionDto>> RevalidateAsync(Guid uploadId, CancellationToken ct)
    {
        var (session, error) = Find(uploadId);
        if (session is null) return Fail<UploadSessionDto>(ServiceErrors.NotFound, error!);
        if (session.Schema is null || !session.TryTransition(UploadState.Validating))
            return Fail<UploadSessionDto>(ServiceErrors.Conflict, "The upload cannot be revalidated in its current state.");

        var reference = await ReferenceFor(session, ct);
        await session.Gate.WaitAsync(ct);
        try
        {
            var sw = Stopwatch.StartNew();
            validation.ValidateAll(session, reference, ct);
            session.ValidationDuration = sw.Elapsed;
        }
        finally
        {
            session.TryTransition(UploadState.Ready);
            session.Gate.Release();
        }
        return ServiceResult<UploadSessionDto>.Ok(ToDto(session));
    }

    public bool Reset(Guid uploadId)
    {
        var (session, _) = Find(uploadId);
        if (session is null || session.State == UploadState.Uploading) return false;
        store.Remove(uploadId);
        return true;
    }

    public (UploadSession? Session, string? Error) Find(Guid uploadId)
    {
        var user = userContext.Current;
        if (user is null) return (null, "Your session has expired. Please sign in again.");
        var s = store.Get(uploadId, user.UserId);
        return s is null ? (null, "This upload was not found or has expired. Please upload the workbook again.") : (s, null);
    }

    // ---------- mapping ----------

    public UploadSessionDto ToDto(UploadSession s)
    {
        var summary = Summarize(s);
        var (canSubmit, reason) = SubmitEligibility(s, summary);
        var columns = s.Schema?.Columns.Where(c => !c.IsBlank)
            .Select(c => new ColumnDto(c.Index, c.Letter, c.Header, c.FieldKey, c.Group, c.IsEditable, c.IsSensitive, c.Kind.ToString()))
            .ToList() ?? [];
        return new UploadSessionDto(s.Id, s.State.ToString(), s.StateMessage, s.Category.ToString(), s.FileName, s.FileSize, s.FileType,
            s.SheetName, s.ClientCode, s.ClientName, s.GroupName, s.HeaderReport, s.FileIssues, summary, columns,
            s.ParseDuration?.TotalMilliseconds, s.ValidationDuration?.TotalMilliseconds, canSubmit, reason, s.IsMockCorporate,
            s.DestinationClientCode, s.DestinationClientName);
    }

    public static UploadSummaryDto Summarize(UploadSession s)
    {
        int valid = 0, invalid = 0, warn = 0, edited = 0, dup = 0;
        foreach (var r in s.Records)
        {
            switch (r.Status)
            {
                case RecordStatus.Valid: valid++; break;
                case RecordStatus.Error: invalid++; break;
                default: warn++; break;
            }
            if (r.IsEdited) edited++;
            if (r.DuplicateRows is { Length: > 0 }) dup++;
        }
        var fileErrors = s.FileIssues.Count(i => i.Severity == ValidationSeverity.Error);
        return new UploadSummaryDto(s.Records.Count, valid, invalid, warn, edited, dup, valid + warn, s.SkippedEmptyRows, fileErrors);
    }

    /// <summary>Partial upload of only the valid rows is not approved, so any row error blocks submission.</summary>
    public static (bool, string?) SubmitEligibility(UploadSession s, UploadSummaryDto summary) =>
        s.State != UploadState.Ready ? (false, "The upload is not ready for submission.")
        : summary.Total == 0 ? (false, "There are no records to submit.")
        : summary.Invalid > 0 ? (false, $"Correct the {summary.Invalid} record(s) with errors before submitting.")
        : (true, null);

    private static PreviewRowDto ToRow(UploadRecord r, TemplateSchema schema)
    {
        var severityByColumn = new Dictionary<int, int>();
        foreach (var i in r.Issues.Where(i => i.ColumnIndex.HasValue))
            severityByColumn[i.ColumnIndex!.Value] = Math.Max(severityByColumn.GetValueOrDefault(i.ColumnIndex.Value, -1), (int)i.Severity);

        var cells = schema.Columns.Where(c => !c.IsBlank).Select(c =>
        {
            var v = r[c.Index];
            return new PreviewCellDto(c.Index, c.IsSensitive ? (string.IsNullOrEmpty(v) ? v : FieldRules.Mask(v)) : v,
                r.OriginalValues?.ContainsKey(c.Index) == true, severityByColumn.GetValueOrDefault(c.Index, -1));
        }).ToList();

        return new PreviewRowDto(r.RowNumber, r.Status.ToString().ToLowerInvariant(), r.IsEdited, r.DuplicateRows, cells,
            r.Issues.OrderByDescending(i => i.Severity).ToList(),
            r.Outcome == RecordOutcome.NotSubmitted ? null : r.Outcome.ToString(), r.OutcomeMessage);
    }

    private static IEnumerable<UploadRecord> ApplyFilter(IEnumerable<UploadRecord> records, string? filter) => filter?.ToLowerInvariant() switch
    {
        "valid" => records.Where(r => r.Status == RecordStatus.Valid),
        "errors" => records.Where(r => r.Status == RecordStatus.Error),
        "warnings" => records.Where(r => r.Status == RecordStatus.Warning),
        "edited" => records.Where(r => r.IsEdited),
        "duplicates" => records.Where(r => r.DuplicateRows is { Length: > 0 }),
        _ => records
    };

    private static IEnumerable<(int, string)> ParseColumnFilters(string? json)
    {
        if (string.IsNullOrWhiteSpace(json) || json.Length > 4000) return [];
        try
        {
            var dict = JsonSerializer.Deserialize<Dictionary<string, string>>(json) ?? [];
            return dict.Where(kv => int.TryParse(kv.Key, out _) && !string.IsNullOrWhiteSpace(kv.Value))
                .Select(kv => (int.Parse(kv.Key), kv.Value.Trim())).Take(20).ToList();
        }
        catch (JsonException) { return []; }
    }

    private static void SetCell(UploadRecord record, int column, string? value)
    {
        var original = record.OriginalValues?.TryGetValue(column, out var o) == true ? o : record[column];
        record.OriginalValues ??= [];
        if (!record.OriginalValues.ContainsKey(column)) record.OriginalValues[column] = record[column];
        record[column] = value;
        if (value == original) record.OriginalValues.Remove(column);
        record.NumericCells?.Remove(column);
        record.DateCells?.Remove(column);
    }

    private static bool CanEdit(UploadSession s) => s.State == UploadState.Ready && s.Schema is not null && s.Records.Count > 0;

    /// <summary>Reference data the rows are checked against: the selected corporate's, for a transfer the destination's.</summary>
    public async Task<Models.Corporate.CorporateReferenceData> ReferenceFor(UploadSession session, CancellationToken ct)
    {
        var code = session.DestinationClientCode ?? session.ClientCode;
        var corp = await corporates.GetAuthorizedCorporateAsync(code, ct);
        return corp.Success
            ? await corporates.GetReferenceDataAsync(corp.Value!, ct)
            : Models.Corporate.CorporateReferenceData.Unavailable(code, corp.ErrorMessage ?? "Not authorized.");
    }

    /// <summary>Transfer destination: selected, authorized for the user, in the source's tenant and not the source itself.</summary>
    public async Task<ServiceResult<Models.Corporate.CorporateRecord>> AuthorizedDestinationAsync(Models.Corporate.CorporateRecord source,
        string? destinationClientCode, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(destinationClientCode))
            return Fail<Models.Corporate.CorporateRecord>(ServiceErrors.Validation, "Please select the destination corporate.");
        if (string.Equals(destinationClientCode.Trim(), source.ClientCode, StringComparison.OrdinalIgnoreCase))
            return Fail<Models.Corporate.CorporateRecord>(ServiceErrors.Validation, "Source and destination corporate must be different.");
        var dest = await corporates.GetAuthorizedCorporateAsync(destinationClientCode, ct);
        if (!dest.Success) return dest;
        if (!string.Equals(dest.Value!.TenantId, source.TenantId, StringComparison.OrdinalIgnoreCase))
            return Fail<Models.Corporate.CorporateRecord>(ServiceErrors.Validation, "Employees can only be transferred within the same tenant.");
        return dest;
    }

    private void TrimUserSessions(string userId)
    {
        store.RemoveExpired(TimeSpan.FromMinutes(options.Value.SessionIdleMinutes));
        var existing = store.ForUser(userId).Where(s => s.State != UploadState.Uploading).ToList();
        foreach (var old in existing.Take(Math.Max(0, existing.Count - options.Value.MaxSessionsPerUser + 1)))
            store.Remove(old.Id);
    }

    private static ServiceResult<T> Fail<T>(string code, string message) => ServiceResult<T>.Fail(code, message);
}
