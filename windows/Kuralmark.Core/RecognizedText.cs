using System.Text;

namespace Kuralmark.Core;

/// <summary>Tidies the text that Tesseract reads from a picture or PDF before it goes into the editor
/// (the cases are in shared/tests/ocr.json).</summary>
public static class RecognizedText
{
    /// <summary>Drops the U+200C that Tesseract puts after every Tamil pulli, joins the lines of a paragraph with
    /// a space, keeps paragraphs (and pages) apart with a blank line, and shrinks runs of spaces to one.</summary>
    public static string Clean(string raw)
    {
        var s = raw.Replace("\r\n", "\n").Replace('\r', '\n').Replace("\f", "\n\n").Replace("\u0BCD\u200C", "\u0BCD");
        var paragraphs = new List<string>();
        var current = new List<string>();
        foreach (var line in s.Split('\n'))
        {
            var tidy = TidyLine(line);
            if (tidy.Length == 0)
            {
                if (current.Count > 0) paragraphs.Add(string.Join(" ", current));
                current.Clear();
            }
            else current.Add(tidy);
        }
        if (current.Count > 0) paragraphs.Add(string.Join(" ", current));
        return string.Join("\n\n", paragraphs);
    }

    /// <summary>Runs of spaces, tabs and no-break spaces become one space, and the ends are trimmed.</summary>
    static string TidyLine(string line)
    {
        var sb = new StringBuilder(line.Length);
        var inSpace = false;
        foreach (var c in line)
        {
            if (c is ' ' or '\t' or '\u00A0') { inSpace = true; continue; }
            if (inSpace && sb.Length > 0) sb.Append(' ');
            inSpace = false;
            sb.Append(c);
        }
        return sb.ToString();
    }

    /// <summary>The pages of a PDF (or a picture with several frames) as one text.</summary>
    public static string JoinPages(IEnumerable<string> pages) =>
        string.Join("\n\n", pages.Select(Clean).Where(p => p.Length > 0));

    /// <summary>Sinhala letters and no Tamil ones: Kuralmark shows such text but can't read it aloud.</summary>
    public static bool SinhalaOnly(string text)
    {
        var sinhala = false;
        foreach (var c in text)
        {
            if (c is >= '\u0B80' and <= '\u0BFF') return false;
            if (c is >= '\u0D80' and <= '\u0DFF') sinhala = true;
        }
        return sinhala;
    }

    /// <summary>How alike two texts are, from 0 to 1, ignoring how they are spaced (used by the self-test).</summary>
    public static double Similarity(string a, string b)
    {
        static int[] Points(string s) =>
            string.Join(" ", s.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)).EnumerateRunes().Select(r => r.Value).ToArray();
        var x = Points(a);
        var y = Points(b);
        if (x.Length == 0 || y.Length == 0) return x.Length == 0 && y.Length == 0 ? 1 : 0;
        var row = Enumerable.Range(0, y.Length + 1).ToArray();
        for (var i = 1; i <= x.Length; i++)
        {
            var diagonal = row[0];
            row[0] = i;
            for (var j = 1; j <= y.Length; j++)
            {
                var above = row[j];
                row[j] = x[i - 1] == y[j - 1] ? diagonal : Math.Min(diagonal, Math.Min(above, row[j - 1])) + 1;
                diagonal = above;
            }
        }
        return 1 - (double)row[y.Length] / Math.Max(x.Length, y.Length);
    }
}
