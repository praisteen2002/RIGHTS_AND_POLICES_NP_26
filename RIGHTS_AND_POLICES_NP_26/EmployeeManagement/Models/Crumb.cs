namespace Employee_Management.Models
{
    /// <summary>
    /// One breadcrumb step after "Employee Management" in the top bar. Set by a view as
    /// <c>ViewData["Crumbs"] = new[] { new Crumb("Employees", url), new Crumb("Edit profile") };</c>
    /// The last step is the current page and is never a link.
    /// </summary>
    public sealed record Crumb(string Label, string? Url = null);
}
