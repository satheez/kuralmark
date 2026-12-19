using System.Globalization;
using System.Text.Json;

namespace Kuralmark;

/// <summary>The choices Kuralmark remembers, kept in settings.json in its folder.</summary>
public sealed class AppSettings
{
    public string Language { get; set; } = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ta" ? "ta" : "en";
    public string Voice { get; set; } = "";
    public double Speed { get; set; } = 1.0;
    public string SaveFolder { get; set; } = "";
    /// <summary>The language of the text in pictures and PDFs, a Tesseract choice like "tam+eng".</summary>
    public string OcrLanguage { get; set; } = "";

    static readonly JsonSerializerOptions Options = new() { WriteIndented = true };

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(AppPaths.Settings))
                return JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(AppPaths.Settings)) ?? new();
        }
        catch (Exception) { /* a damaged file: start again with the defaults */ }
        return new();
    }

    public void Save()
    {
        try
        {
            AppPaths.Ensure(AppPaths.Home);
            File.WriteAllText(AppPaths.Settings, JsonSerializer.Serialize(this, Options));
        }
        catch (Exception) { /* settings are a convenience; never stop the app over them */ }
    }
}
