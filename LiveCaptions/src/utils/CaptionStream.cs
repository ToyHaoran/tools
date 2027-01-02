using System.Text.RegularExpressions;

namespace LiveCaptionsTranslator.utils;

// Windows supplies a rolling, revisable snapshot, not a stream of individual sentences.
internal sealed class CaptionStream
{
    private string snapshot = "", prefix = "";
    private static readonly Regex boundaries = new(
        @"(?:[。！？!?]+|(?<!\d)\.+(?!\w)|(?<=\d)\.+(?!\d))[""”’）)]*|\n",
        RegexOptions.Compiled);

    public string[]? Read(string raw)
    {
        var next = Regex.Replace(raw, @"\s+", " ").Trim();
        if (next.Length == 0 || snapshot == next) return null;
        if (snapshot.Length != 0)
        {
            int start = FindStart(snapshot, next);
            if (start < 0)
            {
                // A fresh, disjoint block must not overwrite an unfinished sentence.
                prefix += snapshot + "\n";
            }
            else if (start > 0)
                prefix += snapshot[..start];
        }
        snapshot = next;
        if (prefix.Length > 16384) prefix = prefix[^16384..];
        return Split(prefix + snapshot).TakeLast(64).ToArray();
    }

    private static int FindStart(string old, string next)
    {
        if (next.StartsWith(old, StringComparison.Ordinal) || old.StartsWith(next, StringComparison.Ordinal))
            return 0;

        // Similar short sentences can be consecutive, even when the old block vanished.
        if (TextUtil.PUNC_EOS.Contains(old[^1]) && old.IndexOfAny(TextUtil.PUNC_EOS) == old.Length - 1)
        {
            string stem = old[..^1];
            if (stem.Length > 0 && next.StartsWith(stem, StringComparison.OrdinalIgnoreCase)) return 0;
            if (TextUtil.PUNC_EOS.Contains(next[^1])) return -1;
        }

        // Match the start of the new viewport even if its last words were corrected.
        int longest = 0, position = -1;
        for (int i = old.IndexOf(next[0]); i >= 0; i = old.IndexOf(next[0], i + 1))
        {
            int n = 0;
            while (n < next.Length && i + n < old.Length && old[i + n] == next[n]) n++;
            if (n > longest && (n >= 8 || (i + n == old.Length && n >= 2) ||
                (i == 0 && (n >= 3 || !TextUtil.PUNC_EOS.Contains(old[^1])))))
            {
                longest = n;
                position = i;
            }
            if (n == next.Length || n == old.Length - i && n >= 8) break;
        }
        return position;
    }

    private static IEnumerable<string> Split(string text)
    {
        int offset = 0;
        foreach (int end in boundaries.Matches(text).Select(m => m.Index + m.Length).Append(text.Length))
        {
            string part = text[offset..end].Trim();
            offset = end;
            while (part.Length > 220)
            {
                int cut = part.LastIndexOf(' ', 219);
                if (cut < 100) cut = char.IsLowSurrogate(part[220]) ? 219 : 220;
                yield return part[..cut];
                part = part[cut..].TrimStart();
            }
            if (part.Length > 0) yield return part;
        }
    }
}
