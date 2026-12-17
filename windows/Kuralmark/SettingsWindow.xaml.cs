using System.Diagnostics;
using System.Windows;

namespace Kuralmark;

public partial class SettingsWindow : Window
{
    public SettingsWindow() => InitializeComponent();

    void Notices_Click(object sender, RoutedEventArgs e)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "THIRD_PARTY_NOTICES.md");
        if (File.Exists(path)) Process.Start(new ProcessStartInfo("notepad.exe", $"\"{path}\"") { UseShellExecute = true });
    }

    void Repo_Click(object sender, RoutedEventArgs e) =>
        Process.Start(new ProcessStartInfo("https://github.com/satheez/kuralmark") { UseShellExecute = true });
}
