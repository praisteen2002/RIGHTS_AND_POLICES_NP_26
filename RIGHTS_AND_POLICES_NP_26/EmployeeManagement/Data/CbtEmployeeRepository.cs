#nullable disable
using System.Globalization;
using System.Text.Json;
using Employee_Management.Models.EmployeeProfile;
using Employee_Management.Models.Employees;
using Microsoft.AspNetCore.Mvc.Rendering;

namespace Employee_Management.Data
{
    /// <summary>
    /// OtaEmployeeRepository of Employee_Management, with every database call sent to the CBT service instead
    /// (api/user/employee-profile/manage, CorporatePoliciesController), which runs the same P_EMP_V1_* procedures
    /// (Employee_Management/Sql/Employee-V1-Crud-Procs.sql): T_M_EMPLOYEE_DETAILS_V1 (profile), T_M_TRAVELLER_DOCUMENT (every travel
    /// document: type, number, country, expiry), T_M_FFN (frequent flyer numbers), T_M_APPROVER_DETAILS (approvers, one row each).
    /// The service takes the tenant and the user from the signed-in user's CBT token. Corporates and hierarchy come from the catalog;
    /// drafts, lookups and the other screen lists stay with <paramref name="inner"/>, as in the original. Delete is soft.
    /// The storage rules are the original's (OtaEmployeeRepository).
    /// </summary>
    public sealed class CbtEmployeeRepository(InMemoryEmployeeProfileRepository inner)
        : IEmployeeProfileRepository, IEmployeeDirectory
    {
        // Fields not stored (no column in T_M_EMPLOYEE_DETAILS_V1): middle name and "use for booking", passport issue date /
        // place / names / address / expiry alert, finance approver, secretary, welcome mail,
        // preferred hotels, hierarchy levels beyond org unit / grade / cost centre.
        // Travel co-ordinator: the role is EMP_SCREEN_ROLE_ID, the corporates one row each in T_M_EMP_ASSIGNED_CORPORATE
        // (EAC_TYPE 'TC'); an API user's corporates are rows of the same table with EAC_TYPE 'API'.

        static readonly (string Field, string Message) RoleRefused = ("ScreenRoleId", "This role was switched off or deleted. Choose another role.");
        static readonly (string Field, string Message) CorporateRefused = ("AssignedCorporates", "One of the chosen corporates is no longer available to you. Check the list and try again.");
        static readonly (string Field, string Message) ApiCorporateRefused = ("ApiCorporates", "One of the API user's corporates is no longer available to you. Check the list and try again.");

        // ------------------------------------------------------------------ corporate, lookups, drafts: unchanged
        public Task<bool> CanManageCorporateAsync(string userId, string corporateId) => inner.CanManageCorporateAsync(userId, corporateId);
        public Task<string> GetCorporateNameAsync(string userId, string corporateId) => inner.GetCorporateNameAsync(userId, corporateId);
        public Task<IList<LookupItem>> LookupAsync(string userId, string type, string term) => inner.LookupAsync(userId, type, term);
        public Task<IList<AttributeField>> GetCorporateAttributesAsync(string userId, string corporateId) => inner.GetCorporateAttributesAsync(userId, corporateId);
        public Task<IList<SelectListItem>> GetLanguagesAsync() => inner.GetLanguagesAsync();
        public Task<IList<CheckItem>> GetCheckListAsync(string name, string userId, string corporateId) => inner.GetCheckListAsync(name, userId, corporateId);
        // group (T_M_CLIENT_GROUP) -> corporate (T_M_CLIENT), user-scoped: P_FETCH_EMP_COORDINATOR_SCOPE (Sql/Coordinator-Scope-Procs.sql)
        public async Task<IList<CoordinatorScopeRow>> GetCoordinatorScopeAsync(string userId) =>
            (await CbtProcedureResult.FetchAsync("COORDINATOR_SCOPE", new { })).Set(0)
                .Where(r => !string.IsNullOrEmpty(r.Str(2)))
                .Select(r => new CoordinatorScopeRow(r.Str(0), r.Str(1) ?? r.Str(0), r.Str(2), r.Str(3) ?? r.Str(2))).ToList();
        public Task<IList<string>> GetApprovalProductsAsync(string corporateId) => Task.FromResult<IList<string>>(["Air", "Hotel"]);   // AIR and HTL, the tenant's active products (T_M_TENANT_PRODUCT)
        public Task<Guid> SaveDraftAsync(Guid? draftId, string userId, EmployeeProfileInput m) => inner.SaveDraftAsync(draftId, userId, m);
        public Task<EmployeeProfileInput> GetDraftAsync(Guid draftId, string userId) => inner.GetDraftAsync(draftId, userId);
        public Task DeleteDraftAsync(Guid draftId, string userId) => inner.DeleteDraftAsync(draftId, userId);
        public Task<IReadOnlyList<CorporateOption>> GetCorporatesAsync(string userId) => inner.GetCorporatesAsync(userId);
        public Task<IReadOnlyList<DraftSummary>> GetDraftsAsync(string userId) => inner.GetDraftsAsync(userId);
        public Task<string> GetDocumentPathAsync(long documentId, string kind, string userId) => Task.FromResult<string>(null);   // no document files in the OTA tables

        // ------------------------------------------------------------------ store rules
        public bool SupportsDelete => true;

        public void CheckStorageRules(EmployeeProfileInput m, IDictionary<string, string> errors)
        {
            void Add(string key, string msg) { if (!errors.ContainsKey(key)) errors[key] = msg; }
            if (!string.IsNullOrEmpty(m.PassportNumber))
            {
                if (string.IsNullOrEmpty(m.PassportIssuingCountry)) Add("PassportIssuingCountry", "Select the issuing country to save the passport.");
                if (!m.PassportExpiryDate.HasValue) Add("PassportExpiryDate", "Enter the expiry date to save the passport.");
            }
            if (!string.IsNullOrEmpty(m.PassportDocumentToken)) Add("PassportDocumentToken", "Passport scans can't be stored yet. Remove the file to save.");
            for (int i = 0; i < m.Visas.Count; i++)
                if (!string.IsNullOrEmpty(m.Visas[i].DocumentToken)) Add($"Visas[{i}].DocumentToken", "Visa copies can't be stored yet. Remove the file to save.");
            if (m.HotelMemberships.Count > 0) Add("HotelMemberships[0].ChainCode", "Hotel memberships can't be stored yet. Remove them to save.");
            for (int i = 0; i < m.Approvals.Count; i++)
            {
                if (m.Approvals[i].Approver?.Length > 50) Add($"Approvals[{i}].Approver", "Approver email can be at most 50 characters.");
                if (m.Approvals[i].BehalfOf?.Length > 50) Add($"Approvals[{i}].BehalfOf", "Behalf of email can be at most 50 characters.");
            }
        }

        // PDO_DOCUMENT_TYPE: one letter per type ('P' was already used for passports), and the country of types that have only one
        static readonly (string Type, string Code, string Country)[] ProofCodes =
        [
            ("PAN Card", "C", "IN"), ("Aadhar ID", "A", "IN"), ("Voter ID", "E", "IN"), ("Driving License Number", "D", "IN"),
            ("National ID", "N", null), ("KTN Number", "K", "US"), ("TSA Number", "T", "US")
        ];

        /// <summary>Every travel document as [{"t":type code,"n":number,"c":country,"e":expiry or null}] for @Documents.</summary>
        static string DocumentsJson(EmployeeProfileInput m)
        {
            static string Iso(DateTime? d) => d?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            var docs = new List<object>();
            if (!string.IsNullOrEmpty(m.PassportNumber)) docs.Add(new { t = "P", n = m.PassportNumber, c = m.PassportIssuingCountry, e = Iso(m.PassportExpiryDate) });
            docs.AddRange(m.Visas.Select(v => new { t = "V", n = v.VisaNumber, c = v.CountryCode, e = Iso(v.ExpiryDate) }));
            foreach (var p in m.Proofs.Where(p => !string.IsNullOrEmpty(p.ProofNumber)))
            {
                var code = ProofCodes.First(x => x.Type == p.ProofType);
                docs.Add(new { t = code.Code, n = p.ProofNumber, c = p.ProofCountry ?? code.Country, e = Iso(p.ExpiryDate) });
            }
            return JsonSerializer.Serialize(docs);
        }

        // ------------------------------------------------------------------ duplicate checks
        public async Task<bool> IsEmailAvailableAsync(string email, long? excludeEmployeeId = null) =>
            (await CbtProcedureResult.FetchAsync("EMAIL_IN_USE", new { email, excludeRcode = excludeEmployeeId })).Set(0).Count == 0;

        public async Task<bool> IsEmployeeCodeAvailableAsync(string corporateId, string code)
        {
            var rows = (await CbtProcedureResult.FetchAsync("CODE_IN_USE", new { clientId = corporateId, employeeCode = code })).Set(0);
            return rows.Count == 0 || rows[0].Int(0) == 0;
        }

        public async Task<EmployeeEmailMatch> FindEmployeeByEmailAsync(string email, string userId)
        {
            var r = (await CbtProcedureResult.FetchAsync("EMAIL", new { email })).Set(0).FirstOrDefault();
            if (r == null) return null;
            var m = new EmployeeEmailMatch { EmployeeId = r.Long(0), CorporateId = r.Str(1), CanManage = r.Bool(2), CorporateName = r.Str(3), Title = r.Str(4), FirstName = r.Str(5), LastName = r.Str(6) };
            m.DateOfBirth = r.Date(7);
            m.PassengerType = r.Str(8); m.Language = r.Str(9);
            (m.MobileCountryCode, m.MobileNumber) = SplitPhone(r.Str(10));
            m.Address = r.Str(11); m.EmployeeCode = r.Str(12);
            return m;
        }

        // ------------------------------------------------------------------ list
        public async Task<EmployeePage> SearchAsync(string userId, EmployeeSearch q)
        {
            var total = 0;
            var rows = (await CbtProcedureResult.FetchAsync("SEARCH", new { term = q.Term, clientId = q.CorporateId, offset = q.Offset, pageSize = q.PageSize }))
                .Set(0).Select(r =>
                {
                    var e = new EmployeeSummary(r.Long(0), r.Str(1), r.Str(2), r.Str(3), r.Str(4) ?? "", r.Str(5) ?? "", r.Str(6) ?? "", r.Str(7) ?? "", r.Str(8), r.Date(9).Value,
                        r.Str(11)?.Trim(), r.Str(12)?.Trim());
                    total = r.Int(10);
                    return e;
                }).ToList();
            return new EmployeePage(rows, total, q);
        }

        // ------------------------------------------------------------------ insert / update
        public async Task<CreateEmployeeResult> CreateEmployeeAsync(EmployeeProfileInput m, string userId, IDictionary<string, string> documentPaths)
        {
            var (result, id) = await SaveAsync(m, null, null);
            return result switch
            {
                0 => new CreateEmployeeResult { Success = true, EmployeeId = id },
                3 => new CreateEmployeeResult { DuplicateField = "Email" },
                4 => new CreateEmployeeResult { DuplicateField = "EmployeeCode" },
                1 => new CreateEmployeeResult { RefusedField = "CorporateId", RefusedMessage = "This corporate cannot take new employees for your login: it is inactive, deleted or outside your access." },
                5 => new CreateEmployeeResult { RefusedField = "", RefusedMessage = "A hierarchy value is not valid for this corporate. Re-select the hierarchy values (Hierarchy & Attribute Config may have changed)." },
                6 => new CreateEmployeeResult { RefusedField = RoleRefused.Field, RefusedMessage = RoleRefused.Message },
                7 => new CreateEmployeeResult { RefusedField = CorporateRefused.Field, RefusedMessage = CorporateRefused.Message },
                8 => new CreateEmployeeResult { RefusedField = ApiCorporateRefused.Field, RefusedMessage = ApiCorporateRefused.Message },
                _ => throw new InvalidOperationException($"P_EMP_V1_SAVE refused the new employee (result {result}).")
            };
        }

        public async Task<UpdateEmployeeResult> UpdateEmployeeAsync(EmployeeProfileInput m, string userId, IDictionary<string, string> documentPaths)
        {
            int? version = string.IsNullOrEmpty(m.RowVersion) ? null : (int)BitConverter.ToInt64(Convert.FromBase64String(m.RowVersion));
            var (result, _) = await SaveAsync(m, m.EmployeeId, version);
            return result switch
            {
                0 => new UpdateEmployeeResult { Success = true, RemovedDocumentPaths = [] },
                2 => new UpdateEmployeeResult { Conflict = true },
                3 => new UpdateEmployeeResult { DuplicateField = "Email" },
                1 => new UpdateEmployeeResult { NotFound = true },
                5 => new UpdateEmployeeResult { RefusedField = "", RefusedMessage = "A hierarchy value is not valid for this corporate. Re-select the hierarchy values (Hierarchy & Attribute Config may have changed)." },
                6 => new UpdateEmployeeResult { RefusedField = RoleRefused.Field, RefusedMessage = RoleRefused.Message },
                7 => new UpdateEmployeeResult { RefusedField = CorporateRefused.Field, RefusedMessage = CorporateRefused.Message },
                8 => new UpdateEmployeeResult { RefusedField = ApiCorporateRefused.Field, RefusedMessage = ApiCorporateRefused.Message },
                _ => throw new InvalidOperationException($"P_EMP_V1_SAVE refused the update (result {result}).")
            };
        }

        /// <summary>P_EMP_V1_SAVE through the CBT service: the same parameters the original sent (tenant, user and "by" come from the token).</summary>
        async Task<(int Result, long Id)> SaveAsync(EmployeeProfileInput m, long? id, int? version)
        {
            static int? Seat(bool chosen, string priority) => !chosen ? null : priority is { Length: 2 } && priority[0] == 'P' && char.IsDigit(priority[1]) ? priority[1] - '0' : 0;
            static string Null(string s) => string.IsNullOrWhiteSpace(s) ? null : s;
            static string Day(DateTime? d) => d?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            var phone = string.IsNullOrWhiteSpace(m.MobileNumber) ? null      // never a dial code on its own
                : string.Join(' ', new[] { m.MobileCountryCode, m.MobileNumber }.Where(s => !string.IsNullOrWhiteSpace(s)));

            var p = new Dictionary<string, object>
            {
                ["ClientId"] = m.CorporateId,
                ["EmployeeCode"] = m.EmployeeCode,
                ["Title"] = Null(m.Title),
                ["FirstName"] = m.FirstName,
                ["LastName"] = m.LastName,
                ["Email"] = m.Email,
                ["Phone"] = phone,
                ["AltEmail"] = Null(m.AlternateEmail),
                ["OfficePhone"] = Null(m.OfficeContactNumber),
                ["Address"] = Null(m.Address),
                ["AddressLandmark"] = Null(m.AddressLandmark),
                ["AddressCity"] = Null(m.AddressCity),
                ["AddressState"] = Null(m.AddressState),
                ["AddressPin"] = Null(m.AddressPin),
                ["AddressCountry"] = Null(m.AddressCountry),
                ["AddressType"] = Null(m.AddressType),
                ["Gender"] = Null(m.Gender),
                ["EmergencyName"] = Null(m.EmergencyName),
                ["EmergencyRelation"] = Null(m.EmergencyRelationship),
                ["EmergencyPhone"] = Null(string.Join(' ', new[] { m.EmergencyCountryCode, m.EmergencyPhone }.Where(s => !string.IsNullOrWhiteSpace(s)))),
                ["DateOfBirth"] = Day(m.DateOfBirth),
                ["Nationality"] = Null(m.Nationality),
                ["Language"] = Null(m.Language),
                ["PassengerType"] = Null(m.PassengerType),
                ["DateOfJoining"] = Day(m.DateOfJoining),
                ["Par"] = Null(m.Par),
                ["NcDomTitle"] = Null(m.NcTitle),
                ["NcDomFirstName"] = Null(m.NcFirstName),
                ["NcDomLastName"] = Null(m.NcLastName),
                ["NcIntlTitle"] = Null(m.NcIntlTitle),
                ["NcIntlFirstName"] = Null(m.NcIntlFirstName),
                ["NcIntlLastName"] = Null(m.NcIntlLastName),
                ["BookType"] = Null(m.BookType),
                ["IsTravelArranger"] = m.IsTravelCoordinator,
                ["IsTravelApprover"] = m.IsTravelApprover,
                ["AllowLogin"] = m.AllowLogin,
                ["Meal"] = Null(m.MealPreference),
                ["Wheelchair"] = m.Wheelchair,
                ["SeatWindow"] = Seat(m.SeatWindow, m.SeatWindowPriority),
                ["SeatMiddle"] = Seat(m.SeatMiddle, m.SeatMiddlePriority),
                ["SeatAisle"] = Seat(m.SeatAisle, m.SeatAislePriority),
                ["OnBehalfEmail"] = Null(m.OnBehalfEmail),
                ["Hierarchy"] = JsonSerializer.Serialize(
                    m.Attributes.Where(a => !string.IsNullOrEmpty(a.Key) && !string.IsNullOrEmpty(a.Value)).Select(a => new { k = a.Key, v = a.Value })),
                ["Documents"] = DocumentsJson(m),
                ["Ffn"] = JsonSerializer.Serialize(
                    m.FrequentFlyers.Where(f => !string.IsNullOrEmpty(f.AirlineCode) && !string.IsNullOrEmpty(f.Number)).Select(f => new { a = f.AirlineCode, n = f.Number })),
                ["Approvals"] = JsonSerializer.Serialize(
                    m.Approvals.Select((a, i) => new { i, p = a.Product, ap = a.Approver, t = a.Type, s = a.Serial, b = a.BehalfOf, o = a.Policies, bt = a.BookTypes }))
            };
            // API user: a new employee who is not one leaves it out (the service saves 0), so a CBT service from before the flag
            // still accepts the save. Sent when ticked, and on every edit, so that unticking clears it.
            if (m.IsApiUser || id.HasValue) p["IsApiUser"] = m.IsApiUser;
            // travel co-ordinator role and corporates, API user corporates: this screen always sends all three (empty when the box is not ticked)
            p["SetCoordinator"] = true;
            p["ScreenRoleId"] = m.IsTravelCoordinator ? Null(m.ScreenRoleId) : null;
            p["AssignedCorporates"] = JsonSerializer.Serialize(m.IsTravelCoordinator ? m.AssignedCorporates.Distinct().ToArray() : Array.Empty<string>());
            p["ApiCorporates"] = JsonSerializer.Serialize(m.IsApiUser ? m.ApiCorporates.Distinct().ToArray() : Array.Empty<string>());

            var saved = await CbtProcedureResult.RunAsync(id.HasValue ? "UPDATE" : "INSERT", p,
                id: id?.ToString(CultureInfo.InvariantCulture), version: version?.ToString(CultureInfo.InvariantCulture));   // one transaction inside the procedure
            return (saved.OutputInt("Result") ?? -1, saved.OutputLong("NewRcode") ?? 0);
        }

        // ------------------------------------------------------------------ fetch one (edit screen)
        public async Task<SavedEmployeeProfile> GetEmployeeAsync(long employeeId, string userId)
        {
            var res = await CbtProcedureResult.FetchAsync("ONE", new { }, employeeId.ToString(CultureInfo.InvariantCulture));
            var r = res.Set(0).FirstOrDefault();
            if (r == null) return null;                  // not found, deleted, or not in this user's corporates

            var m = new EmployeeProfileInput
            {
                EmployeeId = r.Long("EMP_RCODE"), CorporateId = r.Str("EMP_CLIENT_ID"), EmployeeCode = r.Str("EMP_EMPLOYEE_CODE"),
                Title = r.Str("EMP_TITLE"), FirstName = r.Str("EMP_FIRST_NAME"), LastName = r.Str("EMP_LAST_NAME"), Email = r.Str("EMP_EMAIL"),
                AlternateEmail = r.Str("EMP_ALT_EMAIL"), OfficeContactNumber = r.Str("EMP_OFFICE_PHONE_NO"), Address = r.Str("EMP_ADDRESS_LINE"),
                DateOfBirth = r.Date("EMP_DATE_OF_BIRTH"), Nationality = r.Str("EMP_NATIONALITY"), Language = r.Str("EMP_LANGUAGE_ID"),
                PassengerType = r.Str("EMP_PASSENGER_TYPE") ?? "None", DateOfJoining = r.Date("EMP_DATE_OF_JOINING"), Par = r.Str("EMP_PAR"),
                NcTitle = r.Str("EMP_DOM_TITLE"), NcFirstName = r.Str("EMP_DOM_FIRST_NAME"), NcLastName = r.Str("EMP_DOM_LAST_NAME"),
                NcIntlTitle = r.Str("EMP_INTL_TITLE"), NcIntlFirstName = r.Str("EMP_INTL_FIRST_NAME"), NcIntlLastName = r.Str("EMP_INTL_LAST_NAME"),
                BookType = r.Str("EMP_BOOK_TYPE"), IsTravelCoordinator = r.Bool("EMP_IS_TRAVEL_ARRANGER"), IsTravelApprover = r.Bool("EMP_IS_TRAVEL_APPROVER"), IsApiUser = r.Bool("EMP_IS_API_USER"),
                AllowLogin = r.Str("EMP_LOGIN_STATUS") == "A", MealPreference = r.Str("EMP_MEAL_PREFERENCE"), Wheelchair = r.Str("EMP_WHEELCHAIR") == "Y",
                OnBehalfEmail = r.Str("EMP_ON_BEHALF_EMAIL"), ScreenRoleId = r.Str("EMP_SCREEN_ROLE_ID"),
                RowVersion = Convert.ToBase64String(BitConverter.GetBytes((long)(r.IntOrNull("EMP_VERSION") ?? 0)))
            };
            (m.MobileCountryCode, m.MobileNumber) = SplitPhone(r.Str("EMP_PHONE_NO"));
            (m.EmergencyCountryCode, m.EmergencyPhone) = SplitPhone(r.Str("EMP_EMERGENCY_PHONE_NO"));
            m.EmergencyName = r.Str("EMP_EMERGENCY_NAME"); m.EmergencyRelationship = r.Str("EMP_EMERGENCY_RELATION"); m.Gender = r.Str("EMP_GENDER");
            m.AddressLandmark = r.Str("EMP_ADDRESS_LANDMARK"); m.AddressCity = r.Str("EMP_ADDRESS_CITY"); m.AddressState = r.Str("EMP_ADDRESS_STATE");
            m.AddressPin = r.Str("EMP_ADDRESS_PIN"); m.AddressCountry = r.Str("EMP_ADDRESS_COUNTRY"); m.AddressType = r.Str("EMP_ADDRESS_TYPE");
            if (m.Address != null)      // addresses saved earlier as two lines: one line now
                m.Address = string.Join(", ", m.Address.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Select(x => x.TrimEnd(',')));
            static string Pr(int? n) => n is > 0 ? "P" + n.Value.ToString(CultureInfo.InvariantCulture) : null;
            var (w, mid, a) = (r.IntOrNull("EMP_SEAT_WINDOW_PRIORITY"), r.IntOrNull("EMP_SEAT_MIDDLE_PRIORITY"), r.IntOrNull("EMP_SEAT_AISLE_PRIORITY"));
            (m.SeatWindow, m.SeatWindowPriority) = (w != null, Pr(w));
            (m.SeatMiddle, m.SeatMiddlePriority) = (mid != null, Pr(mid));
            (m.SeatAisle, m.SeatAislePriority) = (a != null, Pr(a));

            foreach (var x in res.Set(1)) m.Attributes.Add(new AttributeInput { Key = x.Str(0), Value = x.Str(1) });
            foreach (var x in res.Set(2))
            {
                var type = x.Str(0)?.Trim(); var number = x.Str(1); var country = x.Str(2)?.Trim(); var expiry = x.Date(3);
                if (type == "P") { if (m.PassportNumber == null) (m.PassportNumber, m.PassportIssuingCountry, m.PassportExpiryDate) = (number, country, expiry); }   // the primary one comes first
                else if (type == "V") m.Visas.Add(new VisaInput { VisaNumber = number, CountryCode = country, ExpiryDate = expiry });
                else if (ProofCodes.FirstOrDefault(p => p.Code == type).Type is { } proof && m.Proofs.All(p => p.ProofType != proof))
                    m.Proofs.Add(new ProofInput { ProofType = proof, ProofNumber = number, ProofCountry = proof == "National ID" ? country : null, ExpiryDate = expiry });
            }
            foreach (var x in res.Set(3)) m.FrequentFlyers.Add(new LoyaltyInput { AirlineCode = x.Str(0), Number = x.Str(1) });
            foreach (var x in res.Set(4))
                m.Approvals.Add(new ApprovalInput
                {
                    Product = x.Str(0), Serial = x.Int(1), Approver = x.Str(2), Type = x.Str(3), BehalfOf = x.Str(4), Policies = x.Str(5), BookTypes = x.Str(6)
                });
            foreach (var x in res.Set(5))                           // 6. assigned corporates: EAC_TYPE 'TC' travel co-ordinator, 'API' API user
            {
                var corp = x.Str(0);
                if (string.IsNullOrEmpty(corp)) continue;
                (x.Str(2) == "API" ? m.ApiCorporates : m.AssignedCorporates).Add(corp);
            }

            foreach (var f in m.FrequentFlyers)                    // display name of the airline (not stored)
                f.Label = (await inner.LookupAsync(userId, "airlines", f.AirlineCode)).FirstOrDefault(x => x.value == f.AirlineCode)?.label;
            return new SavedEmployeeProfile { Profile = m };
        }

        // ------------------------------------------------------------------ delete (soft)
        public async Task<bool> DeleteEmployeeAsync(long employeeId, string userId) =>
            (await CbtProcedureResult.RunAsync("DELETE", id: employeeId.ToString(CultureInfo.InvariantCulture))).OutputInt("Result") == 0;

        public async Task<bool> SetStatusAsync(long employeeId, string status, string userId) =>
            (await CbtProcedureResult.RunAsync("UPDATE", data: new { Status = status }, id: employeeId.ToString(CultureInfo.InvariantCulture))).OutputInt("Result") == 0;

        /// <summary>"+91 9876543210" → ("+91", "9876543210"); a number without a code → (null, number).</summary>
        static (string Code, string Number) SplitPhone(string phone)
        {
            if (string.IsNullOrEmpty(phone)) return (null, null);
            var sp = phone.IndexOf(' ');
            if (sp < 0 && phone[0] == '+' && phone.Length <= 5) return (phone, null);      // only a dial code was saved
            return sp > 0 && phone[0] == '+' ? (phone[..sp], phone[(sp + 1)..]) : (null, phone);
        }
    }
}
