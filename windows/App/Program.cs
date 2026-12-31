using System.Windows;

namespace ClaudeChats;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args is ["--pictures", var folder])
        {
            Pictures.Draw(folder);
            return 0;
        }
        var quiet = args.Contains("--background");
        // Held by the copy that runs. A second one only asks it to show its settings.
        using var wake = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\ClaudeChats.ShowSettings", out var isFirst);
        if (!isFirst)
        {
            if (quiet) return 0;
            Native.AllowSetForegroundWindow(-1);
            wake.Set();
            return 0;
        }

        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        var folders = ClaudeFolders.Current;
        var settings = new Settings(folders.Own);
        var monitor = new ChatMonitor(folders);
        var panel = new PanelWindow(monitor);
        var shortcut = new ShortcutSetting(settings, panel.Toggle);
        SettingsWindow? window = null;
        using var tray = new Tray(panel, ShowSettings, app.Shutdown);
        NameTray();
        shortcut.Changed += NameTray;
        Autostart.Refresh();
        if (settings.CloudChats) monitor.SetCloud(true);
        monitor.Start();
        ThreadPool.RegisterWaitForSingleObject(wake, (_, _) => app.Dispatcher.BeginInvoke(ShowSettings), null, Timeout.Infinite, executeOnlyOnce: false);
        if (!quiet) app.Dispatcher.BeginInvoke(ShowSettings);
        return app.Run();

        void NameTray() => tray.Tooltip = Words.Tooltip(shortcut.Current?.Name);

        void ShowSettings()
        {
            if (window is null)
            {
                window = new SettingsWindow(monitor, settings, shortcut, app.Shutdown);
                window.Closed += (_, _) => window = null;
                window.Show();
            }
            if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
            window.Activate();
        }
    }
}
