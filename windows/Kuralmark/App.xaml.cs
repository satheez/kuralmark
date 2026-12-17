using System.Windows;
using Kuralmark.Core;

namespace Kuralmark;

public partial class App : Application
{
    public static MainViewModel? Model { get; private set; }

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        var args = e.Args;
        var sharedDir = SharedFiles.Locate(AppContext.BaseDirectory);
        if (sharedDir == null)
        {
            MessageBox.Show("Kuralmark's shared files are missing. Please download Kuralmark again.", "Kuralmark");
            Shutdown(1);
            return;
        }
        var shared = SharedFiles.Load(sharedDir);

        if (args.Length >= 2 && args[0] == "--self-test")
        {
            Shutdown(await SelfTest.Run(shared, args[1]));
            return;
        }

        var settings = AppSettings.Load();
        Model = new MainViewModel(shared, settings);
        var window = new MainWindow { DataContext = Model };
        window.Closed += (_, _) => { Model.Shutdown(); Shutdown(); };
        MainWindow = window;
        window.Show();
        // A text file dropped on Kuralmark.exe, or chosen with Open with, opens in the editor.
        if (args.Length == 1 && File.Exists(args[0]))
        {
            try { Model.Text = File.ReadAllText(args[0]); } catch (Exception) { }
        }
    }
}
