#nullable enable
using System.ComponentModel.DataAnnotations;

namespace Employee_Management.Operations.Configuration;

/// <summary>
/// Upload behaviour. Bound from the "BulkUpload" section.
/// Values follow the legacy Employee Bulk Upload (see LEGACY_ANALYSIS.md).
/// </summary>
public sealed class UploadOptions
{
    public const string SectionName = "BulkUpload";

    [Range(1, 20)]
    public int MaxUploadSizeMB { get; set; } = 20;

    /// <summary>Legacy preview processed up to 3000 records per batch; used here as the validation chunk size.</summary>
    [Range(1, 3000)]
    public int PreviewBatchSize { get; set; } = 3000;

    /// <summary>
    /// Records per CBT batch (employee-operations INSERT), sent one after another without a delay. Source: LocalDatabase:BatchSize
    /// (Local Database Mode, the only mode in the Rights &amp; Policies app; the legacy-API batching of 1 + 750 with 10 s pauses is gone).
    /// </summary>
    [Range(1, 10000)]
    public int SubmitBatchSize { get; set; } = 10000;

    /// <summary>Extra attempts for one batch after a timeout or service error, with the SAME batch id (source: LocalDatabase:RetryCount).</summary>
    [Range(0, 5)]
    public int SubmitRetryCount { get; set; } = 2;

    /// <summary>Time limit of one CBT batch call in seconds (source: LocalDatabase:TimeoutSeconds).</summary>
    [Range(10, 3600)]
    public int SubmitTimeoutSeconds { get; set; } = 300;

    /// <summary>Hard safety limit on data rows per workbook.</summary>
    [Range(1, 100000)]
    public int MaxRecords { get; set; } = 20000;

    /// <summary>Maximum total uncompressed size of an .xlsx package (zip-bomb protection).</summary>
    [Range(1, 2048)]
    public int MaxUncompressedWorkbookMB { get; set; } = 250;

    [Range(5, 1440)]
    public int SessionIdleMinutes { get; set; } = 60;

    [Range(1, 20)]
    public int MaxSessionsPerUser { get; set; } = 3;

    /// <summary>Mandatory fields per category, taken from the legacy preview (.mandval inputs). Hierarchy levels are always mandatory.</summary>
    public Dictionary<string, string[]> MandatoryFields { get; set; } = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>Legacy: Booking Type defaults to D where permitted. Set to null/empty to disable the default.</summary>
    public string? DefaultBookingType { get; set; } = "TD";

    /// <summary>Legacy: Passenger Type defaults to None where permitted.</summary>
    public string? DefaultPassengerType { get; set; } = "None";

    /// <summary>When true, possible duplicates are reported as errors instead of advisory warnings.</summary>
    public bool RejectDuplicates { get; set; }

    /// <summary>When true, emails outside the corporate's known domains are errors instead of warnings.</summary>
    public bool EnforceEmailDomains { get; set; }
}
