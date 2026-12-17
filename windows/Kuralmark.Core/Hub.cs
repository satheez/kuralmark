using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Kuralmark.Core;

/// <summary>A file in a Hugging Face model's listing. Big files have an lfs part with their SHA-256;
/// small ones only have their git hash.</summary>
public sealed record HubLfs(string? Oid, long Size);
public sealed record HubEntry(string Type, string Oid, long Size, string Path, HubLfs? Lfs);
public sealed record ExpectedHash(string Algorithm, string Value);

public static class Hub
{
    public static ExpectedHash Expected(HubEntry e) =>
        e.Lfs is { Oid: { Length: 64 } oid } ? new("sha256", oid) : new("git-sha1", e.Oid);

    public static string GitBlobSha1(byte[] data)
    {
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
        sha.AppendData(Encoding.ASCII.GetBytes($"blob {data.Length}\0"));
        sha.AppendData(data);
        return Convert.ToHexStringLower(sha.GetHashAndReset());
    }

    public static string Hash(string algorithm, string path)
    {
        using var f = File.OpenRead(path);
        if (algorithm == "sha256") return Convert.ToHexStringLower(SHA256.HashData(f));
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
        sha.AppendData(Encoding.ASCII.GetBytes($"blob {f.Length}\0"));
        var buf = new byte[1 << 16];
        int n;
        while ((n = f.Read(buf)) > 0) sha.AppendData(buf, 0, n);
        return Convert.ToHexStringLower(sha.GetHashAndReset());
    }

    public static List<HubEntry> ParseTree(string json) =>
        JsonSerializer.Deserialize<List<HubEntry>>(json, SharedFiles.Json) ?? [];
}
