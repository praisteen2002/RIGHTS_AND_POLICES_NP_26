using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace Rights_And_Polices.Models
{
    /// <summary>
    /// Checks the values of a policy rule against its catalogue definition and normalises them
    /// (unknown keys dropped, numbers as decimals, tags trimmed and de-duplicated).
    /// The same checks run in the browser (validateRule in rp-app.js) so users see errors before saving.
    /// </summary>
    public static class RuleValidator
    {
        static readonly Regex Time = new Regex(@"^([01]\d|2[0-3]):[0-5]\d$");
        const int MaxTags = 50;
        const int MaxTagLength = 60;
        const int MaxText = 300;
        const int MaxTextArea = 20000;   // long enough for terms and conditions written in HTML
        const int MaxCorpCode = 20;
        const int MaxTabName = 40;
        const int MaxPricingCode = 30;
        const int MaxDisplayName = 60;

        /// <summary>Returns an error message, or null when the rule is valid. Replaces rule.Params with the clean values.</summary>
        public static string Validate(RuleDefinition def, PolicyRule rule)
        {
            var label = def.Name + (rule.Product != null && rule.Product != "All" ? " (" + rule.Product + ")" : "");
            var input = rule.Params ?? new Dictionary<string, object>();
            var clean = new Dictionary<string, object>();

            foreach (var f in def.Fields)
            {
                object raw;
                input.TryGetValue(f.Key, out raw);
                object value;
                var error = Check(f, raw, out value);
                if (error != null)
                {
                    // A field hidden by its condition (e.g. "Upper amount" unless "Between") is not the user's problem.
                    if (!IsVisible(f, input)) { clean[f.Key] = f.Default; continue; }
                    return label + ": “" + f.Label + "” " + error;
                }
                clean[f.Key] = value;
            }

            if (def.Key == "basedOnAmount" && (clean["operator"] as string) == "Between" &&
                Convert.ToDecimal(clean["amountTo"]) <= Convert.ToDecimal(clean["amount"]))
                return label + ": “Upper amount” must be greater than “Amount”.";

            if (def.Key == "timeWindow" && string.CompareOrdinal((string)clean["from"], (string)clean["to"]) >= 0)
                return label + ": “Allowed from” must be earlier than “Allowed until”.";

            if (def.Key == "airCommunication")
            {
                var email = (clean["email"] as string ?? "").Trim();
                var mobile = (clean["mobile"] as string ?? "").Trim();
                if (email.Length > 0 && !Email.IsMatch(email)) return label + ": “Email id” is not a valid email address.";
                if (mobile.Length > 0 && !Mobile.IsMatch(mobile)) return label + ": “Mobile no.” should be 7–16 digits (a leading + is allowed).";
            }

            // Availability display, Multiple: one tab per "Number of tabs".
            if (def.Key == "hotelAvailabilityDisplay" && (clean["mode"] as string) == "Multiple")
            {
                var tabs = clean["tabs"] as Array;
                var want = int.Parse((string)clean["tabCount"]);
                if (tabs == null || tabs.Length != want) return label + ": set up all " + want + " tabs (a name and hotel types for each).";
            }

            // Approval options: hours between 1 and 720; a specific escalation employee must be named.
            if ((def.Key == "approvalEscalation" || def.Key == "bypassApprovalWindow" || def.Key == "preApprovalWindow"))
            {
                var h = Convert.ToDecimal(clean["hours"]);
                if (h < 1 || h > 720) return label + ": hours must be between 1 and 720.";
            }
            if (def.Key == "approvalEscalation" && (clean["escalateTo"] as string) == Catalog.EscalateSpecific &&
                string.IsNullOrWhiteSpace(clean["employee"] as string))
                return label + ": enter the employee ID or email to escalate to.";

            rule.Params = clean;
            return null;
        }

        /// <summary>Checks the settings of a common right that has fields. Returns an error, or null with the clean values.</summary>
        public static string ValidateRightSettings(RightDefinition def, Dictionary<string, object> input, out Dictionary<string, object> clean)
        {
            clean = null;
            var rule = new PolicyRule { Key = def.Key, Product = "All", Params = input ?? new Dictionary<string, object>() };
            var error = Validate(new RuleDefinition { Key = def.Key, Name = def.Name, Fields = def.Fields ?? new List<RuleField>() }, rule);
            if (error == null) clean = rule.Params;
            // Departure time filter: only the slots of the chosen slot length are kept.
            object hours, slots;
            int h;
            if (clean != null && def.Key == "airDeptTimeFilter" && clean.TryGetValue("hours", out hours) && int.TryParse(Convert.ToString(hours), out h)
                && clean.TryGetValue("slots", out slots) && slots is string[])
            {
                var ofLength = Catalog.AirTimeSlotsOf(h);
                clean["slots"] = ofLength.Where(((string[])slots).Contains).ToArray();
            }
            return error;
        }

        /// <summary>The catalogue defaults of a right's settings.</summary>
        public static Dictionary<string, object> Defaults(List<RuleField> fields)
        {
            return (fields ?? new List<RuleField>()).ToDictionary(f => f.Key, f => f.Default);
        }

        static bool IsVisible(RuleField f, IDictionary<string, object> values)
        {
            if (string.IsNullOrEmpty(f.ShowIf)) return true;
            var kv = f.ShowIf.Split('=');
            object v;
            return values.TryGetValue(kv[0], out v) && Convert.ToString(v) == kv[1];
        }

        static string Check(RuleField f, object raw, out object value)
        {
            value = null;
            switch (f.Type)
            {
                case "number":
                    if (raw == null && f.Optional) { value = null; return null; }   // e.g. Allow Rebook limits may be left empty
                    if (raw == null || raw is string || raw is bool || !(raw is IConvertible)) return "needs a number.";
                    decimal d;
                    try { d = Convert.ToDecimal(raw); }
                    catch (Exception) { return "needs a number."; }
                    if (d < 0) return "can’t be negative.";
                    if (d > 100000000) return "is too large.";
                    value = d;
                    return null;

                case "select":
                case "radio":
                    var s = raw as string;
                    if (s == null || !f.Options.Contains(s)) return "needs a value from the list.";
                    value = s;
                    return null;

                case "multi":
                    var picked = Strings(raw);
                    if (picked == null) return "has an invalid value.";
                    if (picked.Any(x => !f.Options.Contains(x))) return "has an option that doesn’t exist.";
                    if (picked.Count == 0 && !f.Optional) return "needs at least one option.";
                    value = picked.Distinct().ToArray();
                    return null;

                case "tags":
                    var tags = Strings(raw);
                    if (tags == null) return "has an invalid value.";
                    tags = tags.Select(t => t.Trim()).Where(t => t.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                    if (tags.Count == 0 && !f.Optional) return "needs at least one entry.";
                    if (tags.Count > MaxTags) return "can have at most " + MaxTags + " entries.";
                    if (tags.Any(t => t.Length > MaxTagLength)) return "entries must be " + MaxTagLength + " characters or fewer.";
                    value = tags.ToArray();
                    return null;

                case "fareRules":
                    return FareRules(f, raw, out value);

                case "rbdBlocks":
                    return RbdBlocks(raw, out value);

                case "fareCompare":
                    return FareCompare(f, raw, out value);

                case "excludeFares":
                    return ExcludeFares(f, raw, out value);

                case "hotelRates":
                    return HotelRates(f, raw, out value);

                case "hotelTabs":
                    return HotelTabs(f, raw, out value);

                case "payModes":
                    return PayModes(f, raw, out value);

                case "textarea":
                    var area = (raw as string ?? "").Trim();
                    if (area.Length > MaxTextArea) return "must be " + MaxTextArea + " characters or fewer.";
                    value = area;
                    return null;

                case "time":
                    var t2 = raw as string;
                    if (t2 == null || !Time.IsMatch(t2)) return "needs a time (HH:mm).";
                    value = t2;
                    return null;

                case "bool":
                    if (!(raw is bool)) return "must be on or off.";
                    value = raw;
                    return null;

                default:
                    var text = (raw as string ?? "").Trim();
                    if (text.Length > MaxText) return "must be " + MaxText + " characters or fewer.";
                    value = text;
                    return null;
            }
        }

        /// <summary>
        /// Airline-wise fare type exclusions: rows of { airportType, airlines, fareTypes, subFareTypes }.
        /// Each row removes the chosen fare types / sub fare types for the chosen airlines.
        /// </summary>
        static string FareRules(RuleField f, object raw, out object value)
        {
            value = null;
            if (raw == null) { value = new object[0]; return null; }
            var rows = raw as IEnumerable;
            if (rows == null || raw is string) return "has an invalid value.";
            var clean = new List<Dictionary<string, object>>();
            int n = 0;
            foreach (var item in rows)
            {
                n++;
                var row = item as IDictionary<string, object>;
                if (row == null) return "row " + n + " is invalid.";
                object v;
                var airport = row.TryGetValue("airportType", out v) && v is string ? (string)v : "All";
                if (!Catalog.AirportTypes.Contains(airport)) return "row " + n + ": unknown airport type.";
                var airlines = Strings(row.TryGetValue("airlines", out v) ? v : null);
                var fares = Strings(row.TryGetValue("fareTypes", out v) ? v : null);
                var subs = Strings(row.TryGetValue("subFareTypes", out v) ? v : null);
                if (airlines == null || fares == null || subs == null) return "row " + n + " is invalid.";
                airlines = airlines.Select(a => a.Trim().ToUpperInvariant()).Where(a => a.Length > 0).Distinct().ToList();
                if (airlines.Count == 0) return "row " + n + ": choose at least one airline.";
                if (airlines.Any(a => a.Length < 2 || a.Length > 3)) return "row " + n + ": airline codes are 2–3 characters (e.g. 6E, AI).";
                if (fares.Count == 0 && subs.Count == 0) return "row " + n + ": choose a fare type or sub fare type to remove.";
                if (fares.Any(x => !f.Options.Contains(x))) return "row " + n + ": has a fare type that doesn’t exist.";
                if (subs.Any(x => !Catalog.AirRuleSubFareTypes.Contains(x))) return "row " + n + ": has a sub fare type that doesn’t exist.";
                clean.Add(new Dictionary<string, object>
                {
                    { "airportType", airport }, { "airlines", airlines.ToArray() },
                    { "fareTypes", fares.Distinct().ToArray() }, { "subFareTypes", subs.Distinct().ToArray() }
                });
            }
            if (clean.Count > 50) return "can have at most 50 rows.";
            value = clean.ToArray();
            return null;
        }

        static readonly Regex Rbd = new Regex("^[A-Z]$");
        static readonly Regex AirportCode = new Regex("^[A-Z]{3}$");

        /// <summary>
        /// Block RBD rows: { location, email, airline, airport, rbds }. Location, email and airport may be "ALL";
        /// the airline is a 2–3 character code; rbds are one-letter booking classes (S, T, U...).
        /// </summary>
        static string RbdBlocks(object raw, out object value)
        {
            value = null;
            if (raw == null) { value = new object[0]; return null; }
            var rows = raw as IEnumerable;
            if (rows == null || raw is string) return "has an invalid value.";
            var clean = new List<Dictionary<string, object>>();
            int n = 0;
            Func<IDictionary<string, object>, string, string> text = (row, k) =>
            {
                object o; var s = row.TryGetValue(k, out o) && o != null ? Convert.ToString(o).Trim() : "";
                return s.Length == 0 || s.Equals("ALL", StringComparison.OrdinalIgnoreCase) ? "ALL" : s;
            };
            foreach (var item in rows)
            {
                n++;
                var row = item as IDictionary<string, object>;
                if (row == null) return "row " + n + " is invalid.";
                var location = text(row, "location");
                var email = text(row, "email");
                var airline = text(row, "airline").ToUpperInvariant();
                var airport = text(row, "airport").ToUpperInvariant();
                object v;
                var rbds = Strings(row.TryGetValue("rbds", out v) ? v : null);
                if (rbds == null) return "row " + n + " is invalid.";
                rbds = rbds.Select(x => x.Trim().ToUpperInvariant()).Where(x => x.Length > 0).Distinct().ToList();
                if (location.Length > MaxText || email.Length > MaxText) return "row " + n + ": location and email must be " + MaxText + " characters or fewer.";
                if (email != "ALL" && !email.Contains("@")) return "row " + n + ": enter an email id, or ALL.";
                if (airline == "ALL" || airline.Length < 2 || airline.Length > 3) return "row " + n + ": choose an airline (a 2–3 character code, e.g. 6E, AI).";
                if (airport != "ALL" && !AirportCode.IsMatch(airport)) return "row " + n + ": the airport is a 3-letter code (e.g. DEL), or ALL.";
                if (rbds.Count == 0) return "row " + n + ": enter the booking classes to block (e.g. S, T, U).";
                if (rbds.Any(x => !Rbd.IsMatch(x))) return "row " + n + ": booking classes are single letters (e.g. S, T, U).";
                clean.Add(new Dictionary<string, object>
                {
                    { "location", location }, { "email", email }, { "airline", airline }, { "airport", airport }, { "rbds", rbds.ToArray() }
                });
            }
            if (clean.Count > 50) return "can have at most 50 rows.";
            value = clean.ToArray();
            return null;
        }

        /// <summary>
        /// Personal Booking (Exclude Fares) rows: { department, email, airline, airport, fareTypes }. Department, email,
        /// airline and airport may be "ALL"; a row needs at least one fare type to leave out.
        /// </summary>
        static string ExcludeFares(RuleField f, object raw, out object value)
        {
            value = null;
            if (raw == null) { value = new object[0]; return null; }
            var rows = raw as IEnumerable;
            if (rows == null || raw is string) return "has an invalid value.";
            var clean = new List<Dictionary<string, object>>();
            int n = 0;
            foreach (var item in rows)
            {
                n++;
                var row = item as IDictionary<string, object>;
                if (row == null) return "row " + n + " is invalid.";
                Func<string, string> text = k =>
                {
                    object o; var s = row.TryGetValue(k, out o) && o != null ? Convert.ToString(o).Trim() : "";
                    return s.Length == 0 || s.Equals("ALL", StringComparison.OrdinalIgnoreCase) ? "ALL" : s;
                };
                var department = text("department");
                var email = text("email");
                var airline = text("airline").ToUpperInvariant();
                var airport = text("airport").ToUpperInvariant();
                object v;
                var fares = Strings(row.TryGetValue("fareTypes", out v) ? v : null);
                if (fares == null) return "row " + n + " is invalid.";
                if (department.Length > MaxText || email.Length > MaxText) return "row " + n + ": department and email must be " + MaxText + " characters or fewer.";
                if (email != "ALL" && !email.Contains("@")) return "row " + n + ": enter an email id, or ALL.";
                if (airline != "ALL" && (airline.Length < 2 || airline.Length > 3)) return "row " + n + ": the airline is a 2–3 character code (e.g. 6E, AI), or ALL.";
                if (airport != "ALL" && !AirportCode.IsMatch(airport)) return "row " + n + ": the airport is a 3-letter code (e.g. DEL), or ALL.";
                if (fares.Any(x => !f.Options.Contains(x))) return "row " + n + ": has a fare type that doesn’t exist.";
                if (fares.Count == 0) return "row " + n + ": choose at least one fare type to exclude.";
                clean.Add(new Dictionary<string, object>
                {
                    { "department", department }, { "email", email }, { "airline", airline }, { "airport", airport },
                    { "fareTypes", f.Options.Where(fares.Contains).ToArray() }
                });
            }
            if (clean.Count > 50) return "can have at most 50 rows.";
            value = clean.ToArray();
            return null;
        }

        /// <summary>
        /// Fare Comparison rows: { location, email, fareTypes, restrictSameFlight }. Location and email may be "ALL";
        /// a row needs a fare type or "Restrict same flight fare".
        /// </summary>
        static string FareCompare(RuleField f, object raw, out object value)
        {
            value = null;
            if (raw == null) { value = new object[0]; return null; }
            var rows = raw as IEnumerable;
            if (rows == null || raw is string) return "has an invalid value.";
            var clean = new List<Dictionary<string, object>>();
            int n = 0;
            foreach (var item in rows)
            {
                n++;
                var row = item as IDictionary<string, object>;
                if (row == null) return "row " + n + " is invalid.";
                object v;
                Func<string, string> text = k =>
                {
                    object o; var s = row.TryGetValue(k, out o) && o != null ? Convert.ToString(o).Trim() : "";
                    return s.Length == 0 || s.Equals("ALL", StringComparison.OrdinalIgnoreCase) ? "ALL" : s;
                };
                var location = text("location");
                var email = text("email");
                var fares = Strings(row.TryGetValue("fareTypes", out v) ? v : null);
                if (fares == null) return "row " + n + " is invalid.";
                var restrict = row.TryGetValue("restrictSameFlight", out v) && v is bool && (bool)v;
                if (location.Length > MaxText || email.Length > MaxText) return "row " + n + ": location and email must be " + MaxText + " characters or fewer.";
                if (email != "ALL" && !email.Contains("@")) return "row " + n + ": enter an email id, or ALL.";
                if (fares.Any(x => !f.Options.Contains(x))) return "row " + n + ": has a fare type that doesn’t exist.";
                if (fares.Count == 0 && !restrict) return "row " + n + ": choose a fare type, or Restrict same flight fare.";
                clean.Add(new Dictionary<string, object>
                {
                    { "location", location }, { "email", email },
                    { "fareTypes", f.Options.Where(fares.Contains).ToArray() }, { "restrictSameFlight", restrict }
                });
            }
            if (clean.Count > 50) return "can have at most 50 rows.";
            value = clean.ToArray();
            return null;
        }

        /// <summary>
        /// Payment modes of a trip type: { modes, cards, passThrough }. Topup and Non-UATP exclude each other; ADOC link needs Topup or Non-UATP;
        /// cards are kept only with Payment Gateway, and Pay at hotel / Bill to company only with Pass Through (Accommodation).
        /// </summary>
        static string PayModes(RuleField f, object raw, out object value)
        {
            value = null;
            var row = raw as IDictionary<string, object>;
            if (raw != null && row == null) return "has an invalid value.";
            object v;
            var modes = Strings(row != null && row.TryGetValue("modes", out v) ? v : null) ?? new List<string>();
            var cards = Strings(row != null && row.TryGetValue("cards", out v) ? v : null) ?? new List<string>();
            var pass = row != null && row.TryGetValue("passThrough", out v) && v is string ? (string)v : Catalog.PayPassThroughOptions[0];
            if (modes.Any(m => !f.Options.Contains(m))) return "has a payment mode that doesn’t exist.";
            foreach (var pair in Catalog.PayExclusive)
                if (modes.Contains(pair[0]) && modes.Contains(pair[1])) return "can’t have both " + pair[0] + " and " + pair[1] + ".";
            // ADOC link without Topup or Non-UATP is dropped (the screen shows it unticked), so older values still save.
            foreach (var need in Catalog.PayNeeds)
            {
                var with = need.Skip(1).Where(f.Options.Contains).ToList();
                if (with.Count > 0 && !with.Any(modes.Contains)) modes.Remove(need[0]);
            }
            if (cards.Any(c => !Catalog.PayGatewayCards.Contains(c))) return "has a card type that doesn’t exist.";
            if (!Catalog.PayPassThroughOptions.Contains(pass)) return "has an invalid Pass Through option.";
            if (!modes.Contains(Catalog.PayGateway)) cards = new List<string>();
            if (!f.PassThroughChoice || !modes.Contains(Catalog.PayPassThrough)) pass = Catalog.PayPassThroughOptions[0];
            value = new Dictionary<string, object>
            {
                { "modes", f.Options.Where(modes.Contains).ToArray() },
                { "cards", Catalog.PayGatewayCards.Where(cards.Contains).ToArray() },
                { "passThrough", pass }
            };
            return null;
        }

        /// <summary>
        /// Hotel types with star ratings (Accommodation rates): one row per hotel type of the field, in its order,
        /// { code, on, stars (1–5), corpCode (GDS types only) }. Missing rows get the field's default row.
        /// </summary>
        static string HotelRates(RuleField f, object raw, out object value)
        {
            value = null;
            var given = new Dictionary<string, IDictionary<string, object>>();
            if (raw != null)
            {
                var rows = raw as IEnumerable;
                if (rows == null || raw is string) return "has an invalid value.";
                foreach (var item in rows)
                {
                    var row = item as IDictionary<string, object>;
                    object v;
                    if (row == null || !row.TryGetValue("code", out v) || !(v is string)) return "has an invalid row.";
                    if (!f.Options.Contains((string)v)) return "has a hotel type that doesn’t exist.";
                    given[(string)v] = row;
                }
            }
            var clean = new List<Dictionary<string, object>>();
            foreach (var code in f.Options)
            {
                IDictionary<string, object> row;
                object v;
                var on = !Catalog.HotelOffByDefault.Contains(code);
                var stars = new List<int> { 1, 2, 3, 4, 5 };
                var corp = "";
                if (given.TryGetValue(code, out row))
                {
                    if (row.TryGetValue("on", out v)) { if (!(v is bool)) return Catalog.HotelTypeName(code) + ": must be on or off."; on = (bool)v; }
                    if (row.TryGetValue("stars", out v) && v != null)
                    {
                        var list = v as IEnumerable;
                        if (list == null || v is string) return Catalog.HotelTypeName(code) + ": invalid star rating.";
                        stars = new List<int>();
                        foreach (var s in list)
                        {
                            if (!(s is IConvertible) || s is string || s is bool) return Catalog.HotelTypeName(code) + ": invalid star rating.";
                            int n;
                            try { n = Convert.ToInt32(s); } catch (Exception) { return Catalog.HotelTypeName(code) + ": invalid star rating."; }
                            if (n < 1 || n > 5) return Catalog.HotelTypeName(code) + ": star ratings are 1 to 5.";
                            stars.Add(n);
                        }
                        stars = stars.Distinct().OrderBy(n => n).ToList();
                    }
                    if (row.TryGetValue("corpCode", out v) && v != null)
                    {
                        if (!(v is string)) return Catalog.HotelTypeName(code) + ": invalid pricing code.";
                        corp = ((string)v).Trim().ToUpperInvariant();
                    }
                }
                if (!Catalog.HotelCodeTypes.Contains(code)) corp = "";
                if (corp.Length > MaxCorpCode) return Catalog.HotelTypeName(code) + ": pricing code must be " + MaxCorpCode + " characters or fewer.";
                if (on && stars.Count == 0) return Catalog.HotelTypeName(code) + ": choose at least one star rating, or untick it.";
                var cleanRow = new Dictionary<string, object> { { "code", code }, { "on", on }, { "stars", stars.ToArray() }, { "corpCode", corp } };
                if (code == Catalog.HotelTrvInxt)
                {
                    object providers;
                    var error = TrvProviders(row != null && row.TryGetValue("providers", out v) ? v : null, out providers);
                    if (error != null) return Catalog.HotelTypeName(code) + " providers: " + error;
                    cleanRow["providers"] = providers;
                }
                clean.Add(cleanRow);
            }
            value = clean.ToArray();
            return null;
        }

        /// <summary>
        /// TrvInxt providers: rows of { providerId, pricingCode, displayName, allowMembership } (the "TrvInxt Provider" window).
        /// Each provider once; a provider is required on every row.
        /// </summary>
        static string TrvProviders(object raw, out object value)
        {
            value = new object[0];
            if (raw == null) return null;
            var rows = raw as IEnumerable;
            if (rows == null || raw is string) return "invalid value.";
            var clean = new List<Dictionary<string, object>>();
            var seen = new HashSet<string>();
            int n = 0;
            foreach (var item in rows)
            {
                n++;
                var row = item as IDictionary<string, object>;
                if (row == null) return "row " + n + " is invalid.";
                object v;
                var id = (row.TryGetValue("providerId", out v) ? v as string : null) ?? "";
                if (id.Length == 0) return "row " + n + ": choose a provider.";
                if (!Catalog.TrvInxtProviders.Contains(id)) return "row " + n + ": unknown provider.";
                if (!seen.Add(id)) return "row " + n + ": " + id + " is already listed.";
                var pricing = ((row.TryGetValue("pricingCode", out v) ? v as string : null) ?? "").Trim();
                var display = ((row.TryGetValue("displayName", out v) ? v as string : null) ?? "").Trim();
                if (pricing.Length > MaxPricingCode) return "row " + n + ": pricing code must be " + MaxPricingCode + " characters or fewer.";
                if (display.Length > MaxDisplayName) return "row " + n + ": display name must be " + MaxDisplayName + " characters or fewer.";
                var member = row.TryGetValue("allowMembership", out v) && v is bool && (bool)v;
                clean.Add(new Dictionary<string, object> { { "providerId", id }, { "pricingCode", pricing }, { "displayName", display }, { "allowMembership", member } });
            }
            value = clean.ToArray();
            return null;
        }

        /// <summary>
        /// Availability display tabs (Multiple): rows of { name, products (hotel type codes), offline (Offline form), order }.
        /// An "Offline form" tab has no hotel types and no display order, as on the old screen.
        /// </summary>
        static string HotelTabs(RuleField f, object raw, out object value)
        {
            value = null;
            if (raw == null) { value = new object[0]; return null; }
            var rows = raw as IEnumerable;
            if (rows == null || raw is string) return "has an invalid value.";
            var orders = Catalog.HotelDisplayOrders;
            var clean = new List<Dictionary<string, object>>();
            int n = 0;
            foreach (var item in rows)
            {
                n++;
                var row = item as IDictionary<string, object>;
                if (row == null) return "tab " + n + " is invalid.";
                object v;
                var name = (row.TryGetValue("name", out v) ? v as string : null) ?? "";
                name = name.Trim();
                if (name.Length == 0) return "tab " + n + ": enter a name.";
                if (name.Length > MaxTabName) return "tab " + n + ": the name must be " + MaxTabName + " characters or fewer.";
                var offline = row.TryGetValue("offline", out v) && v is bool && (bool)v;
                var products = Strings(row.TryGetValue("products", out v) ? v : null);
                if (products == null) return "tab " + n + " is invalid.";
                if (products.Any(p => !f.Options.Contains(p))) return "tab " + n + ": has a hotel type that doesn’t exist.";
                var order = (row.TryGetValue("order", out v) ? v as string : null) ?? "Default";
                if (!orders.Contains(order)) return "tab " + n + ": has a display order that doesn’t exist.";
                if (offline) { products = new List<string>(); order = "Default"; }
                else if (products.Count == 0) return "tab " + n + ": choose at least one hotel type, or Offline form.";
                clean.Add(new Dictionary<string, object> { { "name", name }, { "products", products.Distinct().ToArray() }, { "offline", offline }, { "order", order } });
            }
            if (clean.Count > 5) return "can have at most 5 tabs.";
            value = clean.ToArray();
            return null;
        }

        static readonly Regex Email = new Regex(@"^[^@\s]+@[^@\s]+\.[^@\s]+$");
        static readonly Regex Mobile = new Regex(@"^\+?[0-9 ]{7,16}$");

        static List<string> Strings(object raw)
        {
            if (raw == null) return new List<string>();
            if (raw is string) return null;
            var list = raw as IEnumerable;
            if (list == null) return null;
            var result = new List<string>();
            foreach (var item in list)
            {
                var s = item as string;
                if (s == null) return null;
                result.Add(s);
            }
            return result;
        }
    }
}
