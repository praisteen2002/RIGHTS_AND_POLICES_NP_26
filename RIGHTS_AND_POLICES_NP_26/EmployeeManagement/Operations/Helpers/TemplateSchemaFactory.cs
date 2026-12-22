#nullable enable
using Employee_Management.Operations.Models.Upload;

namespace Employee_Management.Operations.Helpers;

/// <summary>
/// Builds the exact positional column layout of every legacy worksheet.
/// Header texts (including the double spaces in "Second  Approver"/"Third  Approver" and the repeated
/// Serial/Policies headers) are preserved exactly; field keys give every position a unique identity.
/// </summary>
public static class TemplateSchemaFactory
{
    public const string SheetEmployeeWithHierarchy = "Employee with Hierarchy";
    public const string SheetEmployee = "Employee";
    public const string SheetHierarchy = "Hierarchy";
    public const string SheetHierarchyMaster = "Hierarchy Master";
    public const string SheetProductwiseApprover = "ProductwiseApprover";
    public const string SheetProductwiseDescriptions = "ProductwiseApproverDescriptions";
    public const string SheetActiveInactive = "Active Inactive AllowLogin";
    public const string SheetHierarchywiseApprover = "Hierarchywiseapprover";
    public const string FallbackSheet = "Sheet1";
    public const string SheetAllCorporateCode = "AllCorporateCode";
    /// <summary>Compact transfer sheet of the first Transfer Employee release (A..T). Still read; the legacy Employee sheets are the default.</summary>
    public const string SheetTransferEmployee = "Transfer Employee";

    /// <summary>
    /// Every worksheet name of the legacy and current sample workbooks. Update / Transfer read the first worksheet when the expected one
    /// is missing (legacy Importexcel1 read Tables[0]), but never one of these: a supporting sheet is never read as employee data.
    /// </summary>
    public static readonly IReadOnlySet<string> KnownSheetNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "Employee with Hierarchy", "Employee", "Hierarchy", "Hierarchy Master", "ProductwiseApprover", "ProductwiseApproverDescriptions",
        "Active Inactive AllowLogin", "AllCorporateCode", "Hierarchywiseapprover", "Transfer Employee", "Reference Data",
        "Existing Hierarchies", "Hierarchy Name"
    };

    /// <summary>The eight sheets of the sample workbook, in the exact legacy order.</summary>
    public static readonly IReadOnlyList<string> WorkbookSheetOrder =
    [
        SheetEmployeeWithHierarchy,
        SheetEmployee,
        SheetHierarchy,
        SheetHierarchyMaster,
        SheetProductwiseApprover,
        SheetProductwiseDescriptions,
        SheetActiveInactive,
        SheetHierarchywiseApprover
    ];

    public const int EmployeeColumnCount = 34;
    public const int ProductwiseColumnCount = 62;
    public const int HierarchywiseColumnCount = 57;
    public const int ApproverGroupCount = 5;

    private static readonly string[] Ordinals = ["1st", "2nd", "3rd", "4th", "5th"];

    public static string SheetNameFor(UploadCategory category) => category switch
    {
        UploadCategory.EH => SheetEmployeeWithHierarchy,
        UploadCategory.E => SheetEmployee,
        UploadCategory.H => SheetHierarchy,
        UploadCategory.PW => SheetProductwiseApprover,
        UploadCategory.HWA => SheetHierarchywiseApprover,
        UploadCategory.HM => SheetHierarchyMaster,
        // Update / Transfer read the legacy sheets (legacy UT mode used the same workbook as the bulk upload).
        UploadCategory.UE or UploadCategory.TE => SheetEmployee,
        UploadCategory.UEH or UploadCategory.TEH => SheetEmployeeWithHierarchy,
        UploadCategory.UES => SheetActiveInactive,
        UploadCategory.TH => SheetHierarchy,
        _ => throw new ArgumentOutOfRangeException(nameof(category))
    };

    public static TemplateSchema Create(UploadCategory category, IReadOnlyList<string>? hierarchyLevels = null)
    {
        hierarchyLevels ??= [];
        var columns = category switch
        {
            UploadCategory.E => [.. EmployeeColumns(), .. EmployeeMasterColumns()],
            // EH = the Employee (E) sheet, then one column per hierarchy of the corporate (AL onwards).
            UploadCategory.EH => [.. EmployeeColumns(), .. EmployeeMasterColumns(), .. HierarchyColumns(EmployeeColumnCount + 3, hierarchyLevels)],
            UploadCategory.H => HierarchyOnlyColumns(hierarchyLevels),
            UploadCategory.PW => ProductwiseColumns(),
            UploadCategory.HWA => HierarchywiseColumns(),
            UploadCategory.HM => HierarchyMasterColumns(),
            // Update / Transfer: the legacy Employee layout A..AH, hierarchy from AI (directly after PAN Card), then the optional
            // extension columns (Org Unit Code, Grade Code[, Products]) so no legacy position moves. Transfer hierarchy = destination's.
            UploadCategory.UE or UploadCategory.TE => [.. OperationEmployeeColumns(category.IsTransfer()), .. ExtensionColumns(EmployeeColumnCount, category)],
            UploadCategory.UEH or UploadCategory.TEH => [.. OperationEmployeeColumns(category.IsTransfer()), .. HierarchyColumns(EmployeeColumnCount, hierarchyLevels),
                .. ExtensionColumns(EmployeeColumnCount + hierarchyLevels.Count, category)],
            UploadCategory.UES => StatusColumns(),
            // Transfer, Hierarchy Only: A From Corporate, B To Corporate, C Email ID, destination hierarchy from D (legacy Hierarchy sheet),
            // then the optional destination Org Unit Code / Grade Code.
            UploadCategory.TH => [.. TransferHierarchyColumns(), .. HierarchyColumns(TransferHierarchyColumnCount, hierarchyLevels),
                .. ExtensionColumns(TransferHierarchyColumnCount + hierarchyLevels.Count, category)],
            _ => throw new ArgumentOutOfRangeException(nameof(category))
        };
        var identifier = category switch { UploadCategory.HWA => "LevelCode", UploadCategory.HM => "Code", _ => "EmailId" };
        return new TemplateSchema(category, SheetNameFor(category), columns, identifier);
    }

    // ------------------------------------------------------------------ Update / Transfer (legacy UT mode)

    /// <summary>
    /// Update / Transfer schema for an uploaded file. A..AH are fixed by position (legacy). From AI each header is matched by name: a
    /// hierarchy of the corporate (UEH / TEH; transfer: the destination's), an extension column, or an unrecognised column that is
    /// ignored (warning). Legacy read the hierarchy columns by their header name too (L_DISPLAY_NAME), so their order and a
    /// missing hierarchy column do not matter. <paramref name="levels"/> null = the corporate's hierarchies are not known: every other
    /// header after PAN Card is taken as a hierarchy (reported to the user).
    /// </summary>
    public static TemplateSchema CreateForUpload(UploadCategory category, IReadOnlyList<string>? levels, IReadOnlyList<string?> headers, int offset = 0)
    {
        if (category is UploadCategory.UES) return Create(category);
        if (!category.IsEmployeeUpdate() && !category.IsTransfer()) throw new ArgumentOutOfRangeException(nameof(category));
        // Transfer Hierarchy Only: the legacy Hierarchy sheet (A..C fixed, hierarchy from D); the others: the Employee layout (A..AH).
        var columns = category == UploadCategory.TH ? TransferHierarchyColumns() : OperationEmployeeColumns(category.IsTransfer());
        var start = columns.Count;
        var extensions = ExtensionColumns(0, category).ToDictionary(c => ExcelColumnMapper.NormalizeHeader(c.Header), c => c);
        var known = levels?.ToDictionary(l => ExcelColumnMapper.NormalizeHeader(l), l => l) ?? [];
        var used = new HashSet<string>();
        var hasHierarchy = category.HasHierarchyColumns();

        var last = headers.Count - 1 - offset;
        while (last >= start && string.IsNullOrWhiteSpace(headers[last + offset])) last--;
        for (var i = start; i <= last; i++)
        {
            var header = headers[i + offset]?.Trim() ?? "";
            var norm = ExcelColumnMapper.NormalizeHeader(header);
            ColumnDefinition col;
            if (norm.Length > 0 && extensions.TryGetValue(norm, out var ext) && used.Add("ext:" + norm))
                col = ext with { Index = i };
            else if (hasHierarchy && norm.Length > 0 && (levels is null || known.ContainsKey(norm)) && used.Add("lvl:" + norm))
            {
                var name = levels is null ? header : known[norm];
                col = new ColumnDefinition(i, name, $"Hierarchy.{i - start}", FieldKind.Hierarchy)
                { Group = "Hierarchy", HierarchyLevel = name, IsIdentifier = true };
            }
            else
                col = new ColumnDefinition(i, header, $"Unrecognised.{i}", FieldKind.Blank) { IsUnrecognised = true, HeaderOptional = true };
            columns.Add(col);
        }
        return new TemplateSchema(category, SheetNameFor(category), columns, "EmailId");
    }

    /// <summary>Compact transfer sheet of the first Transfer Employee release (A..T, hierarchy from U). Read only; never generated.</summary>
    public static TemplateSchema CreateCompactTransfer(UploadCategory category, IReadOnlyList<string>? levels) =>
        category.IsTransfer()
            ? new TemplateSchema(category, SheetTransferEmployee,
                [.. TransferColumns(), .. (category == UploadCategory.TEH ? HierarchyColumns(TransferColumnCount, levels ?? []) : [])], "EmailId")
            : throw new ArgumentOutOfRangeException(nameof(category));

    /// <summary>
    /// Legacy Employee / Employee with Hierarchy columns A..AH for Update / Transfer. Update: A "Company ID" (hidden without a header in
    /// legacy when the corporate had no company records), B blank. Transfer: A "From Corporate", B "To Corporate" (legacy UT transfer).
    /// </summary>
    public static List<ColumnDefinition> OperationEmployeeColumns(bool transfer)
    {
        var cols = EmployeeColumns();
        if (transfer)
        {
            cols[0] = new(0, "From Corporate", "CompanyId", FieldKind.Code) { HeaderOptional = true, AlternateHeaders = ["Company ID"] };
            cols[1] = new(1, "To Corporate", "NewCompanyId", FieldKind.Code) { HeaderOptional = true, AlternateHeaders = ["New Company ID"] };
        }
        else
            cols[0] = new(0, "Company ID", "CompanyId", FieldKind.Code) { HeaderOptional = true, AlternateHeaders = ["From Corporate"] };
        return cols;
    }

    public const int TransferHierarchyColumnCount = 3;

    /// <summary>
    /// Transfer Hierarchy Only (TH), legacy Hierarchy sheet: A From Corporate, B To Corporate (legacy Company ID / blank column accepted),
    /// C Email ID. The destination hierarchy follows from D.
    /// </summary>
    public static List<ColumnDefinition> TransferHierarchyColumns() =>
    [
        new(0, "From Corporate", "CompanyId", FieldKind.Code) { HeaderOptional = true, AlternateHeaders = ["Company ID"] },
        new(1, "To Corporate", "NewCompanyId", FieldKind.Code) { HeaderOptional = true, AlternateHeaders = ["New Company ID"] },
        new(2, "Email ID", "EmailId", FieldKind.Email)
    ];

    /// <summary>
    /// Backward-compatible extension columns of Update (Org Unit Code, Grade Code, Products) and Transfer (destination Org Unit Code,
    /// Grade Code), after every legacy column. Absent in a legacy workbook: the stored values are kept (transfer: kept only when the
    /// destination has them, otherwise the row fails with a clear message; nothing is assigned silently).
    /// </summary>
    public static IEnumerable<ColumnDefinition> ExtensionColumns(int start, UploadCategory category)
    {
        var group = category.IsTransfer() ? "Destination" : "Employee Master";
        yield return new(start, "Org Unit Code", "OrgUnitCode", FieldKind.Code) { Group = group, IsExtension = true, HeaderOptional = true };
        yield return new(start + 1, "Grade Code", "GradeCode", FieldKind.Code) { Group = group, IsExtension = true, HeaderOptional = true };
        if (!category.IsTransfer())
            yield return new(start + 2, "Products", "Products", FieldKind.CodeList) { Group = group, IsExtension = true, HeaderOptional = true };
    }

    /// <summary>
    /// Active Inactive AllowLogin (legacy sheet 7): A Company ID (hidden without a header when the corporate had no company records),
    /// B blank (legacy "To Corporate" in transfer mode, never read), C Email ID, D Employee Status, E Allow Login.
    /// </summary>
    public static List<ColumnDefinition> StatusColumns() =>
    [
        new(0, "Company ID", "CompanyId", FieldKind.Code) { HeaderOptional = true, AlternateHeaders = ["From Corporate"] },
        new(1, "", "Blank2", FieldKind.Blank),
        new(2, "Email ID", "EmailId", FieldKind.Email),
        new(3, "Employee Status", "EmployeeStatus", FieldKind.Code),
        new(4, "Allow Login", "AllowLogin", FieldKind.Code)
    ];

    /// <summary>Legacy Allow Login values (USD_ALLOW_LOGIN): Y allows, N blocks. Yes / No are accepted too.</summary>
    public static bool? ParseAllowLogin(string? value) => value?.Trim().ToUpperInvariant() switch
    {
        "Y" or "YES" => true,
        "N" or "NO" => false,
        _ => null
    };

    /// <summary>Placeholder e-mails of the generated samples: such a row is a synthetic example and is never submitted.</summary>
    public static bool IsSampleEmail(string? email) =>
        email is not null && email.Trim().StartsWith("replace.with.", StringComparison.OrdinalIgnoreCase);

    /// <summary>A..AH, 34 columns (Employee sheet).</summary>
    public static List<ColumnDefinition> EmployeeColumns()
    {
        var cols = new List<ColumnDefinition>(EmployeeColumnCount + 4)
        {
            new(0, "Company ID", "CompanyId"),
            new(1, "", "Blank2", FieldKind.Blank),
            new(2, "Email ID", "EmailId", FieldKind.Email),
            new(3, "Title", "Title", FieldKind.Code),
            new(4, "First Name", "FirstName"),
            new(5, "Middle Name", "MiddleName"),
            new(6, "Last Name", "LastName"),
            new(7, "Mobile No.", "MobileNo", FieldKind.Identifier) { IsIdentifier = true },
            new(8, "Employee Code", "EmployeeCode", FieldKind.Identifier) { IsIdentifier = true },
            new(9, "DOB", "DOB", FieldKind.Date),
            new(10, "DOJ", "DOJ", FieldKind.Date),
            new(11, "Address", "Address"),
            new(12, "Booking Type", "BookingType", FieldKind.Code),
            new(13, "User Type", "UserType", FieldKind.CodeList)
        };

        string[] approverHeaders = ["First Approver", "Second  Approver", "Third  Approver"];
        string[] groupNames = ["First Approver", "Second Approver", "Third Approver"];
        for (var a = 0; a < 3; a++)
        {
            var b = 14 + a * 5;
            var n = a + 1;
            var group = groupNames[a];
            cols.Add(new(b, approverHeaders[a], $"Approver{n}.Email", FieldKind.Email) { Group = group });
            cols.Add(new(b + 1, "Serial", $"Approver{n}.Serial", FieldKind.Code) { Group = group });
            cols.Add(new(b + 2, $"On Behalf {n}", $"Approver{n}.OnBehalf") { Group = group });
            cols.Add(new(b + 3, $"Approval Type{n}", $"Approver{n}.ApprovalType", FieldKind.Code) { Group = group });
            cols.Add(new(b + 4, "Policies", $"Approver{n}.Policies", FieldKind.CodeList) { Group = group });
        }

        cols.Add(new(29, "Passenger Type", "PassengerType"));
        cols.Add(new(30, "Aadhar ID", "AadharId", FieldKind.Identifier) { IsIdentifier = true, IsSensitive = true, Group = "Identity Proof" });
        cols.Add(new(31, "Voter ID", "VoterId", FieldKind.Identifier) { IsIdentifier = true, IsSensitive = true, Group = "Identity Proof" });
        cols.Add(new(32, "Driving License", "DrivingLicense", FieldKind.Identifier) { IsIdentifier = true, IsSensitive = true, Group = "Identity Proof" });
        cols.Add(new(33, "PAN Card", "PanCard", FieldKind.Identifier) { IsIdentifier = true, IsSensitive = true, Group = "Identity Proof" });
        return cols;
    }

    /// <summary>
    /// Employee (E) only, AI..AK: the employee master (T_M_EMPLOYEE) needs the client's org unit (OUN_CODE), grade (EGR_CODE)
    /// and the employee's products (tenant product codes, e.g. AIR,HTL).
    /// </summary>
    public static List<ColumnDefinition> EmployeeMasterColumns() =>
    [
        new(EmployeeColumnCount, "Org Unit Code", "OrgUnitCode", FieldKind.Code) { Group = "Employee Master" },
        new(EmployeeColumnCount + 1, "Grade Code", "GradeCode", FieldKind.Code) { Group = "Employee Master" },
        new(EmployeeColumnCount + 2, "Products", "Products", FieldKind.CodeList) { Group = "Employee Master" }
    ];

    /// <summary>
    /// Template fields that are read and validated but not saved (no equivalent in T_M_EMPLOYEE_DETAILS_V1 / T_M_APPROVER_DETAILS yet),
    /// with the reason shown in the sample header note and as a preview warning on every filled cell. Null = the field is saved.
    /// User Type is saved for C and A only (see <see cref="UserTypeNotSaved"/>).
    /// </summary>
    public static string? NotSavedReason(string fieldKey) => fieldKey switch
    {
        "CompanyId" => "Company ID is not saved: the corporate comes from the Corporate selection.",
        "MiddleName" => "Middle Name is not saved: the employee table (T_M_EMPLOYEE_DETAILS_V1) has no middle-name column.",
        "AadharId" or "VoterId" or "DrivingLicense" or "PanCard" =>
            "Identity numbers are not saved yet: they need the approved secure (encrypted) document storage.",
        _ when fieldKey.EndsWith(".Serial", StringComparison.Ordinal) =>
            "Serial (Y/N) is not saved yet: the sequential / parallel approval setting has no equivalent in the current approval tables.",
        _ => null
    };

    /// <summary>User Type codes with no employee flag yet (C = travel arranger and A = travel approver are saved).</summary>
    public static readonly IReadOnlySet<string> UserTypeNotSaved = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "F", "S" };

    private static IEnumerable<ColumnDefinition> HierarchyColumns(int start, IReadOnlyList<string> levels) =>
        levels.Select((level, i) => new ColumnDefinition(start + i, level, $"Hierarchy.{i}", FieldKind.Hierarchy)
        {
            Group = "Hierarchy",
            HierarchyLevel = level,
            IsIdentifier = true
        });

    /// <summary>A Company ID, B blank; C Email ID; D onwards dynamic hierarchy levels.</summary>
    public static List<ColumnDefinition> HierarchyOnlyColumns(IReadOnlyList<string> levels) =>
    [
        new(0, "Company ID", "CompanyId"),
        new(1, "", "Blank2", FieldKind.Blank),
        new(2, "Email ID", "EmailId", FieldKind.Email),
        .. HierarchyColumns(3, levels)
    ];

    /// <summary>62 columns: A Company ID, B Email ID, five 12-column product groups from C.</summary>
    public static List<ColumnDefinition> ProductwiseColumns()
    {
        var cols = new List<ColumnDefinition>(ProductwiseColumnCount)
        {
            new(0, "Company ID", "CompanyId"),
            new(1, "Email ID", "EmailId", FieldKind.Email)
        };
        for (var g = 0; g < ApproverGroupCount; g++)
            cols.AddRange(ProductGroup(2 + g * 12, g, includeBookingType: true));
        return cols;
    }

    /// <summary>57 columns: A Company ID, B Level Code, five 11-column product groups from C (no Booking Type).</summary>
    public static List<ColumnDefinition> HierarchywiseColumns()
    {
        var cols = new List<ColumnDefinition>(HierarchywiseColumnCount)
        {
            new(0, "Company ID", "CompanyId"),
            new(1, "Level Code", "LevelCode", FieldKind.LevelCode) { IsIdentifier = true }
        };
        for (var g = 0; g < ApproverGroupCount; g++)
            cols.AddRange(ProductGroup(2 + g * 11, g, includeBookingType: false));
        return cols;
    }

    private static IEnumerable<ColumnDefinition> ProductGroup(int start, int groupIndex, bool includeBookingType)
    {
        var n = groupIndex + 1;
        var group = $"Product Wise {Ordinals[groupIndex]}";
        var p = $"PW{n}";
        yield return new(start, group, $"{p}.Products", FieldKind.ProductCodes) { Group = group };
        yield return new(start + 1, "First Approver", $"{p}.A1.Email", FieldKind.Email) { Group = group };
        yield return new(start + 2, "Serial", $"{p}.A1.Serial", FieldKind.Code) { Group = group };
        yield return new(start + 3, "On Behalf", $"{p}.A1.OnBehalf") { Group = group };
        yield return new(start + 4, "Approval Type", $"{p}.A1.ApprovalType", FieldKind.Code) { Group = group };
        yield return new(start + 5, "Policies", $"{p}.A1.Policies", FieldKind.CodeList) { Group = group };
        yield return new(start + 6, "Second Approver", $"{p}.A2.Email", FieldKind.Email) { Group = group };
        yield return new(start + 7, "Serial", $"{p}.A2.Serial", FieldKind.Code) { Group = group };
        yield return new(start + 8, "On Behalf", $"{p}.A2.OnBehalf") { Group = group };
        yield return new(start + 9, "Approval Type", $"{p}.A2.ApprovalType", FieldKind.Code) { Group = group };
        yield return new(start + 10, "Policies", $"{p}.A2.Policies", FieldKind.CodeList) { Group = group };
        if (includeBookingType)
            yield return new(start + 11, "Booking Type", $"{p}.BookingType", FieldKind.CodeList) { Group = group };
    }

    public const int TransferColumnCount = 20;

    /// <summary>
    /// Transfer Employee (TE), A..T: A Company ID (source), B New Company ID (destination), C Email ID, D Org Unit Code and E Grade Code
    /// of the destination (blank = keep the current code when the destination has it), F..T three destination approvers
    /// (Email, Serial, On Behalf, Approval Type, Policies). TEH adds the destination's hierarchy columns from U.
    /// </summary>
    public static List<ColumnDefinition> TransferColumns()
    {
        var cols = new List<ColumnDefinition>(TransferColumnCount)
        {
            new(0, "Company ID", "CompanyId", FieldKind.Code),
            new(1, "New Company ID", "NewCompanyId", FieldKind.Code),
            new(2, "Email ID", "EmailId", FieldKind.Email),
            new(3, "Org Unit Code", "OrgUnitCode", FieldKind.Code) { Group = "Destination" },
            new(4, "Grade Code", "GradeCode", FieldKind.Code) { Group = "Destination" }
        };
        string[] groupNames = ["First Approver", "Second Approver", "Third Approver"];
        for (var a = 0; a < 3; a++)
        {
            var b = 5 + a * 5;
            var n = a + 1;
            var group = groupNames[a];
            cols.Add(new(b, groupNames[a], $"Approver{n}.Email", FieldKind.Email) { Group = group });
            cols.Add(new(b + 1, "Serial", $"Approver{n}.Serial", FieldKind.Code) { Group = group });
            cols.Add(new(b + 2, $"On Behalf {n}", $"Approver{n}.OnBehalf") { Group = group });
            cols.Add(new(b + 3, $"Approval Type{n}", $"Approver{n}.ApprovalType", FieldKind.Code) { Group = group });
            cols.Add(new(b + 4, "Policies", $"Approver{n}.Policies", FieldKind.CodeList) { Group = group });
        }
        return cols;
    }

    /// <summary>Hierarchy Master upload (original format): A Hierarchy, B Name, C Code, D Email Id (cost-center head e-mail, optional).</summary>
    public static List<ColumnDefinition> HierarchyMasterColumns() =>
    [
        new(0, "Hierarchy", "Hierarchy"),
        new(1, "Name", "Name"),
        new(2, "Code", "Code", FieldKind.Code) { IsIdentifier = true },
        new(3, "Email Id", "EmailIds")
    ];

    /// <summary>Active Inactive AllowLogin sheet: A, B blank; C Email ID; D Employee Status; E Allow Login.</summary>
    public static readonly IReadOnlyList<string> ActiveInactiveHeaders = ["", "", "Email ID", "Employee Status", "Allow Login"];

    /// <summary>ProductwiseApproverDescriptions headers (legacy spelling "Desciption" preserved).</summary>
    public static readonly IReadOnlyList<string> DescriptionHeaders =
    [
        "Key", "Domestic (Air/Hotel)", "Key", "International (Air/Hotel)", "Key", "Other Products",
        "Policies", "Description", "Booking Type", "Desciption"
    ];
}
