using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.Json;

namespace Rights_And_Polices.Models
{
    /// <summary>Leaves a property or field out of JSON (as System.Web.Script.Serialization.ScriptIgnoreAttribute did).</summary>
    [AttributeUsage(AttributeTargets.Property | AttributeTargets.Field)]
    public sealed class ScriptIgnoreAttribute : Attribute { }

    /// <summary>
    /// A replacement for System.Web.Script.Serialization.JavaScriptSerializer (.NET Framework), which .NET 10 does not
    /// have. The application's logic depends on how that class behaved, so this one behaves the same way:
    ///   • DeserializeObject: objects → Dictionary&lt;string, object&gt;, arrays → object[], whole numbers → int (then
    ///     long, then decimal), other numbers → decimal (double only when decimal can't hold them), true/false → bool.
    ///   • Deserialize&lt;T&gt;: JSON property names match C# properties and fields ignoring case; unknown names are
    ///     skipped; values are converted to the member's type (numbers, strings, enums, lists, arrays, dictionaries).
    ///   • Serialize: public fields and properties under their C# names (no renaming), nulls included, dictionaries as
    ///     objects, any other IEnumerable as an array, enums as numbers, DateTime as "\/Date(ms)\/", and strings escaped
    ///     like the old serializer (&lt; &gt; &amp; ' as < > & '), so JSON stored in SQL Server is
    ///     byte-for-byte what the .NET Framework version wrote.
    /// </summary>
    public class JavaScriptSerializer
    {
        public int MaxJsonLength { get; set; } = int.MaxValue;
        public int RecursionLimit { get; set; } = 256;

        // ------------------------------------------------------------------ reading

        public object DeserializeObject(string input)
        {
            if (input == null) throw new ArgumentNullException(nameof(input));
            if (input.Length > MaxJsonLength) throw new ArgumentException("The JSON text is longer than MaxJsonLength.");
            // Empty or blank text was read as null, not as an error.
            if (string.IsNullOrWhiteSpace(input)) return null;
            var options = new JsonDocumentOptions { MaxDepth = RecursionLimit, AllowTrailingCommas = false };
            try
            {
                using (var doc = JsonDocument.Parse(input, options))
                    return ToObject(doc.RootElement);
            }
            catch (JsonException ex)
            {
                // The old serializer threw ArgumentException for text that is not JSON; callers catch exactly that
                // (e.g. SqlSource.ParseObject for a CPR_RIGHTS_VALUE such as "N").
                throw new ArgumentException("Invalid JSON primitive: " + ex.Message, nameof(input), ex);
            }
        }

        public T Deserialize<T>(string input)
        {
            return (T)ConvertToType(DeserializeObject(input), typeof(T));
        }

        public object Deserialize(string input, Type targetType)
        {
            return ConvertToType(DeserializeObject(input), targetType);
        }

        public T ConvertToType<T>(object obj)
        {
            return (T)ConvertToType(obj, typeof(T));
        }

        static object ToObject(JsonElement e)
        {
            switch (e.ValueKind)
            {
                case JsonValueKind.Object:
                    var d = new Dictionary<string, object>();
                    foreach (var p in e.EnumerateObject()) d[p.Name] = ToObject(p.Value);
                    return d;
                case JsonValueKind.Array:
                    return e.EnumerateArray().Select(ToObject).ToArray();
                case JsonValueKind.String:
                    return ParseString(e.GetRawText(), e.GetString());
                case JsonValueKind.Number:
                    return ParseNumber(e.GetRawText());
                case JsonValueKind.True: return true;
                case JsonValueKind.False: return false;
                default: return null;
            }
        }

        /// <summary>
        /// "\/Date(1700000000000)\/" (written with the escaped slashes) was turned into a DateTime by the old serializer;
        /// every other string, including "/Date(...)/" without the escapes, is kept as text.
        /// </summary>
        static object ParseString(string raw, string s)
        {
            if (s != null && raw.StartsWith("\"\\/Date(", StringComparison.Ordinal) && raw.EndsWith(")\\/\"", StringComparison.Ordinal))
            {
                var inner = s.Substring(6, s.Length - 8);
                var cut = inner.IndexOfAny(new[] { '+', '-' }, 1);
                long ms;
                if (long.TryParse(cut > 0 ? inner.Substring(0, cut) : inner, NumberStyles.Integer, CultureInfo.InvariantCulture, out ms))
                    return new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(ms);
            }
            return s;
        }

        static object ParseNumber(string raw)
        {
            // As the old serializer: int, then long, then decimal; a number with an exponent (1e3) is a double.
            int i;
            if (int.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out i)) return i;
            long l;
            if (long.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out l)) return l;
            decimal m;
            if (raw.IndexOfAny(new[] { 'e', 'E' }) < 0 && decimal.TryParse(raw, NumberStyles.Number, CultureInfo.InvariantCulture, out m)) return m;
            return double.Parse(raw, NumberStyles.Float, CultureInfo.InvariantCulture);
        }

        // ------------------------------------------------------------------ converting to a type

        public object ConvertToType(object value, Type type)
        {
            if (type == typeof(object)) return value;
            if (value == null)
            {
                if (!type.IsValueType || Nullable.GetUnderlyingType(type) != null) return null;
                throw new InvalidOperationException("Cannot convert null to " + type.Name + ".");
            }
            if (type.IsInstanceOfType(value) && !(value is IDictionary<string, object>) && !(value is object[])) return value;

            var under = Nullable.GetUnderlyingType(type);
            if (under != null)
            {
                // As the old serializer: "" for an optional number / switch means "not set".
                if (value is string && ((string)value).Length == 0) return null;
                return ConvertToType(value, under);
            }

            if (type == typeof(string))
            {
                if (value is string) return value;
                if (value is IDictionary || value is object[])
                    throw new InvalidOperationException("Cannot convert " + value.GetType().Name + " to String.");
                return InvariantText(value);
            }
            if (type.IsEnum)
            {
                var s = value as string;
                if (s != null) return Enum.Parse(type, s, true);
                return Enum.ToObject(type, Convert.ChangeType(value, Enum.GetUnderlyingType(type), CultureInfo.InvariantCulture));
            }
            if (type == typeof(Guid)) return value is Guid ? value : Guid.Parse(Convert.ToString(value, CultureInfo.InvariantCulture));
            if (type == typeof(DateTime))
            {
                if (value is DateTime) return value;
                return DateTime.Parse(Convert.ToString(value, CultureInfo.InvariantCulture), CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind);
            }
            if (type.IsPrimitive || type == typeof(decimal))
            {
                if (value is IDictionary || value is object[])
                    throw new InvalidOperationException("Cannot convert " + value.GetType().Name + " to " + type.Name + ".");
                return ParsePrimitive(value as string ?? InvariantText(value), type);
            }

            var dict = value as IDictionary<string, object>;
            var list = value as object[];

            // Dictionaries: Dictionary<string, X>, IDictionary<string, X>, IDictionary.
            if (dict != null)
            {
                var dictTypes = DictionaryTypes(type);
                if (dictTypes != null)
                {
                    var target = type.IsInterface
                        ? (IDictionary)Activator.CreateInstance(typeof(Dictionary<,>).MakeGenericType(dictTypes))
                        : (IDictionary)Activator.CreateInstance(type);
                    foreach (var kv in dict)
                        target[ConvertToType(kv.Key, dictTypes[0])] = dictTypes[1] == typeof(object)
                            ? Loose(kv.Value)   // as the old serializer: arrays inside a Dictionary<string, object> are ArrayLists
                            : ConvertToType(kv.Value, dictTypes[1]);
                    return target;
                }
                return ToCustomObject(dict, type);
            }

            // Lists and arrays.
            if (list != null)
            {
                if (type.IsArray)
                {
                    var el = type.GetElementType();
                    var arr = Array.CreateInstance(el, list.Length);
                    for (var k = 0; k < list.Length; k++) arr.SetValue(ConvertToType(list[k], el), k);
                    return arr;
                }
                var elType = ElementType(type);
                if (elType != null)
                {
                    Type concrete = type;
                    if (type.IsInterface || type.IsAbstract) concrete = typeof(List<>).MakeGenericType(elType);
                    var target = Activator.CreateInstance(concrete);
                    var add = concrete.GetMethod("Add", new[] { elType });
                    foreach (var item in list) add.Invoke(target, new[] { ConvertToType(item, elType) });
                    return target;
                }
                if (typeof(IList).IsAssignableFrom(type) && !type.IsInterface)
                {
                    var target = (IList)Activator.CreateInstance(type);
                    foreach (var item in list) target.Add(item);
                    return target;
                }
                if (type.IsAssignableFrom(typeof(object[]))) return list;
            }

            if (value is IConvertible && typeof(IConvertible).IsAssignableFrom(type))
                return Convert.ChangeType(value, type, CultureInfo.InvariantCulture);
            throw new InvalidOperationException("Cannot convert " + value.GetType().Name + " to " + type.Name + ".");
        }

        /// <summary>A parsed value as the old serializer kept it under an "object" dictionary value: arrays as ArrayList.</summary>
        static object Loose(object value)
        {
            var arr = value as object[];
            if (arr != null)
            {
                var list = new ArrayList(arr.Length);
                foreach (var x in arr) list.Add(Loose(x));
                return list;
            }
            var d = value as IDictionary<string, object>;
            if (d != null)
            {
                var copy = new Dictionary<string, object>();
                foreach (var kv in d) copy[kv.Key] = Loose(kv.Value);
                return copy;
            }
            return value;
        }

        /// <summary>A number or switch as text, the way .NET's type converters wrote it (true → "True").</summary>
        static string InvariantText(object value)
        {
            if (value is double) return ((double)value).ToString("R", CultureInfo.InvariantCulture);
            if (value is float) return ((float)value).ToString("R", CultureInfo.InvariantCulture);
            return Convert.ToString(value, CultureInfo.InvariantCulture);
        }

        /// <summary>
        /// Text to a number or switch, as the old serializer did (through the type's converter): "5" and 5 give 5, but
        /// 1.7 or 1.0 for a whole number, or 1 for true / false, are refused rather than rounded or guessed.
        /// </summary>
        static object ParsePrimitive(string s, Type type)
        {
            var inv = CultureInfo.InvariantCulture;
            s = s.Trim();
            if (type == typeof(bool)) return bool.Parse(s);
            if (type == typeof(int)) return int.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(long)) return long.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(short)) return short.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(byte)) return byte.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(sbyte)) return sbyte.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(uint)) return uint.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(ulong)) return ulong.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(ushort)) return ushort.Parse(s, NumberStyles.Integer, inv);
            if (type == typeof(decimal)) return decimal.Parse(s, NumberStyles.Number | NumberStyles.AllowExponent, inv);
            if (type == typeof(double)) return double.Parse(s, NumberStyles.Float | NumberStyles.AllowThousands, inv);
            if (type == typeof(float)) return float.Parse(s, NumberStyles.Float | NumberStyles.AllowThousands, inv);
            if (type == typeof(char)) return char.Parse(s);
            return Convert.ChangeType(s, type, inv);
        }

        static Type[] DictionaryTypes(Type type)
        {
            if (type == typeof(IDictionary) || type == typeof(Hashtable)) return new[] { typeof(object), typeof(object) };
            foreach (var t in new[] { type }.Concat(type.GetInterfaces()))
                if (t.IsGenericType && t.GetGenericTypeDefinition() == typeof(IDictionary<,>)) return t.GetGenericArguments();
            return null;
        }

        static Type ElementType(Type type)
        {
            foreach (var t in new[] { type }.Concat(type.GetInterfaces()))
            {
                if (!t.IsGenericType) continue;
                var g = t.GetGenericTypeDefinition();
                if (g == typeof(IEnumerable<>) || g == typeof(ICollection<>) || g == typeof(IList<>) ||
                    g == typeof(IReadOnlyList<>) || g == typeof(IReadOnlyCollection<>) || g == typeof(ISet<>))
                    return t.GetGenericArguments()[0];
            }
            return null;
        }

        object ToCustomObject(IDictionary<string, object> dict, Type type)
        {
            var target = Activator.CreateInstance(type, true);
            foreach (var kv in dict)
            {
                // Names match ignoring case, as in the old serializer ("corporateId" fills CorporateId).
                var prop = type.GetProperty(kv.Key, BindingFlags.Instance | BindingFlags.Public | BindingFlags.IgnoreCase);
                if (prop != null && prop.CanWrite && prop.GetIndexParameters().Length == 0)
                {
                    prop.SetValue(target, ConvertToType(kv.Value, prop.PropertyType));
                    continue;
                }
                var field = type.GetField(kv.Key, BindingFlags.Instance | BindingFlags.Public | BindingFlags.IgnoreCase);
                if (field != null && !field.IsInitOnly) field.SetValue(target, ConvertToType(kv.Value, field.FieldType));
            }
            return target;
        }

        // ------------------------------------------------------------------ writing

        public string Serialize(object obj)
        {
            var sb = new StringBuilder();
            Write(sb, obj, 0);
            if (sb.Length > MaxJsonLength) throw new InvalidOperationException("The JSON text is longer than MaxJsonLength.");
            return sb.ToString();
        }

        void Write(StringBuilder sb, object o, int depth)
        {
            if (depth > RecursionLimit) throw new ArgumentException("RecursionLimit exceeded.");
            if (o == null || o is DBNull) { sb.Append("null"); return; }
            var s = o as string;
            if (s != null) { WriteString(sb, s); return; }
            if (o is char) { if ((char)o == '\0') sb.Append("null"); else WriteString(sb, o.ToString()); return; }
            if (o is bool) { sb.Append((bool)o ? "true" : "false"); return; }
            if (o is Enum) { sb.Append(Convert.ToInt64(o, CultureInfo.InvariantCulture).ToString(CultureInfo.InvariantCulture)); return; }
            // "R" (capital) gives 1E+20 as .NET Framework did; -0 was written as 0.
            if (o is double) { var v = (double)o; sb.Append(v == 0 ? "0" : v.ToString("R", CultureInfo.InvariantCulture)); return; }
            if (o is float) { var v = (float)o; sb.Append(v == 0 ? "0" : v.ToString("R", CultureInfo.InvariantCulture)); return; }
            if (o is decimal || o is int || o is long || o is short || o is byte || o is sbyte || o is uint || o is ulong || o is ushort)
            { sb.Append(((IFormattable)o).ToString(null, CultureInfo.InvariantCulture)); return; }
            if (o is DateTime)
            {
                var utc = ((DateTime)o).ToUniversalTime();
                var ms = (long)(utc - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
                sb.Append("\"\\/Date(").Append(ms.ToString(CultureInfo.InvariantCulture)).Append(")\\/\"");
                return;
            }
            if (o is Guid || o is Uri) { WriteString(sb, o.ToString()); return; }

            var dict = o as IDictionary;
            if (dict != null)
            {
                sb.Append('{');
                var first = true;
                foreach (DictionaryEntry kv in dict)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    WriteString(sb, Convert.ToString(kv.Key, CultureInfo.InvariantCulture));
                    sb.Append(':');
                    Write(sb, kv.Value, depth + 1);
                }
                sb.Append('}');
                return;
            }
            var seq = o as IEnumerable;
            if (seq != null)
            {
                sb.Append('[');
                var first = true;
                foreach (var item in seq)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    Write(sb, item, depth + 1);
                }
                sb.Append(']');
                return;
            }

            // Any other object: public fields, then public readable properties, under their own names.
            var type = o.GetType();
            sb.Append('{');
            var firstMember = true;
            foreach (var f in type.GetFields(BindingFlags.Instance | BindingFlags.Public))
            {
                if (f.IsDefined(typeof(ScriptIgnoreAttribute), true)) continue;
                if (!firstMember) sb.Append(',');
                firstMember = false;
                WriteString(sb, f.Name);
                sb.Append(':');
                Write(sb, f.GetValue(o), depth + 1);
            }
            foreach (var p in type.GetProperties(BindingFlags.Instance | BindingFlags.Public))
            {
                if (!p.CanRead || p.GetIndexParameters().Length > 0 || p.GetGetMethod() == null) continue;
                if (p.IsDefined(typeof(ScriptIgnoreAttribute), true)) continue;
                if (!firstMember) sb.Append(',');
                firstMember = false;
                WriteString(sb, p.Name);
                sb.Append(':');
                Write(sb, p.GetValue(o), depth + 1);
            }
            sb.Append('}');
        }

        /// <summary>Quotes and escapes a string exactly as the .NET Framework JavaScriptSerializer did.</summary>
        static void WriteString(StringBuilder sb, string s)
        {
            sb.Append('"');
            foreach (var c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\b': sb.Append("\\b"); break;
                    case '\f': sb.Append("\\f"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    case '<': case '>': case '&': case '\'':
                        sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture)); break;
                    default:
                        if (c < ' ' || c == '\u0085' || c == (char)0x2028 || c == (char)0x2029)
                            sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
        }
    }
}
