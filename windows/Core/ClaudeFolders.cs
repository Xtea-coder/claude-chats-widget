namespace ClaudeChats;

/// <summary>Where Claude Code and the Claude app keep their files on Windows.</summary>
public sealed record ClaudeFolders(string Home, string Local, string Roaming)
{
    public static ClaudeFolders Current { get; } = new(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData));

    /// <summary>This app's own folder: the settings are in it.</summary>
    public string Own => Path.Combine(Local, "ClaudeChats");

    /// <summary>Where Claude Code is started to ask it for the cloud chats. Its own session there is not a chat of the user's.</summary>
    public string Cloud => Path.Combine(Own, "cloud");

    public string Sessions => Path.Combine(Home, ".claude", "sessions");
    public string Projects => Path.Combine(Home, ".claude", "projects");

    private static readonly string[] packages = ["Claude_pzs8sxrjxfjjc", "AnthropicPBC.Claude_fnn82j28hfe8t"];

    /// <summary>
    /// Every place the Claude app may keep its data in. It depends on the app's version and on how it was installed: what an
    /// MSIX package writes to AppData, Windows puts into the package's own folder. After a move the old folder can remain.
    /// </summary>
    public IEnumerable<string> AppData
    {
        get
        {
            yield return Path.Combine(Roaming, "Claude");
            foreach (var folder in DataIn(Local)) yield return folder;
            foreach (var package in packages)
            {
                var copy = Path.Combine(Local, "Packages", package, "LocalCache");
                yield return Path.Combine(copy, "Roaming", "Claude");
                foreach (var folder in DataIn(Path.Combine(copy, "Local"))) yield return folder;
            }
        }
    }

    private static IEnumerable<string> DataIn(string local) =>
        packages.Select(package => package.ToLowerInvariant()).Prepend("").Select(name => Path.Combine(local, "Claude-Data", name));
}
