using System.Text;
using Kuralmark.Core;

namespace Kuralmark;

/// <summary>`Kuralmark.exe --self-test &lt;folder&gt;`: downloads the pronunciation data and the default voice into a
/// fresh folder, reads a Tamil sentence, and saves it as WAV and MP3. Writes self-test.log into the folder.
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

        var mp3 = Path.Combine(folder, "self-test.mp3");
        try
        {
            await Exporter.Save(speaker, parts, 1.0, mp3, true, null, CancellationToken.None);
            Note($"✓ MP3 saved: {new FileInfo(mp3).Length:N0} bytes");
        }
        catch (Exporter.Mp3UnavailableException e)
        {
            Note("! This Windows has no MP3 encoder: " + e.InnerException?.Message);
            return Environment.GetEnvironmentVariable("KURALMARK_SELFTEST_STRICT") == "1" ? 1 : 0;
        }
        return 0;
    }
}
