using System;
using System.Diagnostics;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using static Votely.UI;

namespace Votely;

internal enum Preference { General, Reminders, Shortcuts, Updates }

internal sealed class SettingsWindow : PanelWindow
{
    private Preference page;
    private Board Data => App.Data;
    private bool waiting;
    internal AlertWindow Preview { get; private set; }
    internal Button TryCard, SwitchLanguage, ToggleCheck, ToggleInstall;
    internal Slider Zoom;

    internal SettingsWindow(Session app) : base(app, 758, "Votely")
    {
        app.Updates.Changed += () => { if (IsVisible && page == Preference.Updates) Draw(); };
    }

    internal void Open()
    {
        if (App.Guide.Capturing) return;
        if (App.Guide.IsVisible) App.Guide.Dismiss();
        Draw(!IsVisible);
        Activate();
    }

    internal void Select(Preference next)
    {
        page = next;
        Draw();
    }

    private void Draw(bool animate = false)
    {
        string[] names = { T("通用","General"), T("提醒与时间","Reminders"), T("快捷操作","Shortcuts"), T("软件更新","Updates") };
        string[] symbols = { "settings","bell","keyboard","update" };
        var nav = Stack(Draggable(Brand()), Gap(24));
        for (int i = 0; i < names.Length; i++)
        {
            var item = (Preference)i;
            bool selected = item == page;
            var content = H(Mark(symbols[i],selected ? Accent : Muted,17),Gap(1,13),Text(names[i],14,Ink,selected));
            content.Width = 128;
            var button = Tool(content,names[i],() => Select(item));
            button.Width = 158;
            button.Height = 38;
            if (selected)
            {
                button.Background = Paper;
                button.MouseLeave += (o,e) => button.Background = Paper;
            }
            nav.Children.Add(button);
            nav.Children.Add(Gap(6));
        }
        SwitchLanguage = Hint(Btn(Chinese ? "简体中文    /    EN" : "English    /    ZH", () =>
        {
            App.ChangeLanguage(!Chinese);
            Draw();
        },quiet:true),T("切换为英文","Switch to Simplified Chinese"));
        SwitchLanguage.Background = Paper;
        SwitchLanguage.MouseLeave += (_,_) => SwitchLanguage.Background = Paper;
        var bottom = Stack(Text(T("语言","Language"),12,Muted),Gap(6),SwitchLanguage,Gap(19),
            Text("Votely " + ReleaseInfo.Installed,12,Muted));
        var side = new DockPanel();
        DockPanel.SetDock(bottom,Dock.Bottom);
        side.Children.Add(bottom);
        side.Children.Add(nav);
        var rail = Pad(side,14,24,Surface,11);
        rail.Width = 190;
        var pane = page switch
        {
            Preference.General => General(),
            Preference.Shortcuts => Shortcuts(),
            Preference.Reminders => Reminders(),
            _ => Updates()
        };
        var title = Row(Draggable(Text(names[(int)page],22,Ink,true)),Icon("close",T("关闭设置","Close settings"),Dismiss));
        var scroll = new ScrollViewer { Content = pane, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Height = 423 };
        var body = Row(Pad(Stack(title,Gap(17),scroll),28,18),null,rail);
        body.Height = 532;
        Title = "Votely · " + T("设置","Settings");
        Present(body, animate);
    }

    private static TextBlock Heading(string title) => Text(title,14,Ink,true);
    private static TextBlock Help(string label) => Text(label,12.6,Muted);
    private static UIElement Caption(string name, string help) => Stack(Heading(name),Gap(4),Help(help));
    private static Button Switch(string name, bool on, Action action)
    {
        var thumb = new Ellipse { Fill = Paper, Width = 16, Height = 16,
            HorizontalAlignment = on ? HorizontalAlignment.Right : HorizontalAlignment.Left };
        var track = Pad(thumb,3,3,on ? Accent : Muted,12);
        track.Width = 42;
        var button = Tool(track,name + " · " + (on ? T("开","On") : T("关","Off")),action);
        button.Padding = new Thickness(5,4,5,4);
        button.Width = 56;
        return button;
    }
    private static void Launch(string uri)
    {
        try { Process.Start(new ProcessStartInfo(uri){ UseShellExecute = true }); }
        catch (Exception) { MessageBox.Show(T("未能打开此位置。","Could not open this location."),"Votely"); }
    }

    private UIElement General()
    {
        var themes = new UniformGrid { Columns = 3, Width = 268 };
        foreach (Appearance appearance in Enum.GetValues(typeof(Appearance)))
        {
            var title = appearance == Appearance.System ? T("跟随系统","System") :
                appearance == Appearance.Dark ? T("炭黑","Charcoal") : T("暖瓷白","Porcelain");
            themes.Children.Add(Btn(title,() => { App.Commit(b => b.Theme = appearance); Draw(); },Data.Theme == appearance));
        }
        var amount = Text(Data.Zoom.ToString("P0"),13,Ink,true);
        amount.Width = 59;
        amount.TextAlignment = TextAlignment.Center;
        var scaleName = T("便签大小","Note size");
        Zoom = Hint(new Slider { Minimum = .8, Maximum = 1.5, Value = Data.Zoom, Width = 170, TickFrequency = .05,
            IsSnapToTickEnabled = true, VerticalAlignment = VerticalAlignment.Center },scaleName);
        AutomationProperties.SetName(Zoom,scaleName);
        Zoom.ValueChanged += (_,e) =>
        {
            amount.Text = e.NewValue.ToString("P0");
            App.Zoom(e.NewValue,!Zoom.IsMouseCaptureWithin);
        };
        Zoom.LostMouseCapture += (_,_) => App.Zoom(Zoom.Value,true);
        var scale = Row(Heading(scaleName), H(Zoom,Gap(1,6),amount,Btn(T("重置","Reset"),() => Zoom.Value = 1.0)));
        var visible = T("显示桌面便签","Show notes on desktop");
        var top = T("在所有窗口上方显示","Always on top");
        bool examples = Data.Active.Any(n => n.Example);
        return Stack(Row(Heading(T("外观","Appearance")),themes),Gap(17),scale,Gap(9),
            Help(T("拖动任意便签右下角一起调节。双击恢复 100%。","Drag any lower-right corner to resize all notes. Double-click to reset.")),
            Gap(9),Rule(),Gap(8),
            Row(Caption(visible,T("收起后提醒和快捷键仍然有效。","Reminders and shortcuts still work when hidden.")),
                Switch(visible,!Data.Hidden,() => { App.ToggleDesktop(); Draw(); })),Gap(16),
            Row(Caption(top,T("开启后可逐张取消置顶。关闭后保留原有的单张置顶。","Unpin individual notes while this is on. Turning it off keeps earlier manual pins.")),
                Switch(top,Data.OnTop,() => { App.SetAllPinned(!Data.OnTop); Draw(); })),Gap(8),Rule(),Gap(8),
            Row(Caption(T("本地数据","Local data"),T("便签和草稿保存在本机，不保存录音。","Notes and drafts stay on this PC. Audio isn’t stored.")),
                Btn(T("打开文件夹","Open folder"),() => Launch(App.File.Folder))),Gap(19),
            Row(H(Btn(T("新手引导","Take the tour"),() => { Dismiss(); App.Hub.Welcome(); }),Gap(1,6),
                Btn(examples ? T("收起示例","Archive examples") : T("查看三张示例","Show examples"),() =>
                { if (examples) App.HideExamples(); else App.ShowExamples(); Draw(); })),Btn(T("退出","Quit"),App.Quit,quiet:true)));
    }

    private UIElement Reminders()
    {
        var inApp = T("到点显示提醒卡","Show reminder cards");
        var system = T("退出后使用系统通知","Notify after quitting");
        var symbols = new UniformGrid { Columns = 5 };
        double[] times = { 0, 172800, 21600, 1800, 0 };
        foreach (Scale level in Enum.GetValues(typeof(Scale)))
        {
            var bar = new TimeRail();
            bar.Update(times[(int)level],level);
            var tile = Pad(Stack(Symbol(level,21),Gap(8),bar),6,9,Surface,8);
            tile.Margin = new Thickness(3,0,3,0);
            symbols.Children.Add(Stack(Hint(tile, ScaleText(level)),Gap(6),Center(ScaleText(level),11.5,Tone(level),true)));
        }
        TryCard = Btn(waiting ? T("即将弹出…","Coming up…") : T("试一下提醒卡","Try a reminder"),ShowPreview);
        TryCard.IsEnabled = !waiting;
        return Stack(Row(Caption(inApp,T("收起便签后也能看到。关闭后使用系统通知。","Visible even with notes hidden. Turn off to use Windows notifications.")),
            Switch(inApp,!Data.SystemOnly,() =>
            {
                if (Data.SystemOnly || App.SystemAlerts.Enable())
                    App.Commit(b => { b.SystemOnly = !b.SystemOnly; if (b.SystemOnly) b.SystemReminders = true; });
                Draw();
            })),Gap(12),
            H(TryCard,Gap(1,9),Help(T("3 秒后预览，不创建便签。","Preview in 3 seconds. No note is created."))),
            Gap(5),Rule(),Gap(3),Row(Caption(system,T("启用时添加开始菜单快捷方式，最多预约 64 次。","Adds a Start menu shortcut. Schedules up to 64 alerts on exit.")),
            Switch(system,Data.SystemReminders,() =>
            {
                if (Data.SystemReminders || App.SystemAlerts.Enable())
                    App.Commit(b => { b.SystemReminders = !b.SystemReminders; if (!b.SystemReminders) b.SystemOnly = false; });
                Draw();
            })),Gap(9),
            Row(Help(App.SystemAlerts.Status),Btn(T("通知设置","Notification settings"),() => Launch("ms-settings:notifications"))),
            Gap(4),Rule(),Gap(4),Heading(T("时间刻度","Time scale")),Gap(10),symbols,Gap(12),
            Help(T("线越短，剩余时间越少。两道刻度代表 1 小时和 1 天。只设截止时间不会弹出提醒。",
                "The line shortens with time. The ticks mark one hour and one day. A deadline alone stays silent.")),Gap(7),
            Help(T("输入日期和任务，默认当天 09:00 提醒。写明时刻则提前 15 分钟。","For a dated task in Mandarin, get a 9 AM alert or a 15-minute lead for a specific time.")));
    }

    private async void ShowPreview()
    {
        if (waiting) return;
        waiting = true;
        Draw();
        await Task.Delay(3000);
        waiting = false;
        if (App.Closing) return;
        if (IsVisible) Draw();
        if (App.Alert != null) return;
        Preview?.Retire();
        var sample = new Note { Text = T("提醒预览 · 喝杯水","Preview · Drink water"), Reminder = DateTime.Now };
        var card = new AlertWindow(App,sample,1,true);
        Preview = card;
        card.Closed += (_,_) => { if (Preview == card) Preview = null; };
        card.Show();
        var area = SystemParameters.WorkArea;
        card.Place(area.Right - card.Width - 7, area.Bottom - card.ActualHeight - 8);
        Arrive(card);
    }

    private UIElement Shortcuts()
    {
        static UIElement Shortcut(string title,string key) => Row(Text(title,13),Pad(Text(key,12.6,Ink,true),10,5,Surface,6));
        return Stack(Heading(T("随时记录","Capture anywhere")),Gap(12),
            Shortcut(T("新建便签","New note"),"Ctrl + Alt + N"),Gap(7),
            Shortcut(T("按住口述，松开保存","Hold to dictate, release to save"),"Ctrl + Alt + V"),Gap(7),
            Shortcut(T("保存正在编辑的便签","Save edits"),"Ctrl + Enter"),Gap(7),
            Shortcut(T("收起或还原所有便签","Hide or show notes"),T("Alt + 单击托盘图标","Alt + click tray icon")),
            App.KeyWarning == null ? null : Text(App.KeyWarning,12,Accent),Gap(4),Rule(),Gap(4),
            Heading(T("桌面便签","On the desktop")),Gap(9),
            Help(T("双击正文修改。点时钟后选中年月日、时分，滚轮上下调整。滚动叠放的便签可翻页。",
                "Double-click to edit. Select a clock field and scroll to adjust it. Scroll a stack to turn pages.")),Gap(8),
            Help(T("抓住点阵快速摇动可摇散。按住片刻，拖到其他便签上稍停，就能按顺序叠起来。",
                "Shake the grip to spread notes. Hold the grip, then pause over each note to collect it in order.")),
            Gap(6),Rule(),Gap(4),Row(Caption(T("普通话口述","Mandarin dictation"),T("内置离线识别，无需中文语言包。","On-device recognition. No language pack required.")),
                Btn(T("麦克风权限","Microphone privacy"),() => Launch("ms-settings:privacy-microphone"))));
    }

    private UIElement Updates()
    {
        var updates = App.Updates;
        string check = T("自动检查更新","Check for updates automatically");
        string install = T("自动下载安装","Download and install automatically");
        ToggleCheck = Switch(check,!Data.SkipUpdateChecks,() =>
        {
            App.Commit(b => b.SkipUpdateChecks = !b.SkipUpdateChecks,false);
            updates.ResetPreferences();
            Draw();
        });
        ToggleInstall = Switch(install,!Data.ManualInstall && !Data.SkipUpdateChecks,() =>
        {
            App.Commit(b => b.ManualInstall = !b.ManualInstall,false);
            updates.ResetPreferences();
            Draw();
        });
        ToggleInstall.IsEnabled = !Data.SkipUpdateChecks;
        bool ready = updates.State == UpdateState.Ready;
        string label = ready ? T("安装并重新打开","Install and restart") :
            updates.State == UpdateState.Available ? T("下载更新","Download update") : T("检查更新","Check for updates");
        var action = Btn(label,() => { if (ready) _ = updates.Install(true); else _ = updates.Check(true); },true);
        action.IsEnabled = !updates.Busy && (!ready || App.RestartSafe);
        action.VerticalAlignment = VerticalAlignment.Center;
        return Stack(Pad(Row(Stack(Brand(31),Gap(8),Help(ReleaseInfo.Installed + "   ·   Windows x64")),action),16,14,Surface,12),
            Gap(12), Help(updates.Status), Gap(9),Rule(),Gap(9),
            Row(Caption(check,T("启动时及每小时检查 GitHub 正式版。","Checks stable GitHub releases on startup and hourly.")),ToggleCheck),
            Gap(20),Row(Caption(install,T("验证签名后，在空闲时重新打开。编辑或即将提醒时会等待。",
                "Verifies signed downloads and restarts when idle. Editing and upcoming alerts take priority.")),ToggleInstall),
            Gap(11),Rule(),Gap(6),Help(T("便签、草稿和语音不会发送给 GitHub。安装更新不会更改本地资料。",
                "Your notes, drafts and speech are never sent to GitHub. Updating keeps your local data.")),Gap(14),
            Row(Help(T("Votely 发布记录","Votely release history")),Btn(T("在 GitHub 查看","View on GitHub"),() => Launch(ReleaseInfo.Origin))));
    }
}
