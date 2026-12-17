using Kuralmark.Core;

namespace Kuralmark;

/// <summary>Where Kuralmark keeps its voices and settings. KURALMARK_HOME moves everything (used by the self-test).</summary>
public static class AppPaths
{
    static string? home;

    public static string Home => home ??= Pick();

    static string Pick()
    {
        var custom = Environment.GetEnvironmentVariable("KURALMARK_HOME");
        if (!string.IsNullOrEmpty(custom)) return Path.GetFullPath(custom);
        var local = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Kuralmark");
        Directory.CreateDirectory(local);
        // The speech engine can't open files under a folder whose name has Tamil (or other non-English) letters,
        // as can happen with a Windows user name in Tamil. Use the short form of the path, or a shared folder.
        if (NativePath.IsAscii(NativePath.For(local))) return local;
        var common = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Kuralmark",
            Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(Environment.UserName)))[..8]);
        try { Directory.CreateDirectory(common); return common; }
        catch (Exception) { return local; }
    }

    public static string Settings => Path.Combine(Home, "settings.json");

    public static string Ensure(string dir)
    {
        Directory.CreateDirectory(dir);
        return dir;
    }
}
