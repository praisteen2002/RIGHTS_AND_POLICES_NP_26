#nullable enable
using Employee_Management.Operations.Models.Validation;

namespace Employee_Management.Operations.Models.Upload;

// DTOs sent to / received from the browser. They never contain unmasked identity proof numbers.

public sealed record ColumnDto(int Index, string Letter, string Header, string FieldKey, string? Group, bool Editable, bool Sensitive, string Kind);

public sealed record UploadSummaryDto(
    int Total,
    int Valid,
    int Invalid,
    int Warnings,
    int Edited,
    int Duplicates,
    int Eligible,
    int SkippedEmptyRows,
    int FileErrors);

public sealed record UploadSessionDto(
    Guid UploadId,
    string State,
    string? StateMessage,
    string Category,
    string FileName,
    long FileSize,
    string FileType,
    string? SheetName,
    string ClientCode,
    string ClientName,
    string GroupName,
    HeaderReport? Header,
    IReadOnlyList<ValidationIssue> FileIssues,
    UploadSummaryDto Summary,
    IReadOnlyList<ColumnDto> Columns,
    double? ParseMs,
    double? ValidationMs,
    bool CanSubmit,
    string? SubmitBlockedReason,
    bool IsMock,
    string? DestinationClientCode = null,
    string? DestinationClientName = null);

public sealed record PreviewCellDto(int I, string? V, bool Edited, int Sev);

public sealed record PreviewRowDto(
    int RowNumber,
    string Status,
    bool Edited,
    int[]? DuplicateRows,
    IReadOnlyList<PreviewCellDto> Cells,
    IReadOnlyList<ValidationIssue> Issues,
    string? Outcome,
    string? OutcomeMessage);

public sealed record PreviewPageDto(
    int Page,
    int PageSize,
    int TotalRows,
    int TotalPages,
    IReadOnlyDictionary<string, int> FilterCounts,
    IReadOnlyList<PreviewRowDto> Rows);

public sealed record PreviewQuery
{
    public Guid UploadId { get; init; }
    public int Page { get; init; } = 1;
    public int PageSize { get; init; } = 25;
    public string? Filter { get; init; }
    public string? Search { get; init; }
    public int? SortColumn { get; init; }
    public bool SortDesc { get; init; }
    /// <summary>JSON object of column index → contains-text filter.</summary>
    public string? ColumnFilters { get; init; }
}

public sealed record UpdateCellRequest(Guid UploadId, int RowNumber, int ColumnIndex, string? Value);

public sealed record UploadIdRequest(Guid UploadId);

public sealed record SubmitRequest(Guid UploadId, bool Confirmed, bool Retry = false, bool HierarchyGroupWide = false);

public sealed record SubmitBatchRequest(Guid UploadId, int BatchNumber);

/// <summary>Progress of the sequential legacy batch loop. NextBatch is null when nothing more may be sent.</summary>
public sealed record UploadStatusDto(
    Guid UploadId,
    string State,
    string? Message,
    int CurrentBatch,
    int TotalBatches,
    int? NextBatch,
    int BatchDelayMilliseconds,
    int Total,
    int Processed,
    int Succeeded,
    int Failed,
    int Unknown,
    double ElapsedSeconds,
    bool IsMockBackend,
    double ApiSeconds = 0,
    double DbSeconds = 0)
{
    /// <summary>Outcome of every record of the batch just processed (SubmitBatch only).</summary>
    public IReadOnlyList<ResultRowDto>? Rows { get; init; }
}

public sealed record ResultRowDto(int RowNumber, string Identifier, string? Name, string Category, string Status, string? Reason, string NextAction);

public sealed record UploadResultsDto(
    Guid UploadId,
    string State,
    string Category,
    string FileName,
    string ClientName,
    int Total,
    int Succeeded,
    int Failed,
    int Unknown,
    int NotSubmitted,
    double DurationSeconds,
    bool IsMockBackend,
    int Page,
    int PageSize,
    int TotalRows,
    IReadOnlyList<ResultRowDto> Rows);