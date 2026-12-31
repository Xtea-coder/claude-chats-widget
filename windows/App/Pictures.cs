using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace ClaudeChats;

/// <summary>Draws the panel and the settings with made-up chats into PNG files, to look at them without a Windows computer.</summary>
internal static class Pictures
{
    private const double scale = 2;

    public static void Draw(string folder)
    {
        Directory.CreateDirectory(folder);
        var now = DateTimeOffset.UtcNow;
        var monitor = new ChatMonitor(new ClaudeFolders(folder, folder, folder));
        var settings = new Settings(Path.Combine(folder, "none"));
        var shortcut = new ShortcutSetting(settings, () => { });
        foreach (var russian in new[] { false, true })
        {
            Words.Russian = russian;
            var language = russian ? "ru" : "en";
            foreach (var palette in new[] { Palette.Dark, Palette.Light })
            {
                var name = $"{language}-{(palette.IsDark ? "dark" : "light")}";
                var panel = new PanelView(Words.Sample(now), palette, 1000, scale);
                panel.Select("2");
                Save(panel, Path.Combine(folder, $"panel-{name}.png"));
                Save(new PanelView([], palette, 1000, scale), Path.Combine(folder, $"empty-{name}.png"));
                Save(new PanelView(Words.Sample(now), palette, 250, scale), Path.Combine(folder, $"low-{name}.png"));
            }
            var window = new SettingsWindow(monitor, settings, shortcut, () => { });
            var content = (FrameworkElement)window.Content;
            window.Content = null;
            content.Width = window.Width;
            Save(content, Path.Combine(folder, $"settings-{language}.png"));
        }
    }

    private static void Save(FrameworkElement element, string path)
    {
        var frame = new Grid { Children = { element } };
        element.Margin = new Thickness(24);
        frame.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        frame.Arrange(new Rect(frame.DesiredSize));
        frame.UpdateLayout();
        var picture = new RenderTargetBitmap((int)Math.Ceiling(frame.ActualWidth * scale), (int)Math.Ceiling(frame.ActualHeight * scale), 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        picture.Render(frame);
        var file = new PngBitmapEncoder { Frames = { BitmapFrame.Create(picture) } };
        using var stream = File.Create(path);
        file.Save(stream);
    }
}
