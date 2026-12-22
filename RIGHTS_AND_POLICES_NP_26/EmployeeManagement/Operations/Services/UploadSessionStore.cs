#nullable enable
using System.Collections.Concurrent;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Services.Interfaces;

namespace Employee_Management.Operations.Services;

/// <summary>In-memory upload sessions (local / single-instance). Sessions are owner-scoped and expire when idle.</summary>
public sealed class UploadSessionStore : IUploadSessionStore
{
    private readonly ConcurrentDictionary<Guid, UploadSession> _sessions = new();

    public void Add(UploadSession session) => _sessions[session.Id] = session;

    public UploadSession? Get(Guid uploadId, string userId)
    {
        if (!_sessions.TryGetValue(uploadId, out var s) || !string.Equals(s.UserId, userId, StringComparison.Ordinal)) return null;
        s.LastAccessedAt = DateTimeOffset.UtcNow;
        return s;
    }

    public void Remove(Guid uploadId) => _sessions.TryRemove(uploadId, out _);

    public IReadOnlyList<UploadSession> ForUser(string userId) =>
        _sessions.Values.Where(s => s.UserId == userId).OrderBy(s => s.CreatedAt).ToList();

    public int RemoveExpired(TimeSpan idle)
    {
        var cutoff = DateTimeOffset.UtcNow - idle;
        var removed = 0;
        foreach (var s in _sessions.Values)
            if (s.State != UploadState.Uploading && s.LastAccessedAt < cutoff && _sessions.TryRemove(s.Id, out _)) removed++;
        return removed;
    }
}
