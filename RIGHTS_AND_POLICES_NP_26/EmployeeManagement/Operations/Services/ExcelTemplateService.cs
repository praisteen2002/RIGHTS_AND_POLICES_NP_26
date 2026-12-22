#nullable enable
using ClosedXML.Excel;
using Microsoft.Extensions.Options;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Services.Interfaces;

namespace Employee_Management.Operations.Services;

/// <summary>Generates the exact eight-sheet legacy sample workbook (positions, repeated headers and blank columns preserved).</summary>
public sealed class ExcelTemplateService(IOptions<UploadOptions> options) : IExcelTemplateService
{
    private static readonly XLColor HeaderFill = XLColor.FromHtml("#0F172A");      // reference sheets (not upload templates)
    // Upload template headers, as the old application: required = red, every other column = sky blue; white bold text on both.
    private static readonly XLColor MandatoryFill = XLColor.FromHtml("#C00000");
    private static readonly XLColor OptionalFill = XLColor.FromHtml("#12B6EC");

    public byte[] CreateSampleWorkbook(CorporateRecord corporate, CorporateReferenceData reference, UploadCategory? category = null)
    {
        if (category == UploadCategory.HM) return CreateHierarchyMasterWorkbook(corporate, reference);
        var levels = reference.HierarchyLevels.Select(l => l.Name).ToList();
        var firstCodes = reference.HierarchyLevels.Select(l => l.Items.FirstOrDefault()?.Code ?? "").ToList();
        var domain = reference.AllowedEmailDomains.FirstOrDefault() ?? "example.com";
        var mandatory = options.Value.MandatoryFields;
        // Example values and lists come from the selected corporate's active codes (blank when not known).
        string[] masterCodes = [reference.OrgUnits.FirstOrDefault()?.Code ?? "", reference.Grades.FirstOrDefault()?.Code ?? "",
            string.Join(",", reference.Products.Select(p => p.Code))];
        // Approver sheets: the tenant's products from the product master.
        // Unknown master data stays blank (never an invented code or email); the upload validation then reports the missing value.
        var approverProducts = string.Join(",", reference.Products.Take(2).Select(p => p.Code));
        // Example approvers: active employees of the corporate when known, else blank.
        var approver1 = reference.SampleApprovers.ElementAtOrDefault(0)?.Code ?? "";
        // H / PW update an existing employee: the example row uses an existing employee of the corporate when one is known, and the
        // PW approvers are two other employees (never the employee itself).
        var existingEmployee = reference.SampleApprovers.ElementAtOrDefault(0)?.Code ?? "";
        var pwApprover1 = reference.SampleApprovers.ElementAtOrDefault(1)?.Code ?? "";
        var pwApprover2 = reference.SampleApprovers.ElementAtOrDefault(2)?.Code ?? "";

        using var wb = new XLWorkbook();
        foreach (var name in TemplateSchemaFactory.WorkbookSheetOrder)
        {
            switch (name)
            {
                case TemplateSchemaFactory.SheetEmployeeWithHierarchy:
                    var ehSchema = TemplateSchemaFactory.Create(UploadCategory.EH, levels);
                    AddClientCodes(WriteDataSheet(wb, ehSchema, [EmployeeExample(domain, approver1, [.. masterCodes, .. firstCodes])], mandatory), ehSchema, corporate, reference);
                    break;
                case TemplateSchemaFactory.SheetEmployee:
                    var eSchema = TemplateSchemaFactory.Create(UploadCategory.E);
                    AddClientCodes(WriteDataSheet(wb, eSchema, [EmployeeExample(domain, approver1, masterCodes)], mandatory), eSchema, corporate, reference);
                    break;
                case TemplateSchemaFactory.SheetHierarchy:
                    WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.H, levels), [["", "", existingEmployee, .. firstCodes]], mandatory);
                    break;
                case TemplateSchemaFactory.SheetHierarchyMaster:
                    WriteHierarchyMaster(wb, reference);
                    break;
                case TemplateSchemaFactory.SheetProductwiseApprover:
                    WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.PW),
                        [["", existingEmployee, approverProducts, .. Block(pwApprover1, "Y", "", "A", "OP,NC"), .. Block(pwApprover2, "N", "", "I", "ALL"), "T"]], mandatory);
                    break;
                case TemplateSchemaFactory.SheetProductwiseDescriptions:
                    WriteDescriptions(wb, reference.Products);
                    break;
                case TemplateSchemaFactory.SheetActiveInactive:
                    WriteSimpleSheet(wb, name, TemplateSchemaFactory.ActiveInactiveHeaders);
                    break;
                case TemplateSchemaFactory.SheetHierarchywiseApprover:
                    WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.HWA),
                        [["", firstCodes.FirstOrDefault(c => c.Length > 0) ?? "", approverProducts, .. Block(approver1, "Y", "", "A", "ALL")]], mandatory);
                    break;
            }
        }

        // Legacy: Company ID (column A) of the approver sheets is hidden, not removed, when DETAILS4 has no corporate records.
        if (reference.HasCompanyRecords == false)
            foreach (var sheet in new[] { TemplateSchemaFactory.SheetProductwiseApprover, TemplateSchemaFactory.SheetHierarchywiseApprover })
                wb.Worksheet(sheet).Column(1).Hide();

        // Open the workbook on the worksheet the selected upload type is read from (sheet order is unchanged).
        if (category is { } cat)
        {
            var target = wb.Worksheet(TemplateSchemaFactory.SheetNameFor(cat));
            foreach (var sheet in wb.Worksheets) sheet.TabSelected = false;
            target.TabSelected = true;
            target.SetTabActive();
        }

        var info = wb.Worksheet(1).Cell(1, 1);
        info.CreateComment().AddText(
            $"Sample format for {corporate.ClientName} ({corporate.ClientCode}). Row 2 of each sheet is a SYNTHETIC EXAMPLE: delete or replace it before uploading. " +
            "Dates use DD-MMM-YYYY. Keep columns A/B blank where present.");

        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        return ms.ToArray();
    }

    /// <summary>
    /// Hierarchy Master upload: its own workbook (the eight-sheet employee workbook is unchanged). Sheet "Hierarchy Master" in the original
    /// format Hierarchy | Name | Code | Email Id, and "Existing Hierarchies" with the corporate's saved values in the same columns (reference only).
    /// </summary>
    private byte[] CreateHierarchyMasterWorkbook(CorporateRecord corporate, CorporateReferenceData reference)
    {
        var domain = reference.AllowedEmailDomains.FirstOrDefault() ?? "example.com";
        var hierarchy = reference.HierarchyLevels.FirstOrDefault()?.Name ?? "Department";
        using var wb = new XLWorkbook();
        var ws = WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.HM),
            [[hierarchy, "Sample Level Name", "SAMPLE01", $"replace.with.head.email@{domain}"]], options.Value.MandatoryFields);
        ws.Cell(1, 1).CreateComment().AddText($"Hierarchy Master for {corporate.ClientName} ({corporate.ClientCode}). Row 2 is a SYNTHETIC EXAMPLE: " +
            "replace it before uploading. A hierarchy name that does not exist yet is added to the hierarchy master.");

        var existing = wb.Worksheets.Add("Existing Hierarchies");
        string[] headers = ["Hierarchy", "Name", "Code"];
        for (var c = 0; c < headers.Length; c++) existing.Cell(1, c + 1).Value = headers[c];
        existing.Row(1).Style.Font.Bold = true;
        existing.Column(3).Style.NumberFormat.Format = "@";
        var row = 2;
        foreach (var level in reference.HierarchyLevels)
            foreach (var item in level.Items)
            {
                existing.Cell(row, 1).SetValue(level.Name);
                existing.Cell(row, 2).SetValue(item.Name);
                existing.Cell(row, 3).SetValue(item.Code);
                row++;
            }
        if (row == 2) existing.Cell(2, 1).Value = reference.IsAvailable ? "No hierarchy values saved yet" : "Hierarchy information is not available yet";
        existing.Columns(1, 3).AdjustToContents(1, Math.Min(row, 500));
        existing.SheetView.FreezeRows(1);

        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        return ms.ToArray();
    }

    /// <summary>
    /// Update Employee / Transfer Employee sample in the legacy UT workbook format: the legacy sheet names in the legacy order, only the
    /// sheets of the module's upload types (Product Wise Approver is not a UT type and is left out).
    /// Update: Employee with Hierarchy, Employee, Hierarchy, Hierarchy Master, Active Inactive AllowLogin, AllCorporateCode, Hierarchywiseapprover.
    /// Transfer: the same seven sheets. Employee with Hierarchy / Employee / Hierarchy are transfers (their hierarchy, org unit and grade codes
    /// and the Hierarchy Master are the destination's); Active Inactive AllowLogin and Hierarchywiseapprover act on the source corporate, as
    /// in the legacy Transfer mode (TransferFlag S / approver upload of the selected corporate).
    /// Employee sheets keep the legacy columns A..AH; hierarchy starts at AI; the optional Org Unit Code / Grade Code (/ Products) follow.
    /// Example rows never name a real employee or approver: their e-mails are placeholders that the upload rejects, so an unchanged sample
    /// can never update or transfer anyone. <paramref name="category"/> selects the sheet the workbook opens on.
    /// </summary>
    public byte[] CreateOperationWorkbook(UploadCategory category, CorporateRecord corporate, CorporateReferenceData reference, CorporateRecord? destination,
        CorporateReferenceData? sourceReference = null)
    {
        var transfer = destination is not null;
        if (!category.IsOperation() && category is not (UploadCategory.H or UploadCategory.HWA))
            throw new ArgumentOutOfRangeException(nameof(category));
        if (category.IsTransfer() && destination is null) throw new ArgumentNullException(nameof(destination));
        if (transfer && (category.IsEmployeeUpdate() || category == UploadCategory.H)) throw new ArgumentOutOfRangeException(nameof(category));
        var source = sourceReference ?? reference;
        var codesOf = transfer ? destination! : corporate;
        var levels = reference.HierarchyLevels.Select(l => l.Name).ToList();
        var domain = reference.AllowedEmailDomains.FirstOrDefault() ?? "example.com";
        var placeholder = $"replace.with.existing.employee.email@{domain}";
        var mandatory = options.Value.MandatoryFields;
        var blankEmployee = new string?[TemplateSchemaFactory.EmployeeColumnCount];

        // Employee sheets: A/B corporate(s), C the employee; every other cell blank (Update: blank keeps; Transfer: personal data is kept).
        string?[] OperationExample(TemplateSchema schema)
        {
            var row = new string?[schema.Columns.Count];
            blankEmployee.CopyTo(row, 0);
            row[0] = corporate.ClientCode;
            if (transfer) row[1] = destination!.ClientCode;
            row[2] = placeholder;
            return row;
        }

        using var wb = new XLWorkbook();
        var (eh, e) = transfer ? (UploadCategory.TEH, UploadCategory.TE) : (UploadCategory.UEH, UploadCategory.UE);
        foreach (var cat in new[] { eh, e })
        {
            var schema = TemplateSchemaFactory.Create(cat, levels);
            AddClientCodes(WriteDataSheet(wb, schema, [OperationExample(schema)], mandatory), schema, codesOf, reference);
        }
        if (!transfer)
            WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.H, levels), [["", "", placeholder]], mandatory);
        else
        {
            // Transfer, Hierarchy Only: A From / B To Corporate, C Email ID, destination hierarchy from D, destination org unit / grade.
            var th = TemplateSchemaFactory.Create(UploadCategory.TH, levels);
            var example = new string?[th.Columns.Count];
            example[0] = corporate.ClientCode; example[1] = destination!.ClientCode; example[2] = placeholder;
            AddClientCodes(WriteDataSheet(wb, th, [example], mandatory), th, destination, reference);
        }
        WriteHierarchyMaster(wb, reference);
        // Active / Inactive, Allow Login: always the source corporate's employees (legacy TransferFlag S never moved anyone).
        WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.UES), [[corporate.ClientCode, "", placeholder, "Active", "Y"]], mandatory);
        WriteAllCorporateCode(wb, transfer ? [corporate, destination!] : [corporate]);
        {
            // Hierarchy Wise Approver: level codes and approvers of the source corporate (legacy: APD_COMPANY_ID = the selected corporate).
            var products = string.Join(",", source.Products.Take(2).Select(p => p.Code));
            var level = source.HierarchyLevels.SelectMany(l => l.Items).FirstOrDefault()?.Code ?? "";
            WriteDataSheet(wb, TemplateSchemaFactory.Create(UploadCategory.HWA),
                [["", level, products, $"replace.with.approver.email@{domain}", "Y", "", "A", "ALL"]], mandatory);
            if (source.HasCompanyRecords == false) wb.Worksheet(TemplateSchemaFactory.SheetHierarchywiseApprover).Column(1).Hide();
        }

        var target = wb.Worksheet(category switch
        {
            UploadCategory.H or UploadCategory.TH => TemplateSchemaFactory.SheetHierarchy,
            UploadCategory.HWA => TemplateSchemaFactory.SheetHierarchywiseApprover,
            _ => TemplateSchemaFactory.SheetNameFor(category)
        });
        foreach (var sheet in wb.Worksheets) sheet.TabSelected = false;
        target.TabSelected = true;
        target.SetTabActive();

        var info = wb.Worksheet(1).Cell(1, 1);
        var comment = info.HasComment ? info.GetComment() : info.CreateComment();
        if (comment.Count > 0) comment.AddNewLine();
        comment.AddText(transfer
            ? $"Transfer from {corporate.ClientName} ({corporate.ClientCode}) to {destination!.ClientName} ({destination.ClientCode}). Row 2 of each sheet is a " +
              "SYNTHETIC EXAMPLE (its e-mail is rejected): replace it before uploading. Personal details are kept by a transfer; hierarchy, org unit, grade " +
              "and approvers are the destination's (Hierarchy Master lists the destination's codes). Active Inactive AllowLogin and Hierarchywiseapprover " +
              "change the source corporate and transfer nobody. Dates use DD-MMM-YYYY."
            : $"Update employees of {corporate.ClientName} ({corporate.ClientCode}). Row 2 of each sheet is a SYNTHETIC EXAMPLE (its e-mail is rejected): " +
              "replace it before uploading. The employee is found by Email ID; blank cells keep the saved value. Dates use DD-MMM-YYYY.");

        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        return ms.ToArray();
    }

    /// <summary>Legacy AllCorporateCode sheet: Icust ID | Company Name of the corporates the file may name (reference only, not read).</summary>
    private static void WriteAllCorporateCode(XLWorkbook wb, IEnumerable<CorporateRecord> corporates)
    {
        var ws = WriteSimpleSheet(wb, TemplateSchemaFactory.SheetAllCorporateCode, ["Icust ID", "Company Name"]);
        ws.Column(1).Style.NumberFormat.Format = "@";
        var row = 2;
        foreach (var c in corporates)
        {
            ws.Cell(row, 1).SetValue(c.ClientCode);
            ws.Cell(row, 2).SetValue(c.ClientName);
            row++;
        }
        ws.Columns(1, 2).Width = 30;
    }

    /// <summary>One sample approver block: the approver and its details, or all blank when no valid approver is known.</summary>
    private static string[] Block(string approver, params string[] details) =>
        approver.Length == 0 ? new string[details.Length + 1].Select(_ => "").ToArray() : [approver, .. details];

    private static string?[] EmployeeExample(string domain, string approver, IReadOnlyList<string> hierarchyCodes) =>
    [
        "", "", $"replace.with.employee.email@{domain}", "Mr", "Sample", "", "Employee", "09876543210", "000123", "05-Jan-1990", "01-Apr-2020",
        "Example address", "D", "C,A", .. Block(approver, "Y", "", "A", "OP,NC"), "", "", "", "", "", "", "", "", "", "",
        "None", "", "", "", "", .. hierarchyCodes
    ];

    /// <summary>Writes a positional data sheet. Reused for the corrected-workbook download.</summary>
    public static IXLWorksheet WriteDataSheet(XLWorkbook wb, TemplateSchema schema, IEnumerable<string?[]> rows,
        IReadOnlyDictionary<string, string[]>? mandatory = null, bool exampleRows = true)
    {
        var ws = wb.Worksheets.Add(schema.SheetName);
        // Required columns: the same per-category list the upload validation enforces (UploadOptions.MandatoryFields), applied to the
        // columns this corporate's template actually has (e.g. its hierarchy levels). Nothing is hardcoded here.
        var required = mandatory is not null && mandatory.TryGetValue(schema.Category.ToString(), out var m) ? m.ToHashSet() : [];

        foreach (var col in schema.Columns)
        {
            var c = col.Index + 1;
            var cell = ws.Cell(1, c);
            cell.Value = col.Header; // exact header text, including double spaces
            if (!col.IsBlank)
            {
                cell.Style.Font.Bold = true;
                cell.Style.Font.FontColor = XLColor.White;
                cell.Style.Fill.BackgroundColor = OptionalFill;
                if (required.Contains(col.FieldKey))
                {
                    cell.Style.Fill.BackgroundColor = MandatoryFill;
                    cell.CreateComment().AddText("Mandatory." + (Hint(col) is { } h ? " " + h : ""));
                }
                else if (col.IsExtension) // Update / Transfer only
                    cell.CreateComment().AddText(ExtensionNote + (Hint(col) is { } h ? " " + h : ""));
                else if (TemplateSchemaFactory.NotSavedReason(col.FieldKey) is { } notSaved)
                    cell.CreateComment().AddText("Validated only. " + notSaved);
                else if (Hint(col) is { } hint) cell.CreateComment().AddText(hint);
            }

            var column = ws.Column(c);
            if (col.IsIdentifier || col.Kind is FieldKind.Date or FieldKind.Code or FieldKind.CodeList or FieldKind.ProductCodes or FieldKind.Hierarchy or FieldKind.LevelCode)
                column.Style.NumberFormat.Format = "@"; // text: preserves leading zeros and DD-MMM-YYYY text
            column.Width = col.IsBlank ? 4 : Math.Clamp(col.Header.Length + 4, 12, 30);
            if (col.Kind == FieldKind.Email) column.Width = 30;
            AddDropDown(ws, col);
        }

        var r = 2;
        foreach (var row in rows)
        {
            for (var i = 0; i < row.Length && i < schema.Columns.Count; i++)
                if (!string.IsNullOrEmpty(row[i])) ws.Cell(r, i + 1).SetValue(row[i]); // stored as a text cell: never evaluated as a formula
            if (exampleRows) ws.Row(r).Style.Font.Italic = true;
            r++;
        }

        ws.SheetView.FreezeRows(1);
        ws.Row(1).Height = 22;
        return ws;
    }

    /// <summary>Optional pick-lists for single-code columns. Errors are not enforced so legacy inputs are never rejected by Excel.</summary>
    /// <summary>Employee (E) sheet: the corporate's valid org unit / grade codes as dropdowns, and all valid codes in the header notes.</summary>
    private static void AddClientCodes(IXLWorksheet ws, TemplateSchema schema, CorporateRecord corporate, CorporateReferenceData reference)
    {
        void Apply(string key, IReadOnlyList<HierarchyItem> items, string label, bool dropDown)
        {
            if (items.Count == 0 || schema.Find(key) is not { } col) return;
            var header = ws.Cell(1, col.Index + 1);
            var isMandatory = header.Style.Fill.BackgroundColor == MandatoryFill; // keep the mandatory note when the comment is replaced
            header.Clear(XLClearOptions.Comments);
            header.CreateComment().AddText((isMandatory ? "Mandatory. " : col.IsExtension ? ExtensionNote + " " : "") + $"{label} valid for {corporate.ClientName}: " +
                string.Join(", ", items.Select(i => i.Name == i.Code ? i.Code : $"{i.Code} ({i.Name})")));
            var list = string.Join(",", items.Select(i => i.Code));
            if (!dropDown || list.Length > 250) return; // Excel inline lists are limited to 255 characters
            var dv = ws.Range(2, col.Index + 1, 5000, col.Index + 1).CreateDataValidation();
            dv.List($"\"{list}\"");
            dv.ShowErrorMessage = false;
        }
        Apply("OrgUnitCode", reference.OrgUnits, "Org unit codes", dropDown: true);
        Apply("GradeCode", reference.Grades, "Grade codes", dropDown: true);
        Apply("Products", reference.Products, "Product codes (comma-separated, e.g. " + string.Join(",", reference.Products.Take(2).Select(p => p.Code)) + ")", dropDown: false);
    }

    /// <summary>Header note of the Update / Transfer extension columns (not in the legacy template).</summary>
    private const string ExtensionNote = "Optional column added after the legacy columns (old workbooks without it are accepted): blank keeps the saved value.";

    private static void AddDropDown(IXLWorksheet ws, ColumnDefinition col)
    {
        var list = col.FieldKey switch
        {
            "BookingType" => "EB,TD,TC",
            "AllowLogin" => "Y,N",
            _ when col.FieldKey.EndsWith(".Serial") => "Y,N",
            _ when col.FieldKey.EndsWith(".ApprovalType") => "A,I",
            _ => null
        };
        if (list is null) return;
        var dv = ws.Range(2, col.Index + 1, 5000, col.Index + 1).CreateDataValidation();
        dv.List($"\"{list}\"");
        dv.ShowErrorMessage = false;
        dv.IgnoreBlanks = true;
    }

    private static string? Hint(ColumnDefinition col) => col.FieldKey switch
    {
        "EmailId" => "Employee email address (identifier).",
        "DOB" or "DOJ" => "Date as text: DD-MMM-YYYY, e.g. 05-Jan-1990.",
        "BookingType" => "EB = Self Booking, TD = Travel Desk, TC = Travel Coordinator.",
        "UserType" => "C, A, F, S (comma-separated, e.g. C,A). C = travel arranger and A = travel approver are saved; F and S are not saved yet. Blank keeps the stored flags.",
        "LevelCode" => "Hierarchy level code from the Hierarchy Master sheet (not an email).",
        "OrgUnitCode" => "Org unit code (OUN_CODE) of an active org unit of the selected corporate.",
        "GradeCode" => "Grade code (EGR_CODE) of an active grade of the selected corporate.",
        "Products" => "3-letter product codes active for the tenant, comma-separated (e.g. AIR,HTL).",
        "Hierarchy" => "Hierarchy name (e.g. Department). A name that does not exist yet is added to the hierarchy master.",
        "Name" => "Level name, unique within the hierarchy for the corporate.",
        "Code" => "Level code, unique for the corporate (max 15 characters).",
        "EmailIds" => "Optional cost-center head e-mail; separate several with a comma.",
        "EmployeeStatus" => "Employee status code or name of the status master, e.g. Active (A).",
        "AllowLogin" => "Y = login allowed, N = login blocked. Passwords, usernames, roles and MFA are not changed.",
        "NewCompanyId" => "Destination corporate (To Corporate) selected on the screen.",
        _ when col.Kind == FieldKind.ProductCodes => "Comma-separated product codes (see ProductwiseApproverDescriptions).",
        _ when col.Kind == FieldKind.Hierarchy => $"{col.HierarchyLevel} code from the Hierarchy Master sheet.",
        _ when col.FieldKey.EndsWith(".Policies") => "OP, WP, CF, NC, EA, ALL (comma-separated).",
        _ when col.FieldKey.EndsWith(".ApprovalType") => "A = Approval, I = Intimation.",
        _ when col.FieldKey.EndsWith(".Serial") => "Y or N.",
        _ => null
    };

    private static void WriteHierarchyMaster(XLWorkbook wb, CorporateReferenceData reference)
    {
        var ws = wb.Worksheets.Add(TemplateSchemaFactory.SheetHierarchyMaster);
        ws.Cell(1, 1).Value = "Corporate Hierarchy";
        ws.Cell(1, 1).Style.Font.Bold = true;
        if (reference.HierarchyLevels.Count == 0)
        {
            ws.Cell(2, 1).Value = reference.IsAvailable ? "No hierarchy levels configured" : "Hierarchy information is not available yet";
            return;
        }
        var col = 1;
        foreach (var level in reference.HierarchyLevels)
        {
            ws.Cell(2, col).Value = level.Name;
            ws.Cell(2, col).Style.Font.Bold = true;
            ws.Cell(3, col).Value = "NAME";
            ws.Cell(3, col + 1).Value = "CODE";
            ws.Range(3, col, 3, col + 1).Style.Font.Bold = true;
            ws.Range(3, col, 3, col + 1).Style.Fill.BackgroundColor = XLColor.FromHtml("#E2E8F0");
            ws.Column(col + 1).Style.NumberFormat.Format = "@";
            var row = 4;
            foreach (var item in level.Items)
            {
                ws.Cell(row, col).SetValue(item.Name);
                ws.Cell(row, col + 1).SetValue(item.Code);
                row++;
            }
            ws.Column(col).Width = 28;
            ws.Column(col + 1).Width = 14;
            col += 3;
        }
        ws.SheetView.FreezeRows(3);
    }

    private static void WriteDescriptions(XLWorkbook wb, IReadOnlyList<HierarchyItem> products)
    {
        var ws = WriteSimpleSheet(wb, TemplateSchemaFactory.SheetProductwiseDescriptions, TemplateSchemaFactory.DescriptionHeaders);
        // The tenant's products (product master) replace the legacy product lists when they are known.
        var known = products.Count > 0;
        if (known)
        {
            ws.Cell(1, 2).Value = "Product";
            ws.Cell(1, 4).Value = ws.Cell(1, 6).Value = "";
        }
        IReadOnlyList<CodeDescription>[] lists =
        [
            known ? [.. products.Select(p => new CodeDescription(p.Code, p.Name))] : ReferenceCodeHelper.DomesticProducts,
            known ? [] : ReferenceCodeHelper.InternationalProducts, known ? [] : ReferenceCodeHelper.OtherProducts,
            ReferenceCodeHelper.Policies, ReferenceCodeHelper.BookingTypes
        ];
        for (var l = 0; l < lists.Length; l++)
            for (var i = 0; i < lists[l].Count; i++)
            {
                ws.Cell(i + 2, l * 2 + 1).Value = lists[l][i].Code;
                ws.Cell(i + 2, l * 2 + 2).Value = lists[l][i].Description;
            }
        ws.Columns().AdjustToContents(1, 20);
    }

    private static IXLWorksheet WriteSimpleSheet(XLWorkbook wb, string name, IReadOnlyList<string> headers)
    {
        var ws = wb.Worksheets.Add(name);
        for (var i = 0; i < headers.Count; i++)
        {
            ws.Cell(1, i + 1).Value = headers[i];
            if (headers[i].Length > 0)
            {
                ws.Cell(1, i + 1).Style.Font.Bold = true;
                ws.Cell(1, i + 1).Style.Font.FontColor = XLColor.White;
                ws.Cell(1, i + 1).Style.Fill.BackgroundColor = HeaderFill;
                ws.Column(i + 1).Width = 22;
            }
            else ws.Column(i + 1).Width = 4;
        }
        ws.SheetView.FreezeRows(1);
        return ws;
    }

    /// <summary>Spreadsheet formula-injection protection for generated files.</summary>
    public static string ReportSafe(string? value) =>
        string.IsNullOrEmpty(value) ? "" : value[0] is '=' or '+' or '-' or '@' or '\t' or '\r' ? "'" + value : value;
}
