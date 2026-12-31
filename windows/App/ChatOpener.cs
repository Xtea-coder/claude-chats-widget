using System.ComponentModel;
using System.Diagnostics;
using System.Windows;

namespace ClaudeChats;

internal static class ChatOpener
{
    /// <summary>Away from the interface, because Windows can take a while to start the program, and the panel is sliding just now.</summary>
    public static void Open(string link) => Task.Run(() =>
    {
        try { Process.Start(new ProcessStartInfo(link) { UseShellExecute = true })?.Dispose(); }
        catch (Exception error) when (error is Win32Exception or InvalidOperationException)
        {
            Application.Current?.Dispatcher.BeginInvoke(() => MessageBox.Show(Words.NoClaudeApp, Words.AppName));
        }
    });
}
