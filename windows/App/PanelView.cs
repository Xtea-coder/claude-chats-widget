using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shapes;

namespace ClaudeChats;

/// <summary>What the panel shows. Made anew each time it opens, so it always has the present colors.</summary>
internal sealed class PanelView : Grid
{
    public const double PanelWidth = 344;
    private const double headerHeight = 45, inset = 8, radius = 20;

    public event Action<Chat>? Opened;

    private readonly Palette palette;
    private readonly double maxHeight;
    private readonly Motion motion = new();
    private readonly TextBlock count;
    private readonly RotateTransform turn = new();
    private readonly ScaleTransform breath = new();
    private readonly Grid list = new() { Margin = new Thickness(inset), VerticalAlignment = VerticalAlignment.Top };
    private readonly TextBlock empty;
    private readonly ScrollViewer scroller;
    private readonly Dictionary<string, ChatRow> rows = [];
    private List<Chat> chats = [];
    private string? selected;
    private bool turning;
    private Native.Point mouse;

    /// <param name="scale">Pixels in a unit of length, for the shadow to be drawn as sharp as the rest.</param>
    public PanelView(IReadOnlyList<Chat> chats, Palette palette, double maxHeight, double scale)
    {
        this.palette = palette;
        this.maxHeight = maxHeight;
        Width = PanelWidth;
        TextElement.SetFontFamily(this, Look.Mono);
        TextElement.SetFontSize(this, 12);
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
        UseLayoutRounding = true;

        // The shadow is kept as a picture. Otherwise every step of an animation above it would blur it anew.
        var shadow = new Grid { CacheMode = new BitmapCache(scale), IsHitTestVisible = false };
        shadow.Children.Add(new Border
        {
            Background = palette.Background.Brush(), CornerRadius = new CornerRadius(radius),
            Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Direction = 270, Opacity = 0.28, Color = Colors.Black },
        });
        Children.Add(shadow);

        count = ChatRow.Text("", palette.Muted);
        empty = ChatRow.Text(Words.NoChats, palette.Secondary);
        empty.Margin = new Thickness(16, 0, 16, 0);
        scroller = new ScrollViewer
        {
            Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            PanningMode = PanningMode.VerticalOnly, Focusable = false,
        };

        var content = new DockPanel { Background = palette.Background.Brush() };
        var header = Header();
        DockPanel.SetDock(header, Dock.Top);
        content.Children.Add(header);
        var line = new Rectangle { Height = 1, Fill = palette.Line.Brush(), Margin = new Thickness(16, 0, 16, 0) };
        DockPanel.SetDock(line, Dock.Top);
        content.Children.Add(line);
        var body = new Grid();
        body.Children.Add(empty);
        body.Children.Add(scroller);
        content.Children.Add(body);
        // Rows scrolled halfway out would stick out of the round corners.
        content.SizeChanged += (_, e) => content.Clip = new RectangleGeometry(new Rect(e.NewSize), radius, radius);
        Children.Add(content);
        Children.Add(new Border { BorderBrush = palette.Line.Brush(), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(radius), IsHitTestVisible = false });

        Native.GetCursorPos(out mouse);
        Show(chats, animated: false);
    }

    private Grid Header()
    {
        var spark = new Path { Data = Look.Spark(7.5), Fill = palette.Clay.Brush(), RenderTransform = new TransformGroup { Children = { breath, turn } } };
        // The spark is drawn around zero, so the canvas has no size and stands where the middle of the spark goes.
        var place = new Canvas { Width = 0, Height = 0, Margin = new Thickness(7.5, 0, 15.5, 0), VerticalAlignment = VerticalAlignment.Center };
        place.Children.Add(spark);
        var name = ChatRow.Text("Claude Code", palette.Text);
        name.FontWeight = FontWeights.SemiBold;
        var left = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left };
        left.Children.Add(place);
        left.Children.Add(name);
        count.HorizontalAlignment = HorizontalAlignment.Right;
        var header = new Grid { Height = headerHeight, Margin = new Thickness(16, 0, 16, 0) };
        header.Children.Add(left);
        header.Children.Add(count);
        return header;
    }

    public void Show(IReadOnlyList<Chat> news, bool animated)
    {
        chats = [.. news];
        animated &= Look.Moves;
        count.Text = Words.Chats(chats.Count);
        empty.Visibility = chats.Count == 0 ? Visibility.Visible : Visibility.Hidden;
        list.Height = chats.Count * ChatRow.RowHeight;

        foreach (var (id, row) in rows.Where(known => !chats.Exists(chat => chat.Id == known.Key)).ToList())
        {
            rows.Remove(id);
            row.Stop();
            row.IsHitTestVisible = false;
            if (animated) Fade(row, 0, () => list.Children.Remove(row));
            else list.Children.Remove(row);
        }
        for (var i = 0; i < chats.Count; i++)
        {
            var (chat, top) = (chats[i], i * ChatRow.RowHeight);
            if (rows.TryGetValue(chat.Id, out var row))
            {
                row.Update(chat);
                row.MoveTo(top);
                continue;
            }
            row = rows[chat.Id] = new ChatRow(chat, palette, top);
            row.Clicked += () => Opened?.Invoke(row.Chat);
            row.MouseMove += (_, _) => { if (HasMouseMoved() && row.Chat.Session != null) Select(chat.Id); };
            row.MouseLeave += (_, _) => { if (selected == chat.Id) Select(null); };
            list.Children.Add(row);
            if (animated)
            {
                row.Opacity = 0;
                Fade(row, 1);
            }
        }
        if (selected != null && !rows.ContainsKey(selected)) selected = null;

        var height = Math.Min(headerHeight + 1 + Math.Max(chats.Count, 1) * ChatRow.RowHeight + inset * 2, maxHeight);
        if (animated) BeginAnimation(HeightProperty, new DoubleAnimation(height, TimeSpan.FromSeconds(0.35)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
        else Height = height;

        // The spark turns while any chat works.
        var works = chats.Exists(chat => chat.State == ChatState.Working);
        if (works == turning) return;
        turning = works;
        motion.Stop();
        if (!works) return;
        motion.Run(turn, RotateTransform.AngleProperty, 0, 360, 6);
        motion.Run(breath, ScaleTransform.ScaleXProperty, 1, 0.6, Math.PI / 2.6, swings: true);
        motion.Run(breath, ScaleTransform.ScaleYProperty, 1, 0.6, Math.PI / 2.6, swings: true);
    }

    private static void Fade(ChatRow row, double to, Action? then = null)
    {
        var fade = new DoubleAnimation(to, TimeSpan.FromSeconds(0.25));
        if (then != null) fade.Completed += (_, _) => then();
        row.BeginAnimation(OpacityProperty, fade);
    }

    public void Tick(DateTimeOffset now)
    {
        foreach (var row in rows.Values) row.Tick(now);
    }

    public void Stop()
    {
        motion.Stop();
        foreach (var row in rows.Values) row.Stop();
    }

    // Choosing a chat

    /// <summary>True when the key was meant for the panel.</summary>
    public bool Handle(Key key)
    {
        var open = chats.FindAll(chat => chat.Session != null);
        var current = open.FindIndex(chat => chat.Id == selected);
        switch (key)
        {
            case Key.Down: SelectByKey(open, current < 0 ? 0 : Math.Min(current + 1, open.Count - 1)); return true;
            case Key.Up: SelectByKey(open, current < 0 ? open.Count - 1 : Math.Max(current - 1, 0)); return true;
            case Key.Enter:
                if (current >= 0) Opened?.Invoke(open[current]);
                return true;
            default: return false;
        }
    }

    private void SelectByKey(List<Chat> open, int index)
    {
        if (index < 0 || index >= open.Count) return;
        Select(open[index].Id);
        var top = inset + chats.IndexOf(open[index]) * ChatRow.RowHeight;
        if (top < scroller.VerticalOffset) scroller.ScrollToVerticalOffset(top - inset);
        else if (top + ChatRow.RowHeight > scroller.VerticalOffset + scroller.ViewportHeight) scroller.ScrollToVerticalOffset(top + ChatRow.RowHeight + inset - scroller.ViewportHeight);
    }

    /// <summary>Rows also pass under a mouse that lies still, and that must not undo a choice made with the keys.</summary>
    private bool HasMouseMoved()
    {
        Native.GetCursorPos(out var now);
        if (now == mouse) return false;
        mouse = now;
        return true;
    }

    public void Select(string? id)
    {
        selected = id;
        foreach (var (key, row) in rows) row.Light(key == id);
    }
}
