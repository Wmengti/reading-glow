using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using ReadingGlow.Windows.Services;
using System.Runtime.InteropServices;
using WinRT.Interop;

namespace ReadingGlow.Windows;

public sealed partial class MainWindow : Window
{
    private readonly SelectionWatcher _selectionWatcher;
    private readonly OfflineTranslationService _translationService;
    private readonly AppWindow _appWindow;
    private bool _isBusy;

    public MainWindow()
    {
        InitializeComponent();

        var hwnd = WindowNative.GetWindowHandle(this);
        var windowId = Microsoft.UI.Win32Interop.GetWindowIdFromWindow(hwnd);
        _appWindow = AppWindow.GetFromWindowId(windowId);
        _appWindow.Resize(new global::Windows.Graphics.SizeInt32(520, 500));

        _translationService = new OfflineTranslationService();
        _selectionWatcher = new SelectionWatcher(
            DispatcherQueue.GetForCurrentThread()
            ?? throw new InvalidOperationException("无法取得 WinUI UI 线程队列"));
        _selectionWatcher.SelectionCaptured += SelectionWatcher_SelectionCaptured;
        if (!string.Equals(
                Environment.GetEnvironmentVariable("READING_GLOW_SKIP_MOUSE_HOOK"),
                "1",
                StringComparison.Ordinal))
        {
            try
            {
                _selectionWatcher.Start();
            }
            catch (Exception error)
            {
                // A security tool or a non-interactive Windows session may
                // reject a global mouse hook. Keep the app usable and explain
                // the problem instead of terminating during startup.
                StateTitle.Text = "鼠标监听暂不可用";
                StateSubtitle.Text = "Reading Glow 已打开";
                MessageText.Text = error.Message;
                SourceText.Text = "你仍然可以点击“重新读取选区”进行测试。";
            }
        }

        Closed += MainWindow_Closed;
        Activated += MainWindow_Activated;
    }

    private void MainWindow_Activated(object sender, WindowActivatedEventArgs args)
    {
        if (args.WindowActivationState == WindowActivationState.Deactivated && !_isBusy)
        {
            // Keep the first-run instructions visible. After a translation the
            // user can close this panel with the X button or the app menu.
        }
    }

    private void SelectionWatcher_SelectionCaptured(object? sender, string text)
    {
        if (_isBusy || string.IsNullOrWhiteSpace(text))
        {
            return;
        }

        _ = TranslateAsync(text);
    }

    private async Task TranslateAsync(string text)
    {
        _isBusy = true;
        SourceText.Text = text.Trim();
        TranslationText.Text = "正在检查本机离线翻译包…";
        StateTitle.Text = "正在翻译";
        StateSubtitle.Text = "文字只会留在这台电脑";
        MessageText.Text = "正在读取本机离线引擎…";
        DownloadButton.Visibility = Visibility.Collapsed;
        ShowNearCursor();

        try
        {
            var availability = await _translationService.GetAvailabilityAsync();
            if (availability == TranslationAvailability.NeedsInstallation)
            {
                StateTitle.Text = "需要下载离线包";
                StateSubtitle.Text = "首次下载约 67 MB，之后永久离线";
                MessageText.Text = "首次使用请点击“下载离线包”。";
                TranslationText.Text = "下载完成后会自动翻译当前选中的文字。";
                DownloadButton.Visibility = Visibility.Visible;
                return;
            }

            if (availability == TranslationAvailability.Unavailable)
            {
                StateTitle.Text = "暂时无法翻译";
                MessageText.Text = "没有找到可用的 Python 3。请先安装 Python 3 后重新打开 Reading Glow。";
                TranslationText.Text = "Windows 版离线引擎需要本机 Python 3。";
                return;
            }

            await TranslateReadyAsync(text);
        }
        catch (Exception error)
        {
            StateTitle.Text = "暂时无法翻译";
            MessageText.Text = "离线翻译没有完成。";
            TranslationText.Text = error.Message;
        }
        finally
        {
            _isBusy = false;
        }
    }

    private async Task TranslateReadyAsync(string text)
    {
        TranslationText.Text = "正在用本机离线包翻译…";
        var result = await _translationService.TranslateAsync(text);
        StateTitle.Text = "翻译完成";
        StateSubtitle.Text = "本机离线翻译";
        MessageText.Text = "划选英文即可再翻译一段";
        TranslationText.Text = result;
    }

    private async void DownloadButton_Click(object sender, RoutedEventArgs e)
    {
        if (_isBusy || string.IsNullOrWhiteSpace(SourceText.Text))
        {
            return;
        }

        _isBusy = true;
        DownloadButton.IsEnabled = false;
        MessageText.Text = "正在下载并准备离线包，首次可能需要几分钟…";
        TranslationText.Text = "首次下载约 67 MB，完成后不再联网翻译。";

        try
        {
            await _translationService.InstallAsync();
            await TranslateReadyAsync(SourceText.Text);
        }
        catch (Exception error)
        {
            StateTitle.Text = "下载失败";
            MessageText.Text = "请检查网络后重新划选。";
            TranslationText.Text = error.Message;
        }
        finally
        {
            _isBusy = false;
            DownloadButton.IsEnabled = true;
            DownloadButton.Visibility = Visibility.Collapsed;
        }
    }

    private void ReadSelectionButton_Click(object sender, RoutedEventArgs e)
    {
        _selectionWatcher.TryReadCurrentSelection();
    }

    private void CloseButton_Click(object sender, RoutedEventArgs e) => HidePanel();

    private void QuitButton_Click(object sender, RoutedEventArgs e) => Close();

    private void HidePanel() => _appWindow.Hide();

    private void ShowNearCursor()
    {
        if (!GetCursorPos(out var point))
        {
            _appWindow.Show();
            Activate();
            return;
        }

        var display = DisplayArea.GetFromPoint(new global::Windows.Graphics.PointInt32(point.X, point.Y), DisplayAreaFallback.Nearest);
        var work = display.WorkArea;
        var width = 520;
        var height = 500;
        var x = Math.Clamp(point.X + 18, work.X + 12, work.X + work.Width - width - 12);
        var y = Math.Clamp(point.Y - height - 18, work.Y + 12, work.Y + work.Height - height - 12);
        _appWindow.Move(new global::Windows.Graphics.PointInt32(x, y));
        _appWindow.Show();
        Activate();
    }

    private void MainWindow_Closed(object sender, WindowEventArgs args)
    {
        _selectionWatcher.Dispose();
    }

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out POINT point);

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT
    {
        public int X;
        public int Y;
    }
}
