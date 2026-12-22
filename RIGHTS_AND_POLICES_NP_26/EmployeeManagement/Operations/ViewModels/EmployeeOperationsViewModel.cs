#nullable enable
namespace Employee_Management.Operations.ViewModels;

/// <summary>Settings the Bulk Upload / Update / Transfer pages pass to their scripts (the source's EmployeeBulkUploadViewModel, without the mock / legacy-API flags).</summary>
public sealed class EmployeeOperationsViewModel
{
    /// <summary>BulkUpload, Update or Transfer: the page that is open.</summary>
    public string Page { get; init; } = "BulkUpload";
    public string UserName { get; init; } = "";
    /// <summary>Records per CBT batch (BulkUpload:SubmitBatchSize).</summary>
    public int BulkBatchSize { get; init; }
    public int MaxUploadSizeMB { get; init; }
    public IReadOnlyDictionary<string, string[]> MandatoryFields { get; init; } = new Dictionary<string, string[]>();
}
