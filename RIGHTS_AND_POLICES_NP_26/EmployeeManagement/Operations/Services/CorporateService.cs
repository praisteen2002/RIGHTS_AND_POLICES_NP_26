#nullable enable
using Employee_Management.Operations.Models.Api;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Services.Interfaces;
using Microsoft.Extensions.Caching.Memory;
using Rights_And_Polices.Models;

namespace Employee_Management.Operations.Services;

/// <summary>
/// Group / Corporate loading and server-side corporate authorization, read through the CBT service (employee-operations FETCH), which
/// replaces the source app's master data service (api/master/*). Only the source's master-data path is kept: there is no mock or legacy
/// corporate API any more. A corporate is authorized when the CORPORATE fetch returns it (CBT checks F_USER_VISIBLE_CLIENTS and the
/// tenant of the token); identifiers posted by the browser are only ever used to look a corporate up through that check.
/// </summary>
public sealed class CorporateService(
    CbtEmployeeOperationsClient api,
    IUserContextService userContext,
    IMemoryCache cache,
    ILogger<CorporateService> logger) : ICorporateService
{
    private static readonly TimeSpan CorporateCacheDuration = TimeSpan.FromMinutes(10);
    private static readonly TimeSpan ReferenceCacheDuration = TimeSpan.FromMinutes(5);

    public async Task<ServiceResult<IReadOnlyList<GroupOption>>> GetGroupsAsync(CancellationToken ct) =>
        await MasterAsync("groups", async (_, c) => (IReadOnlyList<GroupOption>)(await api.FetchGroupsAsync(c))
            .Select(g => new GroupOption(g.GroupId, g.GroupName, g.ClientCount, false)).ToList(), ct);

    public async Task<ServiceResult<IReadOnlyList<CorporateOption>>> GetCorporatesAsync(string groupId, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(groupId)) return ServiceResult<IReadOnlyList<CorporateOption>>.Ok([]);
        var clients = await MasterAsync($"clients:{groupId.Trim()}",
            async (_, c) => (IReadOnlyList<CorporateRecord>)(await api.FetchCorporatesAsync(groupId.Trim(), c)).Select(ToRecord).ToList(), ct);
        return clients.Success
            ? ServiceResult<IReadOnlyList<CorporateOption>>.Ok(clients.Value!.Select(ToOption).ToList())
            : ServiceResult<IReadOnlyList<CorporateOption>>.Fail(clients.ErrorCode!, clients.ErrorMessage!);
    }

    public async Task<ServiceResult<IReadOnlyList<CorporateOption>>> SearchCorporatesAsync(string search, CancellationToken ct)
    {
        var text = (search ?? "").Trim();
        if (text.Length < 2) return ServiceResult<IReadOnlyList<CorporateOption>>.Ok([]);
        if (text.Length > 100) text = text[..100];
        var clients = await MasterAsync($"search:{text.ToLowerInvariant()}",
            async (_, c) => (IReadOnlyList<CorporateRecord>)(await api.SearchCorporatesAsync(text, c)).Select(ToRecord).ToList(), ct, cacheResult: false);
        return clients.Success
            ? ServiceResult<IReadOnlyList<CorporateOption>>.Ok(clients.Value!.Select(ToOption).ToList())
            : ServiceResult<IReadOnlyList<CorporateOption>>.Fail(clients.ErrorCode!, clients.ErrorMessage!);
    }

    public async Task<ServiceResult<CorporateRecord>> GetAuthorizedCorporateAsync(string clientCode, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(clientCode))
            return ServiceResult<CorporateRecord>.Fail(ServiceErrors.Validation, "Please select a corporate.");

        // Looked up for the user's own tenant: a client of another tenant (or not visible to the user) is not found.
        var found = await MasterAsync($"client:{clientCode.Trim()}",
            async (_, c) => await api.FetchCorporateAsync(clientCode.Trim(), c) is { } dto ? ToRecord(dto) : null, ct);
        if (!found.Success) return ServiceResult<CorporateRecord>.Fail(found.ErrorCode!, found.ErrorMessage!);
        if (found.Value is null)
        {
            logger.LogWarning("Corporate access denied for requested client code");
            return ServiceResult<CorporateRecord>.Fail(ServiceErrors.Forbidden, "You are not authorized for the selected corporate.");
        }
        return ServiceResult<CorporateRecord>.Ok(found.Value);
    }

    public async Task<ServiceResult<CorporateDetails>> GetCorporateDetailsAsync(string clientCode, CancellationToken ct)
    {
        var corp = await GetAuthorizedCorporateAsync(clientCode, ct);
        if (!corp.Success) return ServiceResult<CorporateDetails>.Fail(corp.ErrorCode!, corp.ErrorMessage!);

        // A corporate (re)selection always loads its current reference data; the upload then reuses it from the cache.
        if (userContext.Current is { } user) cache.Remove($"ref:{user.AuthorizationScope}:{corp.Value!.ClientCode}");
        var reference = await GetReferenceDataAsync(corp.Value!, ct);
        var details = new CorporateDetails(
            ToOption(corp.Value!),
            reference.IsAvailable,
            reference.Message,
            reference.HierarchyLevels.Select(l => new HierarchyLevelSummary(l.Name, l.Items.Count, l.Items.Take(5).ToList())).ToList(),
            reference.ExistingEmployeeEmails.Count,
            reference.AllowedEmailDomains.OrderBy(d => d).ToList(),
            reference.Rights,
            corp.Value!.IsMock || reference.IsMock,
            reference.IsAvailable ? new MasterCodeCounts(reference.OrgUnits.Count, reference.Grades.Count, reference.Products.Count) : null);
        return ServiceResult<CorporateDetails>.Ok(details);
    }

    public async Task<CorporateReferenceData> GetReferenceDataAsync(CorporateRecord corporate, CancellationToken ct)
    {
        var user = userContext.Current;
        if (user is null) return CorporateReferenceData.Unavailable(corporate.ClientCode, "Your session has expired.");

        var key = $"ref:{user.AuthorizationScope}:{corporate.ClientCode}";
        if (cache.TryGetValue(key, out CorporateReferenceData? cached) && cached is not null) return cached;

        CorporateReferenceData data;
        try
        {
            data = await FetchReferenceDataAsync(corporate, ct);
        }
        catch (ServiceException ex)
        {
            logger.LogWarning("Reference data request failed: HTTP {Status}", ex.Status);
            return CorporateReferenceData.Unavailable(corporate.ClientCode, ex.Message == CbtEmployeeOperationsClient.RouteMissingMessage
                ? ex.Message : "Reference information could not be loaded. Please try again.");
        }
        catch (Exception ex) when (ex is System.Text.Json.JsonException or InvalidDataException)
        {
            logger.LogWarning(ex, "Reference data request failed");
            return CorporateReferenceData.Unavailable(corporate.ClientCode, "Reference information could not be loaded. Please try again.");
        }

        cache.Set(key, data, ReferenceCacheDuration);
        return data;
    }

    /// <summary>
    /// The client's active org unit / grade codes, the tenant's active products and the corporate's hierarchies (CODES), for the sample
    /// workbook and the preview checks. Duplicates are still checked by the database procedure when the records are saved.
    /// </summary>
    private async Task<CorporateReferenceData> FetchReferenceDataAsync(CorporateRecord corporate, CancellationToken ct)
    {
        var codes = await api.FetchCodesAsync(corporate.ClientCode, ct);
        if (codes is null) return CorporateReferenceData.Unavailable(corporate.ClientCode, "The corporate's org units and grades could not be found.");
        static List<HierarchyItem> Items(IEnumerable<CbtEmployeeOperationsClient.CodeDto>? list) => [.. (list ?? []).Select(c => new HierarchyItem(c.Name, c.Code))];
        var orgUnits = Items(codes.OrgUnits);
        var grades = Items(codes.Grades);
        var products = Items(codes.Products);
        return new CorporateReferenceData
        {
            ClientCode = corporate.ClientCode,
            IsAvailable = true,
            Message = orgUnits.Count == 0 || grades.Count == 0 || products.Count == 0
                ? $"{corporate.ClientName} has no active {string.Join(" / ", new[] { orgUnits.Count == 0 ? "org units" : null, grades.Count == 0 ? "grades" : null, products.Count == 0 ? "products" : null }.Where(x => x is not null))} in the master data: new employees cannot be saved until they are set up."
                : "Org unit, grade and product codes are checked in the preview; duplicates are checked when the records are saved.",
            OrgUnits = orgUnits,
            Grades = grades,
            Products = products,
            SampleApprovers = Items(codes.Approvers),
            // Every hierarchy of the corporate in display order (level 1 included), each once.
            HierarchyLevels = [.. (codes.Levels ?? []).OrderBy(l => l.DisplayOrder).Select(l => new HierarchyLevel(l.LevelName, Items(l.Values), l.LevelMasterId))]
        };
    }

    public async Task<ServiceResult<IReadOnlyDictionary<string, CorporateEmployee>>> GetEmployeesAsync(CorporateRecord corporate, CancellationToken ct)
    {
        var user = userContext.Current;
        if (user is null) return ServiceResult<IReadOnlyDictionary<string, CorporateEmployee>>.Fail(ServiceErrors.Forbidden, "Your session has expired. Please sign in again.");
        try
        {
            // Not cached: every upload checks the employees as they are now.
            var list = await api.FetchEmployeesAsync(corporate.ClientCode, ct);
            IReadOnlyDictionary<string, CorporateEmployee> map = list
                .Where(e => !string.IsNullOrWhiteSpace(e.Email))
                .Select(e => new CorporateEmployee(e.Email, e.EmployeeCode, e.Status ?? "", e.LoginStatus))
                .GroupBy(e => e.Email, StringComparer.OrdinalIgnoreCase)
                .ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
            return ServiceResult<IReadOnlyDictionary<string, CorporateEmployee>>.Ok(map);
        }
        catch (ServiceException ex)
        {
            if (ex.Status is not (401 or 403 or 504)) logger.LogError("Employee list loading failed: HTTP {Status}", ex.Status);
            return ServiceResult<IReadOnlyDictionary<string, CorporateEmployee>>.Fail(ErrorCode(ex),
                Message(ex, "The corporate's employees could not be loaded right now. Please try again shortly."));
        }
        catch (System.Text.Json.JsonException ex)
        {
            logger.LogError(ex, "Employee list loading failed");
            return ServiceResult<IReadOnlyDictionary<string, CorporateEmployee>>.Fail(ServiceErrors.Unavailable, "The corporate's employees could not be loaded right now. Please try again shortly.");
        }
    }

    public async Task<IReadOnlyList<HierarchyItem>> GetEmployeeStatusesAsync(CancellationToken ct)
    {
        if (userContext.Current is null) return [];
        try { return (await api.FetchStatusesAsync(ct)).Select(c => new HierarchyItem(c.Name, c.Code)).ToList(); }
        catch (Exception ex) when (ex is ServiceException or System.Text.Json.JsonException)
        {
            logger.LogWarning("Employee status codes could not be loaded ({Error})", ex.GetType().Name);
            return []; // the preview then says the status is checked on save
        }
    }

    // ---- helpers ----

    public static CorporateOption ToOption(CorporateRecord c) => new(
        c.ClientCode, c.ClientName, c.DisplayName, c.GroupId, c.GroupName, c.BranchId, c.BranchName,
        c.BranchCityCode, c.InternalCode, c.CustomerId, c.CorporateType, c.IsMock, c.TenantId);

    private static CorporateRecord ToRecord(CbtEmployeeOperationsClient.ClientDto c) => new()
    {
        ClientCode = c.ClientId,
        ClientName = c.ClientName,
        DisplayName = c.ClientName,
        TenantId = c.TenantId,
        GroupId = c.GroupId ?? "",
        GroupName = c.GroupName ?? "",
        BranchId = c.BranchId,
        CorporateType = c.ClientType
    };

    private static string ErrorCode(ServiceException ex) => ex.Status switch
    {
        401 or 403 => ServiceErrors.Forbidden,
        400 => ServiceErrors.Validation,
        404 => ServiceErrors.NotFound,
        409 => ServiceErrors.Conflict,
        504 => ServiceErrors.Timeout,
        _ => ServiceErrors.Unavailable
    };

    /// <summary>The service's own message for refusals and for a CBT build without the endpoint; the source's generic text for other failures.</summary>
    private static string Message(ServiceException ex, string generic) => ex.Status switch
    {
        504 => "The CBT service did not respond in time. Please try again.",
        >= 500 when ex.Message != CbtEmployeeOperationsClient.RouteMissingMessage && !ex.Message.StartsWith("The CBT service address", StringComparison.Ordinal) => generic,
        _ => ex.Message
    };

    /// <summary>CBT call for the signed-in user, cached per user scope (a few calls per session, not per click).</summary>
    private async Task<ServiceResult<T>> MasterAsync<T>(string what, Func<UserContext, CancellationToken, Task<T>> load, CancellationToken ct, bool cacheResult = true)
    {
        var user = userContext.Current;
        if (user is null) return ServiceResult<T>.Fail(ServiceErrors.Forbidden, "Your session has expired. Please sign in again.");
        var key = $"master:{user.AuthorizationScope}:{what}";
        if (cacheResult && cache.TryGetValue(key, out T? cached) && cached is not null) return ServiceResult<T>.Ok(cached);
        try
        {
            var value = await load(user, ct);
            if (cacheResult && value is not null) cache.Set(key, value, CorporateCacheDuration);
            return ServiceResult<T>.Ok(value!);
        }
        catch (ServiceException ex)
        {
            if (ex.Status >= 500) logger.LogError("CBT loading failed ({What}): HTTP {Status}", what, ex.Status);
            return ServiceResult<T>.Fail(ErrorCode(ex), Message(ex, "Groups and corporates could not be loaded right now. Please try again shortly."));
        }
        catch (System.Text.Json.JsonException ex)
        {
            logger.LogError(ex, "CBT loading failed ({What})", what);
            return ServiceResult<T>.Fail(ServiceErrors.Unavailable, "Groups and corporates could not be loaded right now. Please try again shortly.");
        }
    }
}
