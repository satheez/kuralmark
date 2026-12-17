using System.Buffers.Binary;

namespace Kuralmark.Core;

public static class Audio
{
    /// <summary>A sample from -1…1 as a 16-bit value, rounded half away from zero.</summary>
    public static short ToPcm16(double x)
    {
        var c = Math.Min(1, Math.Max(-1, x)) * 32767;
        return (short)Math.Truncate(c + (c >= 0 ? 0.5 : -0.5));
    }

    public static int SilenceSamples(int sampleRate, int ms) => (int)((long)sampleRate * ms / 1000);

    /// <summary>Doubles the sample rate (22,050 Hz voices to 44,100 Hz, which the Windows MP3 encoder needs),
    /// filling each gap with the average of its neighbours.</summary>
    public static float[] Upsample2x(float[] x)
    {
        var o = new float[x.Length * 2];
        for (var i = 0; i < x.Length; i++)
        {
            o[2 * i] = x[i];
            o[2 * i + 1] = i + 1 < x.Length ? (x[i] + x[i + 1]) / 2 : x[i];
        }
        return o;
    }

    /// <summary>The 44-byte header of a 16-bit mono PCM WAV file.</summary>
    public static byte[] WavHeader(int sampleRate, long sampleCount)
    {
        var b = new byte[44];
        var data = (uint)(sampleCount * 2);
        "RIFF"u8.CopyTo(b.AsSpan(0)); BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(4), 36 + data);
        "WAVE"u8.CopyTo(b.AsSpan(8)); "fmt "u8.CopyTo(b.AsSpan(12));
        BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(16), 16);
        BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(20), 1);
        BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(22), 1);
        BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(24), (uint)sampleRate);
        BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(28), (uint)sampleRate * 2);
        BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(32), 2);
        BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(34), 16);
        "data"u8.CopyTo(b.AsSpan(36)); BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(40), data);
        return b;
    }
}

/// <summary>Writes a 16-bit mono WAV file piece by piece, then fills in its header.</summary>
public sealed class WavWriter : IDisposable
{
    readonly FileStream stream;
    public int SampleRate { get; }
    public long Samples { get; private set; }

    public WavWriter(string path, int sampleRate)
    {
        SampleRate = sampleRate;
        stream = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None);
        stream.Write(Audio.WavHeader(sampleRate, 0));
    }

    public void Write(ReadOnlySpan<float> samples)
    {
        var buf = new byte[samples.Length * 2];
        for (var i = 0; i < samples.Length; i++)
            BinaryPrimitives.WriteInt16LittleEndian(buf.AsSpan(i * 2), Audio.ToPcm16(samples[i]));
        stream.Write(buf);
        Samples += samples.Length;
    }

    public void WriteSilence(int ms) => Write(new float[Audio.SilenceSamples(SampleRate, ms)]);

    public void Dispose()
    {
        stream.Position = 0;
        stream.Write(Audio.WavHeader(SampleRate, Samples));
        stream.Dispose();
    }
}
