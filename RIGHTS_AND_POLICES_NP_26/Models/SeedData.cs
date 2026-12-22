using System;
using System.Collections.Generic;
using System.Linq;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Deterministic demo data (6 groups, 36 corporates, ~4,000 employees) used when
    /// App_Data/rights-policies.json does not exist yet. Replace with your real data source.
    /// </summary>
    public static class SeedData
    {
        static readonly string[] LevelNames =
        {
            "L1 · Associate", "L2 · Senior Associate", "L3 · Manager", "L4 · Senior Manager",
            "L5 · Director", "L6 · Vice President", "L7 · CXO"
        };

        static readonly string[] Designations =
        {
            "Associate", "Senior Associate", "Manager", "Senior Manager", "Director", "Vice President", "Chief Officer"
        };

        static readonly string[] FirstNames =
        {
            "Aarav", "Vivaan", "Aditya", "Arjun", "Sai", "Reyansh", "Krishna", "Ishaan", "Rohan", "Kabir",
            "Ananya", "Diya", "Saanvi", "Aadhya", "Kavya", "Meera", "Priya", "Riya", "Nisha", "Pooja",
            "Rahul", "Vikram", "Karthik", "Suresh", "Ramesh", "Deepak", "Manoj", "Sanjay", "Harish", "Naveen",
            "Lakshmi", "Divya", "Sneha", "Shreya", "Anjali", "Swathi", "Keerthi", "Neha", "Tanvi", "Isha"
        };

        static readonly string[] LastNames =
        {
            "Sharma", "Verma", "Iyer", "Nair", "Reddy", "Rao", "Menon", "Pillai", "Gupta", "Mehta",
            "Shah", "Patel", "Joshi", "Kulkarni", "Desai", "Banerjee", "Chatterjee", "Das", "Bose", "Singh",
            "Kapoor", "Malhotra", "Krishnan", "Subramanian", "Naidu", "Hegde", "Shetty", "Agarwal", "Jain", "Mishra"
        };

        /// <summary>
        /// Current data version. 2 = approvers apart from policies; 3 = departments; 4 = approval options are Common Rights;
        /// 5–7 = Travel Request Form and "All products" rights split per product; 8 = values of removed rights cleaned up.
        /// </summary>
        public const int CurrentVersion = 13;

        static readonly string[] DepartmentNames =
        {
            "Sales", "Finance", "Operations", "Human Resources", "Technology", "Marketing", "Procurement", "Legal"
        };

        static readonly string[] DepartmentCodes = { "SAL", "FIN", "OPS", "HR", "TEC", "MKT", "PRC", "LGL" };

        public static DataRoot Create()
        {
            var rnd = new Random(42);
            var data = new DataRoot { Version = CurrentVersion };

            var groups = new[]
            {
                new { Name = "Northwind Group", Code = "NWG", Region = "West", Corps = new[] { "Logistics|Mumbai", "Retail|Pune", "Finance|Mumbai", "Digital|Bengaluru", "Energy|Ahmedabad", "Pharma|Hyderabad" } },
                new { Name = "Bluepeak Industries", Code = "BPI", Region = "South", Corps = new[] { "Steel|Chennai", "Cement|Coimbatore", "Motors|Chennai", "Textiles|Tiruppur", "Infotech|Bengaluru" } },
                new { Name = "Sunrise Conglomerate", Code = "SRC", Region = "North", Corps = new[] { "Foods|Delhi", "Hospitality|Gurugram", "Realty|Noida", "Healthcare|Chandigarh", "Media|Delhi", "Logistics|Lucknow", "Agro|Jaipur" } },
                new { Name = "Vertex Holdings", Code = "VTX", Region = "West", Corps = new[] { "Capital|Mumbai", "Insurance|Mumbai", "Consulting|Pune", "Labs|Bengaluru" } },
                new { Name = "Orion Enterprises", Code = "ORN", Region = "East", Corps = new[] { "Power|Kolkata", "Mining|Bhubaneswar", "Chemicals|Kolkata", "Shipping|Visakhapatnam", "Telecom|Kolkata", "Paper|Guwahati" } },
                new { Name = "Meridian Group", Code = "MRD", Region = "South", Corps = new[] { "Hotels|Kochi", "Aviation Services|Bengaluru", "Software|Hyderabad", "Biotech|Bengaluru", "Education|Chennai", "Exports|Kochi", "Auto Parts|Chennai", "Cables|Hyderabad" } },
            };

            int corpId = 100, deptId = 0, levelId = 1000, empId = 10000;
            for (int g = 0; g < groups.Length; g++)
            {
                var gs = groups[g];
                var group = new Group { Id = g + 1, Name = gs.Name, Code = gs.Code, Region = gs.Region };
                data.Groups.Add(group);
                var brand = gs.Name.Split(' ')[0];

                foreach (var cs in gs.Corps)
                {
                    var parts = cs.Split('|');
                    var corp = new Corporate
                    {
                        Id = ++corpId,
                        GroupId = group.Id,
                        Name = brand + " " + parts[0],
                        Code = gs.Code + "-" + new string(parts[0].Where(char.IsLetter).Take(3).ToArray()).ToUpperInvariant(),
                        City = parts[1]
                    };
                    data.Corporates.Add(corp);
                    var domain = (brand + parts[0].Replace(" ", "")).ToLowerInvariant() + ".example";
                    int seq = 0;

                    // Corporate › Department › Level: 3-5 departments, each with its own L1…Ln.
                    int deptCount = 3 + rnd.Next(3);
                    int firstName = rnd.Next(DepartmentNames.Length);
                    for (int dIdx = 0; dIdx < deptCount; dIdx++)
                    {
                        var k = (firstName + dIdx) % DepartmentNames.Length;
                        var dept = new Department { Id = ++deptId, Name = DepartmentNames[k], Code = DepartmentCodes[k] };
                        int levelCount = 3 + rnd.Next(4);
                        for (int l = 0; l < levelCount; l++)
                            dept.Levels.Add(new Level { Id = ++levelId, Name = LevelNames[l], Rank = l + 1 });
                        corp.Departments.Add(dept);

                        int empCount = 8 + rnd.Next(60);
                        for (int e = 0; e < empCount; e++)
                        {
                            // Pyramid: most people in the lower levels.
                            double r = rnd.NextDouble();
                            int li = (int)Math.Floor(Math.Pow(r, 2.2) * levelCount);
                            if (li >= levelCount) li = levelCount - 1;
                            var fn = FirstNames[rnd.Next(FirstNames.Length)];
                            var ln = LastNames[rnd.Next(LastNames.Length)];
                            ++empId;
                            ++seq;
                            data.Employees.Add(new Employee
                            {
                                Id = empId,
                                CorporateId = corp.Id,
                                DepartmentId = dept.Id,
                                LevelId = dept.Levels[li].Id,
                                Name = fn + " " + ln,
                                Code = corp.Code.Replace("-", "") + seq.ToString("0000"),
                                Email = (fn + "." + ln + (seq % 7 == 0 ? (seq % 90).ToString() : "")).ToLowerInvariant() + "@" + domain,
                                Designation = Designations[li]
                            });
                        }
                    }
                }
            }

            var now = DateTime.UtcNow.ToString("o");
            Func<string, object, KeyValuePair<string, object>> kv = (k, v) => new KeyValuePair<string, object>(k, v);
            Func<string, string, KeyValuePair<string, object>[], PolicyRule> rule = (key, action, ps) =>
                new PolicyRule { Key = key, Action = action, Params = ps.ToDictionary(p => p.Key, p => p.Value) };

            data.Policies.Add(new Policy
            {
                Id = 1, Name = "Standard Travel Policy", Color = "#5b4ff5", Status = "Active",
                Description = "Default policy for most employees: fare caps and hotel city limits.",
                Products = new List<string> { "Air", "Hotel", "Bus" }, CreatedOn = now, UpdatedOn = now,
                Rules = new List<PolicyRule>
                {
                    rule("approvalType", null, new[] { kv("flow", "Reporting hierarchy"), kv("escalateHours", 24) }),
                    rule("basedOnAmount", "Exceptional Approval", new[] { kv("operator", "Greater than"), kv("amount", 15000), kv("amountTo", 25000) }),
                    rule("basedOnL1", "Outside Policy", new[] { kv("allowed", 10), kv("unit", "%") }),
                    rule("bookingRestrictionDays", null, new[] { kv("minDays", 3), kv("mode", "Alert only") }),
                    rule("cappingLimit", "Outside Policy", new[] { kv("tier1", 6000), kv("tier2", 4500), kv("tier3", 3000) }),
                }
            });
            data.Policies.Add(new Policy
            {
                Id = 2, Name = "Leadership Travel", Color = "#f59e0b", Status = "Active",
                Description = "For directors and above: cabin upgrades on long journeys.",
                Products = new List<string> { "Air", "Hotel" }, CreatedOn = now, UpdatedOn = now,
                Rules = new List<PolicyRule>
                {
                    rule("upgradeClass", null, new[] { kv("hours", 4), kv("upgradeTo", "Business") }),
                    rule("approveAndBook", null, new[] { kv("onBehalf", true) }),
                    rule("bypassApproval", null, new[] { kv("hours", 24), kv("products", new[] { "Air", "Hotel" }) }),
                    rule("preApprovalIssuance", null, new[] { kv("hours", 48), kv("hidePnr", true) }),
                }
            });
            data.Policies.Add(new Policy
            {
                Id = 3, Name = "Cost Saver", Color = "#10b981", Status = "Active",
                Description = "Strict lowest-fare policy with RBD blocks and fare-comparison suggestions.",
                Products = new List<string> { "Air" }, CreatedOn = now, UpdatedOn = now,
                Rules = new List<PolicyRule>
                {
                    rule("basedOnL1", "Booking Restriction", new[] { kv("allowed", 0), kv("unit", "INR") }),
                    rule("blockRbd", null, new[] { kv("airlines", new[] { "AI", "UK" }), kv("rbds", new[] { "J", "C", "Z" }) }),
                    rule("fareComparison", null, new[] { kv("savings", 300) }),
                    rule("timeWindow", "Exceptional Approval", new[] { kv("from", "06:00"), kv("to", "21:00") }),
                    rule("compliantFare", "Outside Policy", new[] { kv("hours", 2), kv("tolerance", 750) }),
                    rule("fareType", "Display Restriction", new[] { kv("condition", "Block selected"), kv("fareTypes", new[] { "Flexi", "Special Return" }) }),
                }
            });
            data.Policies.Add(new Policy
            {
                Id = 4, Name = "Domestic Only", Color = "#3b82f6", Status = "Active",
                Description = "International sectors need approval; car bookings show an alert.",
                Products = new List<string> { "Air", "Hotel", "Bus", "Car" }, CreatedOn = now, UpdatedOn = now,
                Rules = new List<PolicyRule>
                {
                    rule("searchProduct", null, new[] { kv("sectors", new[] { "International" }), kv("response", "Requires approval") }),
                    rule("chooseProduct", null, new[] { kv("products", new[] { "Car" }), kv("message", "Please prefer cabs from the approved vendor list.") }),
                }
            });
            data.Policies.Add(new Policy
            {
                Id = 5, Name = "Field Sales Force", Color = "#ec4899", Status = "Draft",
                Description = "Frequent short trips with mandatory document upload. Still being reviewed.",
                Products = new List<string> { "Air", "Bus" }, CreatedOn = now, UpdatedOn = now,
                Rules = new List<PolicyRule>
                {
                    rule("travelDays", "Travel Desk", new[] { kv("days", 2) }),
                    rule("documentUpload", null, new[] { kv("products", new[] { "Air", "Bus" }), kv("mandatory", true) }),
                }
            });

            // Group-wide defaults
            Action<string, int, int> assign = (scope, target, policy) =>
                data.Assignments.Add(new Assignment { Scope = scope, TargetId = target, PolicyId = policy });
            assign(Scopes.Group, 1, 1);
            assign(Scopes.Group, 2, 1);
            assign(Scopes.Group, 3, 3);
            assign(Scopes.Group, 4, 1);
            assign(Scopes.Group, 6, 1);

            // Corporate overrides
            Func<string, int> corpByName = n => data.Corporates.First(c => c.Name == n).Id;
            assign(Scopes.Corporate, corpByName("Sunrise Hospitality"), 1);
            assign(Scopes.Corporate, corpByName("Bluepeak Infotech"), 3);
            assign(Scopes.Corporate, corpByName("Orion Power"), 4);
            assign(Scopes.Corporate, corpByName("Orion Telecom"), 1);

            // Department policies: Finance in Northwind saves on fares, Sales in Sunrise stays domestic
            foreach (var corp in data.Corporates)
                foreach (var dept in corp.Departments)
                {
                    if (corp.GroupId == 1 && dept.Name == "Finance") assign(Scopes.Department, dept.Id, 3);
                    if (corp.GroupId == 3 && dept.Name == "Sales") assign(Scopes.Department, dept.Id, 4);
                }

            // Senior levels get Leadership Travel in Northwind and Vertex
            foreach (var corp in data.Corporates.Where(c => c.GroupId == 1 || c.GroupId == 4))
                foreach (var lvl in corp.AllLevels.Where(l => l.Rank >= 5))
                    assign(Scopes.Level, lvl.Id, 2);

            // A few individual exceptions
            for (int i = 0; i < 18; i++)
            {
                var emp = data.Employees[rnd.Next(data.Employees.Count)];
                if (data.Assignments.Any(a => a.Scope == Scopes.Employee && a.TargetId == emp.Id)) continue;
                assign(Scopes.Employee, emp.Id, i % 3 == 0 ? 3 : 2);
            }

            // Common rights: group defaults = catalog defaults, plus a few corporate overrides
            foreach (var g in data.Groups)
                data.Rights["G:" + g.Id] = Catalog.Rights.ToDictionary(r => r.Key, r => r.DefaultOn);
            data.Rights["G:2"]["ssoLogin"] = true;
            data.Rights["G:2"]["twoFactor"] = true;
            data.Rights["G:4"]["tripExpenses"] = true;
            data.Rights["C:" + corpByName("Northwind Digital")] = new Dictionary<string, bool> { { "ssoLogin", true }, { "waas", true }, { "allowPersonalBooking", true } };
            data.Rights["C:" + corpByName("Bluepeak Steel")] = new Dictionary<string, bool> { { "twoFactor", false } };
            data.Rights["C:" + corpByName("Vertex Capital")] = new Dictionary<string, bool> { { "verifyPassport", true }, { "carbonEmission", false } };

            // Approver Option rights: approve-and-book in Bluepeak.
            RightStore.SetValue(data, "G:2", "approveAndBookOption", true);

            data.Activity.Add(new ActivityEntry { At = now, Kind = "seed", Text = "Workspace initialised from the RBT Rights sheet" });

            // The demo policies above still carry the old approval rules; this turns them into approver set-ups.
            ApproverRules.MigrateFromPolicies(data);
            data.Activity.RemoveAll(a => a.Kind == "approver");

            // A few named approvers: hotel stays in Northwind Logistics' first department need two approvals,
            // and one employee's flights go to a named approver.
            var logistics = data.Corporates.First(c => c.Name == "Northwind Logistics");
            var rankOf = logistics.AllLevels.ToDictionary(l => l.Id, l => l.Rank);
            Func<int, Employee> firstAt = rank => data.Employees.FirstOrDefault(e => e.CorporateId == logistics.Id && rankOf[e.LevelId] == rank);
            var manager = firstAt(3);
            var director = firstAt(5) ?? firstAt(4);
            var associate = firstAt(1);
            var firstDept = logistics.Departments.First();
            if (manager != null && director != null)
            {
                var hotel = ApproverRules.CopySettings(data.Approvers.FirstOrDefault(a => a.Scope == Scopes.Department && a.TargetId == firstDept.Id && a.Product == "All")
                    ?? new ApproverSetup { Flow = ApproverRules.Default, EscalateHours = 24 }, Scopes.Department, firstDept.Id, "Hotel");
                hotel.Flow = ApproverRules.Serial;
                hotel.Level1 = new List<int> { manager.Id, director.Id };
                hotel.Level2 = new List<int>();
                data.Approvers.RemoveAll(a => a.Scope == Scopes.Department && a.TargetId == firstDept.Id && a.Product == "Hotel");
                data.Approvers.Add(hotel);
            }
            if (associate != null && manager != null)
                data.Approvers.Add(new ApproverSetup
                {
                    Scope = Scopes.Employee, TargetId = associate.Id, Product = "Air", Flow = ApproverRules.Normal,
                    Level1 = new List<int> { manager.Id }, EscalateHours = 12, EscalateTo = director != null ? director.Id : (int?)null, UpdatedOn = now
                });
            // Approver details (actions & approvals), as data version 9 stores them.
            ApproverRules.MigrateToDetails(data);
            data.Activity.RemoveAll(a => a.Kind == "approver");
            // Group and corporate names of the RBT Cliq system (data version 10).
            OrgNames.Run(data, false);
            // Location, Department, Job band and Cost center hierarchies (data version 11).
            HierarchyLevels.Run(data, false);
            ApproverCombos.Run(data, false);   // data version 12
            PolicyCombos.Run(data, false);     // data version 13
            return data;
        }
    }

    /// <summary>
    /// Data version 10: the groups take the names and codes of the RBT Cliq system (Update And Transfer Employee
    /// screen). Each corporate keeps its line of business with the new group name in front
    /// (e.g. "Northwind Logistics" → "Happiest Minds Logistics"). Ids stay the same, so rights, approvers and
    /// policies stay attached. A group or corporate whose name was already changed is left alone.
    /// </summary>
    public static class OrgNames
    {
        // old group name → new name, code, and the brand that starts its corporates' names
        static readonly string[][] Groups =
        {
            new[] { "Northwind Group", "Northwind", "Happiest Minds Group", "GRP2024092500366", "Happiest Minds" },
            new[] { "Bluepeak Industries", "Bluepeak", "TEST18 GROUP", "GRP2024101800368", "TEST18" },
            new[] { "Sunrise Conglomerate", "Sunrise", "Abhishek Corporate Group", "GRP2026030200405", "Abhishek" },
            new[] { "Vertex Holdings", "Vertex", "STS V5 Private Ltd Group", "GRP2024070300351", "STS V5" },
            new[] { "Orion Enterprises", "Orion", "Intellect design - API Group", "GRP2024060500334", "Intellect Design" },
            new[] { "Meridian Group", "Meridian", "ACG HRMS Testing Group", "GRP2025021700383", "ACG HRMS" },
        };

        public static void Run(DataRoot d, bool log)
        {
            int groups = 0, corps = 0;
            foreach (var m in Groups)
            {
                var g = d.Groups.FirstOrDefault(x => x.Name == m[0]);
                if (g == null) continue;
                g.Name = m[2];
                g.Code = m[3];
                groups++;
                var n = 0;
                foreach (var c in d.Corporates.Where(x => x.GroupId == g.Id).OrderBy(x => x.Id))
                {
                    n++;
                    if (!c.Name.StartsWith(m[1] + " ")) continue;
                    c.Name = m[4] + c.Name.Substring(m[1].Length);
                    // Corporate code in the same style as the group's: CRP + the group's number + a 2-digit sequence.
                    c.Code = "CRP" + m[3].Substring(3) + n.ToString("00");
                    corps++;
                }
            }
            if (log && groups > 0)
                DataStore.Log(d, "org", "Renamed " + groups + " groups and " + corps + " corporates to the RBT Cliq names");
        }
    }
}