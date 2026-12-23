using System.IO.Compression;
using System.Text;
using System.Xml;
using Employee_Management.Models.Employees;

namespace Employee_Management.Infrastructure
{
    /// <summary>
    /// Writes the employee export as a real .xlsx (Office Open XML) straight into <paramref name="output"/>, row by row:
    /// memory stays flat whether the corporate has 50 or 7 lakh employees. No third-party library.
    /// Header row is bold, frozen and has filters. Every value is text (inline strings), so nothing in the data
    /// can turn into a formula. Excel's sheet limit is 1,048,576 rows: beyond it the export stops and says so in a last row.
    /// </summary>
    public sealed class EmployeeXlsxExport(Stream output) : IEmployeeExportSink, IDisposable
    {
        public const int MaxDataRows = 1_048_574;          // + header + the "stopped" note = Excel's 1,048,576
        public static readonly string[] FixedHeaders =
        [
            "Employee code", "Title", "First name", "Last name", "Email", "Mobile", "Corporate ID", "Corporate", "Booking type",
            "Status", "Login", "Date of joining", "Created on", "Created by", "Updated on", "Updated by"
        ];
        static readonly int[] FixedWidths = [16, 8, 18, 18, 32, 16, 14, 28, 18, 10, 12, 14, 17, 20, 17, 20];

        readonly ZipArchive _zip = new(output, ZipArchiveMode.Create, leaveOpen: true);
        XmlWriter _sheet = null!;
        Stream _sheetStream = null!;
        IReadOnlyList<(string Id, string Name)> _levels = [];
        int _columns;
        public int Rows { get; private set; }
        public bool Truncated { get; private set; }

        public void Begin(IReadOnlyList<(string Id, string Name)> hierarchyColumns)
        {
            _levels = hierarchyColumns;
            _columns = FixedHeaders.Length + _levels.Count;
            _sheetStream = _zip.CreateEntry("xl/worksheets/sheet1.xml", CompressionLevel.Fastest).Open();
            _sheet = XmlWriter.Create(_sheetStream, new XmlWriterSettings { Encoding = new UTF8Encoding(false), CheckCharacters = false });
            var w = _sheet;
            w.WriteStartDocument(true);
            w.WriteStartElement("worksheet", Ns);
            w.WriteStartElement("sheetViews"); w.WriteStartElement("sheetView"); w.WriteAttributeString("workbookViewId", "0");
            w.WriteStartElement("pane"); w.WriteAttributeString("ySplit", "1"); w.WriteAttributeString("topLeftCell", "A2");
            w.WriteAttributeString("activePane", "bottomLeft"); w.WriteAttributeString("state", "frozen"); w.WriteEndElement();
            w.WriteEndElement(); w.WriteEndElement();
            w.WriteStartElement("cols");
            for (var i = 0; i < _columns; i++)
            {
                w.WriteStartElement("col");
                w.WriteAttributeString("min", (i + 1).ToString()); w.WriteAttributeString("max", (i + 1).ToString());
                w.WriteAttributeString("width", (i < FixedWidths.Length ? FixedWidths[i] : 18).ToString());
                w.WriteAttributeString("customWidth", "1");
                w.WriteEndElement();
            }
            w.WriteEndElement();
            w.WriteStartElement("sheetData");
            WriteRow(1, FixedHeaders.Concat(_levels.Select(l => l.Name)), style: 1);
        }

        public bool Row(EmployeeExportRow row)
        {
            if (Rows >= MaxDataRows) { Truncated = true; return false; }
            Rows++;
            IEnumerable<string?> cells = row.Values;
            if (_levels.Count > 0)
                cells = cells.Concat(_levels.Select(l => row.Hierarchy != null && row.Hierarchy.TryGetValue(l.Id, out var v) ? v : null));
            WriteRow(Rows + 1, cells, style: 0);
            return true;
        }

        /// <summary>Closes the sheet and writes the workbook parts. Call once, after the last row.</summary>
        public void Finish()
        {
            if (_sheet == null) Begin([]);
            if (Truncated)
                WriteRow(Rows + 2, [$"Export stopped at {Rows:N0} rows (the Excel limit). Narrow the filters (corporate, booking type, status) and export again."], style: 1);
            var w = _sheet!;
            w.WriteEndElement();                                                     // sheetData
            var lastRow = Rows + 1;
            var range = $"A1:{Col(_columns)}{lastRow}";
            w.WriteStartElement("autoFilter"); w.WriteAttributeString("ref", range); w.WriteEndElement();
            w.WriteEndElement();                                                     // worksheet
            w.WriteEndDocument();
            w.Dispose(); _sheetStream.Dispose();

            Part("[Content_Types].xml", """
                <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>
                """);
            Part("_rels/.rels", """
                <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
                """);
            Part("xl/_rels/workbook.xml.rels", """
                <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>
                """);
            Part("xl/workbook.xml", $"""
                <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                <workbook xmlns="{Ns}" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Employees" sheetId="1" r:id="rId1"/></sheets><definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">Employees!${Col(1)}$1:${Col(_columns)}${lastRow}</definedName></definedNames></workbook>
                """);
            // style 0 = default, 1 = header (bold on light grey)
            Part("xl/styles.xml", $"""
                <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
                <styleSheet xmlns="{Ns}"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFE8EEF7"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
                """);
            _zip.Dispose();
        }

        const string Ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";

        void WriteRow(int r, IEnumerable<string?> cells, int style)
        {
            var w = _sheet;
            w.WriteStartElement("row"); w.WriteAttributeString("r", r.ToString());
            var col = 0;
            foreach (var value in cells)
            {
                col++;
                if (string.IsNullOrEmpty(value) && style == 0) continue;            // empty cell: nothing to write
                w.WriteStartElement("c");
                w.WriteAttributeString("r", Col(col) + r);
                if (style != 0) w.WriteAttributeString("s", style.ToString());
                w.WriteAttributeString("t", "inlineStr");
                w.WriteStartElement("is"); w.WriteStartElement("t");
                w.WriteAttributeString("xml", "space", null, "preserve");
                w.WriteString(Clean(value));
                w.WriteEndElement(); w.WriteEndElement();
                w.WriteEndElement();
            }
            w.WriteEndElement();
        }

        void Part(string name, string xml)
        {
            using var s = _zip.CreateEntry(name, CompressionLevel.Fastest).Open();
            var bytes = new UTF8Encoding(false).GetBytes(xml.Trim());
            s.Write(bytes, 0, bytes.Length);
        }

        /// <summary>1 → A, 27 → AA.</summary>
        static string Col(int n)
        {
            var s = "";
            for (; n > 0; n = (n - 1) / 26) s = (char)('A' + (n - 1) % 26) + s;
            return s;
        }

        /// <summary>Drops characters XML cannot hold (control characters) and caps at Excel's 32,767 characters per cell.</summary>
        static string Clean(string? v)
        {
            if (string.IsNullOrEmpty(v)) return "";
            if (v.Length > 32_767) v = v[..32_767];
            StringBuilder? b = null;                                   // only allocated when something must be dropped
            for (var i = 0; i < v.Length; i++)
            {
                var c = v[i];
                if (char.IsHighSurrogate(c) && i + 1 < v.Length && char.IsLowSurrogate(v[i + 1])) { b?.Append(c).Append(v[i + 1]); i++; continue; }
                var ok = !(c < 0x20 && c is not '\t' and not '\n' and not '\r') && c is not '\uFFFE' and not '\uFFFF' && !char.IsSurrogate(c);
                if (ok) b?.Append(c);
                else b ??= new StringBuilder(v.Length).Append(v, 0, i);
            }
            return b?.ToString() ?? v;
        }

        public void Dispose()
        {
            _sheet?.Dispose();
            _sheetStream?.Dispose();
            _zip.Dispose();
        }
    }
}
