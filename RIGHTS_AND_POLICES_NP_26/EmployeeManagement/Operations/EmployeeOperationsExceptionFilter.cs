#nullable enable
using System.Diagnostics;
using Employee_Management.Operations.Models.Api;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Rights_And_Polices.Models;

namespace Employee_Management.Operations;

/// <summary>
/// The source app's central exception handling for the AJAX endpoints of /EmployeeOperations: unhandled exceptions answer the same
/// envelope the scripts read ({success:false, error:{code, message, correlationId}}); no stack trace is returned. Page requests
/// (no X-Requested-With) are left to the module's error pages.
/// </summary>
public sealed class EmployeeOperationsExceptionFilter(ILogger<EmployeeOperationsExceptionFilter> log) : IExceptionFilter
{
    public void OnException(ExceptionContext context)
    {
        var http = context.HttpContext;
        if (http.Request.Headers.XRequestedWith != "XMLHttpRequest" && !http.Request.Headers.Accept.ToString().Contains("application/json", StringComparison.OrdinalIgnoreCase))
            return;
        var id = Activity.Current?.Id ?? http.TraceIdentifier;
        var (status, code, message) = context.Exception switch
        {
            OperationCanceledException => (499, "CANCELLED", "The request was cancelled."),
            BadHttpRequestException b => (b.StatusCode, "BAD_REQUEST", "The request could not be processed. Check the file size and try again."),
            ServiceException s when s.Status is 401 => (401, "SESSION_EXPIRED", s.Message),
            ServiceException s when s.Status is 403 => (403, ServiceErrors.Forbidden, s.Message),
            ServiceException s => (503, ServiceErrors.Unavailable, s.Message),
            _ => (500, "SERVER_ERROR", "Something went wrong on our side. Please try again.")
        };
        if (status == 500) log.LogError(context.Exception, "Unhandled exception {CorrelationId} {Path}", id, http.Request.Path);
        context.Result = new ObjectResult(ApiEnvelope.Fail(code, message, id)) { StatusCode = status };
        context.ExceptionHandled = true;
    }
}
