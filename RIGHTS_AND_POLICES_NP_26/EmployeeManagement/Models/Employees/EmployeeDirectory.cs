namespace Employee_Management.Models.Employees
{
    /// <summary>One row of the employee directory. Deliberately excludes passport, ID, VISA and other sensitive data.</summary>
    public sealed record EmployeeSummary(
        long EmployeeId, string CorporateId, string? CorporateName, string? Title, string FirstName, string LastName,
        string Email, string EmployeeCode, string? BookType, DateTime CreatedAtUtc,
        string? StatusCode = null, string? LoginCode = null, IReadOnlyDictionary<string, string>? Levels = null)
    {
        /// <summary>ACTIVE, INACTIVE or BLOCKED, from EMP_STATUS and EMP_LOGIN_STATUS (L = locked). Null when the database does not return them yet.</summary>
        public string? Status => StatusCode == null ? null : LoginCode == "L" ? "BLOCKED" : StatusCode is "A" or "O" ? "ACTIVE" : "INACTIVE";
        public string StatusLabel => Status switch { "BLOCKED" => "Blocked", "INACTIVE" => "Inactive", "ACTIVE" => StatusCode == "O" ? "On leave" : "Active", _ => "" };
        public string FullName => string.Join(' ', new[] { Title, FirstName, LastName }.Where(s => !string.IsNullOrWhiteSpace(s)));
        public string Initials => $"{FirstName.FirstOrDefault()}{LastName.FirstOrDefault()}".ToUpperInvariant();
        /// <summary>This employee's value for a hierarchy level (level master id), or null.</summary>
        public string? Level(string masterId) => Levels != null && Levels.TryGetValue(masterId, out var v) ? v : null;

        /// <summary>"&lt;masterId&gt;\u001F&lt;value&gt;" pairs joined by \u001E, as P_EMP_V1_SEARCH / P_EMP_V1_EXPORT return them.</summary>
        public static IReadOnlyDictionary<string, string>? ParseLevels(string? packed)
        {
            if (string.IsNullOrEmpty(packed)) return null;
            var d = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var part in packed.Split('\u001E'))
            {
                var sep = part.IndexOf('\u001F');
                if (sep > 0) d.TryAdd(part[..sep], part[(sep + 1)..]);
            }
            return d;
        }
    }

    /// <summary>Validated directory query. Built only through <see cref="Create"/>, so every value is bounded.</summary>
    /// <param name="BookType">EB self booking, TD travel desk, TC travel co-ordinator; null = all.</param>
    /// <param name="Status">ACTIVE, INACTIVE or BLOCKED; null = all.</param>
    /// <param name="Hierarchy">Also fetch each employee's hierarchy values (one column per level, on screen and in Excel).</param>
    public sealed record EmployeeSearch(string? Term, string? CorporateId, int Page, int PageSize,
        string? BookType = null, string? Status = null, bool Hierarchy = false)
    {
        public const int DefaultPageSize = 25;
        public const int MaxTermLength = 100;
        public const int MaxPage = 10_000;
        public int Offset => (Page - 1) * PageSize;
        public bool HasFilters => Term != null || BookType != null || Status != null;

        public static readonly IReadOnlyList<(string Value, string Label)> BookTypes =
            [("EB", "Self booking"), ("TD", "Travel desk"), ("TC", "Travel co-ordinator")];
        public static readonly IReadOnlyList<(string Value, string Label)> Statuses =
            [("ACTIVE", "Active"), ("INACTIVE", "Inactive"), ("BLOCKED", "Blocked")];
        public static string BookLabel(string? b) => BookTypes.FirstOrDefault(x => x.Value == b).Label ?? b ?? "";

        /// <summary>The term is a complete email address, which finds its employee without choosing a corporate.</summary>
        public bool IsFullEmail => Term != null && System.Text.RegularExpressions.Regex.IsMatch(Term, @"^[^@\s]+@[^@\s]+\.[^@\s.]{2,}$");

        public static EmployeeSearch Create(string? term, string? corporateId, int page,
            string? bookType = null, string? status = null, bool hierarchy = false)
        {
            term = string.IsNullOrWhiteSpace(term) ? null : string.Join(' ', term.Split(' ', StringSplitOptions.RemoveEmptyEntries));
            if (term?.Length > MaxTermLength) term = term[..MaxTermLength];
            corporateId = string.IsNullOrWhiteSpace(corporateId) || corporateId.Length > 20 ? null : corporateId.Trim();
            bookType = BookTypes.Any(x => x.Value == bookType) ? bookType : null;
            status = Statuses.Any(x => x.Value == status) ? status : null;
            return new EmployeeSearch(term, corporateId, Math.Clamp(page, 1, MaxPage), DefaultPageSize, bookType, status, hierarchy);
        }

        /// <summary>Route values of the filters (page only when above 1), for links, the pager, the status form and the Excel export.</summary>
        public Dictionary<string, string> Route(int? page = null)
        {
            var r = new Dictionary<string, string>();
            if (Term != null) r["q"] = Term;
            if (CorporateId != null) r["corp"] = CorporateId;
            if (BookType != null) r["book"] = BookType;
            if (Status != null) r["status"] = Status;
            if (Hierarchy) r["hier"] = "true";
            if (page is > 1) r["page"] = page.Value.ToString();
            return r;
        }
    }

    /// <summary>
    /// Total = rows matching every filter. Active / Inactive / Blocked = the split before the status filter (null when the
    /// database does not return it yet). HierarchyColumns (with hierarchy only): one column per level (master id, name), in level order.
    /// </summary>
    public sealed record EmployeePage(IReadOnlyList<EmployeeSummary> Items, int Total, EmployeeSearch Query,
        int? Active = null, int? Inactive = null, int? Blocked = null, IReadOnlyList<(string Id, string Name)>? HierarchyColumns = null)
    {
        public IReadOnlyList<(string Id, string Name)> Levels => HierarchyColumns ?? [];
        public bool HasCounts => Active.HasValue;
        public int PageCount => Math.Max(1, (int)Math.Ceiling(Total / (double)Query.PageSize));
        public int From => Total == 0 ? 0 : Query.Offset + 1;
        public int To => Query.Offset + Items.Count;
        public bool HasPrevious => Query.Page > 1;
        public bool HasNext => Query.Page < PageCount;
    }

    /// <summary>A saved server draft. The label is read from the encrypted payload by the app; the database never sees it.</summary>
    public sealed record DraftSummary(Guid DraftId, string? CorporateName, string Label, DateTime UpdatedAtUtc);

    public sealed record CorporateOption(string Id, string Name);

    /// <summary>One exported employee, every value already as display text. Hierarchy: level master id → value name.</summary>
    public sealed record EmployeeExportRow(string?[] Values, IReadOnlyDictionary<string, string>? Hierarchy);

    /// <summary>
    /// Receives an export as it is read, so 7+ lakh rows never sit in memory: first the hierarchy columns
    /// (level master id, name; empty without hierarchy), then each row. Row returns false to stop reading.
    /// </summary>
    public interface IEmployeeExportSink
    {
        void Begin(IReadOnlyList<(string Id, string Name)> hierarchyColumns);
        bool Row(EmployeeExportRow row);
    }

    public sealed class DirectoryViewModel
    {
        public required EmployeePage Results { get; init; }
        public IReadOnlyList<CorporateOption> Corporates { get; init; } = [];
        public IReadOnlyList<DraftSummary> Drafts { get; init; } = [];
        public bool CorporateLocked { get; init; }
    }
}
