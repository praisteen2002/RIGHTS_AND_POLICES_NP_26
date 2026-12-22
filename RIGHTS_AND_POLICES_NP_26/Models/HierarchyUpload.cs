using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Xml;

namespace Rights_And_Polices.Models
{
    // ======================================================================
    // Hierarchy Creation: bulk upload (CSV / XLSX) and downloads, migrated from HIERARCHY_CONFIG_NP6 (HierarchyUploadController,
    // HierarchyImportService). The original kept upload jobs in its own tables (BulkUploadJobs / Rows / Errors); here nothing is stored
    // by this app: the file is read in memory, checked against what the CBT service returns for the selection, and the valid rows are
    // saved by ONE service call (api/user/corporate-hierarchy/manage INSERT, all or nothing), the same call as the screen's Save.
    // Rows marked inactive are then switched off one by one (UPDATE action TOGGLE). Downloads read the levels through the service.
    // ======================================================================

    public static partial class HierarchyStore
    {
        public static readonly string[] UploadHeaders = { "HierarchyName", "LevelName", "LevelCode", "EmailId", "IsActive" };
        public const long MaxUploadBytes = 10L * 1024 * 1024;
        static readonly int[] UploadWidths = { 22, 32, 14, 40, 10 };

        static readonly Dictionary<string, string> HeaderAliases = new Dictionary<string, string>
        {
            { "hierarchyname", "HierarchyName" }, { "hierarchy", "HierarchyName" },
            { "levelname", "LevelName" }, { "name", "LevelName" },
            { "levelcode", "LevelCode" }, { "code", "LevelCode" },
            { "emailid", "EmailId" }, { "email", "EmailId" }, { "emailids", "EmailId" },
            { "isactive", "IsActive" }, { "active", "IsActive" }, { "status", "IsActive" }
        };   // any other column is ignored

        /// <summary>One data row of an upload with its outcome: valid (to add), skipped (already there) or invalid (Errors).</summary>
        class UpRow
        {
            public int RowNo;
            public string HierarchyName, LevelName, LevelCode, EmailId;
            public bool IsActive = true;
            public HmMaster Master;   // null: a new hierarchy (created by the save)
            public readonly Dictionary<string, string> Errors = new Dictionary<string, string>();
            public string SkipReason;
            public bool Valid { get { return Errors.Count == 0 && SkipReason == null; } }
            public bool Skipped { get { return Errors.Count == 0 && SkipReason != null; } }
            public void Err(string col, string msg) { if (!Errors.ContainsKey(col)) Errors[col] = msg; }
        }

        class UpCheck
        {
            public string FileName, FileType;
            public List<UpRow> Rows;
            public HmScope Scope;
        }

        static string NormHeader(string h) { return new string((h ?? "").Where(char.IsLetterOrDigit).ToArray()).ToLowerInvariant(); }

        /// <summary>The sheet of an uploaded file (base64 content of an .xlsx or .csv); a 422 when it cannot be read.</summary>
        static List<string[]> ReadUpload(string fileName, string content, out string fileType)
        {
            fileName = Path.GetFileName((fileName ?? "").Trim());
            var ext = (Path.GetExtension(fileName) ?? "").ToLowerInvariant();
            fileType = ext.TrimStart('.');
            if (string.IsNullOrWhiteSpace(content)) throw new HierarchyError(422, "Select an Excel (.xlsx) or CSV file.", new Dictionary<string, string> { { "file", "Select a file." } });
            if (ext != ".xlsx" && ext != ".csv") throw new HierarchyError(422, "Unsupported file type. Upload an .xlsx or .csv file.", new Dictionary<string, string> { { "file", "Use .xlsx or .csv." } });
            if (content.Length > MaxUploadBytes / 3 * 4 + 8) throw new HierarchyError(422, "The file is too large. The maximum size is 10 MB.");
            byte[] bytes;
            try { bytes = Convert.FromBase64String(content); }
            catch (FormatException) { throw new HierarchyError(422, "The file could not be read. Select it again."); }
            if (bytes.Length == 0) throw new HierarchyError(422, "The file is empty.");
            if (bytes.Length > MaxUploadBytes) throw new HierarchyError(422, "The file is too large. The maximum size is 10 MB.");
            try
            {
                using (var ms = new MemoryStream(bytes))
                {
                    if (ext == ".xlsx")
                    {
                        if (bytes.Length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) throw new HierarchyError(422, "The file is not a valid Excel workbook (.xlsx).");
                        return Spreadsheet.ReadXlsx(ms);
                    }
                    if (bytes.Take(8192).Any(b => b == 0)) throw new HierarchyError(422, "The file is not a valid CSV text file.");
                    return Spreadsheet.ReadCsv(ms);
                }
            }
            catch (Exception ex) when (ex is InvalidDataException || ex is XmlException)
            {
                throw new HierarchyError(422, "The file could not be read. Make sure it is a valid, unprotected .xlsx or UTF-8 .csv file.");
            }
        }

        /// <summary>Reads and checks an upload for the selection: format rules (same as the screen), Hierarchy Master, and duplicates against the
        /// saved levels of every corporate of the selection and against the earlier rows of the file.</summary>
        static UpCheck CheckUpload(string type, int? corporateId, int? groupId, string fileName, string content)
        {
            string fileType;
            var sheet = ReadUpload(fileName, content, out fileType);
            if (sheet.Count == 0) throw new HierarchyError(422, "The file is empty.");

            // ---- header
            var header = sheet[0];
            var col = new Dictionary<string, int>();
            for (var i = 0; i < header.Length; i++)
            {
                string canonical;
                if (HeaderAliases.TryGetValue(NormHeader(header[i]), out canonical) && !col.ContainsKey(canonical)) col[canonical] = i;
            }
            var missing = new[] { "HierarchyName", "LevelName", "LevelCode" }.Where(h => !col.ContainsKey(h)).ToList();
            if (missing.Count > 0)
                throw new HierarchyError(422, "Invalid template: missing column(s) " + string.Join(", ", missing) + ". Download the upload template for the expected format.");
            Func<string[], string, string> cell = (r, c) =>
            {
                int idx;
                if (!col.TryGetValue(c, out idx) || idx >= r.Length || r[idx] == null) return null;
                var s = r[idx].Trim();
                return s.Length == 0 ? null : s;
            };

            // ---- rows (row numbers as in the spreadsheet: the header is row 1)
            var rows = new List<UpRow>();
            for (var i = 1; i < sheet.Count; i++)
            {
                var r = sheet[i];
                if (r.All(string.IsNullOrWhiteSpace)) continue;
                if (rows.Count >= MaxSave) throw new HierarchyError(422, "The file has more than " + MaxSave.ToString("N0") + " rows. Split it into smaller files.");
                var row = new UpRow { RowNo = i + 1, HierarchyName = CleanName(cell(r, "HierarchyName")), LevelName = CleanName(cell(r, "LevelName")), LevelCode = cell(r, "LevelCode") };
                if (row.HierarchyName == null) row.Err("HierarchyName", "Hierarchy Name is required.");
                else if (row.HierarchyName.Length > MasterNameMax) row.Err("HierarchyName", "Hierarchy Name must not exceed " + MasterNameMax + " characters.");
                string n = row.LevelName, c2 = row.LevelCode, e = cell(r, "EmailId");
                var errs = new Dictionary<string, string>();
                CheckLevel("", ref n, ref c2, ref e, errs);
                row.LevelName = n; row.LevelCode = c2 == "" ? null : c2; row.EmailId = e;
                if (errs.ContainsKey("levelName")) row.Err("LevelName", errs["levelName"]);
                if (errs.ContainsKey("levelCode")) row.Err("LevelCode", errs["levelCode"]);
                if (errs.ContainsKey("emailId")) row.Err("EmailId", errs["emailId"]);
                var act = cell(r, "IsActive");
                if (act != null)
                {
                    var a = act.ToLowerInvariant();
                    if (a == "y" || a == "yes" || a == "true" || a == "1" || a == "active") row.IsActive = true;
                    else if (a == "n" || a == "no" || a == "false" || a == "0" || a == "inactive") row.IsActive = false;
                    else row.Err("IsActive", "IsActive must be Yes / No, True / False or 1 / 0.");
                }
                rows.Add(row);
            }
            if (rows.Count == 0) throw new HierarchyError(422, "The file does not contain any data rows.");

            // ---- the selection and Hierarchy Master, through the service
            var masterList = LoadMasters();
            var masters = MasterMap(masterList);
            var sc = Scope(type, corporateId, groupId);
            if (sc.Clients.Count == 0)
                throw new HierarchyError(422, sc.IsGroup ? "The group has no active corporate. Choose a corporate to add hierarchies." : "Unknown corporate. Reload the page and try again.");

            // an existing hierarchy is reused (its spelling); a new name is created by the save, one spelling per name
            var newNames = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var row in rows.Where(x => x.HierarchyName != null && !x.Errors.ContainsKey("HierarchyName")))
            {
                var m = masterList.FirstOrDefault(x => Same(x.Name, row.HierarchyName));
                if (m == null)
                {
                    string first;
                    if (newNames.TryGetValue(row.HierarchyName, out first)) row.HierarchyName = first; else newNames[row.HierarchyName] = row.HierarchyName;
                    continue;
                }
                row.Master = m;
                row.HierarchyName = m.Name;
                if (!m.IsActive) row.Err("HierarchyName", "'" + m.Name + "' is inactive in Hierarchy Master.");
            }

            // ---- duplicates: a level code once per corporate (any hierarchy), a level name once per hierarchy.
            //      Same hierarchy, code and name as a saved level (of every corporate) or an earlier row → skipped, not an error.
            var many = sc.Clients.Count > 1;
            var seen = new Dictionary<string, UpRow>(StringComparer.OrdinalIgnoreCase);
            foreach (var row in rows)
            {
                if (row.Errors.Count > 0) continue;
                var hk = row.Master != null ? "#" + row.Master.Id : "n:" + row.HierarchyName.ToLowerInvariant();
                var byCode = sc.AllRows.Where(l => Same(l.Code, row.LevelCode)).ToList();
                if (byCode.Count > 0)
                {
                    var exact = row.Master != null && byCode.All(l => l.MasterId == row.Master.Id && Same(l.Name, row.LevelName))
                                && byCode.Select(l => l.ClientId).Distinct(StringComparer.OrdinalIgnoreCase).Count() >= sc.Clients.Count;
                    if (exact) { row.SkipReason = "Already exists in " + row.HierarchyName + "."; continue; }
                    var b = byCode[0];
                    HmMaster bm;
                    var where = masters.TryGetValue(b.MasterId, out bm) ? bm.Name : b.MasterId;
                    row.Err("LevelCode", "Level code '" + row.LevelCode + "' is already used" + (many ? " for corporate " + b.ClientId : "") + " by '" + b.Name + "' in " + where + ".");
                    continue;
                }
                if (row.Master != null)
                {
                    var byName = sc.AllRows.FirstOrDefault(l => l.MasterId == row.Master.Id && Same(l.Name, row.LevelName));
                    if (byName != null)
                    {
                        row.Err("LevelName", "Level name '" + row.LevelName + "' already exists in " + row.HierarchyName + (many ? " for corporate " + byName.ClientId : "") + " (code '" + byName.Code + "').");
                        continue;
                    }
                }
                UpRow prev;
                if (seen.TryGetValue("c|" + row.LevelCode, out prev))
                {
                    if (prev.HierarchyName == row.HierarchyName && Same(prev.LevelName, row.LevelName)) row.SkipReason = "Duplicate of row " + prev.RowNo + ".";
                    else row.Err("LevelCode", "Level code '" + row.LevelCode + "' is already used on row " + prev.RowNo + ".");
                    continue;
                }
                if (seen.TryGetValue(hk + "|n|" + row.LevelName, out prev)) { row.Err("LevelName", "Level name '" + row.LevelName + "' is already used on row " + prev.RowNo + " for " + row.HierarchyName + "."); continue; }
                seen["c|" + row.LevelCode] = row;
                seen[hk + "|n|" + row.LevelName] = row;
            }
            return new UpCheck { FileName = Path.GetFileName((fileName ?? "").Trim()), FileType = fileType, Rows = rows, Scope = sc };
        }

        static Dictionary<string, object> UpRowDto(UpRow r)
        {
            return new Dictionary<string, object>
            {
                { "rowNo", r.RowNo }, { "hierarchyName", r.HierarchyName }, { "levelName", r.LevelName }, { "levelCode", r.LevelCode }, { "emailId", r.EmailId },
                { "isActive", r.IsActive }, { "isNewHierarchy", r.Master == null && r.HierarchyName != null },
                { "status", r.Valid ? "valid" : r.Skipped ? "skipped" : "invalid" },
                { "message", r.Valid ? null : r.Skipped ? r.SkipReason : string.Join(" ", r.Errors.Values) },
                { "errors", r.Errors.ToDictionary(kv => kv.Key, kv => kv.Value) }
            };
        }

        /// <summary>Validates an upload and returns every row with its outcome; nothing is saved.</summary>
        public static object UploadPreview(string type, int? corporateId, int? groupId, string fileName, string content)
        {
            var u = CheckUpload(type, corporateId, groupId, fileName, content);
            var valid = u.Rows.Where(r => r.Valid).ToList();
            return new
            {
                fileName = u.FileName, fileType = u.FileType,
                totalRows = u.Rows.Count, validRows = valid.Count, skippedRows = u.Rows.Count(r => r.Skipped), invalidRows = u.Rows.Count(r => !r.Valid && !r.Skipped),
                inactiveRows = valid.Count(r => !r.IsActive),
                corporates = u.Scope.Clients.Count,
                newHierarchies = valid.Where(r => r.Master == null).Select(r => r.HierarchyName).Distinct(StringComparer.OrdinalIgnoreCase).ToList(),
                rows = u.Rows.Select(UpRowDto).ToList()
            };
        }

        /// <summary>
        /// Checks the file again (the data may have changed since the preview) and saves its valid rows in one service call, all or nothing;
        /// skipped and invalid rows are left out. Rows marked inactive are then switched off.
        /// </summary>
        public static object UploadImport(string type, int? corporateId, int? groupId, string fileName, string content)
        {
            var u = CheckUpload(type, corporateId, groupId, fileName, content);
            var valid = u.Rows.Where(r => r.Valid).ToList();
            if (valid.Count == 0) throw new HierarchyError(422, "There are no valid rows to import.");
            var send = valid.Select(r => new
            {
                masterId = r.Master == null ? null : r.Master.Id,
                masterName = r.Master == null ? r.HierarchyName : null,
                code = r.LevelCode, name = r.LevelName, email = r.EmailId
            }).ToArray();
            List<string> created = null;
            var sc = u.Scope;
            Service(() => CbtService.SaveHierarchyLevels(sc.CorporateId, sc.GroupId, send, out created), k =>
            {
                // items[i].field of the service → the row of the file
                var m = Regex.Match(k, @"^items\[(\d+)\]\.?(.*)$");
                int i;
                return m.Success && int.TryParse(m.Groups[1].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out i) && i < valid.Count
                    ? "row" + valid[i].RowNo.ToString(CultureInfo.InvariantCulture) + (m.Groups[2].Value.Length > 0 ? "." + m.Groups[2].Value : "") : k;
            });

            // rows marked inactive: switch the saved level off (for a group, TOGGLE changes the same level of every corporate)
            var inactive = valid.Where(r => !r.IsActive).ToList();
            int off = 0, offFailed = 0;
            if (inactive.Count > 0)
            {
                var after = MasterMap(LoadMasters());
                var sc2 = Scope(type, corporateId, groupId);
                foreach (var r in inactive)
                {
                    var masterId = r.Master != null ? r.Master.Id : after.Values.Where(m => Same(m.Name, r.HierarchyName)).Select(m => m.Id).FirstOrDefault();
                    var lvl = sc2.Levels.FirstOrDefault(l => l.MasterId == masterId && Same(l.Code, r.LevelCode));
                    if (lvl == null || !lvl.IsActive) continue;
                    try { CbtService.HierarchyAction("UPDATE", Act(sc2, "TOGGLE", new { levelId = lvl.Id })); off++; }
                    catch (ServiceException ex) when (ex.Status == 400 || ex.Status == 404 || ex.Status == 409) { offFailed++; }
                }
            }
            return new
            {
                insertedCount = valid.Count, skippedCount = u.Rows.Count(r => r.Skipped), invalidCount = u.Rows.Count(r => !r.Valid && !r.Skipped),
                inactiveCount = off, inactiveFailed = offFailed, createdHierarchies = created ?? new List<string>()
            };
        }

        // ------------------------------------------------------------------ downloads

        /// <summary>A download: its file name, content type and bytes.</summary>
        public class FileOut
        {
            public string Name, ContentType;
            public byte[] Bytes;
        }

        static FileOut Sheet(string baseName, string format, string sheet, IList<string> headers, IEnumerable<object[]> rows, int[] widths)
        {
            var safe = new string((baseName ?? "download").Where(ch => char.IsLetterOrDigit(ch) || ch == '-' || ch == '_').ToArray());
            if (Same(format, "csv")) return new FileOut { Name = safe + ".csv", ContentType = "text/csv", Bytes = Spreadsheet.WriteCsv(headers, rows) };
            return new FileOut
            {
                Name = safe + ".xlsx", ContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                Bytes = Spreadsheet.WriteXlsx(sheet, headers, rows, widths)
            };
        }

        /// <summary>The upload template with sample rows (level codes of at most 3 characters, as the screen allows).</summary>
        public static FileOut UploadTemplate(string format)
        {
            var rows = new List<object[]>
            {
                new object[] { "Location", "India", "IN", "india.admin@example.com", "Yes" },
                new object[] { "Location", "Chennai", "CHN", "chennai.office@example.com", "Yes" },
                new object[] { "Location", "Bengaluru", "BLR", null, "Yes" },
                new object[] { "Department", "Finance", "FIN", "finance@example.com; accounts@example.com", "Yes" },
                new object[] { "Department", "Accounts Payable", "FAP", null, "No" }
            };
            return Sheet("hierarchy-upload-template", format, "Template", UploadHeaders, rows, UploadWidths);
        }

        /// <summary>Every level of the selection (for a group: the levels every corporate has), in the upload layout, hierarchy by hierarchy.</summary>
        public static FileOut DownloadLevels(string type, int? corporateId, int? groupId, string format)
        {
            var masters = MasterMap(LoadMasters());
            var sc = Scope(type, corporateId, groupId);
            var order = SectionRows(sc, masters).Select(s => (string)s["hierarchyId"]).ToList();
            var rows = sc.Levels
                .OrderBy(l => order.IndexOf(l.MasterId)).ThenBy(l => l.Rcode)
                .Select(l => new object[] { masters.ContainsKey(l.MasterId) ? masters[l.MasterId].Name : l.MasterId, l.Name, l.Code, l.Email, l.IsActive })
                .ToList();
            string code = null;
            if (sc.IsGroup) { var g = groupId; code = DataStore.Read(d => d.Groups.Where(x => x.Id == g).Select(x => x.Code ?? x.Name).FirstOrDefault()); }
            else { var c = corporateId; code = DataStore.Read(d => d.Corporates.Where(x => x.Id == c).Select(x => x.Code ?? x.Name).FirstOrDefault()); }
            var name = "hierarchy-" + (sc.IsGroup ? "group-" : "") + (code ?? (sc.IsGroup ? groupId : corporateId).ToString()) + "-" + DateTime.Now.ToString("yyyyMMdd-HHmm", CultureInfo.InvariantCulture);
            return Sheet(name, format, "Hierarchy", UploadHeaders, rows, UploadWidths);
        }
    }
}
