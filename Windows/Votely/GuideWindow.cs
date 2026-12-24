using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using static Votely.UI;

namespace Votely;

internal sealed class GuideWindow : PanelWindow
{
    private int step, front;
    private long flipped;
    private readonly Note[][] receipts = new Note[2][];
    private bool typing;
    private TextBlock caption, notice;
    private string pending = "";
    private TextBox input;
    private Dictation Voice => App.Hub.voice;
    internal Button Next, Previous, MicrophoneButton, Example, Undo, Toggle;
    internal int Step => step;
    internal bool Capturing => IsVisible && step < 2 && Voice.Busy;
    private static Brush Orange => Brush("#ED531A");

    internal GuideWindow(Session app) : base(app, 758, "Votely") { }

    internal void Open()
    {
        if (IsVisible) { Activate(); return; }
        step = front = 0;
        typing = false;
        pending = "";
        receipts[0] = receipts[1] = null;
        Draw(true);
    }

    internal override void Dismiss()
    {
        if (Capturing) Voice.Cancel();
        App.Commit(b => b.TourDone = true, false);
        Hide();
    }

    private void Move(int delta)
    {
        if (Capturing) return;
        if (step + delta > 3)
        {
            if (App.Data.Hidden) App.ToggleDesktop();
            Dismiss();
            return;
        }
        step = Math.Max(0,step + delta);
        typing = false;
        pending = "";
        Draw(true);
    }

    private void Draw(bool animate = false)
    {
        var intro = Stack();
        intro.Width = 278;
        var progress = H();
        for (int i = 0; i < 4; i++)
        {
            progress.Children.Add(new Border { Height = 4, Width = 21, CornerRadius = new CornerRadius(2),
                Background = i == step ? Orange : i < step ? Muted : Edge });
            progress.Children.Add(Gap(1,5));
        }
        progress.Children.Add(Text("  " + (step + 1) + " / 4", 12,Muted,true));
        intro.Children.Add(progress);
        var titles = new[] {
            T("说一句，\n到点提醒你。", "Say it once.\nGet a reminder."),
            T("一口气，\n记下三件事。", "One sentence.\nThree tasks."),
            T("看一眼，\n知道先做什么。", "See what’s\ncoming up."),
            T("随时收起，\n随时找回来。", "Clear your desk.\nBring it back.")
        };
        var details = new[] {
            T("点麦克风，说出时间和要做的事。\n说完再点一下，便签就保存好了。", "Click the mic and say a task and time in Mandarin. Click again to save."),
            T("用「然后」或「最后」分开几件事。\n说完自动分成一叠，各自算时间。", "Separate tasks with “then” or “finally” in Mandarin. Each gets its own time."),
            T("时间条越短，事情越近。点露出的纸边或滚动翻页，看看哪件最急。", "A shorter bar means less time left. Scroll or click an edge to flip through the stack."),
            T("点托盘声纹图标查看全部便签。按住 Alt 再点，就能收起或还原整个桌面。", "Click the tray icon to see your notes. Alt-click to hide or restore them all.")
        };
        var hints = new[] {
            T("按住 Ctrl + Alt + V 口述，松开保存", "Hold Ctrl + Alt + V and release to save"),
            T("按 Ctrl + Alt + N 也能打字记事", "Press Ctrl + Alt + N to type"),
            T("按住点阵摇散，长按后拖动叠回", "Shake the grip to spread. Hold to collect."),
            T("收起便签后，到点照常提醒", "Reminders still appear when hidden")
        };
        intro.Children.Add(Gap(23));
        var heading = Text(titles[step], 30,Ink,true);
        heading.LineHeight = 41;
        intro.Children.Add(heading);
        intro.Children.Add(Gap(18));
        var detail = Text(details[step], 14.5,Muted);
        detail.LineHeight = 23;
        intro.Children.Add(detail);
        intro.Children.Add(Gap(33));
        intro.Children.Add(Row(Text(hints[step],12,Muted,true),null,
            H(Mark(step == 2 ? "grip" : step == 3 ? "bell" : "keyboard",Muted), Gap(1,7))));
        intro.VerticalAlignment = VerticalAlignment.Center;
        var language = Btn(Chinese ? "简体中文   ▾" : "English   ▾", () =>
        {
            if (Capturing) return;
            if (typing && input != null) pending = input.Text;
            App.ChangeLanguage(!Chinese);
            Draw();
        });
        Hint(language, T("切换为英文","Switch to Simplified Chinese"));
        var head = Row(Draggable(Brand()), H(language, Gap(1,8), Icon("close", T("关闭引导","Close tour"),Dismiss)));
        var panel = Pad(step < 2 ? Capture() : step == 2 ? StackLesson() : TrayLesson(), 21, 14, Surface, 19);
        panel.Height = 334;
        panel.Width = 378;
        panel.BorderBrush = Edge;
        panel.BorderThickness = new Thickness(1);
        var back = Previous = Btn(T("上一步","Back"), () => Move(-1), quiet:true);
        back.Visibility = step == 0 ? Visibility.Collapsed : Visibility.Visible;
        string action = step < 3 ? T("下一步","Next") : App.Data.Hidden ? T("显示桌面便签","Show notes") : T("开始使用","Get started");
        Next = Tool(H(Text(action,13,Paper,true),Gap(1,12),Mark(step == 3 ? "check":"right",Paper,15)), action,
            () => Move(1),true,false);
        var bottom = Row(H(Btn(T("跳过引导","Skip tour"),Dismiss,quiet:true)), H(back, Gap(1,14), Next));
        var body = Pad(Stack(head,Gap(12),Row(intro,panel),Gap(10),Rule(),Gap(4),bottom), 34, 15);
        body.Height = 488;
        Present(body, animate);
    }

    private string Prompt => step == 0 ? T("一分钟后提醒我喝水","Remind me to drink water in a minute") :
        T("十分钟后提醒我取快递，然后买牛奶，最后写周报。","Pick up a parcel in ten minutes, then buy milk and write a report.");

    private UIElement Capture()
    {
        var current = receipts[step];
        var remaining = current?.Select(n => App.Data.Find(n.Id)).Where(n => n != null).ToArray();
        notice = Center("", 12, Accent);
        if (remaining?.Length > 0)
        {
            var rows = Stack();
            foreach (var n in remaining)
            {
                var level = Countdown.Level(n.Edge,DateTime.Now);
                var heading = Row(Text(n.Title,15,Ink,true,true),Symbol(level,15));
                rows.Children.Add(Pad(Stack(heading,n.Edge.HasValue ? Gap(3) : null,
                    n.Edge.HasValue ? Text(Times(n),12,Tone(level)) : null),12,9,Paper,9));
                rows.Children.Add(Gap(5));
            }
            Undo = Btn(T("撤销这次生成","Undo these notes"), () =>
            {
                int kept = 0;
                if (!App.Commit(b => kept = remaining.Length - b.UndoCapture(current))) return;
                receipts[step] = null;
                Draw(true);
                if (kept != 0) notice.Text = T("已保留改动过的便签。","Edited notes were kept.");
            },quiet:true);
            var foot = H(Undo);
            foot.HorizontalAlignment = HorizontalAlignment.Center;
            var receipt = Stack(Center(T($"已钉到桌面 · {remaining.Length} 张", $"{remaining.Length} pinned to desktop"),16,Ink,true),
                Gap(12), new ScrollViewer { Content = rows, MaxHeight = 186, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled },
                Gap(7), Center(T("可保留这些便签，或在这一步撤销。","Keep the notes or undo this step."),12,Muted), Gap(4),foot);
            receipt.VerticalAlignment = VerticalAlignment.Center;
            return receipt;
        }
        if (typing)
        {
            input = Field(pending,T("输入一句话","Type a note"),3);
            input.Background = Paper;
            var save = Btn(T("生成便签","Create notes"), () => Submit(input.Text, true),true);
            input.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == System.Windows.Input.Key.Return &&
                    System.Windows.Input.Keyboard.Modifiers.HasFlag(System.Windows.Input.ModifierKeys.Control))
                { e.Handled = true; Submit(input.Text,true); }
            };
            var typed = Stack(Center(T("先核对内容和时间","Check your note"),16,Ink,true),Gap(13), input, Gap(7),
                notice,Gap(10),Row(Btn(T("再说一次","Try again"), () => { typing = false; Draw(); },quiet:true),save));
            typed.VerticalAlignment = VerticalAlignment.Center;
            input.Dispatcher.BeginInvoke(new Action(() => { input.Focus(); input.CaretIndex = input.Text.Length; }));
            return typed;
        }

        var mic = Pad(Mark("mic",Brush("#FFFFFF"),29),16,16,Orange,34);
        MicrophoneButton = Tool(mic,T("开始或停止普通话口述","Start or stop Mandarin dictation"),ToggleRecording);
        MicrophoneButton.HorizontalAlignment = HorizontalAlignment.Center;
        caption = Center(T("点按开始口述","Click to dictate in Mandarin"),13,Ink,true);
        Example = Btn(T("用示例生成","Use example"), CreateExample,quiet:true);
        var type = Btn(T("自己输入","Type instead"), () => { if (Capturing) return; typing = true; pending = ""; Draw(); },quiet:true);
        var actions = H(Example,Text("  |  ",12,Muted),type);
        actions.HorizontalAlignment = HorizontalAlignment.Center;
        var phrase = Center(Prompt,Chinese ? 18 : 17,Ink,true);
        phrase.LineHeight = 24;
        caption.MaxHeight = 44;
        var body = Stack(Center(T("试着说","Example task"),12,Muted),Gap(6),phrase,Gap(18),MicrophoneButton,Gap(2),caption,
            Gap(8),notice,Gap(8),actions,Gap(3),Center(T("会创建真实便签和提醒，可在这一步撤销。",
                "Creates real notes and alerts. Undo on this step."),11.8,Muted));
        body.VerticalAlignment = VerticalAlignment.Center;
        return body;
    }

    private void CreateExample()
    {
        if (Capturing) return;
        if (Chinese) Submit(Prompt,false);
        else
        {
            string[] titles = step == 0 ? new[] { "Drink water" } : new[] { "Pick up a parcel", "Buy milk", "Write a report" };
            Save(titles.Select((t,i) => new Note { Text = t, Marked = titles.Length > 1,
                Reminder = i == 0 ? DateTime.Now.AddMinutes(step == 0 ? 1 : 10) : null }).ToList());
        }
    }

    internal void ToggleRecording()
    {
        if (Capturing) { Voice.Finish(); return; }
        if (step >= 2 || typing || receipts[step] != null || Voice.Busy) return;
        caption.Text = T("正在打开麦克风…","Opening microphone…");
        notice.Text = "";
        MicrophoneButton.Content = Pad(Mark("stop",Brush("#FFFFFF"),28),16,16,Orange,36);
        Next.IsEnabled = Previous.IsEnabled = Example.IsEnabled = false;
        Voice.Start((text,final) =>
        {
            caption.Text = text;
            if (final) pending = text;
        }, error =>
        {
            if (error != null)
            {
                Draw();
                notice.Text = error;
                return;
            }
            Submit(pending,false);
        }, () => caption.Text = T("正在听，点一下结束","Listening. Click to finish."));
    }

    private void Submit(string text, bool manual)
    {
        var items = Mandarin.Split(text,DateTime.Now);
        if (items.Count == 0 || items.Any(n => n.NeedsTime || n.TimeOnly) || (!manual && Mandarin.NeedsReview(items)))
        {
            typing = true;
            pending = text;
            Draw(true);
            notice.Text = T("请补充具体时间和要做的事。","Specify the time and task, then confirm.");
            return;
        }
        if (items[0].Text != text) items[0].Original = text.Trim();
        Save(items);
    }

    private void Save(List<Note> items)
    {
        if (!App.Add(items)) return;
        receipts[step] = items.Select(n => App.Data.Find(n.Id).Copy()).ToArray();
        typing = false;
        pending = "";
        Draw(true);
    }

    private UIElement StackLesson()
    {
        var names = new[] { T("整理旅行照片","Sort trip photos"),T("核对行程单","Check the itinerary"),T("出门取快递","Pick up a parcel") };
        var seconds = new[] { 604800,86400,600 };
        var stack = Stack(Center(T("点纸边翻页","Click an edge to flip"),13,Muted),Gap(17));
        for (int i = 0; i < 3; i++)
        {
            int index = (i + front) % 3;
            int target = i == 0 ? (front + 1) % 3 : index;
            var tone = (Scale)(index + 1);
            var rail = new TimeRail();
            rail.Update(seconds[index],tone);
            var title = Text(names[index],i == 0 ? 16 : 13,Ink,true);
            var card = Pad(Stack(rail,Gap(7),Row(title,H(Symbol(tone),Gap(1,4),Text(Countdown.Short(seconds[index],Chinese),
                13,Tone(tone),true))),i == 0 ? Gap(12) : null),14,9,Paper,12);
            card.Margin = new Thickness(5 * i,0,5 * i,2);
            card.Cursor = System.Windows.Input.Cursors.Hand;
            card.MouseLeftButtonUp += (_,e) => { e.Handled = true; front = target; Draw(true); };
            stack.Children.Add(Hint(card,T("翻到","Show ") + names[target]));
        }
        stack.Children.Add(Gap(16));
        stack.Children.Add(Center(T("双击正文改字，点时钟改时间。","Double-click to edit. Click the clock to set a time."),12,Muted));
        stack.VerticalAlignment = VerticalAlignment.Center;
        stack.PreviewMouseWheel += (_,e) =>
        {
            e.Handled = true;
            if (Environment.TickCount - flipped < 250 && flipped != 0) return;
            flipped = Environment.TickCount;
            front = (front + (e.Delta < 0 ? 1 : 2)) % 3;
            Draw(true);
        };
        return stack;
    }

    private UIElement TrayLesson()
    {
        Toggle = Btn(App.Data.Hidden ? T("显示桌面便签","Show desktop notes") : T("收起桌面便签","Hide desktop notes"),
            () => { App.ToggleDesktop(); Draw(); },true);
        Toggle.HorizontalAlignment = HorizontalAlignment.Center;
        var icon = H(Brand(32));
        icon.HorizontalAlignment = HorizontalAlignment.Center;
        var sample = Stack(icon,Gap(23),Center(T("Alt + 点按托盘图标","Alt-click the tray icon"),17,Ink,true),Gap(11),
            Center(T("右键可打开设置、查看已完成，\n也能切换全部置顶。","Right-click for Settings, completed notes and always on top."),14,Muted),Gap(25),Toggle);
        sample.VerticalAlignment = VerticalAlignment.Center;
        return sample;
    }
}
