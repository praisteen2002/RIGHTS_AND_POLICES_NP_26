#nullable enable
using System.Text;

namespace Employee_Management.Operations.Helpers;

/// <summary>Converts between zero-based column positions and Excel column letters, and normalises header text.</summary>
public static class ExcelColumnMapper
{
    public static string ToLetter(int zeroBasedIndex)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(zeroBasedIndex);
        var n = zeroBasedIndex + 1;
        Span<char> buffer = stackalloc char[4];
        var pos = buffer.Length;
        while (n > 0)
        {
            var rem = (n - 1) % 26;
            buffer[--pos] = (char)('A' + rem);
            n = (n - 1) / 26;
        }
        return new string(buffer[pos..]);
    }

    public static int ToIndex(string letters)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(letters);
        var result = 0;
        foreach (var ch in letters.Trim().ToUpperInvariant())
        {
            if (ch is < 'A' or > 'Z') throw new ArgumentException($"Invalid column letter '{letters}'.", nameof(letters));
            result = result * 26 + (ch - 'A' + 1);
        }
        return result - 1;
    }

    /// <summary>Trims, collapses internal whitespace and lower-cases. Used only to detect formatting differences.</summary>
    public static string NormalizeHeader(string? header)
    {
        if (string.IsNullOrWhiteSpace(header)) return "";
        var sb = new StringBuilder(header.Length);
        var lastWasSpace = false;
        foreach (var ch in header.Trim())
        {
            if (char.IsWhiteSpace(ch))
            {
                if (!lastWasSpace) sb.Append(' ');
                lastWasSpace = true;
            }
            else
            {
                sb.Append(char.ToLowerInvariant(ch));
                lastWasSpace = false;
            }
        }
        return sb.ToString();
    }
}
