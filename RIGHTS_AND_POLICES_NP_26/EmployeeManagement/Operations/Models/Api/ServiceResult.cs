#nullable enable
namespace Employee_Management.Operations.Models.Api;

/// <summary>Result-based service response used between services and controllers.</summary>
public sealed record ServiceResult<T>(bool Success, T? Value, string? ErrorCode, string? ErrorMessage)
{
    public static ServiceResult<T> Ok(T value) => new(true, value, null, null);
    public static ServiceResult<T> Fail(string code, string message) => new(false, default, code, message);
}

public static class ServiceErrors
{
    public const string NotFound = "NOT_FOUND";
    public const string Forbidden = "FORBIDDEN";
    public const string Validation = "VALIDATION";
    public const string Conflict = "CONFLICT";
    public const string Unavailable = "SERVICE_UNAVAILABLE";
    public const string NotVerified = "CONTRACT_NOT_VERIFIED";
    public const string Timeout = "TIMEOUT";
}

/// <summary>Standard JSON envelope returned by every AJAX endpoint.</summary>
public sealed record ApiEnvelope(bool Success, object? Data, ApiErrorBody? Error)
{
    public static ApiEnvelope Ok(object? data) => new(true, data, null);
    public static ApiEnvelope Fail(string code, string message, string? correlationId = null, object? details = null) =>
        new(false, null, new ApiErrorBody(code, message, correlationId, details));
}

public sealed record ApiErrorBody(string Code, string Message, string? CorrelationId, object? Details);

/// <summary>Thrown by adapters whose backend contract has not been verified yet.</summary>
public sealed class ContractNotVerifiedException(string message) : Exception(message);

/// <summary>Thrown when the backend outcome of a database-changing request cannot be determined.</summary>
public sealed class UncertainOutcomeException(string message, Exception? inner = null) : Exception(message, inner);
