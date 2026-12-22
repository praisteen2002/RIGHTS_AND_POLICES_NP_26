namespace Employee_Management.Models.Employees
{
    /// <summary>One row of the employee directory. Deliberately excludes passport, ID, VISA and other sensitive data.</summary>
    public sealed record EmployeeSummary(
        long EmployeeId, string CorporateId, string? CorporateName, string? Title, string FirstName, string LastName,
        string Email, string EmployeeCode, string? BookType, DateTime CreatedAtUtc,
        string? StatusCode = null, string? LoginCode = null)
    {
        /// <summary>ACTIVE, INACTIVE or BLOCKED, from EMP_STATUS and EMP_LOGIN_STATUS (L = locked). Null when the database does not return them yet.</summary>
        public string? Status => StatusCode == null ? null : LoginCode == "L" ? "BLOCKED" : StatusCode is "A" or "O" ? "ACTIVE" : "INACTIVE";
        public string StatusLabel => Status switch { "BLOCKED" => "Blocked", "INACTIVE" => "Inactive", "ACTIVE" => StatusCode == "O" ? "On leave" : "Active", _ => "" };
        public string FullName => string.Join(' ', new[] { Title, FirstName, LastName }.Where(s => !string.IsNullOrWhiteSpace(s)));
        public string Initials => $"{FirstName.FirstOrDefault()}{LastName.FirstOrDefault()}".ToUpperInvariant();
    }

    /// <summary>Validated directory query. Built only through <see cref="Create"/>, so every value is bounded.</summary>
    public sealed record EmployeeSearch(string? Term, string? CorporateId, int Page, int PageSize)
    {
        public const int DefaultPageSize = 25;
        public const int MaxTermLength = 100;
        public const int MaxPage = 10_000;
        public int Offset => (Page - 1) * PageSize;

        /// <summary>The term is a complete email address, which finds its employee without choosing a corporate.</summary>
        public bool IsFullEmail => Term != null && System.Text.RegularExpressions.Regex.IsMatch(Term, @"^[^@\s]+@[^@\s]+\.[^@\s.]{2,}$");

        public static EmployeeSearch Create(string? term, string? corporateId, int page)
        {
            term = string.IsNullOrWhiteSpace(term) ? null : string.Join(' ', term.Split(' ', StringSplitOptions.RemoveEmptyEntries));
            if (term?.Length > MaxTermLength) term = term[..MaxTermLength];
            corporateId = string.IsNullOrWhiteSpace(corporateId) || corporateId.Length > 20 ? null : corporateId.Trim();
            return new EmployeeSearch(term, corporateId, Math.Clamp(page, 1, MaxPage), DefaultPageSize);
        }
    }

    public sealed record EmployeePage(IReadOnlyList<EmployeeSummary> Items, int Total, EmployeeSearch Query)
    {
        public int PageCount => Math.Max(1, (int)Math.Ceiling(Total / (double)Query.PageSize));
        public int From => Total == 0 ? 0 : Query.Offset + 1;
        public int To => Query.Offset + Items.Count;
        public bool HasPrevious => Query.Page > 1;
        public bool HasNext => Query.Page < PageCount;
    }

    /// <summary>A saved server draft. The label is read from the encrypted payload by the app; the database never sees it.</summary>
    public sealed record DraftSummary(Guid DraftId, string? CorporateName, string Label, DateTime UpdatedAtUtc);

    public sealed record CorporateOption(string Id, string Name);

    public sealed class DirectoryViewModel
    {
        public required EmployeePage Results { get; init; }
        public IReadOnlyList<CorporateOption> Corporates { get; init; } = [];
        public IReadOnlyList<DraftSummary> Drafts { get; init; } = [];
        public bool CorporateLocked { get; init; }
    }
}
