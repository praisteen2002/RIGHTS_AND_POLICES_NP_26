#nullable enable
using System.Diagnostics;
using ClosedXML.Excel;
using Employee_Management.Infrastructure;
using Employee_Management.Operations;
using Employee_Management.Operations.Configuration;
using Employee_Management.Operations.Helpers;
using Employee_Management.Operations.Models.Api;
using Employee_Management.Operations.Models.Corporate;
using Employee_Management.Operations.Models.Upload;
using Employee_Management.Operations.Models.Validation;
using Employee_Management.Operations.Services;
using Employee_Management.Operations.Services.Interfaces;
using Employee_Management.Operations.ViewModels;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;

namespace Employee_Management.Controllers
{
    /// <summary>
    /// Employee Bulk Upload, Update Employee and Transfer Employee (ported from ProfileCreationRBT EmployeeBulkUploadController): the three
    /// pages and the AJAX endpoints their scripts call, with the source's request / response shapes and error envelope
    /// ({success, data, error:{code, message, correlationId, details}}). Business logic lives in Operations/Services; this controller only
    /// maps HTTP. Every POST is anti-forgery checked (header RequestVerificationToken, EmployeeManagementSetup convention).
    /// </summary>
    [Authorize(Policy = EpPolicies.EmployeeAdmin)]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    [TypeFilter(typeof(EmployeeOperationsExceptionFilter))]
    public sealed class EmployeeOperationsController(
        ICorporateService corporates,
        IExcelTemplateService templates,
        EmployeeBulkUploadService uploads,
        UploadSubmissionService submissions,
        IUserContextService userContext,
        IOptions<UploadOptions> uploadOptions) : Controller
    {
        private const int MaxRequestBytes = 21 * 1024 * 1024;

        // ---------------------------------------------------------------- pages

        [HttpGet]
        public IActionResult Index() => RedirectToAction(nameof(BulkUpload));

        [HttpGet]
        public IActionResult BulkUpload() => Page("BulkUpload", "Employee Bulk Upload");

        [HttpGet]
        public IActionResult Update() => Page("Update", "Update Employee");

        [HttpGet]
        public IActionResult Transfer() => Page("Transfer", "Transfer Employee");

        private ViewResult Page(string page, string title)
        {
            ViewData["Title"] = title;
            return View(page, new EmployeeOperationsViewModel
            {
                Page = page,
                UserName = userContext.Current?.UserName ?? "",
                BulkBatchSize = uploadOptions.Value.SubmitBatchSize,
                MaxUploadSizeMB = uploadOptions.Value.MaxUploadSizeMB,
                MandatoryFields = uploadOptions.Value.MandatoryFields
            });
        }

        // ---------------------------------------------------------------- group / corporate

        [HttpGet]
        public async Task<IActionResult> GetGroups(CancellationToken ct) => Envelope(await corporates.GetGroupsAsync(ct));

        [HttpGet]
        public async Task<IActionResult> GetCorporates(string groupId, CancellationToken ct) => Envelope(await corporates.GetCorporatesAsync(groupId, ct));

        /// <summary>Corporate search box (Invite Employee, Update Employee): corporates whose name or code contains q, read from CBT per search.</summary>
        [HttpGet]
        public async Task<IActionResult> SearchCorporates(string? q, CancellationToken ct) => Envelope(await corporates.SearchCorporatesAsync(q ?? "", ct));

        [HttpGet]
        public async Task<IActionResult> GetCorporateDetails(string clientCode, CancellationToken ct) =>
            Envelope(await corporates.GetCorporateDetailsAsync(clientCode, ct));

        // ---------------------------------------------------------------- sample workbook

        [HttpGet]
        public async Task<IActionResult> DownloadSampleFormat(string clientCode, string? category, CancellationToken ct, string? destinationClientCode = null,
            string? module = null)
        {
            if (string.IsNullOrWhiteSpace(clientCode))
                return Envelope(ServiceResult<object>.Fail(ServiceErrors.Validation, "Please select a Group and Corporate before downloading the sample format."));
            if (!ReferenceCodeHelper.TryParseCategory(category, out var cat))
                return Envelope(ServiceResult<object>.Fail(ServiceErrors.Validation, "Please select an upload type before downloading the sample format."));

            var corp = await corporates.GetAuthorizedCorporateAsync(clientCode, ct);
            if (!corp.Success) return Envelope(corp);

            // Update Employee / Transfer Employee: their own legacy UT workbook (a transfer's codes are the destination's). The Update tab's
            // Hierarchy Only and Hierarchy Wise Approver types use the same workbook (their sheets are identical to the bulk upload's).
            var updateModule = string.Equals(module, "update", StringComparison.OrdinalIgnoreCase) && cat is UploadCategory.H or UploadCategory.HWA;
            // Transfer Employee: its five types (TEH, TE, TH and the source-corporate UES / HWA) share the transfer workbook of the selected route.
            var transferModule = string.Equals(module, "transfer", StringComparison.OrdinalIgnoreCase) && (cat.IsTransfer() || cat is UploadCategory.UES or UploadCategory.HWA);
            if (cat.IsOperation() || updateModule || transferModule)
            {
                CorporateRecord? destination = null;
                if (cat.IsTransfer() || transferModule)
                {
                    var dest = await uploads.AuthorizedDestinationAsync(corp.Value!, destinationClientCode, ct);
                    if (!dest.Success) return Envelope(dest);
                    destination = dest.Value;
                }
                try
                {
                    var reference = await corporates.GetReferenceDataAsync(destination ?? corp.Value!, ct);
                    var sourceReference = destination is null ? null : await corporates.GetReferenceDataAsync(corp.Value!, ct);
                    var bytes = templates.CreateOperationWorkbook(cat, corp.Value!, reference, destination, sourceReference);
                    var name = destination is null ? $"UpdateEmployee_{SafeName(corp.Value!.ClientCode)}_{cat}.xlsx"
                        : $"TransferEmployee_{SafeName(corp.Value!.ClientCode)}_to_{SafeName(destination.ClientCode)}_{cat}.xlsx";
                    return ExcelFile(bytes, name);
                }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    return Envelope(ServiceResult<object>.Fail("DOWNLOAD_FAILED", "The sample format could not be generated. Please try again."));
                }
            }
            try
            {
                var reference = await corporates.GetReferenceDataAsync(corp.Value!, ct);
                var bytes = templates.CreateSampleWorkbook(corp.Value!, reference, cat);
                if (bytes is not { Length: > 0 })
                    return Envelope(ServiceResult<object>.Fail("DOWNLOAD_FAILED", "The sample format could not be generated. Please try again."));
                return ExcelFile(bytes, $"EmployeeBulkUpload_{SafeName(corp.Value!.ClientCode)}_{cat}.xlsx");
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                return Envelope(ServiceResult<object>.Fail("DOWNLOAD_FAILED", "The sample format could not be generated. Please try again."));
            }
        }

        // ---------------------------------------------------------------- upload, preview, edit

        [HttpPost]
        [RequestSizeLimit(MaxRequestBytes)]
        [RequestFormLimits(MultipartBodyLengthLimit = MaxRequestBytes)]
        [EnableRateLimiting(EpPolicies.RateLimitUploads)]
        public async Task<IActionResult> UploadExcel(IFormFile? file, string clientCode, string category, CancellationToken ct,
            string? destinationClientCode = null, string? module = null)
        {
            if (file is null || file.Length == 0)
                return Envelope(ServiceResult<object>.Fail(ServiceErrors.Validation, "Please choose an Excel workbook to upload."));
            // Transfer Employee's Active/Inactive, Allow Login and Hierarchy Wise Approver act on the source corporate (legacy Transfer mode):
            // the selected route is checked like a transfer's, then the destination is not used.
            if (string.Equals(module, "transfer", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrWhiteSpace(destinationClientCode)
                && ReferenceCodeHelper.TryParseCategory(category, out var cat) && cat is UploadCategory.UES or UploadCategory.HWA)
            {
                var corp = await corporates.GetAuthorizedCorporateAsync(clientCode, ct);
                if (!corp.Success) return Envelope(corp);
                var dest = await uploads.AuthorizedDestinationAsync(corp.Value!, destinationClientCode, ct);
                if (!dest.Success) return Envelope(dest);
                destinationClientCode = null;
            }
            return Envelope(await uploads.UploadAsync(file, clientCode, category, ct, destinationClientCode));
        }

        [HttpPost]
        public async Task<IActionResult> ApplyHeaderCorrection([FromBody] UploadIdRequest req, CancellationToken ct) =>
            Envelope(await uploads.ApplyHeaderOffsetAsync(req.UploadId, ct));

        [HttpGet]
        public IActionResult GetUploadSession(Guid uploadId) => Envelope(uploads.GetSession(uploadId));

        [HttpGet]
        public IActionResult GetPreview([FromQuery] PreviewQuery query) => Envelope(uploads.GetPreview(query));

        /// <summary>Excel report of the current validation issues. Read-only: reuses the session and preview data (sensitive values stay masked).</summary>
        [HttpGet]
        public IActionResult DownloadErrorReport(Guid uploadId)
        {
            var session = uploads.GetSession(uploadId);
            if (!session.Success) return Envelope(session);

            using var wb = new XLWorkbook();
            var ws = wb.AddWorksheet("Error Report");
            string[] headers = ["Excel Row", "Record Status", "Column", "Column Name", "Value", "Severity", "Error Code", "Message", "Suggestion"];
            for (var i = 0; i < headers.Length; i++) ws.Cell(1, i + 1).Value = headers[i];
            var r = 2;

            foreach (var f in session.Value!.FileIssues)
                WriteIssue(ws, r++, "File", f, null);

            for (var page = 1; ; page++)
            {
                var result = uploads.GetPreview(new PreviewQuery { UploadId = uploadId, Page = page, PageSize = 250 });
                if (!result.Success) return Envelope(result);
                foreach (var row in result.Value!.Rows)
                    foreach (var issue in row.Issues)
                        WriteIssue(ws, r++, row.Status, issue, row.Cells.FirstOrDefault(c => c.I == issue.ColumnIndex)?.V);
                if (page >= result.Value.TotalPages) break;
            }

            var header = ws.Range(1, 1, 1, headers.Length);
            header.Style.Font.Bold = true;
            header.Style.Fill.BackgroundColor = XLColor.FromHtml("#EEEDFE");
            ws.SheetView.FreezeRows(1);
            if (r > 2) ws.Range(1, 1, r - 1, headers.Length).SetAutoFilter();
            ws.Columns().AdjustToContents(1, Math.Min(r, 500), 8, 60);

            using var ms = new MemoryStream();
            wb.SaveAs(ms);
            var name = SafeName(Path.GetFileNameWithoutExtension(session.Value.FileName));
            return ExcelFile(ms.ToArray(), $"EmployeeBulkUpload_ErrorReport_{(name.Length > 0 ? name : "Upload")}.xlsx");
        }

        private static void WriteIssue(IXLWorksheet ws, int r, string status, ValidationIssue i, string? value)
        {
            ws.Cell(r, 1).Value = i.RowNumber > 0 ? i.RowNumber : "";
            ws.Cell(r, 2).Value = status;
            ws.Cell(r, 3).Value = i.ColumnLetter ?? "";
            ws.Cell(r, 4).Value = i.ColumnName ?? "";
            ws.Cell(r, 5).Value = value ?? "";
            ws.Cell(r, 6).Value = i.Severity.ToString();
            ws.Cell(r, 7).Value = i.ErrorCode;
            ws.Cell(r, 8).Value = i.Message;
            ws.Cell(r, 9).Value = i.Suggestion ?? "";
        }

        [HttpGet]
        public IActionResult LocateError(Guid uploadId, int currentRow, bool forward = true, int pageSize = 25) =>
            Envelope(uploads.LocateError(uploadId, currentRow, forward, pageSize));

        [HttpPost]
        public async Task<IActionResult> UpdatePreviewRecord([FromBody] UpdateCellRequest req, CancellationToken ct) =>
            Envelope(await uploads.UpdateCellAsync(req, ct));

        [HttpPost]
        public async Task<IActionResult> UndoEdit([FromBody] UploadIdRequest req, CancellationToken ct) =>
            Envelope(await uploads.UndoAsync(req.UploadId, ct));

        [HttpPost]
        public async Task<IActionResult> Revalidate([FromBody] UploadIdRequest req, CancellationToken ct) =>
            Envelope(await uploads.RevalidateAsync(req.UploadId, ct));

        [HttpPost]
        public IActionResult ResetUpload([FromBody] UploadIdRequest req) =>
            Json(ApiEnvelope.Ok(new { reset = uploads.Reset(req.UploadId) }));

        // ---------------------------------------------------------------- final upload (batches to CBT employee-operations)

        [HttpPost]
        public async Task<IActionResult> StartUpload([FromBody] SubmitRequest req, CancellationToken ct) =>
            Envelope(await submissions.StartAsync(req, ct));

        [HttpPost]
        public async Task<IActionResult> SubmitBatch([FromBody] SubmitBatchRequest req, CancellationToken ct) =>
            Envelope(await submissions.SubmitBatchAsync(req, ct));

        [HttpPost]
        public async Task<IActionResult> CancelUpload([FromBody] UploadIdRequest req, CancellationToken ct) =>
            Envelope(await submissions.CancelAsync(req, ct));

        [HttpGet]
        public IActionResult GetUploadResults(Guid uploadId, int page = 1, int pageSize = 250, string? search = null, string? outcome = null) =>
            Envelope(submissions.GetResults(uploadId, page, pageSize, search, outcome));

        // ---------------------------------------------------------------- helpers

        private IActionResult Envelope<T>(ServiceResult<T> result)
        {
            if (result.Success) return Json(ApiEnvelope.Ok(result.Value));
            var status = result.ErrorCode switch
            {
                ServiceErrors.Forbidden => 403,
                ServiceErrors.NotFound => 404,
                ServiceErrors.Validation => 400,
                ServiceErrors.Conflict => 409,
                ServiceErrors.Timeout => 504,
                _ => 503
            };
            var correlation = Activity.Current?.Id ?? HttpContext.TraceIdentifier;
            return StatusCode(status, ApiEnvelope.Fail(result.ErrorCode ?? "ERROR", result.ErrorMessage ?? "The request failed.", correlation));
        }

        private FileContentResult ExcelFile(byte[] bytes, string name)
        {
            Response.Headers.CacheControl = "no-store";
            return File(bytes, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", name);
        }

        private static string SafeName(string value) => new(value.Where(char.IsLetterOrDigit).Take(40).ToArray());
    }
}
