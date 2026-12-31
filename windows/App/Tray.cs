using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

namespace ClaudeChats;

/// <summary>The spark in the notification area: a click opens the panel, the right button shows a menu.</summary>
internal sealed class Tray : IDisposable
{
    private readonly Forms.NotifyIcon icon;
    private readonly nint picture;
    private bool closes, ignored;

    public Tray(PanelWindow panel, Action openSettings, Action quit)
    {
        picture = Spark(Forms.SystemInformation.SmallIconSize.Width);
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add(Words.SettingsItem, null, (_, _) => openSettings());
        menu.Items.Add(Words.Quit, null, (_, _) => quit());
        icon = new Forms.NotifyIcon { Icon = Drawing.Icon.FromHandle(picture), ContextMenuStrip = menu, Text = Words.Tooltip(null), Visible = true };
        icon.MouseDown += (_, e) =>
        {
            if (e.Button != Forms.MouseButtons.Left) return;
            // Many double-click these icons. The first click has opened the panel, and the second must not close it.
            ignored = e.Clicks > 1;
            closes = panel.IsOpen || panel.HasJustClosed;
        };
        icon.MouseUp += (_, e) =>
        {
            if (e.Button != Forms.MouseButtons.Left) return;
            if (!ignored && (closes || panel.IsOpen)) panel.Dismiss(returningFocus: true);
            else if (!ignored) panel.Open(byClick: true);
            closes = ignored = false;
        };
    }

    public string Tooltip { set => icon.Text = value; }

    private static nint Spark(int size)
    {
        var drawing = new DrawingVisual();
        using (var context = drawing.RenderOpen())
        {
            context.PushTransform(new TranslateTransform(size / 2.0, size / 2.0));
            // A color that is seen on a dark taskbar and on a light one.
            context.DrawGeometry(Palette.Dark.Square.Brush(), null, Look.Spark(size / 2.0));
        }
        var picture = new RenderTargetBitmap(size, size, 96, 96, PixelFormats.Pbgra32);
        picture.Render(drawing);
        using var bitmap = new Drawing.Bitmap(size, size, Drawing.Imaging.PixelFormat.Format32bppPArgb);
        var bits = bitmap.LockBits(new Drawing.Rectangle(0, 0, size, size), Drawing.Imaging.ImageLockMode.WriteOnly, bitmap.PixelFormat);
        picture.CopyPixels(Int32Rect.Empty, bits.Scan0, bits.Stride * size, bits.Stride);
        bitmap.UnlockBits(bits);
        return bitmap.GetHicon();
    }

    public void Dispose()
    {
        icon.Visible = false; // Otherwise it stays there until the mouse passes over it.
        icon.Dispose();
        Native.DestroyIcon(picture);
    }
}
