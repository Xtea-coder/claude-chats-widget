namespace ClaudeChats;

/// <summary>The numbers are those of the Windows function RegisterHotKey.</summary>
[Flags]
public enum KeyModifiers { None = 0, Alt = 1, Ctrl = 2, Shift = 4, Win = 8 }

/// <param name="Key">A Windows virtual-key code.</param>
public readonly record struct Shortcut(int Key, KeyModifiers Modifiers)
{
    public static readonly Shortcut Standard = new('C', KeyModifiers.Ctrl | KeyModifiers.Alt);

    /// <summary>What is printed on a key such as "[", which depends on the keyboard. Set by the app; the letters need no help.</summary>
    public static Func<int, string?> Printed { get; set; } = _ => null;

    private const int f1 = 0x70, f24 = 0x87;
    private static readonly KeyModifiers[] order = [KeyModifiers.Ctrl, KeyModifiers.Alt, KeyModifiers.Shift, KeyModifiers.Win];

    /// <summary>Null when the saved numbers are not a shortcut this app would have saved.</summary>
    public static Shortcut? FromSaved(int[]? saved)
    {
        if (saved is not [> 0 and < 0xFF, >= 0 and <= 15]) return null;
        var shortcut = new Shortcut(saved[0], (KeyModifiers)saved[1]);
        return shortcut.IsSafe ? shortcut : null;
    }

    /// <summary>One modifier is not enough: taking Ctrl+C away from every app would break copying.</summary>
    public bool IsSafe
    {
        get
        {
            var modifiers = Modifiers;
            return Key is >= f1 and <= f24 || order.Count(one => modifiers.HasFlag(one)) >= 2;
        }
    }

    public string Name => NameOf(Modifiers) + KeyName;

    /// <summary>"Ctrl+Alt+", ready for the key to follow.</summary>
    public static string NameOf(KeyModifiers modifiers) => string.Concat(order.Where(one => modifiers.HasFlag(one)).Select(one => $"{one}+"));

    private string KeyName => Key switch
    {
        >= 'A' and <= 'Z' or >= '0' and <= '9' => ((char)Key).ToString(),
        >= f1 and <= f24 => $"F{Key - f1 + 1}",
        >= 0x60 and <= 0x69 => $"Num {Key - 0x60}",
        0x08 => "Backspace", 0x09 => "Tab", 0x0D => "Enter", 0x13 => "Pause", 0x1B => "Esc", 0x20 => Words.Space,
        0x21 => "PgUp", 0x22 => "PgDn", 0x23 => "End", 0x24 => "Home", 0x25 => "←", 0x26 => "↑", 0x27 => "→", 0x28 => "↓",
        0x2C => "PrtSc", 0x2D => "Ins", 0x2E => "Del",
        _ => Printed(Key) ?? $"#{Key}",
    };
}
