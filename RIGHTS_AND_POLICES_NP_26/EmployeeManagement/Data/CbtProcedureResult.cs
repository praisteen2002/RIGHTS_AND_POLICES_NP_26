#nullable disable
using System.Globalization;
using System.Text.Json;
using Rights_And_Polices.Models;

namespace Employee_Management.Data
{
    /// <summary>
    /// What a P_EMP_V1_* / P_FETCH_EMP_* procedure returned through the CBT service (api/user/employee-profile/manage):
    /// its result sets (rows read by ordinal or by column name, like a SqlDataReader) and its OUTPUT values.
    /// </summary>
    public sealed class CbtProcedureResult
    {
        public IReadOnlyList<IReadOnlyList<CbtRow>> Sets { get; }
        readonly Dictionary<string, JsonElement> _outputs = new(StringComparer.OrdinalIgnoreCase);

        CbtProcedureResult(JsonElement root)
        {
            var sets = new List<IReadOnlyList<CbtRow>>();
            if (TryProp(root, "sets", out var arr) && arr.ValueKind == JsonValueKind.Array)
                foreach (var set in arr.EnumerateArray())
                {
                    var columns = TryProp(set, "columns", out var c) && c.ValueKind == JsonValueKind.Array ? c.EnumerateArray().Select(x => x.GetString()).ToList() : [];
                    var index = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                    for (var i = 0; i < columns.Count; i++) index.TryAdd(columns[i], i);
                    var rows = TryProp(set, "rows", out var r) && r.ValueKind == JsonValueKind.Array
                        ? r.EnumerateArray().Select(x => new CbtRow(x.EnumerateArray().ToList(), index)).ToList() : [];
                    sets.Add(rows);
                }
            Sets = sets;
            if (TryProp(root, "outputs", out var o) && o.ValueKind == JsonValueKind.Object)
                foreach (var p in o.EnumerateObject()) _outputs[p.Name] = p.Value;
        }

        /// <summary>Runs one request against the CBT service (the signed-in user's token; tenant and user are the token's own).</summary>
        public static Task<CbtProcedureResult> RunAsync(string flag, object data = null, object filter = null, string id = null, string version = null)
        {
            // CbtService is synchronous; run it off the request thread. The HttpContext (for the token) flows with the task.
            return Task.Run(() => new CbtProcedureResult(CbtService.EmployeeProfile(flag, data, filter, id, version)));
        }

        /// <summary>The same for Employee Role Access (api/user/employee-roles/manage, the P_EMP_ROLE_* procedures).</summary>
        public static Task<CbtProcedureResult> RolesAsync(string flag, object data = null, object filter = null, string id = null, string version = null)
        {
            return Task.Run(() => new CbtProcedureResult(CbtService.EmployeeRoles(flag, data, filter, id, version)));
        }

        public static Task<CbtProcedureResult> FetchAsync(string kind, object filter, string id = null)
        {
            var f = JsonSerializer.SerializeToElement(filter);
            var merged = new Dictionary<string, object> { ["kind"] = kind };
            foreach (var p in f.EnumerateObject()) merged[p.Name] = p.Value;
            return RunAsync("FETCH", filter: merged, id: id);
        }

        /// <summary>The rows of result set <paramref name="i"/> (empty when the procedure returned fewer sets).</summary>
        public IReadOnlyList<CbtRow> Set(int i) => i < Sets.Count ? Sets[i] : [];

        public int? OutputInt(string name) => _outputs.TryGetValue(name, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetInt32() : null;
        public long? OutputLong(string name) => _outputs.TryGetValue(name, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetInt64() : null;
        public string OutputStr(string name) => _outputs.TryGetValue(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

        static bool TryProp(JsonElement e, string name, out JsonElement value)
        {
            value = default;
            if (e.ValueKind != JsonValueKind.Object) return false;
            foreach (var p in e.EnumerateObject())
                if (string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase)) { value = p.Value; return true; }
            return false;
        }
    }

    /// <summary>One row of a procedure result, read like a SqlDataReader (null for DBNull).</summary>
    public sealed class CbtRow(IReadOnlyList<JsonElement> values, IReadOnlyDictionary<string, int> index)
    {
        JsonElement V(int i) => i >= 0 && i < values.Count ? values[i] : default;
        JsonElement V(string n) => index.TryGetValue(n, out var i) ? V(i) : default;
        static bool Null(JsonElement e) => e.ValueKind is JsonValueKind.Null or JsonValueKind.Undefined;

        static string S(JsonElement e) => Null(e) ? null : e.ValueKind == JsonValueKind.String ? e.GetString() : e.GetRawText();
        static long? L(JsonElement e) => Null(e) ? null : e.ValueKind == JsonValueKind.Number ? e.GetInt64() : long.Parse(e.GetString()!, CultureInfo.InvariantCulture);
        static int? I(JsonElement e) => Null(e) ? null : e.ValueKind == JsonValueKind.Number ? e.GetInt32() : int.Parse(e.GetString()!, CultureInfo.InvariantCulture);
        static bool B(JsonElement e) => e.ValueKind == JsonValueKind.True || (e.ValueKind == JsonValueKind.Number && e.GetInt32() != 0);
        static DateTime? D(JsonElement e) => Null(e) ? null : DateTime.Parse(e.GetString()!, CultureInfo.InvariantCulture, DateTimeStyles.None);

        public bool IsNull(int i) => Null(V(i));
        public string Str(int i) => S(V(i));
        public string Str(string column) => S(V(column));
        public long Long(int i) => L(V(i)) ?? 0;
        public int Int(int i) => I(V(i)) ?? 0;
        public int? IntOrNull(string column) => I(V(column));
        public long Long(string column) => L(V(column)) ?? 0;
        public bool Bool(int i) => B(V(i));
        public bool Bool(string column) => B(V(column));
        public DateTime? Date(int i) => D(V(i));
        public DateTime? Date(string column) => D(V(column));
    }
}
