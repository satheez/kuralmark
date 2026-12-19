using System.Runtime.CompilerServices;
using System.Text;
using System.Text.Json;
using Kuralmark.Core;
using Xunit;

namespace Kuralmark.Tests;

/// <summary>Runs the cases in shared/tests. The Mac tests run the same files, so both apps behave alike.</summary>
public class SharedCasesTests
{
    static string SharedDir([CallerFilePath] string here = "") =>
        Path.GetFullPath(Path.Combine(Path.GetDirectoryName(here)!, "..", "..", "shared"));

    readonly SharedFiles files = SharedFiles.Load(SharedDir());

    static JsonElement Cases(string name) =>
        JsonDocument.Parse(File.ReadAllText(Path.Combine(SharedDir(), "tests", name))).RootElement;

    [Fact]
    public void Chunks()
    {
        foreach (var c in Cases("chunks.json").EnumerateArray())
        {
            var want = c.GetProperty("chunks").EnumerateArray()
                .Select(x => new Chunk(x.GetProperty("text").GetString()!, x.GetProperty("pause").GetInt32())).ToList();
            var got = TextRulesEngine.Chunks(c.GetProperty("text").GetString()!, files.Text);
            Assert.True(want.SequenceEqual(got), $"{c.GetProperty("name").GetString()}: got {JsonSerializer.Serialize(got)}");
        }
    }

    [Fact]
    public void FileNames()
    {
        foreach (var c in Cases("filenames.json").EnumerateArray())
            Assert.Equal(c.GetProperty("name").GetString(), TextRulesEngine.SuggestFileName(c.GetProperty("text").GetString()!, files.Text));
    }

    [Fact]
    public void Speed()
    {
        var s = Cases("speed.json");
        foreach (var c in s.GetProperty("clamp").EnumerateArray())
            Assert.Equal(c[1].GetDouble(), TextRulesEngine.ClampSpeed(c[0].GetDouble(), files.Text));
        foreach (var c in s.GetProperty("labels").EnumerateArray())
            Assert.Equal(c[1].GetString(), TextRulesEngine.SpeedLabel(c[0].GetDouble(), files.Text));
        foreach (var c in s.GetProperty("estimate").EnumerateArray())
            Assert.Equal(c.GetProperty("seconds").GetInt32(),
                TextRulesEngine.EstimateSeconds(c.GetProperty("text").GetString()!, c.GetProperty("speed").GetDouble(), files.Text));
        Assert.Equal(files.Text.Speed.Default, TextRulesEngine.ClampSpeed(double.NaN, files.Text));
    }

    [Fact]
    public void Voice()
    {
        var v = Cases("voice.json");
        Assert.Equal(v.GetProperty("tokens").GetString(), VoiceFiles.TokensFile(v.GetProperty("config")));
        var want = v.GetProperty("metadata").EnumerateArray().Select(p => (p[0].GetString()!, p[1].GetString()!)).ToList();
        Assert.Equal(want, VoiceFiles.Metadata(v.GetProperty("config")));
        Assert.Equal(v.GetProperty("metadataHex").GetString(), Convert.ToHexStringLower(VoiceFiles.MetadataBytes(want)));
        Assert.Equal((0.667f, 0.8f, 1f), VoiceFiles.Inference(v.GetProperty("config")));
    }

    [Fact]
    public void AudioRules()
    {
        var a = Cases("audio.json");
        foreach (var c in a.GetProperty("pcm16").EnumerateArray()) Assert.Equal(c[1].GetInt32(), Audio.ToPcm16(c[0].GetDouble()));
        foreach (var c in a.GetProperty("silence").EnumerateArray()) Assert.Equal(c[2].GetInt32(), Audio.SilenceSamples(c[0].GetInt32(), c[1].GetInt32()));
        foreach (var c in a.GetProperty("upsample").EnumerateArray())
            Assert.Equal(c.GetProperty("out").EnumerateArray().Select(x => x.GetSingle()),
                Audio.Upsample2x(c.GetProperty("in").EnumerateArray().Select(x => x.GetSingle()).ToArray()));
        foreach (var c in a.GetProperty("header").EnumerateArray())
            Assert.Equal(c.GetProperty("hex").GetString(),
                Convert.ToHexStringLower(Audio.WavHeader(c.GetProperty("sampleRate").GetInt32(), c.GetProperty("samples").GetInt32())));
    }

    [Fact]
    public void WavWriterMatchesHeader()
    {
        var path = Path.Combine(Path.GetTempPath(), $"kuralmark-{Guid.NewGuid():N}.wav");
        try
        {
            using (var w = new WavWriter(path, 22050))
            {
                w.Write([0f, 0.5f, -1f]);
                w.WriteSilence(1);
            }
            var bytes = File.ReadAllBytes(path);
            var n = 3 + Audio.SilenceSamples(22050, 1);
            Assert.Equal(Audio.WavHeader(22050, n), bytes[..44]);
            Assert.Equal(44 + n * 2, bytes.Length);
            Assert.Equal(16384, BitConverter.ToInt16(bytes, 46));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void HubHashes()
    {
        var h = Cases("hub.json");
        foreach (var c in h.GetProperty("blobs").EnumerateArray())
            Assert.Equal(c.GetProperty("sha1").GetString(), Hub.GitBlobSha1(Encoding.UTF8.GetBytes(c.GetProperty("text").GetString()!)));
        foreach (var c in h.GetProperty("entries").EnumerateArray())
        {
            var entry = JsonSerializer.Deserialize<HubEntry>(c.GetProperty("entry").GetRawText(), SharedFiles.Json)!;
            var e = c.GetProperty("expected");
            Assert.Equal(new ExpectedHash(e.GetProperty("algorithm").GetString()!, e.GetProperty("value").GetString()!), Hub.Expected(entry));
        }
        var path = Path.GetTempFileName();
        File.WriteAllText(path, "hello\n");
        Assert.Equal("ce013625030ba8dba906f756967f9e9ca394464a", Hub.Hash("git-sha1", path));
        File.Delete(path);
    }

    [Fact]
    public void SharedFilesLoad()
    {
        Assert.Equal("valli", files.Engine.DefaultVoice.Id);
        Assert.Equal("kumaran", files.Engine.Voice("kumaran").Id);
        Assert.Equal(700, files.Text.Pauses["paragraph"]);
        var strings = new Strings(files.Strings, "ta");
        Assert.Equal("ta", strings.Language);
        Assert.Contains("3", strings.T("play.progress", ("current", "3"), ("total", "9")));
        Assert.Equal("Kuralmark", new Strings(files.Strings, "fr").T("app.name"));
    }

    [Fact]
    public void RecognizedTextRules()
    {
        var o = Cases("ocr.json");
        foreach (var c in o.GetProperty("clean").EnumerateArray())
            Assert.True(c.GetProperty("text").GetString() == RecognizedText.Clean(c.GetProperty("raw").GetString()!),
                $"{c.GetProperty("name").GetString()}: got {JsonSerializer.Serialize(RecognizedText.Clean(c.GetProperty("raw").GetString()!))}");
        foreach (var c in o.GetProperty("pages").EnumerateArray())
            Assert.Equal(c.GetProperty("text").GetString(),
                RecognizedText.JoinPages(c.GetProperty("pages").EnumerateArray().Select(x => x.GetString()!)));
        foreach (var c in o.GetProperty("sinhalaOnly").EnumerateArray())
            Assert.Equal(c[1].GetBoolean(), RecognizedText.SinhalaOnly(c[0].GetString()!));
        Assert.Equal(1, RecognizedText.Similarity("அகர முதல", "அகர  முதல"));
        Assert.Equal(0.75, RecognizedText.Similarity("abcd", "abxd"), 4);
        Assert.Equal(0, RecognizedText.Similarity("", "a"));
        Assert.Equal(["tam", "eng"], files.Engine.Ocr.DefaultChoice.Languages);
        foreach (var choice in files.Engine.Ocr.Choices)
            foreach (var lang in choice.Languages)
                Assert.NotNull(files.Engine.Ocr.FileFor(lang));
    }
}
