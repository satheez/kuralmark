using System.Text;
using Kuralmark.Core;

namespace Kuralmark;

/// <summary>`Kuralmark.exe --self-test &lt;folder&gt;`: downloads the pronunciation data and the default voice into a
/// fresh folder, reads a Tamil sentence, and saves it as WAV and MP3. When KURALMARK_OCR_SAMPLES names shared/tests/ocr,
/// it also reads the text in scan.png and scan.pdf there. Writes self-test.log into the folder.
/// Exits 0 when every step worked.</summary>
public static class SelfTest
{
    static readonly StringBuilder Log = new();
    static string folder = "";

    static void Note(string s)
    {
        Console.WriteLine(s);
        Log.AppendLine(s);
        try { File.WriteAllText(Path.Combine(folder, "self-test.log"), Log.ToString()); } catch (Exception) { }
    }

    public static async Task<int> Run(SharedFiles files, string dir)
    {
        folder = AppPaths.Ensure(Path.GetFullPath(dir));
        try { return await RunChecks(files); }
        catch (Exception e) { Note("✗ " + e); return 1; }
    }

    static async Task<int> RunChecks(SharedFiles files)
    {
        Note("Shared files: " + files.Directory);
        using var voices = new Voices(files.Engine, Path.Combine(folder, "home"));
        var voice = files.Engine.DefaultVoice;
        await voices.Install(voice, new Progress<InstallProgress>(p => { if (p.Fraction is 1) Note($"  {p.Item} downloaded"); }), CancellationToken.None);
        Note("✓ pronunciation data and the " + voice.Id + " voice are installed");

        var speaker = await voices.Get(voice.Id);
        Note($"✓ voice loaded ({speaker.SampleRate} Hz)");

        const string text = "வணக்கம். இது குரல்மார்க்கின் சோதனை.\nதமிழ் ஒரு பழமையான மொழி, 2024-இல் இதைப் படிக்கிறேன்!";
        var parts = TextRulesEngine.Chunks(text, files.Text);
        var samples = speaker.Speak(parts[0].Text, 1.0);
        var seconds = samples.Length / (double)speaker.SampleRate;
        Note($"✓ first part spoken: {seconds:0.00} s");
        if (seconds < 0.3) { Note("✗ that is too short to be speech"); return 1; }

        var wav = Path.Combine(folder, "self-test.wav");
        await Exporter.Save(speaker, parts, 1.25, wav, false, null, CancellationToken.None);
        Note($"✓ WAV saved: {new FileInfo(wav).Length:N0} bytes");

        var code = 0;
        var mp3 = Path.Combine(folder, "self-test.mp3");
        try
        {
            await Exporter.Save(speaker, parts, 1.0, mp3, true, null, CancellationToken.None);
            Note($"✓ MP3 saved: {new FileInfo(mp3).Length:N0} bytes");
        }
        catch (Exporter.Mp3UnavailableException e)
        {
            Note("! This Windows has no MP3 encoder: " + e.InnerException?.Message);
            if (Environment.GetEnvironmentVariable("KURALMARK_SELFTEST_STRICT") == "1") code = 1;
        }

        var ocrSamples = Environment.GetEnvironmentVariable("KURALMARK_OCR_SAMPLES");
        if (string.IsNullOrEmpty(ocrSamples))
        {
            Note("- text from pictures not checked (KURALMARK_OCR_SAMPLES isn't set)");
            return code;
        }
        return Math.Max(code, await ReadPictures(files, voices.Installer, ocrSamples));
    }

    /// <summary>Downloads the default text-reading data, then reads a picture and a two-page PDF and compares the
    /// text with the words on the pages.</summary>
    static async Task<int> ReadPictures(SharedFiles files, Installer installer, string samples)
    {
        var ocr = files.Engine.Ocr;
        var choice = ocr.DefaultChoice;
        await installer.InstallOcr(choice, null, CancellationToken.None);
        Note($"✓ text-reading data for {choice.Id} is installed");
        TextRecognizer.Load(PageReader.Library);
        Note($"✓ Tesseract {TextRecognizer.Version} loaded");
        using var reader = new TextRecognizer(installer.OcrFolder, choice.Id);
        var pages = System.Text.Json.JsonDocument.Parse(File.ReadAllText(Path.Combine(samples, "pages.json")))
            .RootElement.GetProperty("pages").EnumerateArray().Select(p => p.GetString()!).ToList();
        var code = 0;
        foreach (var (file, expected) in new[] { ("scan.png", pages[0]), ("scan.pdf", string.Join("\n\n", pages)) })
        {
            var started = DateTime.UtcNow;
            var text = await PageReader.Read(Path.Combine(samples, file), ocr, reader, null, CancellationToken.None);
            var score = RecognizedText.Similarity(text, expected);
            Note($"{(score >= 0.9 ? "✓" : "✗")} {file}: {score * 100:0.0}% the same as the page, {(DateTime.UtcNow - started).TotalSeconds:0.0} s");
            Note("  " + text.Replace("\n", "\n  "));
            if (score < 0.9) code = 1;
        }
        return code;
    }
}
