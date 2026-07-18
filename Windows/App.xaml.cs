using Microsoft.UI.Xaml;

namespace ReadingGlow.Windows;

public partial class App : Application
{
    public static MainWindow? MainWindow { get; private set; }

    public App()
    {
        InitializeComponent();
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        MainWindow = new MainWindow();
        MainWindow.Activate();

        // GitHub-hosted Windows runners do not expose an interactive desktop,
        // so MainWindowHandle is not a reliable launch signal there. Writing a
        // marker after construction and activation lets CI verify the complete
        // WinUI startup path without weakening normal desktop behavior.
        var smokeMarker = Environment.GetEnvironmentVariable("READING_GLOW_SMOKE_MARKER");
        if (!string.IsNullOrWhiteSpace(smokeMarker))
        {
            File.WriteAllText(smokeMarker, "Reading Glow window initialized");
        }
    }
}
