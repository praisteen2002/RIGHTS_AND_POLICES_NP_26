#nullable enable
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Models.Upload;

namespace Employee_Management.Operations.Services;

/// <summary>A batch ready for OtherApi/BulkInsertEmployeeDetails: InputDet JSON plus the result key of every record.</summary>
public sealed record LegacyBatchPayload(string UploadType, string InputDet, IReadOnlyList<string> Keys)
{
    /// <summary>Batch identity, used by the local database backend for idempotent staging.</summary>
    public string? BatchId { get; init; }
    public Guid UploadId { get; init; }
    public int BatchNumber { get; init; }
    public string? ClientCode { get; init; }
    public string? TenantId { get; init; }
    /// <summary>Hierarchy Master only: save the values for every active corporate of the selected corporate's group.</summary>
    public bool HierarchyGroupWide { get; init; }
    /// <summary>Transfer (TE / TEH) only: the destination corporate (ClientCode is the source).</summary>
    public string? DestinationClientCode { get; init; }
}

/// <summary>
/// Builds InputDet exactly as legacy EmployeeBulkUpload.js did (BulkUpdatedetails / AssignObj / Approverdetbind /
/// FetchUsertypejson): List&lt;BULKINSERT&gt; for E, EH and H; List&lt;List&lt;APPROVER_DETAILS&gt;&gt; for PW and HWA.
/// Field names, defaults and string formats are copied from the legacy code; see LEGACY_ANALYSIS.md §1.7.
/// </summary>
public static partial class LegacyPayloadBuilder
{
    [GeneratedRegex("[^a-z0-9 ]", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex NonAlphaNumeric();

    public static LegacyBatchPayload Build(UploadSession session, CorporateReferenceData reference, IReadOnlyList<UploadRecord> batch)
    {
        var schema = session.Schema!;
        var keys = batch.Select(r => Key(schema, r)).ToList();
        JsonArray items = session.Category switch
        {
            UploadCategory.PW or UploadCategory.HWA => [.. batch.Select(r => (JsonNode)ApproverRow(schema, session.ClientCode, r))],
            UploadCategory.HM => [.. batch.Select(r => (JsonNode)HierarchyLevel(schema, r))],
            UploadCategory.TE or UploadCategory.TEH or UploadCategory.TH =>
                [.. batch.Select(r => (JsonNode)Transfer(schema, session.ClientCode, session.DestinationClientCode!, reference, r))],
            UploadCategory.UES => [.. batch.Select(r => (JsonNode)Status(schema, session.ClientCode, r))],
            _ => [.. batch.Select(r => (JsonNode)Employee(schema, session.ClientCode, reference, r))]
        };
        // Transfer Hierarchy Only is a transfer whose rows carry only the destination hierarchy (and optional org unit / grade): the
        // service and P_EBU_EMPLOYEE_TRANSFER_PROCESS process it as a TEH batch (no new procedure, no other database behaviour).
        var uploadType = session.Category == UploadCategory.TH ? nameof(UploadCategory.TEH) : session.Category.ToString();
        return new LegacyBatchPayload(uploadType, items.ToJsonString(), keys)
        {
            HierarchyGroupWide = session.Category == UploadCategory.HM && session.HierarchyGroupWide,
            DestinationClientCode = session.Category.IsTransfer() ? session.DestinationClientCode : null
        };
    }

    /// <summary>
    /// Transfer (TE / TEH): legacy BULKINSERT fields with FLAG "T" (USD_ICUSTID = source, USD_NEW_ICUSTID / USD_NEW_COMPANY_CODE =
    /// destination), the destination org unit / grade, the destination hierarchy values (LEVEL_DETAILS) and destination approvers.
    /// The corporates come from the screen selection; the file's Company ID / New Company ID were checked to match them.
    /// </summary>
    private static JsonObject Transfer(TemplateSchema s, string source, string destination, CorporateReferenceData reference, UploadRecord r)
    {
        var o = AssignObj();
        o["FLAG"] = "T";
        o["USD_COMPANY_CODE"] = source;
        o["USD_ICUSTID"] = source;
        o["USD_NEW_COMPANY_CODE"] = destination;
        o["USD_NEW_ICUSTID"] = destination;
        o["USD_MAILID"] = V(s, r, "EmailId").Replace(" ", "");
        o["EMP_ORG_UNIT_CODE"] = V(s, r, "OrgUnitCode").Trim();
        o["EMP_GRADE_CODE"] = V(s, r, "GradeCode").Trim();
        var (approvers, any) = EmployeeApprovers(s, r);
        o["APPROVER_DATA"] = approvers;
        o["USD_APPROVAL_PROCESS_REQ"] = any ? "Y" : "N";
        if (LevelDetails(s, reference, r) is { } levels) o["LEVEL_DETAILS"] = levels;
        return o;
    }

    /// <summary>
    /// Active/Inactive, Allow Login (UES): legacy BULKINSERT with FLAG "S". USD_ACTIVE_STATUS carries the uploaded status text (legacy sent
    /// 1 / 2; the procedure resolves the text against the EMPLOYEE_STATUS lookup by code or label), USD_ALLOW_LOGIN is Y or N.
    /// </summary>
    private static JsonObject Status(TemplateSchema s, string clientCode, UploadRecord r)
    {
        var o = AssignObj();
        o["FLAG"] = "S";
        o["USD_COMPANY_CODE"] = clientCode;
        o["USD_ICUSTID"] = V(s, r, "CompanyId").Trim();
        o["USD_MAILID"] = V(s, r, "EmailId").Replace(" ", "");
        o["USD_ACTIVE_STATUS"] = V(s, r, "EmployeeStatus").Trim();
        o["USD_ALLOW_LOGIN"] = TemplateSchemaFactory.ParseAllowLogin(V(s, r, "AllowLogin")) switch { true => "Y", false => "N", null => V(s, r, "AllowLogin").Trim() };
        return o;
    }

    /// <summary>The chosen value of each hierarchy column, by HIR_ID: [{"levelMasterId","levelCode"}]. Blank cells are left out (null = none).</summary>
    private static string? LevelDetails(TemplateSchema s, CorporateReferenceData reference, UploadRecord r)
    {
        var ids = reference.HierarchyLevels.Where(l => l.Id is not null)
            .ToDictionary(l => ExcelColumnMapper.NormalizeHeader(l.Name), l => l.Id!, StringComparer.OrdinalIgnoreCase);
        var chosen = new JsonArray();
        foreach (var c in s.Columns.Where(c => c.Kind == FieldKind.Hierarchy))
            if ((r[c.Index] ?? "").Trim() is { Length: > 0 } code && ids.TryGetValue(ExcelColumnMapper.NormalizeHeader(c.HierarchyLevel ?? ""), out var id))
                chosen.Add(new JsonObject { ["levelMasterId"] = id, ["levelCode"] = code });
        return chosen.Count > 0 ? chosen.ToJsonString() : null;
    }

    /// <summary>Hierarchy Master: one item of usp_RP_SaveHierarchyLevels @Json (a hierarchy is given by name; the procedure resolves or adds it).</summary>
    private static JsonObject HierarchyLevel(TemplateSchema s, UploadRecord r) => new()
    {
        ["masterName"] = V(s, r, "Hierarchy"),
        ["code"] = V(s, r, "Code"),
        ["name"] = V(s, r, "Name"),
        ["email"] = string.Join(",", V(s, r, "EmailIds").Split([',', ';'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries))
    };

    /// <summary>The value the API echoes in RESULT / ERRORMSG ("key~reason") for a record.</summary>
    public static string Key(TemplateSchema schema, UploadRecord r) => schema.Category switch
    {
        UploadCategory.HWA => V(schema, r, "LevelCode").ToUpperInvariant(),
        UploadCategory.PW => V(schema, r, "EmailId"),
        UploadCategory.HM => V(schema, r, "Code"),
        _ => V(schema, r, "EmailId").Replace(" ", "")
    };

    // ---------------- E / EH / H: BULKINSERT ----------------

    private static JsonObject Employee(TemplateSchema s, string clientCode, CorporateReferenceData reference, UploadRecord r)
    {
        var o = AssignObj();
        var isHierarchyOnly = s.Category == UploadCategory.H;
        // Employee Update: a blank cell keeps the stored value, so no defaults (booking type D, passenger None, gender from a blank title).
        var isUpdate = s.Category.IsEmployeeUpdate();
        o["USD_COMPANY_CODE"] = clientCode;
        o["USD_ICUSTID"] = V(s, r, "CompanyId");
        o["USD_MAILID"] = V(s, r, "EmailId").Replace(" ", "");

        if (!isHierarchyOnly)
        {
            var title = NormalizeTitle(V(s, r, "Title"));
            o["USD_USER_TITLE"] = title;
            o["USD_GENDER"] = isUpdate && title == "" ? "" : title == "Mr." ? "Male" : "Female";
            o["USD_NAME"] = V(s, r, "FirstName");
            o["USD_MIDDLENAME"] = V(s, r, "MiddleName");
            o["USD_LAST_NAME"] = V(s, r, "LastName");
            o["USD_MOBILENO"] = V(s, r, "MobileNo");
            o["USD_EXISTING_EMP_ID"] = V(s, r, "EmployeeCode");
            o["USD_DOB"] = LegacyDate(V(s, r, "DOB"));
            o["USD_ADDRESS"] = V(s, r, "Address");
            var booking = V(s, r, "BookingType");
            o["USD_BOOK_TYPE"] = booking == "" && !isUpdate ? "TD" : booking;

            var userType = V(s, r, "UserType");
            o["USD_USER_TYPE"] = userType;
            foreach (var code in userType.Split(','))
            {
                switch (code)
                {
                    case "C": o["USD_SUPER_USER"] = "Y"; o["USD_ASSIGNED_COMPANY"] = clientCode; break;
                    case "A": o["USD_REPORTING_PERSON"] = "Y"; break;
                    case "F": o["USD_FINANCIER"] = "Y"; break;
                    case "S": o["USD_SECRETARY_RIGHTS"] = "Y"; break;
                }
            }

            var pax = V(s, r, "PassengerType");
            o["USD_PAX_TYPE"] = pax == "" && !isUpdate ? "None" : pax;

            // Raw proof inputs were also copied onto the legacy object (data-name loop) before USD_PROOFS was composed.
            o["USD_AADHARID"] = V(s, r, "AadharId");
            o["USD_VOTERID"] = V(s, r, "VoterId");
            o["USD_DRIVINGLICENSE"] = V(s, r, "DrivingLicense");
            o["USD_PANCARD"] = V(s, r, "PanCard");
            var proofs = Proof("Aadhar ID", V(s, r, "AadharId")) + Proof("Voter ID", V(s, r, "VoterId"))
                + Proof("Driving License", V(s, r, "DrivingLicense")) + Proof("PAN Card", V(s, r, "PanCard"));
            if (proofs != "") o["USD_PROOFS"] = proofs;

            var (approvers, any) = EmployeeApprovers(s, r);
            o["APPROVER_DATA"] = approvers;
            o["USD_APPROVAL_PROCESS_REQ"] = any ? "Y" : "N";
        }
        else
        {
            o["USD_APPROVER_MAILID"] = "";
            o["USD_APPROVAL_PROCESS_REQ"] = "N";
        }

        var levels = string.Concat(s.Columns.Where(c => c.Kind == FieldKind.Hierarchy)
            .Select(c => r[c.Index] ?? "").Where(v => v != "").Select(v => v + ","));
        var corporateLevel = reference.CorporateLevelCode ?? "";
        o["USD_COST_CENTER"] = levels != "" && corporateLevel != "" ? corporateLevel + "," + levels : levels;

        // EH / H / UEH: the chosen value of each hierarchy, by HIR_ID: [{"levelMasterId","levelCode"}]. A blank cell is left out (the stored value stays).
        if (s.Category is UploadCategory.EH or UploadCategory.H or UploadCategory.UEH && LevelDetails(s, reference, r) is { } levelDetails)
            o["LEVEL_DETAILS"] = levelDetails;

        if (s.Category.IsEmployeeSheet())
        {
            // Employee master (T_M_EMPLOYEE): org unit / grade codes of the client and the employee's products.
            o["USD_DOJ"] = LegacyDate(V(s, r, "DOJ"));   // EMP_DATE_OF_JOINING
            o["EMP_ORG_UNIT_CODE"] = V(s, r, "OrgUnitCode");
            o["EMP_GRADE_CODE"] = V(s, r, "GradeCode");
            o["PRODUCT_IDS"] = V(s, r, "Products").Replace(" ", "").ToUpperInvariant();
        }

        o["FLAG"] = isHierarchyOnly ? "U" : "I";
        o["USD_NEW_COMPANY_CODE"] = "";
        o["USD_NEW_ICUSTID"] = "";
        return o;
    }

    /// <summary>Legacy AssignObj(): every BULKINSERT field starts as an empty string.</summary>
    private static JsonObject AssignObj()
    {
        string[] fields =
        [
            "FLAG", "USD_ACTIVE_STATUS", "USD_ADDRESS", "USD_ALLOW_LOGIN", "USD_APPROVAL_PROCESS_REQ", "USD_APPROVER_MAILID",
            "USD_ASSIGNED_COMPANY", "USD_BOOK_TYPE", "USD_CODE", "USD_COMPANY_CODE", "USD_COST_CENTER", "USD_DOB", "USD_DOJ",
            "USD_EXCP_APP_MAIL", "USD_EXISTING_EMP_ID", "USD_FINANCIER", "USD_GENDER", "USD_LAST_NAME", "USD_MAILID",
            "USD_MIDDLENAME", "USD_MOBILENO", "USD_NAME", "USD_NEW_COMPANY_CODE", "USD_PASSWORD", "USD_PAX_TYPE", "USD_PROOFS",
            "USD_REPORTING_PERSON", "USD_SECRETARY_MAILID", "USD_SECRETARY_PROCESS_REQ", "USD_SECRETARY_RIGHTS", "USD_SUPER_USER",
            "USD_USER_TITLE", "USER_NAME", "USD_ICUSTID", "USD_NEW_ICUSTID"
        ];
        var o = new JsonObject();
        foreach (var f in fields) o[f] = "";
        return o;
    }

    /// <summary>Legacy title select: Mr/Mr. → "Mr.", Mrs/Mrs. → "Mrs.", Ms/Ms. → "Ms.", anything else unselected.</summary>
    public static string NormalizeTitle(string? title) => title switch
    {
        "Mr" or "Mr." => "Mr.",
        "Mrs" or "Mrs." => "Mrs.",
        "Ms" or "Ms." => "Ms.",
        _ => ""
    };

    /// <summary>DD-MMM-YYYY (sheet) → DD/MM/YYYY (legacy moment format). Unparseable values are passed through; the API rejects them.</summary>
    private static string LegacyDate(string value) => value == "" ? "" : DateHelper.ToSlashFormat(value) ?? value;

    private static string Proof(string name, string value) => value == "" ? "" : $"{name}|{value}|~";

    /// <summary>Legacy Approverdetbind(): up to three approvers, serialized as a JSON string inside the record.</summary>
    private static (string Json, bool Any) EmployeeApprovers(TemplateSchema s, UploadRecord r)
    {
        var list = new JsonArray();
        for (var n = 1; n <= 3; n++)
        {
            var approver = V(s, r, $"Approver{n}.Email");
            if (approver == "") continue;
            var a = EmptyApprover();
            a["APD_APPROVER"] = approver;
            a["APD_BEHALF_OF"] = V(s, r, $"Approver{n}.OnBehalf");
            a["APD_TYPE"] = V(s, r, $"Approver{n}.ApprovalType");
            a["APD_SERIAL"] = V(s, r, $"Approver{n}.Serial");
            a["APD_POLICIES"] = NonAlphaNumeric().Replace(V(s, r, $"Approver{n}.Policies"), ",");
            a["APD_LEVEL"] = n;   // APD_SERIAL: 1st / 2nd / 3rd approver
            list.Add(a);
        }
        return (list.ToJsonString(), list.Count > 0);
    }

    private static JsonObject EmptyApprover()
    {
        var a = new JsonObject();
        foreach (var f in new[] { "APD_APPROVER", "APD_BEHALF_OF", "APD_AUTO_ID", "APD_COMPANY_ID", "APD_EMP_CODE", "APD_EMP_MAILID",
                     "APD_POLICIES", "APD_PRODUCT", "APD_SERIAL", "APD_STATUS", "APD_TYPE", "APD_ICUST_ID", "APD_BOOKING_TYPE" })
            a[f] = "";
        return a;
    }

    // ---------------- PW / HWA: List<APPROVER_DETAILS> per row ----------------

    private static JsonArray ApproverRow(TemplateSchema s, string clientCode, UploadRecord r)
    {
        var row = new JsonArray();
        var isProductwise = s.Category == UploadCategory.PW;
        for (var g = 1; g <= TemplateSchemaFactory.ApproverGroupCount; g++)
        {
            var product = V(s, r, $"PW{g}.Products");
            foreach (var a in new[] { "A1", "A2" })
            {
                var approver = V(s, r, $"PW{g}.{a}.Email");
                if (approver == "" || product == "") continue; // legacy keeps a block only with approver and product
                var o = new JsonObject
                {
                    ["APD_STATUS"] = "1",
                    ["APD_EMP_MAILID"] = isProductwise ? V(s, r, "EmailId") : "",
                    ["APD_COMPANY_ID"] = clientCode,
                    ["APD_ICUST_ID"] = V(s, r, "CompanyId"),
                    ["APD_COST_CENTER"] = isProductwise ? "" : V(s, r, "LevelCode").ToUpperInvariant(),
                    ["APD_PRODUCT"] = product,
                    ["APD_APPROVER"] = approver,
                    ["APD_SERIAL"] = V(s, r, $"PW{g}.{a}.Serial").ToUpperInvariant(),
                    ["APD_BEHALF_OF"] = V(s, r, $"PW{g}.{a}.OnBehalf"),
                    ["APD_TYPE"] = V(s, r, $"PW{g}.{a}.ApprovalType").ToUpperInvariant(),
                    ["APD_POLICIES"] = V(s, r, $"PW{g}.{a}.Policies").ToUpperInvariant(),
                    ["APD_LEVEL"] = a == "A1" ? 1 : 2   // APD_SERIAL: First / Second Approver
                };
                // HWA has no Booking Type column: the legacy value was undefined and dropped by JSON.stringify.
                if (isProductwise) o["APD_BOOKING_TYPE"] = V(s, r, $"PW{g}.BookingType");
                row.Add(o);
            }
        }
        return row;
    }

    private static string V(TemplateSchema s, UploadRecord r, string key)
    {
        var i = s.IndexOf(key);
        return i < 0 ? "" : r[i] ?? "";
    }

    // ---------------- response ----------------

    /// <summary>
    /// Parses the API response: RESULT = successful keys joined by ","; ERRORMSG = "key~reason" entries joined by ",".
    /// Records whose key appears in neither list are Unknown and must be verified before any retry.
    /// </summary>
    public static IReadOnlyList<(RecordOutcome Outcome, string? Message)> ParseResult(IReadOnlyList<string> keys, string? result, string? errors)
    {
        var success = (result ?? "").TrimEnd(',').Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        var failures = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        string? lastKey = null;
        foreach (var part in (errors ?? "").TrimEnd(',').Split(',', StringSplitOptions.RemoveEmptyEntries))
        {
            var tilde = part.IndexOf('~');
            if (tilde < 0)
            {
                if (lastKey is not null) failures[lastKey] += "," + part; // reason text that itself contained a comma
                continue;
            }
            lastKey = part[..tilde].Trim();
            failures[lastKey] = part[(tilde + 1)..].Trim();
        }

        return keys.Select(k =>
            failures.TryGetValue(k, out var reason) ? (RecordOutcome.Failed, (string?)reason)
            : success.Contains(k) ? (RecordOutcome.Success, (string?)null)
            : (RecordOutcome.Unknown, (string?)"The service did not report a result for this record. Verify it before uploading again.")).ToList();
    }
}
