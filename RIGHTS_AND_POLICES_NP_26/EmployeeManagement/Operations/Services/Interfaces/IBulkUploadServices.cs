#nullable enable
using Employee_Management.Operations.Models.Api;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;

namespace Employee_Management.Operations.Services.Interfaces;

/// <summary>
/// The signed-in user, as the upload services need it. In the Rights &amp; Policies app the user is the CBT sign-in (USR_ID claim, see
/// Infrastructure/Security.cs CurrentUser) and the tenant is the app's tenant (AppSettings:TenantCode); the CBT service takes both from
/// the token again on every call. The legacy session values of the source app (APPTYPE, FLAGEBC, COMPANYID, ...) are not used.
/// </summary>
public sealed record UserContext(string UserId, string UserName, string? TenantId)
{
    /// <summary>Cache partition so corporate data is never shared between users or tenants.</summary>
    public string AuthorizationScope => $"{UserId}|{TenantId}";
}

public interface IUserContextService
{
    UserContext? Current { get; }
}

public interface ICorporateService
{
    Task<ServiceResult<IReadOnlyList<GroupOption>>> GetGroupsAsync(CancellationToken ct);
    Task<ServiceResult<IReadOnlyList<CorporateOption>>> GetCorporatesAsync(string groupId, CancellationToken ct);

    /// <summary>Corporate name search (2+ characters, any group, first 20): read from CBT on every call, not cached.</summary>
    Task<ServiceResult<IReadOnlyList<CorporateOption>>> SearchCorporatesAsync(string search, CancellationToken ct);
    Task<ServiceResult<CorporateRecord>> GetAuthorizedCorporateAsync(string clientCode, CancellationToken ct);
    Task<ServiceResult<CorporateDetails>> GetCorporateDetailsAsync(string clientCode, CancellationToken ct);
    Task<CorporateReferenceData> GetReferenceDataAsync(CorporateRecord corporate, CancellationToken ct);

    /// <summary>Non-deleted employees of an authorized corporate by email (Employee Update / Transfer).</summary>
    Task<ServiceResult<IReadOnlyDictionary<string, CorporateEmployee>>> GetEmployeesAsync(CorporateRecord corporate, CancellationToken ct);

    /// <summary>Active EMPLOYEE_STATUS lookup codes (Active/Inactive, Allow Login preview). Empty when not known; the procedure checks again.</summary>
    Task<IReadOnlyList<HierarchyItem>> GetEmployeeStatusesAsync(CancellationToken ct);
}

public sealed record WorkbookReadResult(
    bool Success,
    string? SheetName,
    bool UsedFallbackSheet,
    IReadOnlyList<string> SheetNames,
    IReadOnlyList<string?> Headers,
    List<UploadRecord> Records,
    int SkippedEmptyRows,
    IReadOnlyList<ValidationIssue> Issues,
    bool TooManyRows);

public interface IExcelReaderService
{
    /// <summary>Reads the worksheet for the schema's category. <paramref name="columnOffset"/> is a user-confirmed header shift.</summary>
    WorkbookReadResult Read(Stream workbook, string fileName, TemplateSchema schema, int columnOffset, CancellationToken ct);

    /// <summary>Validates extension, size and package structure before parsing.</summary>
    ValidationIssue? ValidateFile(string fileName, long length, Stream content);

    /// <summary>Update / Transfer: the sheet the upload would read (legacy rule) and its header row.</summary>
    (string? SheetName, IReadOnlyList<string> SheetNames, IReadOnlyList<string?> Headers) PeekHeaders(Stream workbook, string expectedSheet);
}

public interface IExcelTemplateService
{
    byte[] CreateSampleWorkbook(CorporateRecord corporate, CorporateReferenceData reference, UploadCategory? category = null);

    /// <summary>
    /// Employee Update or Transfer Employee sample (Transfer when <paramref name="destination"/> is given; then reference is the destination's
    /// and <paramref name="sourceReference"/> the source corporate's, used by the Hierarchy Wise Approver sheet).
    /// </summary>
    byte[] CreateOperationWorkbook(UploadCategory category, CorporateRecord corporate, CorporateReferenceData reference, CorporateRecord? destination,
        CorporateReferenceData? sourceReference = null);
}

public interface IEmployeeValidationService
{
    void ValidateAll(UploadSession session, CorporateReferenceData reference, CancellationToken ct);
    void ValidateRecord(UploadSession session, UploadRecord record, CorporateReferenceData reference);
    void DetectDuplicates(UploadSession session);
}

public interface IUploadSessionStore
{
    void Add(UploadSession session);
    UploadSession? Get(Guid uploadId, string userId);
    void Remove(Guid uploadId);
    IReadOnlyList<UploadSession> ForUser(string userId);
    int RemoveExpired(TimeSpan idle);
}

/// <summary>What one submitted batch returned: the outcome of every record in batch order, and the time spent.</summary>
public sealed record BatchSubmitResult(IReadOnlyList<(RecordOutcome Outcome, string? Message)> Outcomes)
{
    /// <summary>Round trip measured by this app, and SQL Server time reported by the CBT service.</summary>
    public long ApiMs { get; init; }
    public long DbMs { get; init; }
}
