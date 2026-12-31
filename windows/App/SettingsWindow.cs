using System.Runtime.InteropServices;
using System.Security;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;

namespace ClaudeChats;

internal sealed class SettingsWindow : Window
{
    private readonly ChatMonitor monitor;
    private readonly Settings settings;
    private readonly ShortcutSetting shortcut;
    private readonly Palette palette = Palette.Current;
    private readonly TextBlock count, shortcutNote, cloudNote, loginProblem;
    private readonly Button keys = new() { MinWidth = 150, Padding = new Thickness(10, 4, 10, 4) };
    private readonly TextBlock reset = new() { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(12, 0, 0, 0) };
    private readonly CheckBox atLogin, cloud;
    private KeyModifiers held;

    public SettingsWindow(ChatMonitor monitor, Settings settings, ShortcutSetting shortcut, Action quit)
    {
        this.monitor = monitor;
        this.settings = settings;
        this.shortcut = shortcut;
        Title = Words.AppName;
        Width = 480;
        SizeToContent = SizeToContent.Height;
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        UseLayoutRounding = true;

        count = Text("", palette.Text);
        count.FontSize = 15;
        count.FontWeight = FontWeights.SemiBold;
        shortcutNote = Text("", palette.Secondary);
        cloudNote = Text("", palette.Secondary);
        loginProblem = Text("", Problem);
        atLogin = Switch(Words.OpenAtLogin, Autostart.IsOn, SetAtLogin);
        cloud = Switch(Words.ShowCloud, settings.CloudChats, on =>
        {
            settings.SetCloudChats(on);
            monitor.SetCloud(on);
        });

        keys.Click += (_, _) =>
        {
            if (shortcut.IsRecording) shortcut.CancelRecording();
            else shortcut.StartRecording();
        };
        var standard = new Hyperlink(new Run(Words.ResetTo(Shortcut.Standard.Name))) { Foreground = palette.Clay.Brush() };
        standard.Click += (_, _) => shortcut.Choose(Shortcut.Standard);
        reset.Inlines.Add(standard);
        var label = Text(Words.QuickPanel, palette.Text);
        label.VerticalAlignment = VerticalAlignment.Center;
        label.Margin = new Thickness(0, 0, 10, 0);
        var row = new StackPanel { Orientation = Orientation.Horizontal, Children = { label, keys, reset } };

        var leave = new Button { Content = Words.Quit, Padding = new Thickness(14, 4, 14, 4), VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(16, 0, 0, 0) };
        leave.Click += (_, _) => quit();
        DockPanel.SetDock(leave, Dock.Right);
        var bottom = new DockPanel { Children = { leave, Text(Words.CanClose, palette.Secondary) } };

        // The background and the font are set here and not on the window, so that the picture for the README has them too.
        Content = new Border
        {
            Background = palette.Background.Brush(), Padding = new Thickness(22),
            Child = Stack(16, count, Text(Words.Hint, palette.Text), Stack(6, row, shortcutNote), Stack(6, atLogin, loginProblem),
                          Stack(6, cloud, cloudNote, Text(Words.AboutCloud, palette.Secondary)), bottom),
        };
        TextElement.SetFontFamily((Border)Content, new FontFamily("Segoe UI"));
        TextElement.SetFontSize((Border)Content, 13);

        // Before the first look at the chats: they are read on another thread, and what changed in between would be missed.
        monitor.Changed += RefreshLater;
        shortcut.Changed += Refresh;
        Refresh();
        Closed += (_, _) =>
        {
            shortcut.CancelRecording();
            monitor.Changed -= RefreshLater;
            shortcut.Changed -= Refresh;
        };
        Deactivated += (_, _) => shortcut.CancelRecording();
        // It can also be switched in Task Manager.
        Activated += (_, _) => atLogin.IsChecked = Autostart.IsOn;
    }

    private Color Problem => palette.IsDark ? Color.FromRgb(0xFF, 0x8A, 0x80) : Color.FromRgb(0xC6, 0x28, 0x28);

    private void RefreshLater() => Dispatcher.BeginInvoke(Refresh);

    private void Refresh()
    {
        count.Text = Words.OpenNow(monitor.Chats.Count);
        if (!shortcut.IsRecording) held = KeyModifiers.None;
        keys.Content = !shortcut.IsRecording ? shortcut.Current?.Name ?? Words.None : held == KeyModifiers.None ? Words.PressKeys : Shortcut.NameOf(held) + "…";
        reset.Visibility = !shortcut.IsRecording && shortcut.Current != Shortcut.Standard ? Visibility.Visible : Visibility.Collapsed;
        Say(shortcutNote, shortcut.Problem ?? (shortcut.IsRecording ? Words.RecordingHint : null), isProblem: shortcut.Problem != null);
        Say(cloudNote, Words.Of(monitor.Cloud), isProblem: monitor.Cloud.Phase == CloudPhase.Failed);
    }

    private void Say(TextBlock place, string? text, bool isProblem)
    {
        place.Text = text ?? "";
        place.Visibility = text is null ? Visibility.Collapsed : Visibility.Visible;
        place.Foreground = (isProblem ? Problem : palette.Secondary).Brush();
    }

    private void SetAtLogin(bool on)
    {
        string? problem = null;
        try { if (on != Autostart.IsOn) Autostart.IsOn = on; }
        catch (Exception error) when (error is UnauthorizedAccessException or SecurityException or System.IO.IOException) { problem = error.Message; }
        Say(loginProblem, problem, isProblem: true);
        atLogin.IsChecked = Autostart.IsOn;
    }

    // Recording a shortcut

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        base.OnPreviewKeyDown(e);
        if (!shortcut.IsRecording) return;
        e.Handled = true;
        if (e.IsRepeat) return;
        ReadModifiers();
        var key = e.Key switch
        {
            Key.System => e.SystemKey, // With Alt held.
            Key.ImeProcessed => e.ImeProcessedKey,
            Key.DeadCharProcessed => e.DeadCharProcessedKey,
            _ => e.Key,
        };
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin or Key.None) return;
        if (held == KeyModifiers.None && key == Key.Escape) shortcut.CancelRecording();
        else if (held == KeyModifiers.None && key is Key.Back or Key.Delete) shortcut.Choose(null);
        else shortcut.Choose(new Shortcut(KeyInterop.VirtualKeyFromKey(key), held));
    }

    protected override void OnPreviewKeyUp(KeyEventArgs e)
    {
        base.OnPreviewKeyUp(e);
        if (!shortcut.IsRecording) return;
        e.Handled = true;
        ReadModifiers();
    }

    private void ReadModifiers()
    {
        held = KeyModifiers.None;
        foreach (var (key, twin, modifier) in new[]
        {
            (Key.LeftCtrl, Key.RightCtrl, KeyModifiers.Ctrl), (Key.LeftAlt, Key.RightAlt, KeyModifiers.Alt),
            (Key.LeftShift, Key.RightShift, KeyModifiers.Shift), (Key.LWin, Key.RWin, KeyModifiers.Win),
        })
        {
            if (Keyboard.IsKeyDown(key) || Keyboard.IsKeyDown(twin)) held |= modifier;
        }
        Refresh();
    }

    // Parts

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var dark = palette.IsDark ? 1 : 0;
        // Windows 10 before version 2004 does not know this and keeps a light title.
        _ = Native.DwmSetWindowAttribute(new WindowInteropHelper(this).Handle, Native.DarkTitleBar, ref dark, Marshal.SizeOf<int>());
    }

    private static TextBlock Text(string text, Color color) => new() { Text = text, Foreground = color.Brush(), TextWrapping = TextWrapping.Wrap };

    private CheckBox Switch(string text, bool isOn, Action<bool> changed)
    {
        var box = new CheckBox { Content = Text(text, palette.Text), IsChecked = isOn, VerticalContentAlignment = VerticalAlignment.Center };
        box.Click += (_, _) => changed(box.IsChecked == true);
        return box;
    }

    private static StackPanel Stack(double spacing, params FrameworkElement[] parts)
    {
        var stack = new StackPanel();
        foreach (var part in parts)
        {
            if (stack.Children.Count > 0) part.Margin = new Thickness(part.Margin.Left, spacing, part.Margin.Right, part.Margin.Bottom);
            stack.Children.Add(part);
        }
        return stack;
    }
}
