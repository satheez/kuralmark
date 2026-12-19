using System.Net;
using System.Text.Json;

namespace Kuralmark.Core;

/// <summary>How far a download has got: which item, and 0…1 (null while the size is unknown).</summary>
public sealed record InstallProgress(string Item, double? Fraction);

/// <summary>Downloads the Tamil pronunciation data and the voices from Hugging Face into Kuralmark's folder,
/// checks every file against the hash Hugging Face lists for it, and prepares each voice for sherpa-onnx.
/// The first time text is read from a picture or PDF, it also downloads the Tesseract language data, checked
/// against the SHA-256 in engine.json. The Windows app has both engines built in, so it needs nothing else.</summary>
public sealed class Installer(EngineSpec spec, string home, HttpClient http)
{
    public string Home { get; } = home;
    public string EspeakFolder => Path.Combine(Home, spec.Espeak.Folder);
    public string VoiceFolder(string id) => Path.Combine(Home, "voices", id);

    const string ReadyFile = ".ready";

    public bool EspeakReady => File.Exists(Path.Combine(EspeakFolder, ReadyFile));
    public string OcrFolder => Path.Combine(Home, "ocr");
    public bool OcrReady(OcrChoice choice) =>
        choice.Languages.All(lang => spec.Ocr.FileFor(lang) is { } f && File.Exists(Path.Combine(OcrFolder, f.File)));
    public bool VoiceReady(string id) => File.Exists(Path.Combine(VoiceFolder(id), ReadyFile));

    /// <summary>Megabytes still to download before the voice can be used.</summary>
    public int MegabytesNeeded(VoiceInfo voice) =>
        (int)Math.Ceiling(((VoiceReady(voice.Id) ? 0 : voice.Size) + (EspeakReady ? 0 : 1_200_000)) / 1_000_000.0);

    public async Task InstallEspeak(IProgress<InstallProgress>? progress, CancellationToken ct)
    {
        if (EspeakReady) return;
        var e = spec.Espeak;
        var (entries, revision) = await Tree(e.Repo, e.Revision, e.Folder, ct);
        var staging = Fresh(EspeakFolder + ".partial");
        for (var i = 0; i < e.Files.Count; i++)
        {
            var path = e.Folder + "/" + e.Files[i];
            var entry = entries.FirstOrDefault(x => x.Path == path)
                ?? throw new InvalidDataException($"{path} isn't in {e.Repo}");
            var dest = Path.Combine(staging, e.Files[i].Replace('/', Path.DirectorySeparatorChar));
            var done = i;
            await Download(spec.Hub.Download(e.Repo, revision, path), dest, Hub.Expected(entry), entry.Size,
                progress == null ? null : new Progress<double?>(f => progress.Report(new("espeak", (done + (f ?? 0)) / e.Files.Count))), ct);
        }
        await File.WriteAllTextAsync(Path.Combine(staging, ReadyFile), revision, ct);
        Replace(staging, EspeakFolder);
    }

    public async Task InstallVoice(VoiceInfo voice, IProgress<InstallProgress>? progress, CancellationToken ct)
    {
        if (VoiceReady(voice.Id)) return;
        var (entries, revision) = await Tree(voice.Repo, voice.Revision, "", ct);
        HubEntry Find(string name) => entries.FirstOrDefault(x => x.Path == name)
            ?? throw new InvalidDataException($"{name} isn't in {voice.Repo}");
        var model = Find(voice.Model);
        var config = Find(voice.Config);
        var staging = Fresh(VoiceFolder(voice.Id) + ".partial");
        var configPath = Path.Combine(staging, "voice.json");
        var modelPath = Path.Combine(staging, "model.onnx");
        await Download(spec.Hub.Download(voice.Repo, revision, config.Path), configPath, Hub.Expected(config), config.Size, null, ct);
        await Download(spec.Hub.Download(voice.Repo, revision, model.Path), modelPath, Hub.Expected(model), model.Size,
            progress == null ? null : new Progress<double?>(f => progress.Report(new("voice", f))), ct);
        progress?.Report(new("prepare", null));
        await Prepare(staging, ct);
        await File.WriteAllTextAsync(Path.Combine(staging, ReadyFile), revision, ct);
        Replace(staging, VoiceFolder(voice.Id));
    }

    /// <summary>Writes tokens.txt and adds the information sherpa-onnx looks for to the end of model.onnx.</summary>
    public static async Task Prepare(string folder, CancellationToken ct = default)
    {
        using var doc = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(folder, "voice.json"), ct));
        await File.WriteAllTextAsync(Path.Combine(folder, "tokens.txt"), VoiceFiles.TokensFile(doc.RootElement), ct);
        await using var model = new FileStream(Path.Combine(folder, "model.onnx"), FileMode.Append, FileAccess.Write);
        await model.WriteAsync(VoiceFiles.MetadataBytes(VoiceFiles.Metadata(doc.RootElement)), ct);
    }

    /// <summary>Downloads the language data a text-reading choice needs, checking each file against its SHA-256.</summary>
    public async Task InstallOcr(OcrChoice choice, IProgress<InstallProgress>? progress, CancellationToken ct)
    {
        var files = choice.Languages
            .Select(lang => spec.Ocr.FileFor(lang) ?? throw new InvalidDataException($"No text-reading data is listed for {lang}"))
            .Where(f => !File.Exists(Path.Combine(OcrFolder, f.File)))
            .ToList();
        for (var i = 0; i < files.Count; i++)
        {
            var f = files[i];
            var done = i;
            await Download(spec.Ocr.Url(f), Path.Combine(OcrFolder, f.File), new ExpectedHash("sha256", f.Sha256), f.Size,
                progress == null ? null : new Progress<double?>(x => progress.Report(new("ocr", (done + (x ?? 0)) / files.Count))), ct);
        }
    }

    public void RemoveVoice(string id)
    {
        if (Directory.Exists(VoiceFolder(id))) Directory.Delete(VoiceFolder(id), true);
    }

    /// <summary>Lists a folder of a Hugging Face model at the pinned revision. If that revision has gone,
    /// it falls back to the latest one; every file is still checked against the listed hash.</summary>
    async Task<(List<HubEntry>, string)> Tree(string repo, string revision, string path, CancellationToken ct)
    {
        foreach (var rev in new[] { revision, "main" })
        {
            var all = new List<HubEntry>();
            string? url = spec.Hub.Tree(repo, rev, path);
            var missing = false;
            while (url != null)
            {
                using var response = await http.GetAsync(url, ct);
                if (response.StatusCode == HttpStatusCode.NotFound) { missing = true; break; }
                response.EnsureSuccessStatusCode();
                all.AddRange(Hub.ParseTree(await response.Content.ReadAsStringAsync(ct)));
                url = NextLink(response);
            }
            if (!missing) return (all, rev);
        }
        throw new InvalidDataException($"{repo} isn't on Hugging Face any more");
    }

    static string? NextLink(HttpResponseMessage response)
    {
        if (!response.Headers.TryGetValues("Link", out var values)) return null;
        foreach (var part in string.Join(",", values).Split(','))
        {
            var bits = part.Split(';');
            if (bits.Length > 1 && bits[1].Contains("rel=\"next\"")) return bits[0].Trim().Trim('<', '>');
        }
        return null;
    }

    async Task Download(string url, string dest, ExpectedHash expected, long size, IProgress<double?>? progress, CancellationToken ct)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
        var temp = dest + ".download";
        using (var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct))
        {
            response.EnsureSuccessStatusCode();
            var total = response.Content.Headers.ContentLength ?? (size > 0 ? size : null);
            await using var input = await response.Content.ReadAsStreamAsync(ct);
            await using var output = File.Create(temp);
            var buffer = new byte[1 << 16];
            long got = 0, lastReport = 0;
            int n;
            while ((n = await input.ReadAsync(buffer, ct)) > 0)
            {
                await output.WriteAsync(buffer.AsMemory(0, n), ct);
                got += n;
                if (progress != null && got - lastReport > 256 * 1024)
                {
                    lastReport = got;
                    progress.Report(total is > 0 ? Math.Min(1, (double)got / total.Value) : null);
                }
            }
        }
        var actual = Hub.Hash(expected.Algorithm, temp);
        if (!string.Equals(actual, expected.Value, StringComparison.OrdinalIgnoreCase))
        {
            File.Delete(temp);
            throw new InvalidDataException($"{Path.GetFileName(dest)} didn't match its checksum, so it wasn't used");
        }
        File.Move(temp, dest, true);
        progress?.Report(1);
    }

    static string Fresh(string dir)
    {
        if (Directory.Exists(dir)) Directory.Delete(dir, true);
        Directory.CreateDirectory(dir);
        return dir;
    }

    static void Replace(string staging, string target)
    {
        if (Directory.Exists(target)) Directory.Delete(target, true);
        Directory.Move(staging, target);
    }
}
