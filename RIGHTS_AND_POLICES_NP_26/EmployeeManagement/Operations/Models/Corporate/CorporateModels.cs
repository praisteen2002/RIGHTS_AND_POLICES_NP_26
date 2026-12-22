#nullable enable
using System.Text.Json.Serialization;

namespace Employee_Management.Operations.Models.Corporate;

/// <summary>
/// Corporate record using the existing backend field names.
/// CLTCODE (client id) and CLTICUST_ID (WinYatra id) are deliberately kept as separate identifiers.
/// </summary>
public sealed record CorporateRecord
{
    [JsonPropertyName("CLTNAME")] public string ClientName { get; init; } = "";
    [JsonPropertyName("CLTCODE")] public string ClientCode { get; init; } = "";
    [JsonPropertyName("BID")] public string? BranchId { get; init; }
    [JsonPropertyName("BNAME")] public string? BranchName { get; init; }
    [JsonPropertyName("GROUPNAME")] public string GroupName { get; init; } = "";
    [JsonPropertyName("GROUPID")] public string GroupId { get; init; } = "";
    [JsonPropertyName("CLTICUST_ID")] public string? CustomerId { get; init; }
    [JsonPropertyName("DISPLAYNAME")] public string? DisplayName { get; init; }
    [JsonPropertyName("VERSION")] public string? Version { get; init; }
    [JsonPropertyName("CLT_BALANCE_CHECK")] public string? BalanceCheck { get; init; }
    [JsonPropertyName("BRH_CITY_CODE")] public string? BranchCityCode { get; init; }
    [JsonPropertyName("CLT_CORP_TYPE")] public string? CorporateType { get; init; }
    [JsonPropertyName("INTCOP")] public string? InternalCode { get; init; }

    /// <summary>T_M_CLIENT.CLI_TENANT_ID (master data only): the tenant of employees uploaded for this client.</summary>
    [JsonIgnore] public string? TenantId { get; init; }

    /// <summary>True when the record comes from the synthetic mock provider.</summary>
    [JsonIgnore] public bool IsMock { get; init; }
}

public sealed record GroupOption(string GroupId, string GroupName, int CorporateCount, bool IsMock);

public sealed record CorporateOption(
    string ClientCode,
    string ClientName,
    string? DisplayName,
    string GroupId,
    string GroupName,
    string? BranchId,
    string? BranchName,
    string? BranchCityCode,
    string? InternalCode,
    string? CustomerId,
    string? CorporateType,
    bool IsMock,
    string? TenantId = null);

public sealed record HierarchyItem(string Name, string Code);

/// <summary>A hierarchy of the corporate. Id = T_M_HIERARCHY_MASTER.HIR_ID when known (master data), sent with the chosen codes.</summary>
public sealed record HierarchyLevel(string Name, IReadOnlyList<HierarchyItem> Items, string? Id = null);

public sealed record CorporateRights(bool? BasedOnEmp, bool? CorporateGeneral, bool? PolicyBasedApprover);

/// <summary>
/// Corporate-specific reference information returned by FetchEmpEmailid
/// (OtherApi/CommonFetchFunction, P_FETECH_EMPLOYEE_CREATION_DETAILS, flag X).
/// </summary>
public sealed class CorporateReferenceData
{
    public required string ClientCode { get; init; }
    public bool IsAvailable { get; init; }
    public bool IsMock { get; init; }
    public string? Message { get; init; }
    public IReadOnlyList<HierarchyLevel> HierarchyLevels { get; init; } = [];

    /// <summary>L_REF_NO of the "CORPORATE" level (legacy lvl1[0]); prefixed to USD_COST_CENTER.</summary>
    public string? CorporateLevelCode { get; init; }
    public IReadOnlySet<string> ExistingEmployeeEmails { get; init; } = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public IReadOnlySet<string> AllowedEmailDomains { get; init; } = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    public CorporateRights Rights { get; init; } = new(null, null, null);

    /// <summary>Employee master codes of the client (T_M_ORG_UNIT / T_M_EMPLOYEE_GRADE, active) and tenant (T_M_TENANT_PRODUCT, active). Empty = not known.</summary>
    public IReadOnlyList<HierarchyItem> OrgUnits { get; init; } = [];
    public IReadOnlyList<HierarchyItem> Grades { get; init; } = [];
    public IReadOnlyList<HierarchyItem> Products { get; init; } = [];
    /// <summary>A few active employees of the client (Code = email), used only as example approvers in the sample workbook.</summary>
    public IReadOnlyList<HierarchyItem> SampleApprovers { get; init; } = [];

    /// <summary>
    /// Whether P_FETECH_EMPLOYEE_CREATION_DETAILS4 returned corporate (company) records. Legacy: Company ID (column A)
    /// is shown on the approver sheets only when it did, otherwise column A is hidden (never removed). Null = not known: shown.
    /// </summary>
    public bool? HasCompanyRecords { get; init; }

    public static CorporateReferenceData Unavailable(string clientCode, string message) =>
        new() { ClientCode = clientCode, IsAvailable = false, Message = message };
}

/// <summary>A non-deleted employee of a corporate (T_M_EMPLOYEE_DETAILS_V1), for Employee Update / Transfer preview checks.</summary>
public sealed record CorporateEmployee(string Email, string? EmployeeCode, string Status, string? LoginStatus = null)
{
    public bool IsActive => string.Equals(Status, "A", StringComparison.OrdinalIgnoreCase);

    /// <summary>EMP_LOGIN_STATUS D (Disabled) = login not allowed. Null when not known.</summary>
    public bool? LoginAllowed => LoginStatus is { Length: > 0 } s ? !string.Equals(s, "D", StringComparison.OrdinalIgnoreCase) : null;
}

public sealed record CorporateDetails(
    CorporateOption Corporate,
    bool ReferenceAvailable,
    string? ReferenceMessage,
    IReadOnlyList<HierarchyLevelSummary> HierarchyLevels,
    int ExistingEmployeeCount,
    IReadOnlyList<string> EmailDomains,
    CorporateRights Rights,
    bool IsMock,
    MasterCodeCounts? MasterCodes = null);

/// <summary>Active employee master codes of the selected corporate (null when the source does not provide them).</summary>
public sealed record MasterCodeCounts(int OrgUnits, int Grades, int Products);

public sealed record HierarchyLevelSummary(string Name, int ItemCount, IReadOnlyList<HierarchyItem> SampleItems);
