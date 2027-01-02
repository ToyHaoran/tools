using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Automation;

namespace LiveCaptionsTranslator.utils;

internal sealed class LiveCaptionsHandler : IDisposable
{
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(nint hwnd, nint after, int x, int y, int width, int height, uint flags);
    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(nint hwnd, out Rect rect);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern nint FindWindow(string className, string? title);

    private static nint Find() => FindWindow("LiveCaptionsDesktopWindow", null);
    private AutomationElement? text;
    private Process? started;
    private nint handle, moved;
    private int left, top;
    public bool Visible { get; private set; }

    // Keep the UI Automation provider active. Minimizing can invalidate CaptionsTextBlock.
    public void Show(bool visible)
    {
        Visible = visible;
        if (handle == 0 || handle != Find()) return;
        const uint keepSizeOrderAndFocus = 0x0015;
        if (visible && moved == handle)
        {
            SetWindowPos(handle, 0, left, top, 0, 0, keepSizeOrderAndFocus);
            moved = 0;
        }
        else if (!visible && moved != handle && GetWindowRect(handle, out var rect))
        {
            left = rect.Left == -30000 ? 100 : rect.Left;
            top = rect.Top == -30000 ? 100 : rect.Top;
            if (SetWindowPos(handle, 0, -30000, -30000, 0, 0, keepSizeOrderAndFocus))
                moved = handle;
        }
    }

    public async Task<string?> ReadAsync(CancellationToken token)
    {
        var current = Find();
        if (current == 0)
        {
            if (started == null || started.HasExited)
            {
                started?.Dispose();
                started = Process.Start(new ProcessStartInfo("LiveCaptions.exe") { UseShellExecute = true });
            }
            for (int i = 0; i < 80 && current == 0; i++)
            {
                await Task.Delay(150, token);
                current = Find();
            }
            if (current == 0) throw new InvalidOperationException("无法打开 Windows 实时字幕");
        }
        if (handle != current)
        {
            handle = current;
            text = null;
        }
        var cached = text;
        var result = await Task.Run(() =>
        {
            var element = cached ?? AutomationElement.FromHandle(current).FindFirst(TreeScope.Descendants,
                new PropertyCondition(AutomationElement.AutomationIdProperty, "CaptionsTextBlock"));
            return (element, value: element?.Current.Name);
        }, token);
        token.ThrowIfCancellationRequested();
        text = result.element;
        if (text != null && !Visible && moved != handle) Show(false);
        return result.value;
    }

    public void Reset() => text = null;

    public void Dispose()
    {
        Show(true);
        try
        {
            if (started is { HasExited: false }) started.CloseMainWindow();
        }
        catch (InvalidOperationException) { }
        finally { started?.Dispose(); }
    }
}
