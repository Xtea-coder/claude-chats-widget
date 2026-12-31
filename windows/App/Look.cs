using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;
using Microsoft.Win32;

namespace ClaudeChats;

/// <summary>The same colors as on the Mac.</summary>
internal sealed record Palette(bool IsDark, Color Background, Color Text, Color Secondary, Color Muted, Color Line, Color Clay, Color Square,
                               Color Waiting, Color Done, Color Hover, Color Pending)
{
    public static readonly Palette Dark = new(true, Hex(0x262624), Hex(0xF5F4EE), Hex(0xB8B5A9), Hex(0x96938A), Hex(0x3B3A36), Hex(0xE08A6B), Hex(0xD97757),
                                              Hex(0xB1B9F9), Hex(0x8CC58F), Hex(0x363532), Hex(0x4C4A45));
    public static readonly Palette Light = new(false, Hex(0xFAF9F5), Hex(0x1F1E1D), Hex(0x5E5D59), Hex(0x73716A), Hex(0xE3E1D7), Hex(0xAD4F2D), Hex(0xD97757),
                                               Hex(0x4A55C9), Hex(0x2C7A39), Hex(0xECE9DD), Hex(0xD5D2C4));

    /// <summary>As the user has set for apps in the settings of Windows.</summary>
    public static Palette Current =>
        Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0 ? Dark : Light;

    public Color Of(ChatState state) => state switch
    {
        ChatState.Waiting => Waiting,
        ChatState.Working => Clay,
        ChatState.Done => Done,
        _ => Muted,
    };

    private static Color Hex(int value) => Color.FromRgb((byte)(value >> 16), (byte)(value >> 8), (byte)value);
}

internal static class Look
{
    public static readonly FontFamily Mono = new("Cascadia Mono, Consolas, Courier New");
    /// <summary>The first is in Windows 11, the second in Windows 10.</summary>
    public static readonly FontFamily Icons = new("Segoe Fluent Icons, Segoe MDL2 Assets");

    /// <summary>"Animation effects" in the settings of Windows.</summary>
    public static bool Moves => SystemParameters.ClientAreaAnimation;

    /// <summary>The nearest thing Windows has to "Differentiate without color": its color filters, or a contrast theme.</summary>
    public static bool WithoutColor => SystemParameters.HighContrast || Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\ColorFiltering", "Active", 0) is 1;

    public static SolidColorBrush Brush(this Color color)
    {
        var brush = new SolidColorBrush(color);
        brush.Freeze();
        return brush;
    }

    /// <summary>Claude Code's spark, with its center at zero.</summary>
    public static Geometry Spark(double radius)
    {
        var arm = new StreamGeometry();
        using (var pen = arm.Open())
        {
            double thick = 0.17 * radius, end = 0.83 * radius;
            pen.BeginFigure(new Point(0.14 * radius, -0.04 * radius), isFilled: true, isClosed: true);
            pen.LineTo(new Point(end, -thick), false, false);
            pen.ArcTo(new Point(end, thick), new Size(thick, thick), 0, false, SweepDirection.Clockwise, false, false);
            pen.LineTo(new Point(0.14 * radius, 0.04 * radius), false, false);
        }
        var spark = new GeometryGroup { FillRule = FillRule.Nonzero };
        spark.Children.Add(new EllipseGeometry(new Point(), 0.16 * radius, 0.16 * radius));
        for (var i = 0; i < 6; i++)
        {
            var turned = arm.Clone();
            turned.Transform = new RotateTransform(90 + 60 * i);
            spark.Children.Add(turned);
        }
        spark.Freeze();
        return spark;
    }
}

/// <summary>Endless animations. They have to be stopped by hand: in a hidden window WPF keeps running them.</summary>
internal sealed class Motion
{
    private readonly List<(IAnimatable Target, DependencyProperty Property)> running = [];

    /// <summary>There and back like a pendulum, or from the start again.</summary>
    public void Run(IAnimatable target, DependencyProperty property, double from, double to, double seconds, bool swings = false)
    {
        if (!Look.Moves) return;
        var animation = new DoubleAnimation(from, to, TimeSpan.FromSeconds(seconds)) { RepeatBehavior = RepeatBehavior.Forever, AutoReverse = swings };
        if (swings) animation.EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut };
        Timeline.SetDesiredFrameRate(animation, 30);
        target.BeginAnimation(property, animation);
        running.Add((target, property));
    }

    public void Stop()
    {
        foreach (var (target, property) in running) target.BeginAnimation(property, null);
        running.Clear();
    }
}
