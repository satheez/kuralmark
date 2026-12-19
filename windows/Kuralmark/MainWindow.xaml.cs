using System.Windows;

namespace Kuralmark;

public partial class MainWindow : Window
{
    public MainWindow()
    {
        InitializeComponent();
        Loaded += (_, _) => Editor.Focus();
        // A file dropped on the editor opens like one chosen with Open file: text as it is, and the text in a
        // picture or PDF once it's read.
        Editor.AllowDrop = true;
        Editor.PreviewDragOver += (_, e) =>
        {
            if (!e.Data.GetDataPresent(DataFormats.FileDrop)) return;
            e.Effects = DragDropEffects.Copy;
            e.Handled = true;
        };
        Editor.PreviewDrop += (_, e) =>
        {
            if (e.Data.GetData(DataFormats.FileDrop) is not string[] { Length: > 0 } files) return;
            e.Handled = true;
            if (DataContext is MainViewModel model && !model.IsReading) model.OpenPath(files[0]);
        };
    }
}
