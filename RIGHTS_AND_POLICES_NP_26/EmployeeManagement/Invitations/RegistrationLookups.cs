#nullable enable
using System.Text.Json;

namespace Employee_Management.Invitations;

/// <summary>
/// The static lists the Employee Creation page uses (wwwroot/employee-profile/countries.json: [[iso2, name, dial], …] and states.json:
/// {iso2: [state, …]}), read once so the public registration page can render its selects on the server. Used when CBT "options" does not
/// send countries.
/// </summary>
public sealed class RegistrationLookups
{
    private readonly Lazy<IReadOnlyList<RegistrationCode>> _countries;
    private readonly Lazy<IReadOnlyDictionary<string, string[]>> _states;

    public RegistrationLookups(IWebHostEnvironment env, ILogger<RegistrationLookups> logger)
    {
        var dir = Path.Combine(env.WebRootPath ?? Path.Combine(env.ContentRootPath, "wwwroot"), "employee-profile");
        _countries = new Lazy<IReadOnlyList<RegistrationCode>>(() =>
        {
            try
            {
                var rows = JsonSerializer.Deserialize<List<List<string>>>(File.ReadAllText(Path.Combine(dir, "countries.json"))) ?? [];
                return [.. rows.Where(r => r.Count >= 2 && !string.IsNullOrWhiteSpace(r[0]))
                    .Select(r => new RegistrationCode(r[0], r[1], r.Count > 2 && !string.IsNullOrWhiteSpace(r[2]) ? r[2] : null))];
            }
            catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException)
            {
                logger.LogWarning("countries.json could not be read: {Error}", ex.Message);
                return [new RegistrationCode("IN", "India", "91")];
            }
        });
        _states = new Lazy<IReadOnlyDictionary<string, string[]>>(() =>
        {
            try
            {
                return JsonSerializer.Deserialize<Dictionary<string, string[]>>(File.ReadAllText(Path.Combine(dir, "states.json"))) ?? [];
            }
            catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException)
            {
                logger.LogWarning("states.json could not be read: {Error}", ex.Message);
                return new Dictionary<string, string[]>();
            }
        });
    }

    public IReadOnlyList<RegistrationCode> Countries => _countries.Value;
    public IReadOnlyDictionary<string, string[]> States => _states.Value;
}
