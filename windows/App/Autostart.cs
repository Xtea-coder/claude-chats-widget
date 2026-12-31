using Microsoft.Win32;

namespace ClaudeChats;

/// <summary>Starts the app when the user signs in to Windows. The same switch is in Task Manager, under "Startup apps".</summary>
internal static class Autostart
{
    private const string name = "ClaudeChats", explorer = @"Software\Microsoft\Windows\CurrentVersion\";
    private const string run = explorer + "Run", approved = explorer + @"Explorer\StartupApproved\Run";

    private static string Command => $"\"{Environment.ProcessPath}\" --background";

    public static bool IsOn
    {
        get
        {
            using var list = Registry.CurrentUser.OpenSubKey(run);
            if (list?.GetValue(name) is not string) return false;
            // Task Manager leaves the entry and marks it here; an odd first byte means "disabled".
            using var marks = Registry.CurrentUser.OpenSubKey(approved);
            return marks?.GetValue(name) is not byte[] { Length: > 0 } mark || mark[0] % 2 == 0;
        }
        set
        {
            using var list = Registry.CurrentUser.CreateSubKey(run);
            if (value) list.SetValue(name, Command);
            else list.DeleteValue(name, throwOnMissingValue: false);
            using var marks = Registry.CurrentUser.OpenSubKey(approved, writable: true);
            marks?.DeleteValue(name, throwOnMissingValue: false);
        }
    }

    /// <summary>The app may have been moved to another folder since.</summary>
    public static void Refresh()
    {
        using var list = Registry.CurrentUser.OpenSubKey(run, writable: true);
        if (list?.GetValue(name) is string command && command != Command) list.SetValue(name, Command);
    }
}
