using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using static Votely.UI;

namespace Votely;

internal abstract class PanelWindow : SurfaceWindow
{
    protected readonly Session App;
    private readonly double paperWidth;

    protected PanelWindow(Session app, double width, string title) : base(width, title)
    {
        paperWidth = width;
        App = app;
        Topmost = true;
        ShowActivated = true;
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) { e.Handled = true; Dismiss(); }
        };
        Closing += (_, e) =>
        {
            if (app.Closing || Dispatcher.HasShutdownStarted) return;
            e.Cancel = true; Dismiss();
        };
    }

    internal virtual void Dismiss() => Hide();

    protected static UIElement Brand(double size = 22)
    {
        using var icon = System.Drawing.Icon.ExtractAssociatedIcon(System.Windows.Forms.Application.ExecutablePath);
        var image = Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty,
            System.Windows.Media.Imaging.BitmapSizeOptions.FromWidthAndHeight((int)(2 * size), (int)(2 * size)));
        return Hint(H(new Image { Source = image, Width = size, Height = size }, Gap(1,7), Text("Votely",15,Ink,true)),
            T("Votely 桌面语音便签","Votely voice notes"));
    }

    protected static Border Draggable(UIElement label)
    {
        var grip = Pad(label, 0, 5, Brushes.Transparent);
        grip.Cursor = Cursors.SizeAll;
        grip.MouseLeftButtonDown += (_, e) =>
        {
            if (e.LeftButton == MouseButtonState.Pressed) GetWindow(grip)?.DragMove();
        };
        return grip;
    }

    protected void Present(FrameworkElement body, bool animate)
    {
        bool newWindow = !IsVisible;
        var area = SystemParameters.WorkArea;
        var scale = Math.Min(1, Math.Min((area.Width - 30) / paperWidth, (area.Height - 26) / Math.Max(1,body.Height)));
        if (double.IsNaN(scale)) scale = 1;
        Width = paperWidth * scale + 24;
        body.LayoutTransform = new ScaleTransform(scale,scale);
        SetBody(body);
        if (newWindow) Show();
        UpdateLayout();
        if (newWindow)
        {
            Place(area.Left + (area.Width - Width) / 2, area.Top + (area.Height - ActualHeight) / 2);
            Activate();
        }
        if (animate) Arrive(body);
    }
}
