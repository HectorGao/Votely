using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using Microsoft.Win32;

namespace Votely;

internal static class UI
{
    public static bool Chinese;
    public static string T(string zh, string en) => Chinese ? zh : en;
    public static bool Dark = IsDark();
    internal static bool IsDark()
    {
        try
        {
            return (int)Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme", 1) == 0;
        }
        catch (Exception) { return false; }
    }

    public static SolidColorBrush Brush(string hex)
    {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
        brush.Freeze();
        return brush;
    }

    public static Brush Ink => Dark ? Brush("#F5F3EC") : Brush("#232624");
    public static Brush Muted => Tone(Scale.None);
    public static Brush Paper => Dark ? Brush("#242623") : Brush("#F8F7F2");
    public static Brush Surface => Dark ? Brush("#353734") : Brush("#EDECE6");
    public static Brush Hover => Dark ? Brush("#484A46") : Brush("#E0DFD8");
    public static Brush Edge => Dark ? Brush("#4B4E49") : Brush("#DAD9D2");
    public static Brush Accent => Tone(Scale.Minutes);
    public static Brush Tone(Scale scale)
    {
        string[] colors = Dark
            ? new[] { "#B7BBB5", "#A3BDCB", "#E5B864", "#FF966E", "#F694A5" }
            : new[] { "#62665F", "#486476", "#8B611B", "#B04424", "#872E45" };
        return Brush(colors[(int)scale]);
    }

    public static string ScaleText(Scale scale) => scale switch
    {
        Scale.Days => T("超过 24 小时", "Over 24 h"),
        Scale.Hours => T("1–24 小时", "1–24 h"),
        Scale.Minutes => T("最后 1 小时", "Last hour"),
        Scale.Due => T("已到时间", "Due now"),
        _ => T("无时间", "No time")
    };

    public static TView Hint<TView>(TView view, string caption) where TView : FrameworkElement
    {
        if (string.IsNullOrEmpty(caption)) return view;
        ToolTipService.SetInitialShowDelay(view, 1500);
        ToolTipService.SetBetweenShowDelay(view, 60);
        ToolTipService.SetShowDuration(view, 6500);
        ToolTipService.SetShowOnDisabled(view, true);
        view.ToolTip = new ToolTip { Content = Text(caption, 12), Background = Paper, BorderBrush = Edge,
            MaxWidth = 285, Padding = new Thickness(9, 5, 9, 5) };
        AutomationProperties.SetHelpText(view, caption);
        return view;
    }

    public static TextBlock Text(string value, double size = 13, Brush color = null, bool bold = false, bool single = false) =>
        new() { Text = value, Foreground = color ?? Ink, FontSize = size,
            VerticalAlignment = VerticalAlignment.Center, FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
            TextTrimming = TextTrimming.CharacterEllipsis,
            TextWrapping = single ? TextWrapping.NoWrap : TextWrapping.Wrap };

    public static StackPanel Stack(params UIElement[] children)
    {
        var panel = new StackPanel();
        foreach (var c in children.Where(e => e != null)) panel.Children.Add(c);
        return panel;
    }
    public static StackPanel H(params UIElement[] children)
    {
        var panel = Stack(children);
        panel.Orientation = Orientation.Horizontal;
        panel.VerticalAlignment = VerticalAlignment.Center;
        return panel;
    }
    public static DockPanel Row(UIElement middle, UIElement right = null, UIElement left = null)
    {
        var line = new DockPanel { LastChildFill = true, VerticalAlignment = VerticalAlignment.Center };
        if (right != null) { DockPanel.SetDock(right, Dock.Right); line.Children.Add(right); }
        if (left != null) { DockPanel.SetDock(left, Dock.Left); line.Children.Add(left); }
        line.Children.Add(middle);
        return line;
    }
    public static Border Gap(double height = 10, double width = 1) => new() { Height = height, Width = width };
    public static Border Pad(UIElement child, double x = 0, double y = 0, Brush fill = null, double radius = 8)
        => new() { Child = child, Background = fill, CornerRadius = new CornerRadius(radius), Padding = new Thickness(x,y,x,y) };
    public static string DateLabel(DateTime when, bool allDay = false)
    {
        var today = DateTime.Today;
        var date = when.Date == today ? T("今天","Today") : when.Date == today.AddDays(1) ? T("明天","Tomorrow") :
            when.ToString(when.Year == today.Year ? T("M月d日","MMM d") : T("yyyy年M月d日","MMM d, yyyy"),
                System.Globalization.CultureInfo.InvariantCulture);
        return allDay ? date : date + " " + when.ToString("HH:mm", System.Globalization.CultureInfo.InvariantCulture);
    }

    public static string Times(Note n)
    {
        if (n == null) return "";
        return string.Join("   ·   ", new[] {
            n.Reminder.HasValue ? T("提醒 ","Remind ") + DateLabel(n.Reminder.Value) : null,
            n.Deadline.HasValue ? T("截止 ","Due ") + DateLabel(n.DisplayDeadline.Value, n.AllDay) : null
        }.Where(t => t != null));
    }

    public static void Copy(string text)
    {
        try { Clipboard.SetText(text); }
        catch (System.Runtime.InteropServices.COMException)
        {
            MessageBox.Show(T("剪贴板正忙，请重试。","Clipboard is busy. Try again."), "Votely");
        }
    }

    public static TextBlock Center(string value, double size = 13, Brush tone = null, bool bold = false)
    {
        var label = Text(value, size, tone, bold);
        label.TextAlignment = TextAlignment.Center;
        return label;
    }
    public static Button Tool(UIElement view, string hint, Action action, bool primary = false, bool quiet = true)
        => Hint(MakeButton(view, hint, action, primary, false, quiet), hint);

    public static Border Rule() => new() { Height = 1, Background = Edge, Margin = new Thickness(0, 10, 0, 10) };
    public static TextBox Field(string value, string name, int lines = 1)
    {
        var box = new TextBox { Text = value, Foreground = Ink, Background = lines > 1 ? Paper : Surface, BorderThickness = new Thickness(0),
            FontSize = lines > 1 ? 17 : 13, AcceptsReturn = lines > 1, Padding = lines > 1 ? new Thickness(0,4,0,4) : new Thickness(9,7,9,7),
            TextWrapping = lines > 1 ? TextWrapping.Wrap : TextWrapping.NoWrap, CaretBrush = Ink,
            VerticalContentAlignment = lines > 1 ? VerticalAlignment.Top : VerticalAlignment.Center, MinLines = lines, MaxLines = lines,
            VerticalScrollBarVisibility = lines > 1 ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled };
        AutomationProperties.SetName(box, name);
        return box;
    }

    private static ControlTemplate Shape()
    {
        var frame = new FrameworkElementFactory(typeof(Border));
        frame.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
        frame.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
        frame.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        presenter.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        frame.AppendChild(presenter);
        return new ControlTemplate(typeof(Button)) { VisualTree = frame };
    }
    private static readonly ControlTemplate ShapeTemplate = Shape();
    private static Button MakeButton(UIElement content, string name, Action action, bool primary, bool icon, bool quiet)
    {
        var normal = primary ? Ink : quiet || icon ? Brushes.Transparent : Surface;
        var button = new Button { Template = ShapeTemplate, Content = content, Cursor = Cursors.Hand,
            Background = normal, HorizontalContentAlignment = HorizontalAlignment.Center, Padding = icon ? new Thickness(5) :
                new Thickness(11, 6, 11, 6), MinHeight = icon ? 29 : 31, Margin = new Thickness(1,0,1,0) };
        if (icon) button.Width = 29;
        button.MouseEnter += (_, _) => button.Background = primary ? Accent : Hover;
        button.MouseLeave += (_, _) => button.Background = normal;
        button.IsEnabledChanged += (_, _) => button.Opacity = button.IsEnabled ? 1 : .45;
        button.Click += (_, _) => action();
        AutomationProperties.SetName(button, name);
        return button;
    }
    public static Button Btn(string title, Action action, bool primary = false, bool quiet = false) =>
        MakeButton(Text(title, 13, primary ? Paper : Ink, primary, true), title, action, primary, false, quiet);

    // Rounded 24-unit strokes remain legible without relying on an icon font.
    public static Viewbox Mark(string name, Brush stroke = null, double size = 16)
    {
        const string circle = "M12,2 A10,10 0 1,1 11.99,2 Z ";
        string path = name switch
        {
            "clock" => circle + "M12,6 V12 L16,14",
            "calendar" => "M5,4 H19 Q21,4 21,6 V19 Q21,21 19,21 H5 Q3,21 3,19 V6 Q3,4 5,4 Z M3,9 H21 M8,2 V6 M16,2 V6 M8,13 H9 M12,13 H13 M8,17 H9",
            "timer" => "M12,5 A8.5,8.5 0 1,1 7,6.5 M12,5 V13 L8,10 M9,2 H15 M19,6 L20,5",
            "due" => circle + "M12,7 V13 M12,17 V17.1",
            "none" => circle + "M8,12 H16",
            "moon" => "M19,17 A9,9 0 0,1 7,4 A9.5,9.5 0 1,0 19,17 Z",
            "edit" => "M4,20 L5,15 L17,3 Q18,2 19,3 L21,5 Q22,6 21,7 L9,19 Z M15,5 L19,9",
            "pin" or "pin.fill" => "M8,3 H16 M9,3 L8,12 L5,15 H19 L16,12 L15,3 Z M12,15 V22",
            "eye" => "M2,12 Q12,-2 22,12 Q12,26 2,12 Z M12,8.5 A3.5,3.5 0 1,1 11.99,8.5",
            "plus" => "M4,12 H20 M12,4 V20",
            "close" => "M5,5 L19,19 M5,19 L19,5",
            "search" => "M10,2 A8,8 0 1,1 9.99,2 Z M16,16 L22,22",
            "flag" => "M5,21 V3 C9,1 15,7 20,3 V14 C15,17 9,12 5,14",
            "settings" => "M3,6 H7 M13,6 H21 M3,18 H11 M17,18 H21 M10,3 A3,3 0 1,1 9.99,3 Z M14,15 A3,3 0 1,1 13.99,15 Z",
            "keyboard" => "M4,5 H20 Q22,5 22,7 V17 Q22,19 20,19 H4 Q2,19 2,17 V7 Q2,5 4,5 Z M6,9 h.1 M10,9 h.1 M14,9 h.1 M18,9 h.1 M6,12 h.1 M10,12 h.1 M14,12 h.1 M18,12 h.1 M8,15 H16",
            "update" => "M20,10 A8.5,8.5 0 0,0 5,6 L3,9 M3,4 V9 H8 M4,14 A8.5,8.5 0 0,0 19,18 L21,15 M21,20 V15 H16",
            "right" => "M4,12 H20 M14,6 L20,12 L14,18",
            "archive" => "M3,4 H21 V8 H3 Z M5,8 V20 H19 V8 M10,12 H14",
            "mic" => "M9,5 A3,3 0 0,1 15,5 V12 A3,3 0 0,1 9,12 Z M5,11 A7,7 0 0,0 19,11 M12,18 V22 M9,22 H15",
            "stop" => "M6,5 H18 Q19,5 19,6 V18 Q19,19 18,19 H6 Q5,19 5,18 V6 Q5,5 6,5 Z",
            "check" => circle + "M7,12 L10,15 L17,8",
            "layers" => "M2,8 L12,3 L22,8 L12,13 Z M2,12 L12,17 22,12 M2,16 L12,21 22,16",
            "list" => "M4,6 H5 M4,12 H5 M4,18 H5 M9,6 H21 M9,12 H21 M9,18 H21",
            "back" => "M10,5 L3,12 L10,19 M4,12 H21",
            "grip" => "M4,9 h.2 M9,9 h.2 M14,9 h.2 M19,9 h.2 M4,15 h.2 M9,15 h.2 M14,15 h.2 M19,15 h.2",
            "resize" => "M5,19 L19,5 M12,19 L19,12",
            "more" => "M5,12 h.2 M12,12 h.2 M19,12 h.2",
            "bell" => "M4,17 Q6,14 6,10 C6,1 18,1 18,10 Q18,14 20,17 Z M10,20 Q12,22 14,20",
            "circle" => circle,
            _ => throw new ArgumentException(name)
        };
        var canvas = new Canvas { Width = 24, Height = 24 };
        canvas.Children.Add(new Path { Data = Geometry.Parse(path), Stroke = stroke ?? Muted,
            Fill = name == "pin.fill" ? stroke ?? Muted : null,
            StrokeThickness = name == "grip" || name == "more" ? 3 : 1.9, StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round });
        return new Viewbox { Child = canvas, Width = size, Height = size, VerticalAlignment = VerticalAlignment.Center };
    }

    public static Button Icon(string name, string hint, Action action, bool active = false) =>
        Hint(MakeButton(Mark(name, active ? Accent : Muted), hint, action, false, true, true), hint);
    public static string PinAction(bool on) => on ? T("取消这张便签的置顶", "Unpin this note") : T("单独置顶这一张", "Keep this note on top");

    public static Button PinIcon(bool on, Action action, bool inList = false) =>
        Icon(on ? "pin.fill" : "pin", PinAction(on), action, on && !inList);

    public static Viewbox Symbol(Scale level, double size = 14) =>
        Hint(Mark(new[] { "none", "calendar", "clock", "timer", "due" }[(int)level], Tone(level), size), ScaleText(level));

    public static void Arrive(FrameworkElement view, int direction = 1)
    {
        if (!SystemParameters.ClientAreaAnimation) return;
        var offset = new TranslateTransform();
        view.RenderTransform = offset;
        var duration = TimeSpan.FromMilliseconds(195);
        offset.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(9 * direction, 0, duration)
            { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } });
        view.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(.5, 1, duration));
    }
}

internal class SurfaceWindow : Window
{
    protected readonly Border Frame;
    protected SurfaceWindow(double paperWidth, string title)
    {
        Title = title;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        SizeToContent = SizeToContent.Height;
        Width = paperWidth + 24;
        ShowInTaskbar = false;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ShowActivated = false;
        UseLayoutRounding = true;
        FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
        Frame = new Border { BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(14),
            BorderBrush = UI.Edge, Background = UI.Paper, Margin = new Thickness(12),
            Effect = new DropShadowEffect { BlurRadius = 17, Opacity = .19, ShadowDepth = 3, Direction = 270 } };
        Content = Frame;
    }
    protected void SetBody(UIElement body)
    {
        Frame.Background = UI.Paper;
        Frame.BorderBrush = UI.Edge;
        Frame.Child = body;
        UpdateLayout();
    }
    public void Place(double x, double y)
    {
        var work = SystemParameters.WorkArea;
        Left = Math.Max(work.Left - 5, Math.Min(x, work.Right - Width + 5));
        Top = Math.Max(work.Top - 5, Math.Min(y, work.Bottom - Math.Max(125, ActualHeight) + 5));
    }
}
