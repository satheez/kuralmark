using System.Text.Json;

namespace Kuralmark.Core;

public sealed record SpeedRules(double Min, double Max, double Step, double Default);
public sealed record FileNameRules(int MaxLength, string Fallback);

/// <summary>shared/text.json: how text is split into parts that are read one at a time.</summary>
public sealed record TextRules(int MinChunk, int MaxChunk, string Terminators, string Closers, string SoftBreaks,
                               string Bullets, Dictionary<string, int> Pauses, SpeedRules Speed, double CharsPerSecond,
                               FileNameRules FileName);

public sealed record EnginePlatform(string Url, string Sha256, long Size, List<string> Files);
public sealed record EngineInfo(string Name, string Version, string Library, Dictionary<string, EnginePlatform> Platforms);
public sealed record EspeakInfo(string Name, string Repo, string Revision, string Folder, List<string> Files);
public sealed record VoiceInfo(string Id, string Label, string Detail, string Repo, string Revision, string Model,
                               string Config, long Size, bool Default);
public sealed record HubLinks(string Api, string File)
{
    public string Tree(string repo, string revision, string path) =>
        Api.Replace("{repo}", repo).Replace("{revision}", revision).Replace("{path}", path);
    public string Download(string repo, string revision, string path) =>
        File.Replace("{repo}", repo).Replace("{revision}", revision).Replace("{path}", path);
}

/// <summary>shared/engine.json: where the engine, the voices and the pronunciation data come from.</summary>
public sealed record EngineSpec(int Version, EngineInfo Engine, EspeakInfo Espeak, List<VoiceInfo> Voices, HubLinks Hub)
{
    public VoiceInfo DefaultVoice => Voices.FirstOrDefault(v => v.Default) ?? Voices[0];
    public VoiceInfo Voice(string id) => Voices.FirstOrDefault(v => v.Id == id) ?? DefaultVoice;
}

/// <summary>The files in shared/ that both apps read.</summary>
public sealed class SharedFiles
{
    public static readonly JsonSerializerOptions Json = new() { PropertyNameCaseInsensitive = true };

    public required string Directory { get; init; }
    public required TextRules Text { get; init; }
    public required EngineSpec Engine { get; init; }
    public required Dictionary<string, Dictionary<string, string>> Strings { get; init; }

    public static SharedFiles Load(string dir)
    {
        T Read<T>(string name) =>
            JsonSerializer.Deserialize<T>(File.ReadAllText(Path.Combine(dir, name)), Json)
            ?? throw new InvalidDataException($"{name} is empty");
        var strings = new Dictionary<string, Dictionary<string, string>>();
        foreach (var file in System.IO.Directory.GetFiles(Path.Combine(dir, "strings"), "*.json"))
        {
            strings[Path.GetFileNameWithoutExtension(file)] =
                JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(file)) ?? new();
        }
        return new SharedFiles
        {
            Directory = dir,
            Text = Read<TextRules>("text.json"),
            Engine = Read<EngineSpec>("engine.json"),
            Strings = strings,
        };
    }

    /// <summary>The shared folder next to the app, or the repository's while developing.</summary>
    public static string? Locate(string start)
    {
        var dir = new DirectoryInfo(start);
        while (dir != null)
        {
            var candidate = Path.Combine(dir.FullName, "shared");
            if (File.Exists(Path.Combine(candidate, "text.json"))) return candidate;
            dir = dir.Parent;
        }
        return null;
    }
}

/// <summary>Looks up UI text in shared/strings/&lt;lang&gt;.json and fills in {placeholders}.</summary>
public sealed class Strings(Dictionary<string, Dictionary<string, string>> table, string language)
{
    public string Language { get; } = table.ContainsKey(language) ? language : "en";

    public string T(string key, params (string Name, string Value)[] values)
    {
        string? s = null;
        if (table.TryGetValue(Language, out var lang)) lang.TryGetValue(key, out s);
        if (s == null && table.TryGetValue("en", out var en)) en.TryGetValue(key, out s);
        s ??= key;
        foreach (var (name, value) in values) s = s.Replace("{" + name + "}", value);
        return s;
    }
}
