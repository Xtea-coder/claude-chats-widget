using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace ClaudeChats;

/// <summary>One chat of the panel: its name and time, and below them what is going on in it.</summary>
internal sealed class ChatRow : Border
{
    public const double RowHeight = 50;

    public Chat Chat { get; private set; }
    public event Action? Clicked;

    private readonly Palette palette;
    private readonly Motion motion = new();
    private readonly SolidColorBrush fill;
    private readonly TranslateTransform place = new(), nudge = new(-3, 0);
    private TextBlock elapsed = new(), arrow = new();
    private bool lit, pressed;

    public ChatRow(Chat chat, Palette palette, double top)
    {
        this.palette = palette;
        Height = RowHeight;
        VerticalAlignment = VerticalAlignment.Top;
        Padding = new Thickness(8, 0, 8, 0);
        CornerRadius = new CornerRadius(12);
        RenderTransform = place;
        place.Y = top;
        // The same color, but clear: a fade from "transparent white" would pass through gray.
        fill = new SolidColorBrush(Clear(palette.Hover));
        Background = fill;
        Chat = chat;
        Fill();
    }

    public void Update(Chat chat)
    {
        if (chat == Chat) return;
        Chat = chat;
        Fill();
    }

    public void MoveTo(double top)
    {
        if (!Look.Moves)
        {
            place.Y = top;
            return;
        }
        place.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(top, TimeSpan.FromSeconds(0.35)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
    }

    public void Light(bool on)
    {
        if (lit == on) return;
        lit = on;
        var time = TimeSpan.FromSeconds(Look.Moves ? 0.12 : 0);
        fill.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(on ? palette.Hover : Clear(palette.Hover), time));
        nudge.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(on ? 2 : -3, time));
        arrow.BeginAnimation(OpacityProperty, new DoubleAnimation(on ? 1 : 0, time));
    }

    public void Tick(DateTimeOffset now) => elapsed.Text = Words.TimeOf(Chat, now);

    public void Stop() => motion.Stop();

    private static Color Clear(Color color) => Color.FromArgb(0, color.R, color.G, color.B);

    private void Fill()
    {
        motion.Stop();
        var working = Chat.State == ChatState.Working;
        Cursor = Chat.Session is null ? null : Cursors.Hand;

        var title = Text(Words.NameOf(Chat), palette.Text);
        title.FontWeight = FontWeights.SemiBold;
        // Docked to the right of a panel that is only as wide as it needs to be, the cloud follows the name even when that is cut short.
        var name = new DockPanel { HorizontalAlignment = HorizontalAlignment.Left };
        if (Chat.CloudSession != null)
        {
            var cloud = Text("\uE753", palette.Muted);
            cloud.FontFamily = Look.Icons;
            cloud.Margin = new Thickness(8, 0, 0, 0);
            Add(name, cloud, Dock.Right);
        }
        name.Children.Add(title);

        arrow = Text("›", Chat.State == ChatState.Waiting ? palette.Waiting : palette.Text);
        arrow.Margin = new Thickness(8, 0, 0, 0);
        arrow.Opacity = lit ? 1 : 0;
        arrow.RenderTransform = nudge;
        elapsed = Text("", palette.Muted);
        elapsed.Margin = new Thickness(6, 0, 0, 0);
        Tick(DateTimeOffset.UtcNow);

        var top = new DockPanel();
        Add(top, Dot(), Dock.Left);
        Add(top, arrow, Dock.Right);
        Add(top, elapsed, Dock.Right);
        top.Children.Add(name);

        var bottom = new DockPanel { Margin = new Thickness(0, 4, 0, 0) };
        Add(bottom, new Polyline
        {
            Points = [new Point(0.5, 0), new Point(0.5, 7.5), new Point(7, 7.5)], Stroke = palette.Muted.Brush(), StrokeThickness = 1,
            Margin = new Thickness(3, -6, 8, 0), VerticalAlignment = VerticalAlignment.Center,
        }, Dock.Left);
        if (working && Chat is { Step: { } step, Total: { } total }) Add(bottom, Squares(step, total), Dock.Left);
        bottom.Children.Add(Text(Words.LineOf(Chat), working ? palette.Secondary : palette.Of(Chat.State)));

        var lines = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        lines.Children.Add(top);
        lines.Children.Add(bottom);
        Child = lines;
    }

    private static void Add(DockPanel panel, UIElement element, Dock side)
    {
        DockPanel.SetDock(element, side);
        panel.Children.Add(element);
    }

    public static TextBlock Text(string text, Color color) => new()
    {
        Text = text, Foreground = color.Brush(), TextTrimming = TextTrimming.CharacterEllipsis, TextWrapping = TextWrapping.NoWrap, VerticalAlignment = VerticalAlignment.Center,
    };

    private FrameworkElement Dot()
    {
        var color = palette.Of(Chat.State).Brush();
        // A canvas does not clip, so the wave can leave it.
        var dot = new Canvas { Width = 7, Height = 7, Margin = new Thickness(0, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center };
        if (Chat.State == ChatState.Done && Look.WithoutColor)
        {
            dot.Children.Add(new Polyline { Points = [new Point(0, 4), new Point(2.5, 6.5), new Point(7, 1)], Stroke = color, StrokeThickness = 1.5 });
            return dot;
        }
        if (Chat.State == ChatState.Waiting && Look.Moves)
        {
            var size = new ScaleTransform(1, 1);
            var wave = new Ellipse { Width = 7, Height = 7, Stroke = color, StrokeThickness = 1, RenderTransform = size, RenderTransformOrigin = new Point(0.5, 0.5) };
            motion.Run(size, ScaleTransform.ScaleXProperty, 1, 2, 1.6);
            motion.Run(size, ScaleTransform.ScaleYProperty, 1, 2, 1.6);
            motion.Run(wave, OpacityProperty, 1, 0, 1.6);
            dot.Children.Add(wave);
        }
        dot.Children.Add(Chat.State == ChatState.Free
            ? new Ellipse { Width = 7, Height = 7, Stroke = color, StrokeThickness = 1 }
            : new Ellipse { Width = 7, Height = 7, Fill = color });
        return dot;
    }

    /// <summary>One square per step, the current one blinking. Long plans are scaled down so the bar never pushes the text out.</summary>
    private StackPanel Squares(int step, int total)
    {
        const int limit = 8;
        var shown = Math.Clamp(total, 1, limit);
        var current = total <= limit ? step : Math.Max(1, (int)((long)step * limit / total));
        var bar = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 5, 0) };
        for (var i = 1; i <= shown; i++)
        {
            var square = new Rectangle { Width = 7, Height = 7, Margin = new Thickness(0, 0, 3, 0), Fill = (i <= current ? palette.Square : palette.Pending).Brush() };
            if (i == current) motion.Run(square, OpacityProperty, 1, 0.3, Math.PI / 4, swings: true);
            bar.Children.Add(square);
        }
        return bar;
    }

    // The mouse

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e) => pressed = Chat.Session != null;

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        if (pressed) Clicked?.Invoke();
        pressed = false;
    }

    protected override void OnMouseLeave(MouseEventArgs e)
    {
        base.OnMouseLeave(e);
        pressed = false;
    }

    // Screen readers

    protected override AutomationPeer OnCreateAutomationPeer() => new Peer(this);

    private sealed class Peer(ChatRow row) : FrameworkElementAutomationPeer(row), IInvokeProvider
    {
        protected override string GetNameCore() => Words.Spoken(row.Chat);
        protected override string GetClassNameCore() => nameof(ChatRow);
        protected override AutomationControlType GetAutomationControlTypeCore() => row.Chat.Session is null ? AutomationControlType.Text : AutomationControlType.Button;
        /// <summary>The name already says everything.</summary>
        protected override List<AutomationPeer>? GetChildrenCore() => null;
        public override object? GetPattern(PatternInterface pattern) => pattern == PatternInterface.Invoke && row.Chat.Session != null ? this : base.GetPattern(pattern);
        public void Invoke() => row.Dispatcher.BeginInvoke(() => row.Clicked?.Invoke());
    }
}
