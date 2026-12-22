using System.Text.Json;

namespace Employee_Management.Infrastructure
{
    /// <summary>
    /// Server-side copy of the country list the page uses (wwwroot/employee-profile/countries.json),
    /// for showing names on re-render. Loaded once at startup.
    /// </summary>
    public sealed class Countries
    {
        readonly Dictionary<string, string> _map = new(StringComparer.OrdinalIgnoreCase);

        public Countries(IWebHostEnvironment env)
        {
            var path = Path.Combine(env.WebRootPath, "employee-profile", "countries.json");
            if (!File.Exists(path)) return;
            var rows = JsonSerializer.Deserialize<List<List<string>>>(File.ReadAllText(path)) ?? new();
            foreach (var r in rows) if (r.Count >= 2) _map[r[0]] = r[1];
        }

        public bool IsValid(string? iso2) => !string.IsNullOrEmpty(iso2) && _map.ContainsKey(iso2);
        public string? Name(string? iso2) => !string.IsNullOrEmpty(iso2) && _map.TryGetValue(iso2, out var n) ? n : null;
    }
}
