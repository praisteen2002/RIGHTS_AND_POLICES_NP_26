namespace Employee_Management.Infrastructure
{
    /// <summary>
    /// Removes temporary uploads that were never attached to a saved profile (older than 24 h).
    /// Runs at startup and then hourly, so abandoned passport/VISA scans do not pile up between restarts.
    /// </summary>
    public sealed class TempUploadCleanup(DocumentStore docs, ILogger<TempUploadCleanup> log) : BackgroundService
    {
        protected override async Task ExecuteAsync(CancellationToken stop)
        {
            using var timer = new PeriodicTimer(TimeSpan.FromHours(1));
            try
            {
                do
                {
                    try { docs.PurgeExpired(); }
                    catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { log.LogWarning(ex, "Temp upload cleanup skipped this round"); }
                }
                while (await timer.WaitForNextTickAsync(stop).ConfigureAwait(false));
            }
            // The app is shutting down: end the loop quietly.
            catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
        }
    }
}
