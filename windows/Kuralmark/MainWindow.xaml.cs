using System.Windows;

namespace Kuralmark;

public partial class MainWindow : Window
{
    public MainWindow()
    {
        InitializeComponent();
        Loaded += (_, _) => Editor.Focus();
    }
}
