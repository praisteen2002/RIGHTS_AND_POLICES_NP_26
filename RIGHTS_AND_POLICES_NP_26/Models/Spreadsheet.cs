using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Xml;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Dependency-free CSV and XLSX (Office Open XML) reader / writer for the Hierarchy Creation upload and download
    /// (migrated from HIERARCHY_CONFIG_NP6 Infrastructure/Spreadsheet.cs). Works on bytes in memory only: nothing is stored.
    /// </summary>
    public static class Spreadsheet
    {
        /// <summary>Zip-bomb guard: the largest worksheet (uncompressed) that is read.</summary>
        public const long MaxUncompressedSheetBytes = 50L * 1024 * 1024;

        // ------------------------------------------------------------------ CSV

        public static List<string[]> ReadCsv(Stream stream)
        {
            var rows = new List<string[]>();
            using (var reader = new StreamReader(stream, Encoding.UTF8, true))
            {
                var row = new List<string>();
                var field = new StringBuilder();
                bool inQuotes = false, fieldStarted = false;
                int c;
                while ((c = reader.Read()) != -1)
                {
                    var ch = (char)c;
                    if (inQuotes)
                    {
                        if (ch == '"')
                        {
                            if (reader.Peek() == '"') { field.Append('"'); reader.Read(); }
                            else inQuotes = false;
                        }
                        else field.Append(ch);
                        continue;
                    }
                    if (ch == '"' && field.Length == 0) { inQuotes = true; fieldStarted = true; }
                    else if (ch == ',') { row.Add(field.ToString()); field.Clear(); fieldStarted = false; }
                    else if (ch == '\r') { /* handled by \n */ }
                    else if (ch == '\n')
                    {
                        row.Add(field.ToString()); field.Clear(); fieldStarted = false;
                        rows.Add(row.ToArray()); row = new List<string>();
                    }
                    else { field.Append(ch); fieldStarted = true; }
                }
                if (fieldStarted || field.Length > 0 || row.Count > 0)
                {
                    row.Add(field.ToString());
                    rows.Add(row.ToArray());
                }
            }
            return rows;
        }

        public static byte[] WriteCsv(IList<string> headers, IEnumerable<object[]> rows)
        {
            var sb = new StringBuilder();
            sb.Append(string.Join(",", headers.Select(CsvCell))).Append("\r\n");
            foreach (var r in rows) sb.Append(string.Join(",", r.Select(v => CsvCell(Format(v))))).Append("\r\n");
            var preamble = Encoding.UTF8.GetPreamble();
            var body = Encoding.UTF8.GetBytes(sb.ToString());
            var all = new byte[preamble.Length + body.Length];
            Buffer.BlockCopy(preamble, 0, all, 0, preamble.Length);
            Buffer.BlockCopy(body, 0, all, preamble.Length, body.Length);
            return all;
        }

        static string CsvCell(string v)
        {
            if (v == null) return "";
            // neutralise spreadsheet formula injection
            if (v.Length > 0 && "=+@\t\r".IndexOf(v[0]) >= 0) v = "'" + v;
            if (v.IndexOfAny(new[] { ',', '"', '\n', '\r' }) >= 0) return "\"" + v.Replace("\"", "\"\"") + "\"";
            return v;
        }

        static string Format(object v)
        {
            if (v == null) return "";
            if (v is bool) return (bool)v ? "Yes" : "No";
            if (v is DateTime) return ((DateTime)v).ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);
            return Convert.ToString(v, CultureInfo.InvariantCulture);
        }

        // ------------------------------------------------------------------ XLSX

        public static List<string[]> ReadXlsx(Stream stream)
        {
            using (var zip = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                var shared = ReadSharedStrings(zip);
                var entry = zip.GetEntry(FirstSheetPath(zip));
                if (entry == null) throw new InvalidDataException("The workbook does not contain a worksheet.");
                if (entry.Length > MaxUncompressedSheetBytes) throw new InvalidDataException("The worksheet is too large.");

                var rows = new List<string[]>();
                var settings = new XmlReaderSettings { IgnoreWhitespace = false, DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
                using (var es = entry.Open())
                using (var xr = XmlReader.Create(es, settings))
                {
                    List<string> current = null;
                    var lastRowIndex = 0;
                    while (xr.Read())
                    {
                        if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "row")
                        {
                            int rIndex;
                            if (!int.TryParse(xr.GetAttribute("r"), NumberStyles.Integer, CultureInfo.InvariantCulture, out rIndex)) rIndex = lastRowIndex + 1;
                            // keep row numbers aligned with Excel (fill skipped rows)
                            while (lastRowIndex + 1 < rIndex) { rows.Add(new string[0]); lastRowIndex++; }
                            current = new List<string>();
                            lastRowIndex = rIndex;
                            if (xr.IsEmptyElement) { rows.Add(current.ToArray()); current = null; }
                        }
                        else if (xr.NodeType == XmlNodeType.EndElement && xr.LocalName == "row" && current != null)
                        {
                            rows.Add(current.ToArray());
                            current = null;
                        }
                        else if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "c" && current != null)
                        {
                            var refAttr = xr.GetAttribute("r");
                            var type = xr.GetAttribute("t");
                            var col = refAttr != null ? ColumnIndex(refAttr) : current.Count;
                            var value = ReadCellValue(xr, type, shared);
                            if (col > 16383) continue;   // beyond Excel's last column
                            while (current.Count < col) current.Add("");
                            if (current.Count == col) current.Add(value); else current[col] = value;
                        }
                    }
                }
                return rows;
            }
        }

        static string ReadCellValue(XmlReader xr, string type, List<string> shared)
        {
            if (xr.IsEmptyElement) return "";
            string raw = null;
            var sb = new StringBuilder();
            var depth = xr.Depth;
            while (xr.Read())
            {
                if (xr.NodeType == XmlNodeType.EndElement && xr.Depth == depth) break;
                if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "v") raw = xr.ReadElementContentAsString();
                else if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "t") sb.Append(xr.ReadElementContentAsString());
                if (xr.NodeType == XmlNodeType.EndElement && xr.Depth == depth) break;
            }
            switch (type)
            {
                case "s":
                    int idx;
                    return int.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out idx) && idx >= 0 && idx < shared.Count ? shared[idx] : "";
                case "inlineStr": return sb.ToString();
                case "b": return raw == "1" ? "TRUE" : "FALSE";
                default:
                    if (raw == null) return sb.ToString();
                    double d;
                    if (double.TryParse(raw, NumberStyles.Float, CultureInfo.InvariantCulture, out d) && Math.Abs(d % 1) < 1e-9 && Math.Abs(d) < 1e15)
                        return ((long)d).ToString(CultureInfo.InvariantCulture);
                    return raw;
            }
        }

        static List<string> ReadSharedStrings(ZipArchive zip)
        {
            var list = new List<string>();
            var entry = zip.GetEntry("xl/sharedStrings.xml");
            if (entry == null) return list;
            if (entry.Length > MaxUncompressedSheetBytes) throw new InvalidDataException("The workbook is too large.");
            var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
            using (var es = entry.Open())
            using (var xr = XmlReader.Create(es, settings))
            {
                StringBuilder sb = null;
                var inRPh = false;
                while (xr.Read())
                {
                    if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "si") { sb = new StringBuilder(); if (xr.IsEmptyElement) { list.Add(""); sb = null; } }
                    else if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "rPh") inRPh = !xr.IsEmptyElement;
                    else if (xr.NodeType == XmlNodeType.EndElement && xr.LocalName == "rPh") inRPh = false;
                    else if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "t" && sb != null && !inRPh) sb.Append(xr.ReadElementContentAsString());
                    else if (xr.NodeType == XmlNodeType.EndElement && xr.LocalName == "si" && sb != null) { list.Add(sb.ToString()); sb = null; }
                }
            }
            return list;
        }

        static string FirstSheetPath(ZipArchive zip)
        {
            const string fallback = "xl/worksheets/sheet1.xml";
            try
            {
                var wb = zip.GetEntry("xl/workbook.xml");
                var rels = zip.GetEntry("xl/_rels/workbook.xml.rels");
                if (wb == null || rels == null) return fallback;
                string rid = null;
                var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null };
                using (var s = wb.Open())
                using (var xr = XmlReader.Create(s, settings))
                {
                    while (xr.Read())
                        if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "sheet")
                        {
                            rid = xr.GetAttribute("id", "http://schemas.openxmlformats.org/officeDocument/2006/relationships");
                            break;
                        }
                }
                if (rid == null) return fallback;
                using (var s = rels.Open())
                using (var xr = XmlReader.Create(s, settings))
                {
                    while (xr.Read())
                        if (xr.NodeType == XmlNodeType.Element && xr.LocalName == "Relationship" && xr.GetAttribute("Id") == rid)
                        {
                            var target = xr.GetAttribute("Target") ?? "";
                            return target.StartsWith("/") ? target.TrimStart('/') : "xl/" + target;
                        }
                }
            }
            catch (XmlException) { }
            return fallback;
        }

        static int ColumnIndex(string cellRef)
        {
            var col = 0;
            foreach (var ch in cellRef)
            {
                if (ch >= 'A' && ch <= 'Z') col = col * 26 + (ch - 'A' + 1);
                else if (ch >= 'a' && ch <= 'z') col = col * 26 + (ch - 'a' + 1);
                else break;
                if (col > 20000) break;
            }
            return Math.Max(0, col - 1);
        }

        static string ColumnName(int index)
        {
            var name = "";
            index++;
            while (index > 0) { var m = (index - 1) % 26; name = (char)('A' + m) + name; index = (index - m) / 26; }
            return name;
        }

        public static byte[] WriteXlsx(string sheetName, IList<string> headers, IEnumerable<object[]> rows, int[] widths = null)
        {
            using (var ms = new MemoryStream())
            {
                using (var zip = new ZipArchive(ms, ZipArchiveMode.Create, true))
                {
                    AddText(zip, "[Content_Types].xml",
                        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                        "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
                        "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
                        "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
                        "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>" +
                        "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" +
                        "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" +
                        "</Types>");
                    AddText(zip, "_rels/.rels",
                        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
                        "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>" +
                        "</Relationships>");
                    AddText(zip, "xl/workbook.xml",
                        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                        "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">" +
                        "<sheets><sheet name=\"" + System.Security.SecurityElement.Escape(SafeSheetName(sheetName)) + "\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>");
                    AddText(zip, "xl/_rels/workbook.xml.rels",
                        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
                        "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/>" +
                        "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>" +
                        "</Relationships>");
                    // Header row: white bold text on the app's primary colour (#5246E8).
                    AddText(zip, "xl/styles.xml",
                        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                        "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">" +
                        "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><color rgb=\"FFFFFFFF\"/><name val=\"Calibri\"/></font></fonts>" +
                        "<fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>" +
                        "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF5246E8\"/><bgColor indexed=\"64\"/></patternFill></fill></fills>" +
                        "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>" +
                        "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>" +
                        "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" +
                        "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"2\" borderId=\"0\" xfId=\"0\" applyFont=\"1\" applyFill=\"1\"/></cellXfs>" +
                        "</styleSheet>");

                    var sheet = zip.CreateEntry("xl/worksheets/sheet1.xml", CompressionLevel.Fastest);
                    using (var s = sheet.Open())
                    using (var xw = XmlWriter.Create(s, new XmlWriterSettings { Encoding = new UTF8Encoding(false), CheckCharacters = false }))
                    {
                        const string ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
                        xw.WriteStartDocument(true);
                        xw.WriteStartElement("worksheet", ns);
                        xw.WriteStartElement("sheetViews", ns);
                        xw.WriteStartElement("sheetView", ns); xw.WriteAttributeString("workbookViewId", "0");
                        xw.WriteStartElement("pane", ns);
                        xw.WriteAttributeString("ySplit", "1"); xw.WriteAttributeString("topLeftCell", "A2");
                        xw.WriteAttributeString("activePane", "bottomLeft"); xw.WriteAttributeString("state", "frozen");
                        xw.WriteEndElement(); xw.WriteEndElement(); xw.WriteEndElement();
                        xw.WriteStartElement("cols", ns);
                        for (var i = 0; i < headers.Count; i++)
                        {
                            xw.WriteStartElement("col", ns);
                            xw.WriteAttributeString("min", (i + 1).ToString(CultureInfo.InvariantCulture));
                            xw.WriteAttributeString("max", (i + 1).ToString(CultureInfo.InvariantCulture));
                            xw.WriteAttributeString("width", (widths != null && i < widths.Length ? widths[i] : 22).ToString(CultureInfo.InvariantCulture));
                            xw.WriteAttributeString("customWidth", "1");
                            xw.WriteEndElement();
                        }
                        xw.WriteEndElement();
                        xw.WriteStartElement("sheetData", ns);
                        var r = 1;
                        WriteRow(xw, ns, r++, headers.Cast<object>().ToArray(), true);
                        foreach (var row in rows) WriteRow(xw, ns, r++, row, false);
                        xw.WriteEndElement();
                        xw.WriteStartElement("autoFilter", ns);
                        xw.WriteAttributeString("ref", "A1:" + ColumnName(headers.Count - 1) + Math.Max(1, r - 1).ToString(CultureInfo.InvariantCulture));
                        xw.WriteEndElement();
                        xw.WriteEndElement();
                        xw.WriteEndDocument();
                    }
                }
                return ms.ToArray();
            }
        }

        static void WriteRow(XmlWriter xw, string ns, int rowIndex, object[] values, bool header)
        {
            xw.WriteStartElement("row", ns);
            xw.WriteAttributeString("r", rowIndex.ToString(CultureInfo.InvariantCulture));
            for (var c = 0; c < values.Length; c++)
            {
                var v = values[c];
                if (v == null) continue;
                xw.WriteStartElement("c", ns);
                xw.WriteAttributeString("r", ColumnName(c) + rowIndex.ToString(CultureInfo.InvariantCulture));
                if (header) xw.WriteAttributeString("s", "1");
                var numeric = !header && (v is int || v is long || v is decimal || v is double || v is short);
                if (numeric) xw.WriteElementString("v", ns, Convert.ToString(v, CultureInfo.InvariantCulture));
                else
                {
                    xw.WriteAttributeString("t", "inlineStr");
                    xw.WriteStartElement("is", ns);
                    xw.WriteStartElement("t", ns);
                    xw.WriteAttributeString("xml", "space", null, "preserve");
                    xw.WriteString(StripInvalidXml(Format(v)));
                    xw.WriteEndElement();
                    xw.WriteEndElement();
                }
                xw.WriteEndElement();
            }
            xw.WriteEndElement();
        }

        static void AddText(ZipArchive zip, string path, string text)
        {
            var e = zip.CreateEntry(path, CompressionLevel.Fastest);
            using (var s = e.Open())
            {
                var bytes = new UTF8Encoding(false).GetBytes(text);
                s.Write(bytes, 0, bytes.Length);
            }
        }

        static string StripInvalidXml(string s)
        {
            if (string.IsNullOrEmpty(s)) return s;
            var sb = new StringBuilder(s.Length);
            foreach (var ch in s) if (ch == 0x9 || ch == 0xA || ch == 0xD || ch >= 0x20) sb.Append(ch);
            return sb.ToString();
        }

        static string SafeSheetName(string name)
        {
            var cleaned = new string((name ?? "Sheet1").Where(ch => "[]:*?/\\".IndexOf(ch) < 0).ToArray());
            if (cleaned.Length == 0) cleaned = "Sheet1";
            return cleaned.Length > 31 ? cleaned.Substring(0, 31) : cleaned;
        }
    }
}
