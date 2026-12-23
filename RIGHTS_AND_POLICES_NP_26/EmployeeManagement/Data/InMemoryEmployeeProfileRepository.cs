#nullable disable
using System.Collections.Concurrent;
using System.Text.Json;
using Employee_Management.Models.EmployeeProfile;
using Employee_Management.Models.Employees;
using Microsoft.AspNetCore.Mvc.Rendering;

namespace Employee_Management.Data
{
    /// <summary>
    /// DEVELOPMENT ONLY. Used when ConnectionStrings:ProfileDb is empty, so the page runs in Visual Studio
    /// before the database exists. Data is lost on restart. Program.cs refuses to use it outside Development.
    /// Demo data: 48 seeded employees (e.g. taken@demo.test / E1001 in NWT01) for the directory, paging, duplicate checks,
    /// email lookup and editing. Follows the same rules as the SQL procedures (scope, read-only fields, row version).
    /// With ConnectionStrings:OtaDb set, corporates and their hierarchy come from <paramref name="catalog"/> (the OTA
    /// database) instead of the demo list; the seeded demo employees then belong to no visible corporate.
    /// </summary>
    public sealed class InMemoryEmployeeProfileRepository(EpProtection protect, ICorporateCatalog catalog = null) : IEmployeeProfileRepository, IEmployeeDirectory
    {
        static readonly LookupItem[] Corporates =
        [
            new() { value = "NWT01", label = "Northwind Traders", sub = "NWT01" },
            new() { value = "CON22", label = "Contoso Pharma", sub = "CON22" },
            new() { value = "FAB07", label = "Fabrikam Industries", sub = "FAB07" },
            new() { value = "TSP15", label = "Tailspin Logistics", sub = "TSP15" },
            new() { value = "WWI03", label = "Wide World Importers", sub = "WWI03" },
            new() { value = "ADV40", label = "Adventure Works Cycles", sub = "ADV40" },
        ];
        static readonly (string Code, string Name)[] Airlines = [("AI", "Air India"), ("6E", "IndiGo"), ("EK", "Emirates"), ("QR", "Qatar Airways"), ("SQ", "Singapore Airlines"), ("LH", "Lufthansa"), ("BA", "British Airways"), ("EY", "Etihad Airways")];
        static readonly (string Code, string Name)[] Chains = [("MAR", "Marriott Bonvoy"), ("HIL", "Hilton Honors"), ("IHG", "IHG One Rewards"), ("ACC", "Accor Live Limitless"), ("TAJ", "Taj InnerCircle"), ("HYT", "World of Hyatt")];

        /// <summary>One stored employee. Profile is a private copy (never handed out without cloning).</summary>
        sealed class Stored
        {
            public long Id;
            public EmployeeProfileInput Profile;
            public DateTime CreatedAtUtc;
            public long Version = 1;
            public long? PassportDocId;
            public Dictionary<long, long> VisaDocs = new();            // VisaId → DocumentId
        }

        readonly ConcurrentDictionary<long, Stored> _employees = new();
        readonly ConcurrentDictionary<string, long> _emails = new(StringComparer.OrdinalIgnoreCase);
        readonly ConcurrentDictionary<string, long> _codes = new(StringComparer.OrdinalIgnoreCase);
        readonly ConcurrentDictionary<Guid, (string User, byte[] Payload, string Corp, DateTime Updated)> _drafts = new();
        readonly ConcurrentDictionary<long, (string Kind, string Path, string Name)> _docs = new();
        readonly Lock _gate = new();
        long _nextId = 1000, _nextDoc = 1, _nextVisa = 1;
        bool _seeded;

        static EmployeeProfileInput Clone(EmployeeProfileInput m) => JsonSerializer.Deserialize<EmployeeProfileInput>(JsonSerializer.Serialize(m));
        static string Version(long v) => Convert.ToBase64String(BitConverter.GetBytes(v));
        string CorpName(string id) => catalog != null ? catalog.CachedName(id) : Corporates.FirstOrDefault(c => c.value == id)?.label;
        EmployeeSummary Summary(Stored s)
        {
            var m = s.Profile;
            return new EmployeeSummary(s.Id, m.CorporateId, CorpName(m.CorporateId), m.Title, m.FirstName, m.LastName, m.Email, m.EmployeeCode, m.BookType, s.CreatedAtUtc);
        }

        void Seed()
        {
            if (_seeded) return;
            lock (_gate)
            {
                if (_seeded) return;
                string[] first = ["Arjun", "Priya", "Rahul", "Ananya", "Vikram", "Sneha", "Karthik", "Divya", "Rohan", "Meera", "Aditya", "Kavya"];
                string[] last = ["Mehta", "Nair", "Sharma", "Iyer", "Reddy", "Kapoor", "Menon", "Rao"];
                string[] book = ["EB", "TD", "TC"];
                string[] pax = ["None", "None", "VIP", "None", "CIP"];
                string[] lang = ["EN", "HI", "TA", "EN", "FR"];
                string[] city = ["Bengaluru", "Chennai", "Mumbai", "Pune", "Hyderabad"];
                var start = DateTime.UtcNow.AddDays(-120);
                for (int i = 0; i < 48; i++)
                {
                    var corp = Corporates[i % 4];
                    var (f, l) = (first[i % first.Length], last[(i * 5) % last.Length]);
                    var email = i == 0 ? "taken@demo.test" : $"{f}.{l}{i}@demo.test".ToLowerInvariant();
                    var code = i is 0 or 1 ? "E1001" : $"E{1001 + i}";
                    var id = ++_nextId;
                    var m = new EmployeeProfileInput
                    {
                        EmployeeId = id, CorporateId = corp.value, Title = i % 2 == 0 ? "Mr." : "Ms.", FirstName = f, LastName = l,
                        MiddleName = i % 5 == 0 ? "Kumar" : null, UseMiddleNameForBooking = i % 5 == 0,
                        DateOfBirth = new DateTime(1980 + i % 20, 1 + i % 12, 1 + i % 27), PassengerType = pax[i % pax.Length], Language = lang[i % lang.Length],
                        Email = email, MobileCountryCode = "+91", MobileNumber = (9800000000L + i * 7919).ToString(System.Globalization.CultureInfo.InvariantCulture),
                        Address = $"{10 + i}, {(i % 3 == 0 ? "MG Road" : i % 3 == 1 ? "Anna Salai" : "Park Street")}, {city[i % city.Length]}",
                        EmployeeCode = code, BookType = book[i % 3], AllowLogin = true,
                        Attributes = [new() { Key = "DEPT", Value = new[] { "FIN", "HR", "OPS", "SAL" }[i % 4] }, new() { Key = "CC", Value = "CC" + (100 + i % 9) }],
                    };
                    _employees[id] = new Stored { Id = id, Profile = m, CreatedAtUtc = start.AddDays(i * 2.5) };
                    _emails[email] = id;
                    _codes[corp.value + "|" + code] = id;
                }
                _seeded = true;
            }
        }

        public async Task<bool> CanManageCorporateAsync(string userId, string corporateId) =>
            catalog != null ? (await catalog.ListAsync(userId)).Any(c => c.Id == corporateId) : Corporates.Any(c => c.value == corporateId);

        public async Task<string> GetCorporateNameAsync(string userId, string corporateId) =>
            catalog != null ? (await catalog.ListAsync(userId)).FirstOrDefault(c => c.Id == corporateId)?.Name : CorpName(corporateId);

        public Task<bool> IsEmailAvailableAsync(string email, long? excludeEmployeeId = null)
        {
            Seed();
            return Task.FromResult(!_emails.TryGetValue(email, out var id) || (excludeEmployeeId.HasValue && id == excludeEmployeeId.Value));
        }

        public Task<bool> IsEmployeeCodeAvailableAsync(string corporateId, string code) { Seed(); return Task.FromResult(!_codes.ContainsKey(corporateId + "|" + code)); }

        public async Task<EmployeeEmailMatch> FindEmployeeByEmailAsync(string email, string userId)
        {
            Seed();
            if (!_emails.TryGetValue(email, out var id) || !_employees.TryGetValue(id, out var s)) return null;
            var m = s.Profile;
            var match = new EmployeeEmailMatch { EmployeeId = id, CorporateId = m.CorporateId, CanManage = await CanManageCorporateAsync(userId, m.CorporateId) };
            if (!match.CanManage) return match;                // same rule as EP_FindEmployeeByEmail: no details outside the user's scope
            match.CorporateName = CorpName(m.CorporateId);
            match.Title = m.Title; match.FirstName = m.FirstName; match.MiddleName = m.MiddleName; match.LastName = m.LastName;
            match.DateOfBirth = m.DateOfBirth; match.PassengerType = m.PassengerType; match.Language = m.Language;
            match.MobileCountryCode = m.MobileCountryCode; match.MobileNumber = m.MobileNumber; match.Address = m.Address; match.EmployeeCode = m.EmployeeCode;
            return match;
        }

        public async Task<SavedEmployeeProfile> GetEmployeeAsync(long employeeId, string userId)
        {
            Seed();
            if (!_employees.TryGetValue(employeeId, out var s) || !await CanManageCorporateAsync(userId, s.Profile.CorporateId)) return null;
            Stored snap; lock (_gate) snap = new Stored { Profile = Clone(s.Profile), Version = s.Version, PassportDocId = s.PassportDocId, VisaDocs = new(s.VisaDocs) };
            var m = snap.Profile;
            m.EmployeeId = employeeId; m.RowVersion = Version(snap.Version);
            m.PassportDocumentToken = null; m.PassportDocumentName = snap.PassportDocId is long pd && _docs.TryGetValue(pd, out var pdoc) ? pdoc.Name ?? "Passport document" : null;
            foreach (var v in m.Visas)
            {
                v.DocumentToken = null;
                v.CountryName = null;
                v.DocumentName = v.Id is long vid && snap.VisaDocs.TryGetValue(vid, out var did) && _docs.TryGetValue(did, out var vdoc) ? vdoc.Name ?? "Document" : null;
            }
            foreach (var f in m.FrequentFlyers) f.Label = Airlines.FirstOrDefault(a => a.Code == f.AirlineCode).Name;
            foreach (var h in m.HotelMemberships) h.Label = Chains.FirstOrDefault(a => a.Code == h.ChainCode).Name;
            return new SavedEmployeeProfile { Profile = m, PassportDocumentId = snap.PassportDocId };
        }

        public Task<IList<LookupItem>> LookupAsync(string userId, string type, string term)
        {
            if (type == "corporates" && catalog != null) return catalog.SearchAsync(userId, term, 20);
            bool Hit(string a, string b) => a.Contains(term, StringComparison.OrdinalIgnoreCase) || b.Contains(term, StringComparison.OrdinalIgnoreCase);
            IEnumerable<LookupItem> r = type switch
            {
                "corporates" => Corporates.Where(c => Hit(c.label, c.value)),
                "airlines" => Airlines.Where(a => Hit(a.Name, a.Code)).Select(a => new LookupItem { value = a.Code, label = a.Name, sub = a.Code }),
                "hotelchains" => Chains.Where(a => Hit(a.Name, a.Code)).Select(a => new LookupItem { value = a.Code, label = a.Name, sub = a.Code }),
                _ => []
            };
            return Task.FromResult<IList<LookupItem>>(r.Take(20).ToList());
        }

        public Task<IList<AttributeField>> GetCorporateAttributesAsync(string userId, string corporateId) => catalog != null
            ? catalog.HierarchyAsync(userId, corporateId)
            : Task.FromResult<IList<AttributeField>>(
        [
            new() { key = "DEPT", label = "Department", required = true, maxLength = 50, options = [new() { value = "FIN", label = "Finance" }, new() { value = "HR", label = "Human resources" }, new() { value = "OPS", label = "Operations" }, new() { value = "SAL", label = "Sales" }] },
            new() { key = "CC", label = "Cost centre", required = true, maxLength = 20, options = [] },
            new() { key = "GRADE", label = "Grade", required = false, maxLength = 10, options = [] },
        ]);

        public Task<IList<SelectListItem>> GetLanguagesAsync() => Task.FromResult<IList<SelectListItem>>(
            [new("English", "EN"), new("Hindi", "HI"), new("Arabic", "AR"), new("French", "FR"), new("Tamil", "TA")]);

        public async Task<IList<CheckItem>> GetCheckListAsync(string name, string userId, string corporateId)
        {
            if (name == "assignCorporate" && catalog != null)
                return (await catalog.ListAsync(userId)).Select(c => new CheckItem { Value = c.Id, Text = c.Name }).ToList();
            return DemoCheckList(name);
        }

        static IList<CheckItem> DemoCheckList(string name) => (name switch
        {
            "assignCorporate" => Corporates.Select(c => new CheckItem { Value = c.value, Text = c.label }).ToList(),
            "preferredHotels" => [new() { Value = "H1", Text = "Business Bay Suites, Dubai" }, new() { Value = "H2", Text = "Harbour View Inn, Singapore" }, new() { Value = "H3", Text = "Lakeside Residency, Bengaluru" }],
            _ => (IList<CheckItem>)[]
        });

        public Task<IList<string>> GetApprovalProductsAsync(string corporateId) => Task.FromResult<IList<string>>(["Air", "Hotel", "Car"]);

        public Task<CreateEmployeeResult> CreateEmployeeAsync(EmployeeProfileInput m, string userId, IDictionary<string, string> documentPaths)
        {
            Seed();
            lock (_gate)   // same guarantees as the SQL unique indexes
            {
                if (_emails.ContainsKey(m.Email)) return Task.FromResult(new CreateEmployeeResult { DuplicateField = "Email" });
                if (_codes.ContainsKey(m.CorporateId + "|" + m.EmployeeCode)) return Task.FromResult(new CreateEmployeeResult { DuplicateField = "EmployeeCode" });
                var id = ++_nextId;
                var s = new Stored { Id = id, CreatedAtUtc = DateTime.UtcNow };
                StoreDocuments(s, m, documentPaths, null);      // assigns VISA ids first
                s.Profile = Strip(m, id);
                _employees[id] = s;
                _emails[m.Email] = id;
                _codes[m.CorporateId + "|" + m.EmployeeCode] = id;
                return Task.FromResult(new CreateEmployeeResult { Success = true, EmployeeId = id });
            }
        }

        public async Task<UpdateEmployeeResult> UpdateEmployeeAsync(EmployeeProfileInput m, string userId, IDictionary<string, string> documentPaths)
        {
            Seed();
            if (m.EmployeeId is not long id || !_employees.TryGetValue(id, out var s) || !await CanManageCorporateAsync(userId, s.Profile.CorporateId))
                return new UpdateEmployeeResult { NotFound = true };
            lock (_gate)   // same guarantees as EP_UpdateEmployee (UPDLOCK + row version + unique email)
            {
                if (!string.IsNullOrEmpty(m.RowVersion) && m.RowVersion != Version(s.Version)) return new UpdateEmployeeResult { Conflict = true };
                if (_emails.TryGetValue(m.Email, out var owner) && owner != id) return new UpdateEmployeeResult { DuplicateField = "Email" };

                var old = s.Profile;
                var removed = new List<string>();
                StoreDocuments(s, m, documentPaths, removed);   // keeps ids of kept VISAs, assigns ids to new ones
                var next = Strip(m, id);
                next.CorporateId = old.CorporateId; next.EmployeeCode = old.EmployeeCode;        // read-only after creation

                if (!string.Equals(old.Email, next.Email, StringComparison.OrdinalIgnoreCase)) { _emails.TryRemove(old.Email, out _); _emails[next.Email] = id; }
                s.Profile = next;
                s.Version++;
                return new UpdateEmployeeResult { Success = true, RemovedDocumentPaths = removed };
            }
        }

        /// <summary>Copy kept in the store: no secrets, tokens or display-only values.</summary>
        static EmployeeProfileInput Strip(EmployeeProfileInput m, long id)
        {
            var c = Clone(m);
            c.EmployeeId = id; c.RowVersion = null; c.SubmissionId = null; c.Mode = null; c.DraftId = null;
            c.PassportDocumentToken = null; c.PassportDocumentName = null;
            foreach (var v in c.Visas) { v.DocumentToken = null; v.DocumentName = null; v.CountryName = null; }
            foreach (var l in c.FrequentFlyers.Concat(c.HotelMemberships)) l.Label = null;
            return c;
        }

        /// <summary>Applies the same document rules as the procedures; removed/replaced paths go to <paramref name="removed"/> (null on create).</summary>
        void StoreDocuments(Stored s, EmployeeProfileInput m, IDictionary<string, string> paths, List<string> removed)
        {
            string P(string k) => paths != null && paths.TryGetValue(k, out var v) ? v : null;
            void Drop(long docId) { if (_docs.TryRemove(docId, out var d)) removed?.Add(d.Path); }

            var passport = P("passport");
            bool keepPassport = removed != null && string.IsNullOrEmpty(m.PassportDocumentToken) && !string.IsNullOrEmpty(m.PassportDocumentName);
            if (s.PassportDocId is long pd && (passport != null || !keepPassport)) { Drop(pd); s.PassportDocId = null; }
            if (passport != null) { var id = _nextDoc++; _docs[id] = ("passport", passport, m.PassportDocumentName); s.PassportDocId = id; }

            var next = new Dictionary<long, long>();
            var oldIds = new HashSet<long>(s.Profile?.Visas.Where(v => v.Id.HasValue).Select(v => v.Id.Value) ?? []);
            for (int i = 0; i < m.Visas.Count; i++)
            {
                var v = m.Visas[i];
                if (!(v.Id is long vid && oldIds.Contains(vid))) { v.Id = _nextVisa++; }            // new VISA (or an id that is not this employee's)
                var path = P("visa" + i);
                bool keep = path == null && removed != null && string.IsNullOrEmpty(v.DocumentToken) && !string.IsNullOrEmpty(v.DocumentName);
                if (s.VisaDocs.TryGetValue(v.Id.Value, out var existing))
                {
                    if (keep) { next[v.Id.Value] = existing; continue; }
                    Drop(existing);
                }
                if (path != null) { var id = _nextDoc++; _docs[id] = ("visa", path, v.DocumentName); next[v.Id.Value] = id; }
            }
            foreach (var kv in s.VisaDocs) if (!next.ContainsKey(kv.Key) || next[kv.Key] != kv.Value) Drop(kv.Value);
            s.VisaDocs = next;
        }

        public Task<Guid> SaveDraftAsync(Guid? draftId, string userId, EmployeeProfileInput m)
        {
            var id = draftId.HasValue && _drafts.TryGetValue(draftId.Value, out var d) && d.User == userId ? draftId.Value : Guid.NewGuid();
            _drafts[id] = (userId, protect.ProtectDraft(userId, m), m.CorporateId, DateTime.UtcNow);
            return Task.FromResult(id);
        }

        public Task<EmployeeProfileInput> GetDraftAsync(Guid draftId, string userId) =>
            Task.FromResult(_drafts.TryGetValue(draftId, out var d) && d.User == userId ? protect.UnprotectDraft(userId, d.Payload) : null);

        public Task DeleteDraftAsync(Guid draftId, string userId)
        {
            if (_drafts.TryGetValue(draftId, out var d) && d.User == userId) _drafts.TryRemove(draftId, out _);
            return Task.CompletedTask;
        }

        // passport: documentId is the document id; visa: it is the VISA id (as in EP_GetDocumentPath)
        public Task<string> GetDocumentPathAsync(long documentId, string kind, string userId)
        {
            if (kind == "visa")
            {
                var owner = _employees.Values.FirstOrDefault(s => s.VisaDocs.ContainsKey(documentId));
                return Task.FromResult(owner != null && _docs.TryGetValue(owner.VisaDocs[documentId], out var vd) ? vd.Path : null);
            }
            return Task.FromResult(_docs.TryGetValue(documentId, out var d) && d.Kind == kind ? d.Path : null);
        }

        // ------------------------------------------------------------------ IEmployeeDirectory (same rules as the SQL procedures)
        public async Task<EmployeePage> SearchAsync(string userId, EmployeeSearch q)
        {
            Seed();
            var t = q.Term;
            var parts = t?.Split(' ', 2);
            bool Pre(string s, string p) => s != null && s.StartsWith(p, StringComparison.OrdinalIgnoreCase);
            // with a catalog, only employees of corporates this user may manage (same rule as EP_SearchEmployees)
            var visible = catalog == null ? null : (await catalog.ListAsync(userId)).Select(c => c.Id).ToHashSet(StringComparer.Ordinal);
            var all = _employees.Values.Select(Summary)
                .Where(e => visible == null || visible.Contains(e.CorporateId))
                .Where(e => q.CorporateId == null || e.CorporateId == q.CorporateId)
                .Where(e => q.BookType == null || e.BookType == q.BookType)
                .Where(e => t == null || Pre(e.Email, t) || Pre(e.EmployeeCode, t) || Pre(e.FirstName, t) || Pre(e.LastName, t)
                            || (parts.Length == 2 && Pre(e.FirstName, parts[0]) && Pre(e.LastName, parts[1])))
                .OrderByDescending(e => e.CreatedAtUtc).ThenByDescending(e => e.EmployeeId).ToList();
            var shown = q.Status == null ? all : all.Where(e => (e.Status ?? "ACTIVE") == q.Status).ToList();
            return new EmployeePage(shown.Skip(q.Offset).Take(q.PageSize).ToList(), shown.Count, q);
        }

        // no export from the development store: the page says so
        public bool SupportsExport => false;
        public Task ExportAsync(string userId, EmployeeSearch query, IEmployeeExportSink sink, CancellationToken ct) =>
            throw new NotSupportedException("The development store has no Excel export.");

        public Task<IReadOnlyList<CorporateOption>> GetCorporatesAsync(string userId) => catalog != null
            ? catalog.ListAsync(userId)
            : Task.FromResult<IReadOnlyList<CorporateOption>>(Corporates.OrderBy(c => c.label).Select(c => new CorporateOption(c.value, c.label)).ToList());

        public Task<IReadOnlyList<DraftSummary>> GetDraftsAsync(string userId) =>
            Task.FromResult<IReadOnlyList<DraftSummary>>(_drafts.Where(d => d.Value.User == userId).OrderByDescending(d => d.Value.Updated).Take(20)
                .Select(d =>
                {
                    var m = protect.UnprotectDraft(userId, d.Value.Payload);
                    return new DraftSummary(d.Key, CorpName(d.Value.Corp), EmployeeFormat.DraftLabel(m?.FirstName, m?.LastName), d.Value.Updated);
                }).ToList());
    }
}
