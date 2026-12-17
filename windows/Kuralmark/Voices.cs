using System.Net.Http;
using Kuralmark.Core;

namespace Kuralmark;

/// <summary>The voices on this computer: downloads them when needed and keeps each loaded one ready.</summary>
public sealed class Voices : IDisposable
{
    readonly Dictionary<string, Speaker> loaded = new();
    readonly SemaphoreSlim gate = new(1, 1);
    public EngineSpec Spec { get; }
    public Installer Installer { get; }

    public static readonly HttpClient Http = CreateHttp();

    static HttpClient CreateHttp()
    {
        var http = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd("Kuralmark/" + (typeof(Voices).Assembly.GetName().Version?.ToString(3) ?? "0"));
        return http;
    }

    public Voices(EngineSpec spec, string home)
    {
        Spec = spec;
        Installer = new Installer(spec, home, Http);
    }

    public bool IsReady(string id) => Installer.EspeakReady && Installer.VoiceReady(id);

    public async Task Install(VoiceInfo voice, IProgress<InstallProgress>? progress, CancellationToken ct)
    {
        await Installer.InstallEspeak(progress, ct);
        await Installer.InstallVoice(voice, progress, ct);
    }

    /// <summary>The voice, loaded into the speech engine (the first time takes a moment).</summary>
    public async Task<Speaker> Get(string id)
    {
        await gate.WaitAsync();
        try
        {
            if (loaded.TryGetValue(id, out var s)) return s;
            var threads = Math.Clamp(Environment.ProcessorCount, 1, 4);
            var speaker = await Task.Run(() => Speaker.Load(id, Installer.VoiceFolder(id), Installer.EspeakFolder, threads));
            loaded[id] = speaker;
            return speaker;
        }
        finally { gate.Release(); }
    }

    public async Task Remove(string id)
    {
        await gate.WaitAsync();
        try
        {
            if (loaded.Remove(id, out var s)) s.Dispose();
            Installer.RemoveVoice(id);
        }
        finally { gate.Release(); }
    }

    public void Dispose()
    {
        foreach (var s in loaded.Values) s.Dispose();
        loaded.Clear();
    }
}
