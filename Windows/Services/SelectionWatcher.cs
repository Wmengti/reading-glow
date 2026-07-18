using Microsoft.UI.Dispatching;
using System.Diagnostics;
using System.Runtime.InteropServices;
using UIA = Interop.UIAutomationClient;

namespace ReadingGlow.Windows.Services;

public sealed class SelectionWatcher : IDisposable
{
    private const int WH_MOUSE_LL = 14;
    private const int WM_LBUTTONDOWN = 0x0201;
    private const int WM_LBUTTONUP = 0x0202;
    private const int WM_MOUSEMOVE = 0x0200;

    private readonly DispatcherQueue _dispatcher;
    private readonly LowLevelMouseProc _hookDelegate;
    private IntPtr _hookHandle;
    private POINT _mouseDownPoint;
    private bool _isPressed;
    private bool _didDrag;
    private bool _disposed;

    public SelectionWatcher(DispatcherQueue dispatcher)
    {
        _dispatcher = dispatcher;
        _hookDelegate = HookCallback;
    }

    public event EventHandler<string>? SelectionCaptured;

    public void Start()
    {
        if (_hookHandle != IntPtr.Zero)
        {
            return;
        }

        using var process = Process.GetCurrentProcess();
        var module = process.MainModule;
        _hookHandle = SetWindowsHookEx(
            WH_MOUSE_LL,
            _hookDelegate,
            GetModuleHandle(module?.ModuleName),
            0);

        if (_hookHandle == IntPtr.Zero)
        {
            throw new InvalidOperationException("无法启动 Windows 鼠标监听。请确认 Reading Glow 没有被安全软件拦截。");
        }
    }

    public void TryReadCurrentSelection()
    {
        _ = ReadAndDispatchAsync();
    }

    private IntPtr HookCallback(int code, IntPtr wParam, IntPtr lParam)
    {
        if (code >= 0)
        {
            var message = unchecked((int)wParam);
            var data = Marshal.PtrToStructure<MSLLHOOKSTRUCT>(lParam);

            if (message == WM_LBUTTONDOWN)
            {
                _isPressed = true;
                _didDrag = false;
                _mouseDownPoint = data.pt;
            }
            else if (message == WM_MOUSEMOVE && _isPressed)
            {
                var distance = Math.Abs(data.pt.X - _mouseDownPoint.X) + Math.Abs(data.pt.Y - _mouseDownPoint.Y);
                _didDrag = _didDrag || distance >= 6;
            }
            else if (message == WM_LBUTTONUP && _isPressed)
            {
                var shouldRead = _didDrag;
                _isPressed = false;
                _didDrag = false;
                if (shouldRead)
                {
                    _ = ReadAfterMouseSettlesAsync();
                }
            }
        }

        return CallNextHookEx(_hookHandle, code, wParam, lParam);
    }

    private async Task ReadAfterMouseSettlesAsync()
    {
        await Task.Delay(80).ConfigureAwait(false);
        await ReadAndDispatchAsync().ConfigureAwait(false);
    }

    private Task ReadAndDispatchAsync()
    {
        return Task.Run(() =>
        {
            var text = SelectionReader.ReadFocusedSelection();
            if (string.IsNullOrWhiteSpace(text))
            {
                return;
            }

            _dispatcher.TryEnqueue(() => SelectionCaptured?.Invoke(this, text.Trim()));
        });
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        if (_hookHandle != IntPtr.Zero)
        {
            UnhookWindowsHookEx(_hookHandle);
            _hookHandle = IntPtr.Zero;
        }
    }

    private delegate IntPtr LowLevelMouseProc(int code, IntPtr wParam, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT
    {
        public int X;
        public int Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MSLLHOOKSTRUCT
    {
        public POINT pt;
        public uint mouseData;
        public uint flags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelMouseProc callback, IntPtr module, uint threadId);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool UnhookWindowsHookEx(IntPtr hook);

    [DllImport("user32.dll")]
    private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr GetModuleHandle(string? moduleName);
}

internal static class SelectionReader
{
    public static string? ReadFocusedSelection()
    {
        try
        {
            var automation = new UIA.CUIAutomation8();
            var element = automation.GetFocusedElement();
            if (element is null)
            {
                return null;
            }

            var patternObject = element.GetCurrentPattern(UIA.UIA_PatternIds.UIA_TextPatternId);
            if (patternObject is not UIA.IUIAutomationTextPattern textPattern)
            {
                return null;
            }

            var ranges = textPattern.GetSelection();
            if (ranges is null || ranges.Length == 0)
            {
                return null;
            }

            var selected = new List<string>();
            for (var index = 0; index < ranges.Length; index++)
            {
                var range = ranges.GetElement(index);
                var text = range?.GetText(-1);
                if (!string.IsNullOrWhiteSpace(text))
                {
                    selected.Add(text);
                }
            }

            return selected.Count == 0 ? null : string.Join(Environment.NewLine, selected);
        }
        catch (COMException)
        {
            // Not every app exposes a TextPattern selection. Fail quietly so
            // the next selection can be tried without interrupting typing.
            return null;
        }
        catch (InvalidCastException)
        {
            return null;
        }
    }
}
