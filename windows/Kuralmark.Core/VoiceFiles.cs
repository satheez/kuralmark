using System.Text;
using System.Text.Json;

namespace Kuralmark.Core;

/// <summary>Turns a Piper voice (an .onnx model and its .onnx.json) into what sherpa-onnx reads:
/// a tokens.txt file, and the model with a few lines of information added to its end.</summary>
public static class VoiceFiles
{
    /// <summary>"symbol id" on each line, ordered by id, from the voice's phoneme_id_map.</summary>
    public static string TokensFile(JsonElement config)
    {
        var rows = new List<(string Symbol, int[] Cps, long Id)>();
        foreach (var p in config.GetProperty("phoneme_id_map").EnumerateObject())
        {
            if (p.Value.ValueKind != JsonValueKind.Array || p.Value.GetArrayLength() == 0) continue;
            if (p.Name.Contains('\n') || p.Name.Contains('\r')) continue;
            rows.Add((p.Name, p.Name.EnumerateRunes().Select(r => r.Value).ToArray(), p.Value[0].GetInt64()));
        }
        rows.Sort((a, b) =>
        {
            var c = a.Id.CompareTo(b.Id);
            if (c != 0) return c;
            for (var i = 0; i < Math.Min(a.Cps.Length, b.Cps.Length); i++)
                if (a.Cps[i] != b.Cps[i]) return a.Cps[i].CompareTo(b.Cps[i]);
            return a.Cps.Length.CompareTo(b.Cps.Length);
        });
        var sb = new StringBuilder();
        foreach (var (symbol, _, id) in rows) sb.Append(symbol).Append(' ').Append(id).Append('\n');
        return sb.ToString();
    }

    static string? Str(JsonElement o, params string[] path)
    {
        foreach (var key in path)
        {
            if (o.ValueKind != JsonValueKind.Object || !o.TryGetProperty(key, out o)) return null;
        }
        return o.ValueKind switch
        {
            JsonValueKind.String => o.GetString(),
            JsonValueKind.Number => o.GetRawText(),
            _ => null,
        };
    }

    /// <summary>The model information sherpa-onnx reads to treat a Piper voice as one.</summary>
    public static List<(string Key, string Value)> Metadata(JsonElement config) =>
    [
        ("model_type", "vits"),
        ("comment", "piper"),
        ("language", Str(config, "language", "name_english") ?? "Tamil"),
        ("voice", Str(config, "espeak", "voice") ?? "ta"),
        ("has_espeak", "1"),
        ("n_speakers", Str(config, "num_speakers") ?? "1"),
        ("sample_rate", Str(config, "audio", "sample_rate") ?? "22050"),
    ];

    static void Varint(List<byte> o, int n)
    {
        while (n >= 0x80) { o.Add((byte)((n & 0x7f) | 0x80)); n >>= 7; }
        o.Add((byte)n);
    }

    /// <summary>Bytes to append to an .onnx file so it carries metadata_props (field 14 of ModelProto).
    /// A protobuf message read to its end takes fields in any order, so appending is enough.</summary>
    public static byte[] MetadataBytes(IEnumerable<(string Key, string Value)> pairs)
    {
        var o = new List<byte>();
        foreach (var (k, v) in pairs)
        {
            var kb = Encoding.UTF8.GetBytes(k);
            var vb = Encoding.UTF8.GetBytes(v);
            var entry = new List<byte> { 0x0a };
            Varint(entry, kb.Length); entry.AddRange(kb);
            entry.Add(0x12);
            Varint(entry, vb.Length); entry.AddRange(vb);
            o.Add(0x72);
            Varint(o, entry.Count);
            o.AddRange(entry);
        }
        return o.ToArray();
    }

    /// <summary>The voice's own speaking settings, or Piper's usual ones.</summary>
    public static (float Noise, float NoiseW, float Length) Inference(JsonElement config)
    {
        float F(string key, float fallback) =>
            config.TryGetProperty("inference", out var inf) && inf.TryGetProperty(key, out var v) &&
            v.ValueKind == JsonValueKind.Number ? v.GetSingle() : fallback;
        return (F("noise_scale", 0.667f), F("noise_w", 0.8f), F("length_scale", 1f));
    }
}
