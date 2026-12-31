using System.Windows.Interop;

namespace ClaudeChats;

/// <summary>The shortcut of the panel: remembers it, registers it with Windows and changes it.</summary>
internal sealed class ShortcutSetting
{
    private const int id = 1;

    public event Action? Changed;
    /// <summary>Null when the user removed the shortcut.</summary>
    public Shortcut? Current => settings.PanelShortcut;
    public bool IsRecording { get; private set; }
    public string? Problem { get; private set; }

    private readonly Settings settings;
    /// <summary>Never seen; Windows sends the key presses to it.</summary>
    private readonly HwndSource window = new(new HwndSourceParameters("ClaudeChats shortcut") { ParentWindow = Native.MessageOnly, WindowStyle = 0 });

    public ShortcutSetting(Settings settings, Action pressed)
    {
        this.settings = settings;
        window.AddHook((nint _, int message, nint _, nint _, ref bool handled) =>
        {
            if (message != Native.HotKeyMessage) return 0;
            handled = true;
            pressed();
            return 0;
        });
        Shortcut.Printed = key => (char)(Native.MapVirtualKey((uint)key, 2) & 0xFFFF) is > ' ' and var printed ? char.ToUpperInvariant(printed).ToString() : null;
        RegisterCurrent();
    }

    public void StartRecording()
    {
        if (IsRecording) return;
        // Otherwise pressing the present shortcut would open the panel instead of being recorded.
        Unregister();
        IsRecording = true;
        Problem = null;
        Changed?.Invoke();
    }

    public void CancelRecording()
    {
        if (!IsRecording) return;
        IsRecording = false;
        Problem = null;
        RegisterCurrent();
        Changed?.Invoke();
    }

    /// <summary>Saves and registers the shortcut, or says in <see cref="Problem"/> why not. Null removes it.</summary>
    public void Choose(Shortcut? chosen)
    {
        if (chosen is { IsSafe: false })
        {
            Problem = Words.UnsafeShortcut;
        }
        else if (chosen is { } shortcut && !Register(shortcut))
        {
            if (!IsRecording) RegisterCurrent();
            Problem = Words.TakenShortcut(shortcut.Name);
        }
        else
        {
            if (chosen is null) Unregister();
            settings.Set(chosen);
            IsRecording = false;
            Problem = null;
        }
        Changed?.Invoke();
    }

    private void RegisterCurrent()
    {
        if (Current is { } shortcut && !Register(shortcut)) Problem = Words.TakenShortcut(shortcut.Name);
    }

    /// <summary>Replaces the previous shortcut. False when Windows or another program has the new one.</summary>
    private bool Register(Shortcut shortcut)
    {
        Unregister();
        return Native.RegisterHotKey(window.Handle, id, (uint)shortcut.Modifiers | Native.NoRepeat, (uint)shortcut.Key);
    }

    private void Unregister() => Native.UnregisterHotKey(window.Handle, id);
}
