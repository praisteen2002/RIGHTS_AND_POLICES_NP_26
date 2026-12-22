using Microsoft.AspNetCore.Diagnostics;

namespace Employee_Management.Infrastructure
{
    /// <summary>
    /// Central handler for unhandled exceptions. The full exception goes to the log under a short reference;
    /// the user only ever sees the reference. AJAX callers get JSON in the same shape the page scripts already
    /// read ({ ok, message }); page requests fall through to the /Home/Error view.
    /// </summary>
    public sealed class EpExceptionHandler(ILogger<EpExceptionHandler> log) : IExceptionHandler
    {
        public const string ReferenceKey = "ep:error-ref";

        public async ValueTask<bool> TryHandleAsync(HttpContext ctx, Exception ex, CancellationToken ct)
        {
            if (ex is OperationCanceledException && ctx.RequestAborted.IsCancellationRequested) return true;   // client went away: nothing to report

            var reference = Guid.NewGuid().ToString("N")[..8].ToUpperInvariant();
            ctx.Items[ReferenceKey] = reference;
            log.LogError(ex, "Unhandled exception ref={Reference} {Method} {Path}", reference, ctx.Request.Method, ctx.Request.Path);   // path only: no query string, no body

            if (ctx.Request.Headers.XRequestedWith != "XMLHttpRequest" || ctx.Response.HasStarted) return false;
            ctx.Response.StatusCode = StatusCodes.Status500InternalServerError;
            await ctx.Response.WriteAsJsonAsync(new { ok = false, message = $"Something went wrong on our side (ref {reference}). Please try again." }, ct);
            return true;
        }
    }
}
