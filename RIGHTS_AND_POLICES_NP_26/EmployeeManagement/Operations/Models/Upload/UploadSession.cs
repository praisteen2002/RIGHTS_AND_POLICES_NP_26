#nullable enable
using Employee_Management.Operations.Models.Validation;

namespace Employee_Management.Operations.Models.Upload;

/// <summary>Upload state machine. See <see cref="UploadStateMachine"/> for the allowed transitions.</summary>
public enum UploadState
{
    Created,
    Reading,
    Validating,
    Ready,
    Uploading,
    Completed,
    PartiallyCompleted,
    Failed,
    Cancelled,
    OutcomeUnknown
}

public enum RecordOutcome { NotSubmitted, Success, Failed, Unknown }

public enum RecordStatus { Valid, Warning, Error }

/// <summary>One data row of the uploaded worksheet, stored positionally (blank leading columns included).</summary>
public sealed class UploadRecord
{
    public UploadRecord(int rowNumber, string?[] values)
    {
        RowNumber = rowNumber;
        Values = values;
    }

    /// <summary>Excel row number (1-based, header is row 1).</summary>
    public int RowNumber { get; }

    /// <summary>Cell values by zero-based column position. Values are the current (possibly corrected) values.</summary>
    public string?[] Values { get; }

    /// <summary>Original value of every cell the user has edited (column index → original value).</summary>
    public Dictionary<int, string?>? OriginalValues { get; set; }

    /// <summary>Columns whose source cell was numeric in Excel (possible loss of leading zeros).</summary>
    public HashSet<int>? NumericCells { get; set; }

    /// <summary>Columns whose source cell was a real Excel date (converted to DD-MMM-YYYY text).</summary>
    public HashSet<int>? DateCells { get; set; }

    public List<ValidationIssue> Issues { get; } = [];

    /// <summary>Other row numbers that look like duplicates of this record.</summary>
    public int[]? DuplicateRows { get; set; }

    public RecordOutcome Outcome { get; set; } = RecordOutcome.NotSubmitted;
    public string? OutcomeMessage { get; set; }
    public string? BackendReference { get; set; }

    public string? this[int index]
    {
        get => index >= 0 && index < Values.Length ? Values[index] : null;
        set { if (index >= 0 && index < Values.Length) Values[index] = value; }
    }

    public bool IsEdited => OriginalValues is { Count: > 0 };

    public RecordStatus Status =>
        Issues.Any(i => i.Severity == ValidationSeverity.Error) ? RecordStatus.Error
        : Issues.Any(i => i.Severity == ValidationSeverity.Warning) ? RecordStatus.Warning
        : RecordStatus.Valid;
}

public sealed record CellEdit(int RowNumber, int ColumnIndex, string? PreviousValue, string? NewValue, DateTimeOffset At);

/// <summary>
/// Server-side state of one upload (an "upload job"). Held in memory only; employee data is never written to disk
/// and the session is discarded after it has been idle for SessionIdleMinutes.
/// </summary>
public sealed class UploadSession
{
    public required Guid Id { get; init; }
    public required string UserId { get; init; }
    public required string ClientCode { get; init; }
    public required string ClientName { get; init; }
    public required string GroupId { get; init; }
    /// <summary>Tenant of the selected corporate (T_M_CLIENT.CLI_TENANT_ID); null for corporates of the legacy API.</summary>
    public string? TenantId { get; init; }
    public required string GroupName { get; init; }
    public required UploadCategory Category { get; init; }
    public required string FileName { get; init; }
    public required long FileSize { get; init; }
    public required string FileType { get; init; }
    public bool IsMockCorporate { get; init; }
    /// <summary>Hierarchy Master: chosen on submit; true = every active corporate of the group, false = the selected corporate.</summary>
    public bool HierarchyGroupWide { get; set; }

    /// <summary>Transfer (TE / TEH): the destination corporate (authorized, same tenant, not the source).</summary>
    public string? DestinationClientCode { get; init; }
    public string? DestinationClientName { get; init; }

    /// <summary>
    /// Employee Update / Transfer: non-deleted employees of the selected (source) corporate and, for a transfer, of the destination,
    /// by email. Loaded when the file is uploaded; the procedures check the same again when saving. Null = not loaded.
    /// </summary>
    public IReadOnlyDictionary<string, Models.Corporate.CorporateEmployee>? SourceEmployees { get; set; }
    public IReadOnlyDictionary<string, Models.Corporate.CorporateEmployee>? DestinationEmployees { get; set; }

    /// <summary>Active/Inactive, Allow Login (UES): the active EMPLOYEE_STATUS lookup codes (Code, Name = label). Null / empty = not known.</summary>
    public IReadOnlyList<Models.Corporate.HierarchyItem>? EmployeeStatuses { get; set; }

    /// <summary>Update / Transfer: optional columns (legacy hidden Company ID, extension columns) whose header is blank in the file.</summary>
    public IReadOnlySet<int> AbsentColumns { get; set; } = new HashSet<int>();

    public DateTimeOffset CreatedAt { get; } = DateTimeOffset.UtcNow;
    public DateTimeOffset LastAccessedAt { get; set; } = DateTimeOffset.UtcNow;

    public UploadState State { get; private set; } = UploadState.Created;
    public string? StateMessage { get; set; }

    public TemplateSchema? Schema { get; set; }
    public string? SheetName { get; set; }
    public HeaderReport? HeaderReport { get; set; }
    public List<UploadRecord> Records { get; set; } = [];
    public List<ValidationIssue> FileIssues { get; } = [];
    public int SkippedEmptyRows { get; set; }
    public Stack<CellEdit> EditHistory { get; } = new();

    /// <summary>Raw workbook kept only while the user decides on a suggested header correction.</summary>
    public byte[]? PendingWorkbook { get; set; }

    public TimeSpan? ParseDuration { get; set; }
    public TimeSpan? ValidationDuration { get; set; }

    // Submission: the legacy sequential batch loop (first record alone, then UploadBatchSize), driven by the browser.
    public List<List<UploadRecord>> Batches { get; set; } = [];
    /// <summary>Number of batches already sent (1-based index of the last batch).</summary>
    public int CurrentBatch { get; set; }
    /// <summary>1 for the first submission, +1 for every retry; part of the unique database batch id.</summary>
    public int SubmissionAttempt { get; set; }
    public DateTimeOffset? SubmissionStartedAt { get; set; }
    public DateTimeOffset? SubmissionCompletedAt { get; set; }
    /// <summary>Sum of API round trips and of SQL Server time over the batches of the current submission (database mode).</summary>
    public long SubmissionApiMs { get; set; }
    public long SubmissionDbMs { get; set; }
    public bool SubmittedWithMockBackend { get; set; }
    /// <summary>Serialises all mutations of this session (edits, revalidation, submission bookkeeping).</summary>
    public SemaphoreSlim Gate { get; } = new(1, 1);

    public bool TryTransition(UploadState next)
    {
        if (!UploadStateMachine.CanTransition(State, next)) return false;
        State = next;
        return true;
    }

    /// <summary>Only used to re-read a workbook after the user confirmed a header correction (Failed → Created).</summary>
    public void ForceState(UploadState state) => State = state;
}

public static class UploadStateMachine
{
    private static readonly Dictionary<UploadState, UploadState[]> Allowed = new()
    {
        [UploadState.Created] = [UploadState.Reading, UploadState.Failed, UploadState.Cancelled],
        [UploadState.Reading] = [UploadState.Validating, UploadState.Failed, UploadState.Cancelled],
        [UploadState.Validating] = [UploadState.Ready, UploadState.Failed, UploadState.Cancelled],
        [UploadState.Ready] = [UploadState.Validating, UploadState.Uploading, UploadState.Cancelled],
        [UploadState.Uploading] = [UploadState.Completed, UploadState.PartiallyCompleted, UploadState.Failed, UploadState.Cancelled, UploadState.OutcomeUnknown],
        // Retry of failed / not-sent records only (UploadSubmissionService.StartAsync with Retry). Uncertain outcomes stay final.
        [UploadState.PartiallyCompleted] = [UploadState.Uploading],
        [UploadState.Failed] = [UploadState.Uploading],
        [UploadState.Cancelled] = [UploadState.Uploading],
        [UploadState.OutcomeUnknown] = [],
        [UploadState.Completed] = []
    };

    public static bool CanTransition(UploadState from, UploadState to) =>
        Allowed.TryGetValue(from, out var targets) && targets.Contains(to);

    public static bool IsTerminalForSubmission(UploadState state) => state is
        UploadState.Completed or UploadState.PartiallyCompleted or UploadState.Failed
        or UploadState.Cancelled or UploadState.OutcomeUnknown;
}
