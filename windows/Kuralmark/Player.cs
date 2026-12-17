using System.Collections.Concurrent;
using Kuralmark.Core;
using NAudio.Wave;

namespace Kuralmark;

/// <summary>Reads the parts aloud one after another. Each part is spoken while the one before it plays,
/// so playback starts as soon as the first part is ready.</summary>
public sealed class Player : IDisposable
{
    WaveOutEvent? output;
    PartStream? stream;
    CancellationTokenSource? cancel;

    public bool IsPlaying => output?.PlaybackState == PlaybackState.Playing;
    public bool IsPaused => output?.PlaybackState == PlaybackState.Paused;
    public bool IsActive => output != null;

    /// <summary>Called on a background thread when a part starts playing (its index), and with -1 at the end.</summary>
    public event Action<int>? PartStarted;
    public event Action<Exception>? Failed;

    public void Start(Speaker speaker, IReadOnlyList<Chunk> parts, Func<double> speed)
    {
        Stop();
        cancel = new CancellationTokenSource();
        var ct = cancel.Token;
        stream = new PartStream(speaker.SampleRate);
        var s = stream;
        s.PartStarted += i => PartStarted?.Invoke(i);
        output = new WaveOutEvent { DesiredLatency = 200 };
        output.Init(s);
        output.PlaybackStopped += (_, e) =>
        {
            if (e.Exception != null) Failed?.Invoke(e.Exception);
            if (!ct.IsCancellationRequested) PartStarted?.Invoke(-1);
        };
        output.Play();
        Task.Run(() =>
        {
            try
            {
                for (var i = 0; i < parts.Count && !ct.IsCancellationRequested; i++)
                {
                    while (s.Waiting > 2 && !ct.IsCancellationRequested) Thread.Sleep(40);
                    var samples = speaker.Speak(parts[i].Text, speed());
                    var pause = Audio.SilenceSamples(speaker.SampleRate, parts[i].PauseMs);
                    var all = new float[samples.Length + pause];
                    samples.CopyTo(all, 0);
                    s.Add(i, all);
                }
            }
            catch (Exception e) when (!ct.IsCancellationRequested) { Failed?.Invoke(e); }
            finally { s.Finish(); }
        }, ct);
    }

    public void Pause() => output?.Pause();
    public void Resume() => output?.Play();

    public void Stop()
    {
        cancel?.Cancel();
        var o = output;
        output = null;
        stream = null;
        if (o != null) { o.Stop(); o.Dispose(); }
    }

    public void Dispose() => Stop();

    /// <summary>A queue of spoken parts for the sound card. Plays silence while the next part is still being
    /// spoken, and ends once the last one has played.</summary>
    sealed class PartStream(int sampleRate) : ISampleProvider
    {
        readonly ConcurrentQueue<(int Index, float[] Samples)> queue = new();
        float[] current = [];
        int position;
        volatile bool finished;

        public WaveFormat WaveFormat { get; } = WaveFormat.CreateIeeeFloatWaveFormat(sampleRate, 1);
        public int Waiting => queue.Count;
        public event Action<int>? PartStarted;

        public void Add(int index, float[] samples) => queue.Enqueue((index, samples));
        public void Finish() => finished = true;

        public int Read(float[] buffer, int offset, int count)
        {
            var written = 0;
            while (written < count)
            {
                if (position >= current.Length)
                {
                    if (queue.TryDequeue(out var next))
                    {
                        current = next.Samples;
                        position = 0;
                        PartStarted?.Invoke(next.Index);
                        continue;
                    }
                    if (finished && queue.IsEmpty) return written;
                    Array.Clear(buffer, offset + written, count - written);
                    return count;
                }
                var n = Math.Min(count - written, current.Length - position);
                Array.Copy(current, position, buffer, offset + written, n);
                position += n;
                written += n;
            }
            return written;
        }
    }
}
