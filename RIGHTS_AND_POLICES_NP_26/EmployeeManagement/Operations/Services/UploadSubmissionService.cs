#nullable enable
using ClosedXML.Excel;
using Microsoft.Extensions.Options;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Models.Api;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Services.Interfaces;

namespace Employee_Management.Operations.Services;

/// <summary>
/// Final upload (the source's Local Database Mode, the only mode here): plain batches of BulkUpload:SubmitBatchSize, strictly one after
/// another and without a delay, each sent to the CBT service (employee-operations INSERT). The browser drives the loop (one request per
/// batch); the server builds each batch. A batch without a reply stops the upload and is never resent automatically.
/// </summary>
public sealed class UploadSubmissionService(
    EmployeeBulkUploadService uploads,
    CbtEmployeeOperationsClient api,
    IOptions<UploadOptions> options,
    ILogger<UploadSubmissionService> logger)
{
    public async Task<ServiceResult<UploadStatusDto>> StartAsync(SubmitRequest req, CancellationToken ct)
    {
        if (!req.Confirmed) return Fail(ServiceErrors.Validation, "Please confirm the upload first.");
        var (session, error) = uploads.Find(req.UploadId);
        if (session is null) return Fail(ServiceErrors.NotFound, error!);

        await session.Gate.WaitAsync(ct);
        try
        {
            List<UploadRecord> pending;
            if (req.Retry)
            {
                // Retry: only records with a known failure or never sent. Successful and uncertain records are never resent.
                if (session.State is not (UploadState.PartiallyCompleted or UploadState.Failed or UploadState.Cancelled))
                    return Fail(ServiceErrors.Conflict, "There is nothing to retry for this upload.");
                pending = session.Records.Where(r => r.Outcome is RecordOutcome.Failed or RecordOutcome.NotSubmitted).ToList();
                if (pending.Count == 0) return Fail(ServiceErrors.Conflict, "There are no failed records to retry.");
            }
            else
            {
                var (ok, blocked) = EmployeeBulkUploadService.SubmitEligibility(session, EmployeeBulkUploadService.Summarize(session));
                if (!ok) return Fail(ServiceErrors.Conflict, blocked!);
                pending = session.Records;
            }
            // Hierarchy Master (hidden in the UI, as in the source) is not part of the CBT employee-operations contract.
            if (session.Category == UploadCategory.HM)
                return Fail(ServiceErrors.NotVerified, "The Hierarchy Master upload is not available here. Use Hierarchy Creation instead.");
            // The state change is the duplicate-submission guard.
            if (!session.TryTransition(UploadState.Uploading)) return Fail(ServiceErrors.Conflict, "This upload has already been submitted.");

            foreach (var r in pending) { r.Outcome = RecordOutcome.NotSubmitted; r.OutcomeMessage = null; }
            session.SubmissionAttempt++;
            session.Batches = pending.Chunk(options.Value.SubmitBatchSize).Select(c => c.ToList()).ToList();
            session.CurrentBatch = 0;
            session.SubmissionStartedAt = DateTimeOffset.UtcNow;
            session.SubmissionCompletedAt = null;
            session.SubmissionApiMs = session.SubmissionDbMs = 0;
            session.SubmittedWithMockBackend = false;
            session.StateMessage = null;
            return ServiceResult<UploadStatusDto>.Ok(ToStatus(session));
        }
        finally { session.Gate.Release(); }
    }

    public async Task<ServiceResult<UploadStatusDto>> SubmitBatchAsync(SubmitBatchRequest req, CancellationToken ct)
    {
        var (session, error) = uploads.Find(req.UploadId);
        if (session is null) return Fail(ServiceErrors.NotFound, error!);

        await session.Gate.WaitAsync(ct);
        try
        {
            if (session.State != UploadState.Uploading) return Fail(ServiceErrors.Conflict, "This upload is not in progress.");
            if (req.BatchNumber != session.CurrentBatch + 1 || req.BatchNumber > session.Batches.Count)
                return Fail(ServiceErrors.Conflict, "This batch was already sent or is out of order.");

            var batch = session.Batches[req.BatchNumber - 1];
            session.CurrentBatch = req.BatchNumber; // set before the call: a repeated request can never resend the batch
            var payload = LegacyPayloadBuilder.Build(session, await uploads.ReferenceFor(session, ct), batch) with
            {
                BatchId = $"{session.Id:N}-{session.SubmissionAttempt}-{req.BatchNumber}",
                UploadId = session.Id,
                BatchNumber = req.BatchNumber,
                ClientCode = session.ClientCode,
                TenantId = session.TenantId
            };

            try
            {
                // Not cancellable once sent: aborting mid-request would leave the database outcome uncertain.
                var response = await api.SubmitBatchAsync(payload);
                session.SubmissionApiMs += response.ApiMs;
                session.SubmissionDbMs += response.DbMs;
                var outcomes = response.Outcomes;
                for (var i = 0; i < batch.Count; i++)
                {
                    batch[i].Outcome = outcomes[i].Outcome;
                    batch[i].OutcomeMessage = outcomes[i].Message;
                }
                if (req.BatchNumber == session.Batches.Count) Finish(session, null);
            }
            catch (UncertainOutcomeException ex)
            {
                foreach (var r in batch)
                {
                    r.Outcome = RecordOutcome.Unknown;
                    r.OutcomeMessage = "No reply from the upload service. Verify this record in the system before uploading it again.";
                }
                Finish(session, ex.Message + " The remaining batches were not sent.");
            }
            catch (Rights_And_Polices.Models.ServiceException ex)
            {
                // Refused before sending (no CBT sign-in, no service address): nothing was sent.
                session.CurrentBatch--;
                Finish(session, ex.Message);
            }
            return ServiceResult<UploadStatusDto>.Ok(ToStatus(session) with { Rows = [.. batch.Select(r => ToResultRow(session, r))] });
        }
        finally { session.Gate.Release(); }
    }

    /// <summary>Stops before the next batch. Batches already sent are not undone.</summary>
    public async Task<ServiceResult<UploadStatusDto>> CancelAsync(UploadIdRequest req, CancellationToken ct)
    {
        var (session, error) = uploads.Find(req.UploadId);
        if (session is null) return Fail(ServiceErrors.NotFound, error!);
        await session.Gate.WaitAsync(ct);
        try
        {
            if (session.State != UploadState.Uploading) return Fail(ServiceErrors.Conflict, "There is no running upload to cancel.");
            Finish(session, "Cancelled. Records already sent are not undone.", cancelled: true);
            return ServiceResult<UploadStatusDto>.Ok(ToStatus(session));
        }
        finally { session.Gate.Release(); }
    }

    public ServiceResult<UploadStatusDto> GetStatus(Guid uploadId)
    {
        var (session, error) = uploads.Find(uploadId);
        return session is null ? Fail(ServiceErrors.NotFound, error!) : ServiceResult<UploadStatusDto>.Ok(ToStatus(session));
    }

    private void Finish(UploadSession s, string? message, bool cancelled = false)
    {
        int success = 0, failed = 0, unknown = 0, notSent = 0;
        foreach (var r in s.Records)
        {
            switch (r.Outcome)
            {
                case RecordOutcome.Success: success++; break;
                case RecordOutcome.Failed: failed++; break;
                case RecordOutcome.Unknown: unknown++; break;
                default: notSent++; break;
            }
        }
        var final = unknown > 0 ? UploadState.OutcomeUnknown
            : cancelled ? UploadState.Cancelled
            : failed == 0 && notSent == 0 ? UploadState.Completed
            : success > 0 ? UploadState.PartiallyCompleted
            : UploadState.Failed;
        s.TryTransition(final);
        s.StateMessage = message ?? s.StateMessage;
        s.SubmissionCompletedAt = DateTimeOffset.UtcNow;
        logger.LogInformation("Upload {UploadId} finished as {State}: {Success} succeeded, {Failed} failed, {Unknown} unknown",
            s.Id, final, success, failed, unknown);
    }

    private UploadStatusDto ToStatus(UploadSession s)
    {
        // Counts cover the records of the current submission (all records, or only the retried ones).
        int total = 0, processed = 0, success = 0, failed = 0, unknown = 0;
        foreach (var r in s.Batches.SelectMany(b => b))
        {
            total++;
            if (r.Outcome == RecordOutcome.NotSubmitted) continue;
            processed++;
            if (r.Outcome == RecordOutcome.Success) success++;
            else if (r.Outcome == RecordOutcome.Failed) failed++;
            else unknown++;
        }
        int? next = s.State == UploadState.Uploading && s.CurrentBatch < s.Batches.Count ? s.CurrentBatch + 1 : null;
        return new UploadStatusDto(s.Id, s.State.ToString(), s.StateMessage, s.CurrentBatch, s.Batches.Count, next,
            0, total, processed, success, failed, unknown,
            Elapsed(s), s.SubmittedWithMockBackend, s.SubmissionApiMs / 1000d, s.SubmissionDbMs / 1000d);
    }

    // ---------------- results ----------------

    public ServiceResult<UploadResultsDto> GetResults(Guid uploadId, int page, int pageSize, string? search, string? outcome)
    {
        var (s, error) = uploads.Find(uploadId);
        if (s is null) return ServiceResult<UploadResultsDto>.Fail(ServiceErrors.NotFound, error!);

        IEnumerable<UploadRecord> q = s.Records;
        if (Enum.TryParse<RecordOutcome>(outcome, true, out var o)) q = q.Where(r => r.Outcome == o);
        if (!string.IsNullOrWhiteSpace(search))
        {
            var t = search.Trim();
            q = q.Where(r => r.RowNumber.ToString() == t || Key(s, r).Contains(t, StringComparison.OrdinalIgnoreCase)
                || Name(s, r)?.Contains(t, StringComparison.OrdinalIgnoreCase) == true
                || r.OutcomeMessage?.Contains(t, StringComparison.OrdinalIgnoreCase) == true);
        }
        var filtered = q.ToList();
        pageSize = Math.Clamp(pageSize, 10, 250);
        var pages = Math.Max(1, (int)Math.Ceiling(filtered.Count / (double)pageSize));
        page = Math.Clamp(page, 1, pages);
        var rows = filtered.Skip((page - 1) * pageSize).Take(pageSize).Select(r => ToResultRow(s, r)).ToList();

        int Count(RecordOutcome x) => s.Records.Count(r => r.Outcome == x);
        return ServiceResult<UploadResultsDto>.Ok(new UploadResultsDto(s.Id, s.State.ToString(), s.Category.ToString(), s.FileName, s.ClientName,
            s.Records.Count, Count(RecordOutcome.Success), Count(RecordOutcome.Failed), Count(RecordOutcome.Unknown), Count(RecordOutcome.NotSubmitted),
            Elapsed(s), s.SubmittedWithMockBackend, page, pageSize, filtered.Count, rows));
    }

    /// <summary>Result report (.xlsx) of every record, or only the records that were not created successfully.</summary>
    public ServiceResult<byte[]> CreateResultReport(Guid uploadId, bool failedOnly)
    {
        var (s, error) = uploads.Find(uploadId);
        if (s is null) return ServiceResult<byte[]>.Fail(ServiceErrors.NotFound, error!);

        using var wb = new XLWorkbook();
        var ws = wb.AddWorksheet("Upload Results");
        string[] headers = ["Row", s.Category switch { UploadCategory.HWA => "Level Code", UploadCategory.HM => "Code", _ => "Email ID" },
            "Name", "Status", "Reason", "Next action"];
        for (var c = 0; c < headers.Length; c++) ws.Cell(1, c + 1).Value = headers[c];
        ws.Row(1).Style.Font.Bold = true;

        var row = 2;
        foreach (var r in s.Records.Where(r => !failedOnly || r.Outcome != RecordOutcome.Success))
        {
            var d = ToResultRow(s, r);
            ws.Cell(row, 1).Value = d.RowNumber;
            ws.Cell(row, 2).Value = ExcelTemplateService.ReportSafe(d.Identifier);
            ws.Cell(row, 3).Value = ExcelTemplateService.ReportSafe(d.Name);
            ws.Cell(row, 4).Value = d.Status;
            ws.Cell(row, 5).Value = ExcelTemplateService.ReportSafe(d.Reason);
            ws.Cell(row, 6).Value = d.NextAction;
            row++;
        }
        ws.Columns().AdjustToContents(1, Math.Min(row, 500));
        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        return ServiceResult<byte[]>.Ok(ms.ToArray());
    }

    private static ResultRowDto ToResultRow(UploadSession s, UploadRecord r) =>
        new(r.RowNumber, Key(s, r), Name(s, r), s.Category.ToString(), r.Outcome.ToString(), r.OutcomeMessage, NextAction(r.Outcome));

    private static string Key(UploadSession s, UploadRecord r) => LegacyPayloadBuilder.Key(s.Schema!, r);

    private static string? Name(UploadSession s, UploadRecord r)
    {
        var first = s.Schema!.IndexOf("FirstName");
        var last = s.Schema.IndexOf("LastName");
        if (s.Category == UploadCategory.HM) return string.IsNullOrWhiteSpace(r[s.Schema.IndexOf("Name")]) ? null : r[s.Schema.IndexOf("Name")]!.Trim();
        if (first < 0) return null;
        var n = string.Join(' ', new[] { r[first], last < 0 ? null : r[last] }.Where(x => !string.IsNullOrWhiteSpace(x)));
        return n.Length == 0 ? null : n;
    }

    public static string NextAction(RecordOutcome o) => o switch
    {
        RecordOutcome.Success => "No action needed.",
        RecordOutcome.Failed => "Correct the record and upload it again.",
        RecordOutcome.Unknown => "Verify the record in the system before uploading it again.",
        _ => "Not sent. Upload it again."
    };

    private static double Elapsed(UploadSession s) =>
        s.SubmissionStartedAt is { } start ? ((s.SubmissionCompletedAt ?? DateTimeOffset.UtcNow) - start).TotalSeconds : 0;

    private static ServiceResult<UploadStatusDto> Fail(string code, string message) => ServiceResult<UploadStatusDto>.Fail(code, message);
}
