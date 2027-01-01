using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Saylet;

/// The small pill at the bottom of the screen. It never takes the focus from the app being typed into.
sealed class Overlay
{
    public enum Phase { Hidden, Listening, HandsFree, Working, Message }

    readonly Window window;
    readonly Border pill;
    readonly StackPanel bars = new() { Orientation = Orientation.Horizontal, Height = 24 };
    readonly Ellipse dot = new() { Width = 8, Height = 8, Fill = new SolidColorBrush(Color.FromRgb(0xF3, 0x5B, 0x4F)), Margin = new(0, 0, 10, 0), VerticalAlignment = VerticalAlignment.Center };
    readonly TextBlock text = new() { Foreground = Brushes.White, FontSize = 13.5, MaxWidth = 420, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };
    readonly Queue<float> levels = new(new float[14]);
    readonly DispatcherTimer hide = new();
    public Phase Now { get; private set; }

    public Overlay(FontFamily font)
    {
        for (var i = 0; i < levels.Count; i++) bars.Children.Add(new Rectangle { Width = 3, Height = 3, RadiusX = 1.5, RadiusY = 1.5, Fill = Brushes.White, Margin = new(1.5, 0, 1.5, 0), VerticalAlignment = VerticalAlignment.Center });
        pill = new Border
        {
            Background = new SolidColorBrush(Color.FromArgb(0xEE, 0x14, 0x13, 0x12)), BorderBrush = new SolidColorBrush(Color.FromArgb(0x38, 0xFF, 0xFF, 0xFF)), BorderThickness = new(1),
            CornerRadius = new(20), Padding = new(16, 7, 16, 7), MinHeight = 40, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom,
            Child = new StackPanel { Orientation = Orientation.Horizontal, Children = { dot, bars, text } },
        };
        window = new Window
        {
            Title = "Saylet dictation", Width = 500, Height = 90, WindowStyle = WindowStyle.None, AllowsTransparency = true, Background = Brushes.Transparent, ResizeMode = ResizeMode.NoResize,
            ShowInTaskbar = false, ShowActivated = false, Topmost = true, IsHitTestVisible = false, Focusable = false, FontFamily = font, Content = pill,
        };
        AutomationProperties.SetLiveSetting(text, AutomationLiveSetting.Assertive);
        window.SourceInitialized += (_, _) =>
        {
            const int noActivate = 0x08000000, toolWindow = 0x80, clicksGoThrough = 0x20;
            var h = new WindowInteropHelper(window).Handle;
            Native.SetWindowLongPtr(h, -20, (IntPtr)(Native.GetWindowLongPtr(h, -20).ToInt64() | noActivate | toolWindow | clicksGoThrough));
        };
        hide.Tick += (_, _) => Show(Phase.Hidden);
    }

    public void Push(float level)
    {
        levels.Dequeue();
        levels.Enqueue(level);
        foreach (var (bar, l) in bars.Children.Cast<Rectangle>().Zip(levels, (b, l) => (b, l))) bar.Height = 3 + l * 20;
    }

    public void Show(Phase phase, string message = "")
    {
        hide.Stop();
        if (phase == Phase.Hidden)
        {
            Now = phase;
            window.Hide();
            return;
        }
        if (phase == Phase.Listening) for (var i = 0; i < 14; i++) Push(0);
        dot.Visibility = phase == Phase.HandsFree ? Visibility.Visible : Visibility.Collapsed;
        bars.Visibility = phase is Phase.Listening or Phase.HandsFree ? Visibility.Visible : Visibility.Collapsed;
        text.Text = phase switch { Phase.HandsFree => "Press the key to finish, Esc to cancel", Phase.Working => "Writing…", _ => message };
        text.Visibility = text.Text == "" ? Visibility.Collapsed : Visibility.Visible;
        text.Margin = new(phase == Phase.HandsFree ? 12 : 0, 0, 0, 0);
        if (Now == Phase.Hidden)
        {
            Place();
            window.Show();
            Place(); // again, now that it has the scale of its screen
        }
        Now = phase;
        if (phase != Phase.Message) return;
        hide.Interval = TimeSpan.FromSeconds(4);
        hide.Start();
    }

    /// At the bottom of the screen that is being typed on.
    void Place()
    {
        var h = new WindowInteropHelper(window).EnsureHandle();
        var (area, scale) = Native.Screen(Native.GetForegroundWindow());
        int w = (int)(window.Width * scale), tall = (int)(window.Height * scale);
        const uint noActivate = 0x10;
        Native.SetWindowPos(h, (IntPtr)(-1), (area.left + area.right - w) / 2, area.bottom - tall - (int)(14 * scale), w, tall, noActivate);
    }
}
