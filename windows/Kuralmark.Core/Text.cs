using System.Globalization;
using System.Text;

namespace Kuralmark.Core;

/// <summary>One part of the text, read in one go, and the silence after it.</summary>
public sealed record Chunk(string Text, int PauseMs);

/// <summary>The text rules in shared/text.json. scripts/check-shared.mjs has the same rules in JavaScript,
/// and shared/tests/*.json holds the cases every version must agree on. Lengths count Unicode code points.</summary>
public static class TextRulesEngine
{
    enum Kind { Sentence = 0, Line = 1, Paragraph = 2, End = 3 }

    sealed class Unit(string text, Kind kind)
    {
        public string Text = text;
        public Kind Kind = kind;
    }

    public static bool IsMark(int cp) => Rune.IsValid(cp) && Rune.GetUnicodeCategory(new Rune(cp)) is
        UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark or UnicodeCategory.EnclosingMark;

    public static bool IsWordChar(int cp) => Rune.IsValid(cp) && Rune.GetUnicodeCategory(new Rune(cp)) is
        UnicodeCategory.UppercaseLetter or UnicodeCategory.LowercaseLetter or UnicodeCategory.TitlecaseLetter or
        UnicodeCategory.ModifierLetter or UnicodeCategory.OtherLetter or UnicodeCategory.DecimalDigitNumber or
        UnicodeCategory.LetterNumber or UnicodeCategory.OtherNumber;

    static int[] Cps(string s) => s.EnumerateRunes().Select(r => r.Value).ToArray();
    static string Str(IEnumerable<int> cps)
    {
        var sb = new StringBuilder();
        foreach (var cp in cps) sb.Append(char.ConvertFromUtf32(cp));
        return sb.ToString();
    }
    static bool In(string set, int cp) => cp <= 0xFFFF ? set.Contains((char)cp) : set.Contains(char.ConvertFromUtf32(cp));
    public static int Length(string s) => s.EnumerateRunes().Count();

    static bool IsSpaceLike(char c) => c is '\t' or '\u000B' or '\u000C' or '\u00A0' or '\u1680' or '\u2028' or '\u2029'
        or '\u202F' or '\u205F' or '\u3000' || (c >= '\u2000' && c <= '\u200A');

    /// <summary>Line endings become \n, every other kind of space becomes a plain space, invisible
    /// characters go, runs of spaces shrink to one and each line is trimmed.</summary>
    public static string Normalize(string text)
    {
        var s = text.Replace("\r\n", "\n").Replace('\r', '\n');
        var sb = new StringBuilder(s.Length);
        foreach (var c in s)
        {
            if (c is '\uFEFF' or '\u200B') continue;
            sb.Append(IsSpaceLike(c) ? ' ' : c);
        }
        return string.Join("\n", sb.ToString().Split('\n').Select(line =>
        {
            var l = new StringBuilder();
            foreach (var c in line)
                if (!(c == ' ' && l.Length > 0 && l[^1] == ' ')) l.Append(c);
            return l.ToString().Trim(' ');
        }));
    }

    static string StripBullet(string line, TextRules r)
    {
        var cps = Cps(line);
        var i = 0;
        while (true)
        {
            var j = i;
            while (j < cps.Length && In(r.Bullets, cps[j])) j++;
            if (j == i || j >= cps.Length || cps[j] != ' ') break;
            i = j + 1;
        }
        return Str(cps.Skip(i));
    }

    static List<string> Sentences(string line, TextRules r)
    {
        var cps = Cps(line);
        var outList = new List<string>();
        var start = 0;
        for (var i = 0; i < cps.Length; i++)
        {
            if (!In(r.Terminators, cps[i])) continue;
            var j = i + 1;
            while (j < cps.Length && (In(r.Terminators, cps[j]) || In(r.Closers, cps[j]))) j++;
            if (j == cps.Length || cps[j] == ' ')
            {
                outList.Add(Str(cps[start..j]).Trim(' '));
                start = j;
                i = j - 1;
            }
        }
        var rest = Str(cps[start..]).Trim(' ');
        if (rest.Length > 0) outList.Add(rest);
        return outList.Where(s => s.Length > 0).ToList();
    }

    /// <summary>Cuts a piece longer than MaxChunk after its last , ; or :, else at its last space, else just
    /// before MaxChunk without separating a vowel sign from its letter.</summary>
    static List<string> SplitLong(string text, TextRules r)
    {
        var pieces = new List<string>();
        var cps = Cps(text);
        while (cps.Length > r.MaxChunk)
        {
            var cut = -1;
            for (var i = r.MaxChunk - 1; i > 0; i--) if (In(r.SoftBreaks, cps[i])) { cut = i + 1; break; }
            if (cut < 0) for (var i = r.MaxChunk - 1; i > 0; i--) if (cps[i] == ' ') { cut = i; break; }
            if (cut < 0) { cut = r.MaxChunk; while (cut > 1 && IsMark(cps[cut])) cut--; }
            pieces.Add(Str(cps[..cut]).Trim(' '));
            cps = Cps(Str(cps[cut..]).Trim(' '));
        }
        if (cps.Length > 0) pieces.Add(Str(cps));
        return pieces;
    }

    public static List<Chunk> Chunks(string text, TextRules r)
    {
        var paragraphs = new List<List<string>>();
        var current = new List<string>();
        foreach (var line in Normalize(text).Split('\n'))
        {
            if (line.Length == 0) { if (current.Count > 0) paragraphs.Add(current); current = new(); }
            else current.Add(line);
        }
        if (current.Count > 0) paragraphs.Add(current);

        var units = new List<Unit>();
        foreach (var lines in paragraphs)
        {
            for (var l = 0; l < lines.Count; l++)
            {
                var ss = Sentences(StripBullet(lines[l], r), r);
                for (var s = 0; s < ss.Count; s++)
                {
                    var kind = s < ss.Count - 1 ? Kind.Sentence : l < lines.Count - 1 ? Kind.Line : Kind.Paragraph;
                    var pieces = SplitLong(ss[s], r);
                    for (var k = 0; k < pieces.Count; k++)
                        units.Add(new Unit(pieces[k], k == pieces.Count - 1 ? kind : Kind.Sentence));
                }
            }
        }

        var kept = new List<Unit>();
        foreach (var u in units)
        {
            if (Cps(u.Text).Any(IsWordChar)) kept.Add(new Unit(u.Text, u.Kind));
            else if (kept.Count > 0 && u.Kind > kept[^1].Kind) kept[^1].Kind = u.Kind;
        }

        var result = new List<Unit>();
        foreach (var u in kept)
        {
            if (result.Count > 0 && result[^1].Kind == Kind.Sentence)
            {
                var last = result[^1];
                int a = Length(last.Text), b = Length(u.Text);
                if (a < r.MinChunk && a + 1 + b <= r.MaxChunk)
                {
                    last.Text += " " + u.Text;
                    last.Kind = u.Kind;
                    continue;
                }
            }
            result.Add(new Unit(u.Text, u.Kind));
        }
        if (result.Count > 0) result[^1].Kind = Kind.End;
        return result.Select(u => new Chunk(u.Text, r.Pauses[u.Kind.ToString().ToLowerInvariant()])).ToList();
    }

    public static double ClampSpeed(double x, TextRules r)
    {
        if (!double.IsFinite(x)) return r.Speed.Default;
        var c = Math.Min(r.Speed.Max, Math.Max(r.Speed.Min, x));
        var steps = Math.Round(c / r.Speed.Step, MidpointRounding.AwayFromZero);
        return Math.Round(steps * r.Speed.Step * 100, MidpointRounding.AwayFromZero) / 100;
    }

    public static string SpeedLabel(double x, TextRules r) =>
        ClampSpeed(x, r).ToString("0.##", CultureInfo.InvariantCulture) + "×";

    /// <summary>Seconds of speech, counting letters, digits and signs but not spaces or punctuation.</summary>
    public static int EstimateSeconds(string text, double speed, TextRules r)
    {
        var n = Cps(text).Count(cp => IsWordChar(cp) || IsMark(cp));
        if (n == 0) return 0;
        return (int)Math.Ceiling(n / r.CharsPerSecond / ClampSpeed(speed, r));
    }

    public static string SuggestFileName(string text, TextRules r)
    {
        var first = Normalize(text).Split('\n').Select(l => StripBullet(l, r))
            .FirstOrDefault(l => Cps(l).Any(IsWordChar)) ?? "";
        var cleaned = Str(Cps(first).Select(cp => IsWordChar(cp) || IsMark(cp) || cp == '-' ? cp : ' '));
        cleaned = Normalize(cleaned).Trim(' ').Trim('-').Trim(' ');
        var output = "";
        foreach (var word in cleaned.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            var candidate = output.Length > 0 ? output + " " + word : word;
            if (Length(candidate) <= r.FileName.MaxLength) { output = candidate; continue; }
            if (output.Length == 0)
            {
                var cps = Cps(word);
                var cut = r.FileName.MaxLength;
                while (cut > 1 && IsMark(cps[cut])) cut--;
                output = Str(cps[..cut]);
            }
            break;
        }
        return output.Length > 0 ? output : r.FileName.Fallback;
    }
}
