using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using SherpaOnnx;

namespace Kuralmark.Core;

/// <summary>One Tamil voice loaded into sherpa-onnx, ready to turn text into samples (mono, −1…1).
/// Loading takes a second or two, so the app keeps one Speaker per voice.</summary>
public sealed class Speaker : IDisposable
{
    IntPtr handle;
    readonly object gate = new();

    public string VoiceId { get; }
    public int SampleRate { get; }

    Speaker(string voiceId, IntPtr handle)
    {
        VoiceId = voiceId;
        this.handle = handle;
        SampleRate = SherpaOnnxOfflineTtsSampleRate(handle);
    }

    public static Speaker Load(string voiceId, string voiceFolder, string espeakFolder, int threads)
    {
        foreach (var f in new[] { "model.onnx", "tokens.txt", "voice.json" })
            if (!File.Exists(Path.Combine(voiceFolder, f))) throw new FileNotFoundException($"{f} is missing", f);
        if (!File.Exists(Path.Combine(espeakFolder, "phontab"))) throw new FileNotFoundException("espeak-ng-data is missing");

        using var doc = JsonDocument.Parse(File.ReadAllText(Path.Combine(voiceFolder, "voice.json")));
        var (noise, noiseW, length) = VoiceFiles.Inference(doc.RootElement);
        var config = new OfflineTtsConfig();
        config.Model.Vits.Model = NativePath.For(Path.Combine(voiceFolder, "model.onnx"));
        config.Model.Vits.Tokens = NativePath.For(Path.Combine(voiceFolder, "tokens.txt"));
        config.Model.Vits.DataDir = NativePath.For(espeakFolder);
        config.Model.Vits.Lexicon = "";
        config.Model.Vits.DictDir = "";
        config.Model.Vits.NoiseScale = noise;
        config.Model.Vits.NoiseScaleW = noiseW;
        config.Model.Vits.LengthScale = length;
        config.Model.NumThreads = Math.Max(1, threads);
        config.Model.Provider = "cpu";
        config.Model.Debug = 0;
        config.MaxNumSentences = 1;
        var h = SherpaOnnxCreateOfflineTts(ref config);
        if (h == IntPtr.Zero) throw new InvalidOperationException("sherpa-onnx couldn't load the voice");
        return new Speaker(voiceId, h);
    }

    /// <summary>Speaks one part of the text. speed 1 is the voice's own pace; 2 is twice as fast.</summary>
    public float[] Speak(string text, double speed)
    {
        var bytes = Encoding.UTF8.GetBytes(text + "\0");
        lock (gate)
        {
            if (handle == IntPtr.Zero) throw new ObjectDisposedException(nameof(Speaker));
            var p = SherpaOnnxOfflineTtsGenerate(handle, bytes, 0, (float)speed);
            if (p == IntPtr.Zero) throw new InvalidOperationException("sherpa-onnx returned no audio");
            try
            {
                var audio = Marshal.PtrToStructure<GeneratedAudio>(p);
                var samples = new float[Math.Max(0, audio.N)];
                if (audio.N > 0) Marshal.Copy(audio.Samples, samples, 0, audio.N);
                return samples;
            }
            finally { SherpaOnnxDestroyOfflineTtsGeneratedAudio(p); }
        }
    }

    public void Dispose()
    {
        lock (gate)
        {
            if (handle != IntPtr.Zero) SherpaOnnxDestroyOfflineTts(handle);
            handle = IntPtr.Zero;
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    struct GeneratedAudio
    {
        public IntPtr Samples;
        public int N;
        public int SampleRate;
    }

    const string Lib = "sherpa-onnx-c-api";
    [DllImport(Lib)] static extern IntPtr SherpaOnnxCreateOfflineTts(ref OfflineTtsConfig config);
    [DllImport(Lib)] static extern void SherpaOnnxDestroyOfflineTts(IntPtr handle);
    [DllImport(Lib)] static extern int SherpaOnnxOfflineTtsSampleRate(IntPtr handle);
    [DllImport(Lib)] static extern IntPtr SherpaOnnxOfflineTtsGenerate(IntPtr handle, byte[] utf8Text, int sid, float speed);
    [DllImport(Lib)] static extern void SherpaOnnxDestroyOfflineTtsGeneratedAudio(IntPtr audio);
}

/// <summary>sherpa-onnx takes file paths in the Windows "ANSI" code page, which can't hold Tamil letters.
/// For a path with such letters this returns the short 8.3 form, which is plain ASCII where Windows keeps one.</summary>
public static class NativePath
{
    public static bool IsAscii(string s) => s.All(c => c < 128);

    public static string For(string path)
    {
        if (IsAscii(path) || !OperatingSystem.IsWindows()) return path;
        var sb = new StringBuilder(1024);
        var n = GetShortPathNameW(path, sb, sb.Capacity);
        return n > 0 && n < sb.Capacity ? sb.ToString() : path;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern int GetShortPathNameW(string longPath, StringBuilder shortPath, int bufferSize);
}
