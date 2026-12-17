using System.Runtime.InteropServices;
using Kuralmark.Core;
using NAudio.MediaFoundation;
using NAudio.Wave;

namespace Kuralmark;

/// <summary>Speaks every part and saves the result as a WAV or MP3 file.</summary>
public static class Exporter
{
    public sealed class Mp3UnavailableException(Exception inner) : Exception("No MP3 encoder", inner);

    /// <summary>progress gets (parts done, parts in all). For MP3 the voice is first written as a
    /// 44,100 Hz WAV, then Windows' Media Foundation encoder turns it into MP3.</summary>
    public static async Task Save(Speaker speaker, IReadOnlyList<Chunk> parts, double speed, string path, bool mp3,
                                  IProgress<(int Done, int Total)>? progress, CancellationToken ct)
    {
        var folder = Path.GetDirectoryName(Path.GetFullPath(path))!;
        var temp = Path.Combine(mp3 ? Path.GetTempPath() : folder, $".kuralmark-{Guid.NewGuid():N}.wav");
        try
        {
            await Task.Run(() =>
            {
                using var wav = new WavWriter(temp, mp3 ? speaker.SampleRate * 2 : speaker.SampleRate);
                for (var i = 0; i < parts.Count; i++)
                {
                    ct.ThrowIfCancellationRequested();
                    progress?.Report((i, parts.Count));
                    var samples = speaker.Speak(parts[i].Text, speed);
                    wav.Write(mp3 ? Audio.Upsample2x(samples) : samples);
                    wav.WriteSilence(parts[i].PauseMs);
                }
                progress?.Report((parts.Count, parts.Count));
            }, ct);
            ct.ThrowIfCancellationRequested();
            if (mp3) await Task.Run(() => EncodeMp3(temp, path), ct);
            else File.Move(temp, path, true);
        }
        finally
        {
            try { if (File.Exists(temp)) File.Delete(temp); } catch (Exception) { }
        }
    }

    public static void EncodeMp3(string wavPath, string mp3Path)
    {
        try { MediaFoundationApi.Startup(); }
        catch (Exception e) when (e is COMException or DllNotFoundException or EntryPointNotFoundException)
        {
            throw new Mp3UnavailableException(e);
        }
        using var reader = new WaveFileReader(wavPath);
        try
        {
            MediaFoundationEncoder.EncodeToMp3(reader, mp3Path, 128000);
        }
        catch (InvalidOperationException e) when (e.Message.Contains("encoder", StringComparison.OrdinalIgnoreCase))
        {
            throw new Mp3UnavailableException(e);
        }
    }
}
