using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace ClaudeChats;

/// <summary>
/// The panel that slides out at the right edge of the screen the mouse is on. The window is as high as the screen and
/// clear; Windows passes clicks through the clear part, so only the panel itself is felt.
/// </summary>
internal sealed class PanelWindow : Window
{
    /// <summary>Between the panel and the edges of the screen, and room for the shadow on the left.</summary>
    private const double gap = 12, shadowRoom = 20;
    private const double width = PanelView.PanelWidth + gap + shadowRoom;

    public bool IsOpen { get; private set; }

    private readonly ChatMonitor monitor;
    private readonly Grid stage = new();
    private readonly TranslateTransform slide = new(width, 0);
    private readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(1) };
    private PanelView? view;
    private nint previousWindow;
    private long? closedAt;

    public PanelWindow(ChatMonitor monitor)
    {
        this.monitor = monitor;
        Title = Words.AppName;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ShowInTaskbar = false;
        Topmost = true;
        WindowStartupLocation = WindowStartupLocation.Manual;
        stage.RenderTransform = slide;
        Content = stage;
        clock.Tick += (_, _) => view?.Tick(DateTimeOffset.UtcNow);
        monitor.Changed += () => Dispatcher.BeginInvoke(() => { if (IsOpen) view?.Show(monitor.Chats, animated: true); });
    }

    /// <summary>Pressing the mouse on the icon takes the focus away, which already closes the panel. That press is not to open it again.</summary>
    public bool HasJustClosed => Environment.TickCount64 - closedAt < 300;

    public void Toggle()
    {
        if (IsOpen) Dismiss(returningFocus: true);
        else Open(byClick: false);
    }

    public void Open(bool byClick)
    {
        monitor.RefreshCloud();
        // After a click on the icon that would be the taskbar. Left alone, Windows itself goes back to the last window.
        previousWindow = byClick ? 0 : Native.GetForegroundWindow();
        var (height, scale, taskbarOnTop) = Place();
        Clear();
        view = new PanelView(monitor.Chats, Palette.Current, height - gap * 2, scale)
        {
            HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, gap, gap, gap),
            // Next to the icon it was called from.
            VerticalAlignment = taskbarOnTop ? VerticalAlignment.Top : VerticalAlignment.Bottom,
        };
        view.Opened += OpenChat;
        stage.Children.Add(view);
        IsOpen = true;
        Show();
        Activate();
        Focus();
        clock.Start();
        Slide(0, 0.38, new BackEase { Amplitude = 0.15, EasingMode = EasingMode.EaseOut });
    }

    public void Dismiss(bool returningFocus)
    {
        if (!IsOpen) return;
        IsOpen = false;
        closedAt = Environment.TickCount64;
        clock.Stop();
        Slide(width, 0.2, new CubicEase { EasingMode = EasingMode.EaseIn }, () =>
        {
            if (IsOpen) return;
            Hide();
            Clear();
        });
        if (returningFocus && previousWindow != 0) Native.SetForegroundWindow(previousWindow);
        previousWindow = 0;
    }

    private void Clear()
    {
        view?.Stop();
        view = null;
        stage.Children.Clear();
    }

    private void OpenChat(Chat chat)
    {
        if (chat.Link is not { } link) return;
        Dismiss(returningFocus: false);
        ChatOpener.Open(link);
    }

    private void Slide(double to, double seconds, IEasingFunction ease, Action? then = null)
    {
        if (!Look.Moves)
        {
            slide.BeginAnimation(TranslateTransform.XProperty, null);
            slide.X = to;
            then?.Invoke();
            return;
        }
        var animation = new DoubleAnimation(to, TimeSpan.FromSeconds(seconds)) { EasingFunction = ease };
        if (then != null) animation.Completed += (_, _) => then();
        slide.BeginAnimation(TranslateTransform.XProperty, animation);
    }

    /// <summary>In pixels and past WPF, whose own units differ from screen to screen.</summary>
    private (double Height, double Scale, bool TaskbarOnTop) Place()
    {
        Native.GetCursorPos(out var mouse);
        var screen = Native.MonitorFromPoint(mouse, Native.NearestMonitor);
        var info = new Native.MonitorInfo { Size = Marshal.SizeOf<Native.MonitorInfo>() };
        Native.GetMonitorInfo(screen, ref info);
        var scale = Native.GetDpiForMonitor(screen, 0, out var dpi, out _) == 0 ? dpi / 96.0 : 1;
        var pixels = (int)Math.Ceiling(width * scale);
        var height = info.Work.Bottom - info.Work.Top;
        var window = new WindowInteropHelper(this).EnsureHandle();
        // Coming to a screen of another scale, WPF resizes the window by itself; the second call puts that right.
        for (var i = 0; i < 2; i++) Native.SetWindowPos(window, Native.Topmost, info.Work.Right - pixels, info.Work.Top, pixels, height, Native.NoActivate);
        return (height / scale, scale, info.Work.Top > info.Screen.Top);
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        // Not among the windows of Alt+Tab.
        var window = new WindowInteropHelper(this).Handle;
        Native.SetWindowLongPtr(window, Native.ExtendedStyle, Native.GetWindowLongPtr(window, Native.ExtendedStyle) | Native.ToolWindow);
    }

    protected override void OnDeactivated(EventArgs e)
    {
        base.OnDeactivated(e);
        Dismiss(returningFocus: false);
    }

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        base.OnPreviewKeyDown(e);
        if (!IsOpen) return;
        if ((e.Key == Key.Escape && Keyboard.Modifiers == ModifierKeys.None) || (e.Key == Key.W && Keyboard.Modifiers == ModifierKeys.Control)) Dismiss(returningFocus: true);
        else if (Keyboard.Modifiers != ModifierKeys.None || view?.Handle(e.Key) != true) return;
        e.Handled = true;
    }

    /// <summary>Alt+F4 only puts the panel away. When the app quits, WPF does not ask.</summary>
    protected override void OnClosing(CancelEventArgs e)
    {
        base.OnClosing(e);
        e.Cancel = true;
        Dismiss(returningFocus: true);
    }
}
