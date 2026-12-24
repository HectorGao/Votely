using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using static Votely.UI;

namespace Votely;

internal sealed class Tray : IDisposable
{
    private readonly Session session;
    private readonly Forms.NotifyIcon icon;
    private readonly Forms.ContextMenuStrip menu = new();
    private readonly HwndSource source;
    private readonly Icon logo;
    private readonly DispatcherTimer hold = new() { Interval = TimeSpan.FromMilliseconds(60) };
    private const int NewNote = 2301, Speak = 2302;
    private const int KeyV = 0x56;
    private readonly bool keyboard, microphone;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr hwnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr hwnd, int id);
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    public Tray(Session session, bool register)
    {
        this.session = session;
        logo = System.Drawing.Icon.ExtractAssociatedIcon(Forms.Application.ExecutablePath);
        icon = new Forms.NotifyIcon { Text = "Votely", Icon = logo, ContextMenuStrip = menu };
        icon.MouseDown += (_, e) =>
        {
            if (e.Button == Forms.MouseButtons.Left)
                Click((Forms.Control.ModifierKeys & Forms.Keys.Alt) != 0);
        };
        icon.Visible = true;
        source = new HwndSource(new HwndSourceParameters("Votely.Tray") { ParentWindow = new IntPtr(-3), WindowStyle = 0 });
        source.AddHook(Shortcut);
        if (register)
        {
            const uint ctrlAltOnce = 0x4003;
            keyboard = RegisterHotKey(source.Handle, NewNote, ctrlAltOnce, 0x4E);
            microphone = RegisterHotKey(source.Handle, Speak, ctrlAltOnce, KeyV);
            if (!keyboard || !microphone)
                session.KeyWarning = T("部分快捷键被占用，可用托盘图标新建。", "Shortcut in use. Open Votely from the tray.");
        }
        hold.Tick += (_, _) =>
        {
            // Only track release of the single registered push-to-talk key.
            if ((GetAsyncKeyState(KeyV) & 0x8000) != 0) return;
            hold.Stop();
            session.Hub.EndVoice();
        };
        Refresh();
    }

    internal void Click(bool alt)
    {
        if (alt) session.ToggleDesktop();
        else if (session.Hub.IsVisible) session.Hub.HidePanel();
        else session.Hub.Open();
    }

    public void Refresh()
    {
        bool hidden = session.Data.Hidden;
        icon.Text = hidden ? T("Votely · Alt 点按显示，右键更多","Votely · Alt-click to show notes. Right-click for more.")
            : T("Votely · Alt 点按收起，右键更多","Votely · Alt-click to hide notes. Right-click for more.");
        menu.Items.Clear();
        void Add(string caption, Action action)
        {
            menu.Items.Add(caption, null, (_, _) => session.Hub.Dispatcher.BeginInvoke(action));
        }
        Add(T("新建便签","New note"), () => session.Hub.Compose());
        Add(T("全部便签","All notes"), () => session.Hub.Open());
        Add(T("已完成","Completed"), () => session.Hub.Open(true));
        if (System.Linq.Enumerable.Any(session.Data.Archived))
            Add(T("已收起","Archived"), session.Hub.ArchiveList);
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add(hidden ? T("显示便签","Show notes") : T("收起便签","Hide notes"), session.ToggleDesktop);
        Add(session.Data.OnTop && session.Data.PinExceptions > 0 ? T("恢复全部置顶", "Pin all notes again") :
            session.Data.OnTop ? T("关闭全部置顶", "Turn off always on top") : T("全部置顶", "Keep all on top"), session.ToggleTop);
        if (session.Data.Focus != null) Add(T("退出专注", "Exit focus"), () => session.Focus(null));
        Add(T("新手引导","Quick tour"), session.Hub.Welcome);
        Add(T("设置","Settings"), () => session.Hub.Settings());
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add(T("退出 Votely", "Quit Votely"), session.Quit);
    }

    private IntPtr Shortcut(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg != 0x0312) return IntPtr.Zero;
        if (wParam.ToInt32() == NewNote) session.Hub.Compose();
        else if (wParam.ToInt32() == Speak && !session.Hub.Recording)
        {
            if (session.Guide.IsVisible && session.Guide.Step < 2) session.Guide.ToggleRecording();
            else session.Hub.Compose(true);
            if (session.Hub.Recording) hold.Start();
        }
        handled = true;
        return IntPtr.Zero;
    }

    public void Dispose()
    {
        hold.Stop();
        if (keyboard) UnregisterHotKey(source.Handle, NewNote);
        if (microphone) UnregisterHotKey(source.Handle, Speak);
        source.Dispose();
        icon.Visible = false;
        icon.Dispose();
        logo?.Dispose();
        menu.Dispose();
    }
}
