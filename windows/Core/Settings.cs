using System.Text.Json;

namespace ClaudeChats;

/// <summary>What the user has chosen, in one small file.</summary>
public sealed class Settings
{
    private sealed record Saved(int[]? PanelShortcut, bool CloudChats);

    private readonly string path;

    /// <summary>Null when the user removed the shortcut.</summary>
    public Shortcut? PanelShortcut { get; private set; } = Shortcut.Standard;
    public bool CloudChats { get; private set; }

    public Settings(string folder)
    {
        path = Path.Combine(folder, "settings.json");
        Saved? saved = null;
        try { saved = JsonSerializer.Deserialize<Saved>(File.ReadAllBytes(path)); }
        catch (Exception error) when (Files.IsExpected(error) || error is JsonException) { } // As if nothing had been chosen yet.
        if (saved is null) return;
        CloudChats = saved.CloudChats;
        PanelShortcut = saved.PanelShortcut is { Length: 0 } ? null : Shortcut.FromSaved(saved.PanelShortcut) ?? Shortcut.Standard;
    }

    public void Set(Shortcut? shortcut)
    {
        PanelShortcut = shortcut;
        Save();
    }

    public void SetCloudChats(bool on)
    {
        CloudChats = on;
        Save();
    }

    private void Save()
    {
        int[]? shortcut = PanelShortcut is not { } chosen ? [] : chosen == Shortcut.Standard ? null : [chosen.Key, (int)chosen.Modifiers];
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            // Written aside and then moved, so that a power cut does not leave half a file.
            File.WriteAllBytes(path + ".new", JsonSerializer.SerializeToUtf8Bytes(new Saved(shortcut, CloudChats)));
            File.Move(path + ".new", path, overwrite: true);
        }
        catch (Exception error) when (Files.IsExpected(error)) { } // The choice still holds until the app is closed.
    }
}
