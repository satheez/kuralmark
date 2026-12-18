using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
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

        // For the README pictures: Kuralmark.exe --screenshot text.txt picture.png [en|ta]
        if (args.Length >= 3 && args[0] == "--screenshot")
        {
            Shutdown(await Screenshot(shared, args[1], args[2], args.Length >= 4 ? args[3] : "en"));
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

    /// <summary>Opens the main window with the given text and saves a picture of it.</summary>
    async Task<int> Screenshot(SharedFiles shared, string textFile, string picture, string language)
    {
        try
        {
            var settings = new AppSettings { Language = language };
            Model = new MainViewModel(shared, settings) { Text = File.ReadAllText(textFile) };
            var window = new MainWindow { DataContext = Model, Width = 980, Height = 680 };
            MainWindow = window;
            window.Show();
            await Task.Delay(2000);
            window.UpdateLayout();
            var scale = 2.0;
            var root = (FrameworkElement)window.Content;
            if (root is System.Windows.Controls.Panel panel && panel.Background == null)
            {
                panel.Background = window.Background ?? Brushes.White;
                window.UpdateLayout();
            }
            var bitmap = new RenderTargetBitmap((int)(root.ActualWidth * scale), (int)(root.ActualHeight * scale), 96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(root);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(bitmap));
            using (var stream = File.Create(picture)) png.Save(stream);
            window.Close();
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }
}
