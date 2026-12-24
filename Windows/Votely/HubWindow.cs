using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using static Votely.UI;

namespace Votely;

internal sealed class HubWindow : SurfaceWindow, IDisposable
{
    private enum Page { All, History, Archive, Compose, Settings, Tour }
    private Page page;
    private readonly Session session;
    internal readonly Dictation voice;
    private readonly DispatcherTimer draftDelay = new() { Interval = TimeSpan.FromMilliseconds(650) };
    private readonly DispatcherTimer undoDelay = new() { Interval = TimeSpan.FromSeconds(5) };
    private Note undo;
    private TextBlock status;
    private StackPanel preview;
    private Button micButton, timeButton;
    private Border timing;
    private bool literal;
    private CheckBox task;
    private string originalWords;
    internal SplitPreview SplitView { get; private set; }
    private bool clockOpen;
    internal TextBox Input { get; private set; }
    internal WhenEditor Clock { get; private set; }
    internal Button SaveButton { get; private set; }
    internal MenuItem DeleteItem { get; private set; }
    internal Button UndoButton { get; private set; }
    public bool Recording => voice.Busy;
    internal string CaptureStatus => status?.Text;
    private Board Data => session.Data;

    public HubWindow(Session app) : base(402, "Votely")
    {
        session = app;
        voice = new Dictation(Dispatcher, !app.Testing, app.File.Folder);
        Topmost = true;
        Closing += (_, e) =>
        {
            if (session.Closing || Application.Current.Dispatcher.HasShutdownStarted) return;
            e.Cancel = true;
            HidePanel();
        };
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) { e.Handled = true; HidePanel(); }
            else if (e.Key == Key.Return && Keyboard.Modifiers.HasFlag(ModifierKeys.Control) && page == Page.Compose)
            { e.Handled = true; Save(); }
        };
        draftDelay.Tick += (_, _) => PersistDraft();
        undoDelay.Tick += (_, _) => { undoDelay.Stop(); undo = null; RefreshList(); };
    }

    private void Display(FrameworkElement body, bool animate = true)
    {
        var area = SystemParameters.WorkArea;
        var scroller = new ScrollViewer { Content = Pad(body, 17, 15), MaxHeight = Math.Max(200, area.Height - 46),
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Focusable = false };
        bool wasVisible = IsVisible;
        SetBody(scroller);
        if (!wasVisible) Show();
        UpdateLayout();
        if (!wasVisible) Place(area.Right - Width - 5, area.Bottom - ActualHeight - 6);
        else Place(Left, Top);
        if (animate) { Activate(); Arrive(body); }
    }

    private DockPanel Header(string title, params UIElement[] actions)
    {
        var label = Pad(Text(title, 16, Ink, true, true), 0, 5, Brushes.Transparent);
        label.Cursor = Cursors.SizeAll;
        label.MouseLeftButtonDown += (_, e) => { if (e.LeftButton == MouseButtonState.Pressed) DragMove(); };
        var tools = H(actions);
        tools.Children.Add(Icon("close", T("收起面板，保留草稿","Close and keep draft"), HidePanel));
        return Row(label, tools);
    }

    internal bool PersistDraft()
    {
        draftDelay.Stop();
        if (page != Page.Compose || Input == null) return true;
        string value = Input.Text;
        var savedTime = !string.IsNullOrWhiteSpace(value) ? Clock?.Snapshot() : null;
        if (Clock != null && savedTime == null && !string.IsNullOrWhiteSpace(value))
        {
            status.Text = T("请核对日期和时间后再收起。","Check the date and time before closing.");
            Refit();
            return false;
        }
        var parts = SplitView?.Read(false, out _);
        if (SplitView?.Edited == true && parts == null)
        {
            status.Text = T("请补全各张便签的内容和时间，再收起。","Check the text and time on each note before closing.");
            return false;
        }
        bool marked = task?.IsChecked == true;
        if (Data.Draft == value && Data.KeepOriginal == literal && Data.DraftClock == null && savedTime == null &&
            Data.DraftParts == null && parts == null && marked == Data.DraftMarked && originalWords == Data.DraftSource) return true;
        return session.Commit(b =>
        {
            b.Draft = value;
            b.DraftClock = savedTime;
            b.KeepOriginal = literal;
            b.DraftParts = SplitView?.Edited == true ? parts : null;
            b.DraftSource = originalWords;
            b.DraftMarked = marked;
        }, false);
    }

    private bool Leave()
    {
        voice.Cancel();
        return PersistDraft();
    }

    public void HidePanel()
    {
        if (!Leave()) return;
        if (page == Page.Compose) { page = Page.All; Input = null; Clock = null; }
        Hide();
    }

    public void Open(bool completed = false)
    {
        if (!Leave()) return;
        page = completed ? Page.History : Page.All;
        filter = ""; searching = false;
        DrawList(true);
    }

    public void RefreshList()
    {
        if (IsVisible && (page == Page.All || page == Page.History || page == Page.Archive)) DrawList(false);
    }

    internal TextBox Query { get; private set; }
    private string filter = "";
    private bool searching;
    internal void ArchiveList()
    {
        if (!Leave()) return;
        page = Page.Archive;
        filter = ""; searching = false;
        DrawList(true);
    }

    private void DrawList(bool animate)
    {
        bool history = page == Page.History, archived = page == Page.Archive;
        bool closed = history || archived;
        var source = history ? Data.History : archived ? Data.Archived : Data.Active;
        var list = source.ToArray();
        var title = (history ? T("已完成","Completed") : archived ? T("已收起","Archived") :
            T("全部便签","All notes")) + "  " + list.Length;
        void Search()
        {
            searching = !searching;
            if (!searching) filter = "";
            DrawList(false);
            if (searching) Query.Focus();
        }
        var header = Header(title, Icon("search", T("搜索便签","Search notes"), Search, searching),
            Icon("mic", T("普通话口述  Ctrl + Alt + V","Dictate in Mandarin  Ctrl + Alt + V"), () => Compose(true)),
            Icon("plus", T("新建便签  Ctrl + Alt + N", "New note  Ctrl + Alt + N"), () => Compose()),
            Icon("settings", T("设置","Settings"), Settings));
        var container = Stack(header, Gap());
        if (!closed)
        {
            var hide = Tool(H(Mark("eye", Ink), Gap(1,6), Text(Data.Hidden ? T("显示便签","Show notes") : T("收起便签","Hide notes"),13,Ink,true)),
                T("按住 Alt 点托盘图标也可切换","Or Alt-click the tray icon"), session.ToggleDesktop);
            var pin = Tool(H(Mark("pin", Data.OnTop ? Accent : Muted), Gap(1,6), Text(T("全部置顶","Keep on top"),13,Ink,true),
                Gap(1,7), Text(Data.OnTop ? T("开","On") : T("关","Off"),13,Data.OnTop ? Accent : Muted,true)),
                T("关闭后保留单独置顶的便签","Individually pinned notes stay on top"), session.ToggleTop);
            var bar = new System.Windows.Controls.Primitives.UniformGrid { Columns = 2 };
            bar.Children.Add(hide); bar.Children.Add(pin);
            container.Children.Add(Pad(bar,3,2,Surface));
            if (Data.Focus != null) container.Children.Add(Btn(T("退出专注","Exit focus"), () => session.Focus(null), quiet: true));
            if (!string.IsNullOrEmpty(Data.Draft)) container.Children.Add(Btn(T("继续草稿","Continue draft"), () => Compose(), quiet: true));
            container.Children.Add(Gap(6));
        }
        if (session.KeyWarning != null) container.Children.Add(Text(session.KeyWarning, 12, Accent));
        if (history && undo != null)
        {
            UndoButton = Btn(T("撤销","Undo"), Undo);
            container.Children.Add(Pad(Row(Text(T("已删除完成记录","Completed note deleted"), 13, Ink, true), UndoButton), 11, 6, Surface));
        }
        var rows = Stack();
        void Fill()
        {
            rows.Children.Clear();
            var found = list.Where(n => n.Text.IndexOf(filter.Trim(), StringComparison.CurrentCultureIgnoreCase) >= 0).ToArray();
            if (found.Length == 0)
            {
                rows.Children.Add(Pad(Text(filter.Length > 0 ? T("没有匹配的便签","No matching notes") :
                    history ? T("还没有完成记录","No completed notes yet") :
                    archived ? T("还没有收起的便签","No archived notes yet") :
                    T("点 + 添加第一张便签","Click + to add your first note"), 14, Muted), 9, 19));
                return;
            }
            void Group(string name, IEnumerable<Note> items)
            {
                rows.Children.Add(Pad(Text(name,12,Muted,true),7,6));
                foreach (var note in items) rows.Children.Add(ListRow(note, closed));
            }
            if (closed)
            {
                foreach (var group in found.GroupBy(n => n.Completed.Value.Date))
                    Group(DateLabel(group.Key, true) + "   " + group.Count(), group);
                return;
            }
            var now = DateTime.Now;
            string[] sections = Chinese ? new[] { "现在","今天","稍后","待办","随手记" } :
                new[] { "Now","Today","Later","Tasks","Notes" };
            foreach (var group in found.Reverse().GroupBy(n => n.SectionAt(now)).OrderBy(g => g.Key))
                Group(sections[(int)group.Key], group.OrderBy(n => n.Edge ?? DateTime.MaxValue));
        }
        if (searching)
        {
            Query = Field(filter,T("搜索正文","Search note text"));
            Query.TextChanged += (_, _) => { filter = Query.Text; Fill(); Refit(); };
            container.Children.Add(Pad(Row(Query,null,Mark("search",Muted,14)),9,2,Surface));
        }
        Fill();
        container.Children.Add(new ScrollViewer { Content = rows, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, MaxHeight = 390 });
        container.Children.Add(Rule());
        var footer = H();
        if (closed) footer.Children.Add(Btn(T("全部便签","All notes"), () => Open(), quiet: true));
        if (!history) footer.Children.Add(Btn(T("已完成  ","Completed  ") + Data.History.Count(), () => Open(true), quiet: true));
        if (!archived && Data.Archived.Any()) footer.Children.Add(Btn(T("已收起  ","Archived  ") + Data.Archived.Count(), ArchiveList, quiet: true));
        container.Children.Add(Row(footer, closed || Data.Archived.Any() ? null : Text("Ctrl + Alt + N / V", 11.5, Muted)));
        Display(container, animate);
    }

    private Border ListRow(Note n, bool history)
    {
        var title = Text(n.Title, 14, history ? Muted : Ink, true, true);
        if (history && !n.Shelved) title.TextDecorations = TextDecorations.Strikethrough;
        DateTime? date = history ? n.Completed : n.Edge;
        var detail = date.HasValue ? Text((history ? (n.Shelved ? T("收起  ","Archived  ") : T("完成  ","Done  ")) : n.AlarmEdge ? T("提醒  ","Remind  ") : T("截止  ","Due  ")) +
            DateLabel(!history && !n.AlarmEdge && n.AllDay ? n.DisplayDeadline.Value : date.Value, !history && !n.AlarmEdge && n.AllDay), 12, history ? Muted : Tone(Countdown.Level(date, DateTime.Now))) : null;
        var text = Pad(Stack(title, detail), 6, 5, Brushes.Transparent);
        text.Cursor = Cursors.Hand;
        text.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            if (history)
            {
                bool expanded = title.TextWrapping == TextWrapping.Wrap;
                title.Text = expanded ? n.Title : n.Text;
                title.TextWrapping = expanded ? TextWrapping.NoWrap : TextWrapping.Wrap;
                title.TextDecorations = expanded && !n.Shelved ? TextDecorations.Strikethrough : null;
            }
            else { HidePanel(); session.Reveal(n.Id); }
        };
        Action restore = () => session.Commit(b => b.Restore(n.Id, DateTime.Now));
        var action = history ? Btn(T("恢复", "Restore"), restore) :
            Icon("edit", T("在便签上编辑", "Edit on the desktop"), () =>
            {
                HidePanel();
                session.Reveal(n.Id);
                session.Sheets[n.Group].Edit(n.Id, false);
            });
        var leading = history ? (UIElement)Hint(Pad(Mark(n.Shelved ? "archive" : "check", Tone(Scale.Days)), 7),
                n.Shelved ? T("右键可复制或恢复","Right-click to copy or restore") : T("右键可复制、恢复或删除","Right-click to copy, restore or delete")) :
            Icon("circle", T("完成这张便签", "Mark this note done"), () => session.Complete(n.Id));
        var row = Pad(Row(text, action, leading), 2, 4, Brushes.Transparent);
        row.MinHeight = 50;
        row.MouseEnter += (_, _) => row.Background = Surface;
        row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
        var menu = new ContextMenu();
        MenuItem Item(string name, Action fn)
        {
            var item = new MenuItem { Header = name };
            item.Click += (_, _) => fn();
            menu.Items.Add(item);
            return item;
        }
        Item(T("复制文字","Copy text"), () => UI.Copy(n.Text));
        if (!string.IsNullOrEmpty(n.Original)) Item(T("复制最初的原话","Copy original words"), () => UI.Copy(n.Original));
        if (history)
        {
            Item(T("恢复","Restore"), restore);
            if (!n.Shelved)
            {
                menu.Items.Add(new Separator());
                DeleteItem = Item(T("删除","Delete"), () => Delete(n.Id));
                DeleteItem.Foreground = Tone(Scale.Due);
            }
        }
        else
        {
            Item(T("设置时间","Set time"), () =>
            {
                HidePanel();
                session.Reveal(n.Id);
                session.Sheets[n.Group].Edit(n.Id, true);
            });
            Item(T("收起这张便签","Archive this note"), () => session.Archive(n.Id));
        }
        row.ContextMenu = menu;
        return row;
    }

    private void Delete(Guid id)
    {
        Note deleted = null;
        if (!session.Commit(b => deleted = b.DeleteCompleted(id), false) || deleted == null) return;
        undo = deleted;
        undoDelay.Stop();
        undoDelay.Start();
        RefreshList();
    }
    private void Undo()
    {
        if (undo == null || !session.Commit(b => b.UndoDeletion(undo), false)) return;
        undo = null;
        undoDelay.Stop();
        RefreshList();
    }

    public void Compose(bool startVoice = false)
    {
        if (page == Page.Compose && IsVisible)
        {
            Activate();
            if (startVoice && !Recording) StartVoice(true);
            else Input.Focus();
            return;
        }
        if (!Leave()) return;
        page = Page.Compose;
        Clock = Data.DraftClock != null ? new WhenEditor(Data.DraftClock) : null;
        clockOpen = Clock != null;
        literal = Data.KeepOriginal;
        originalWords = Data.DraftSource;
        SplitView = null;
        task = new CheckBox { Content = T("待办","Task"), Foreground = Ink, FontSize = 13,
            VerticalAlignment = VerticalAlignment.Center, IsChecked = Data.DraftMarked };
        Hint(task,T("未设时间也放入「待办」分组","Keep this in Tasks even without a time"));
        task.Click += (_, _) => DraftSoon();
        if (Clock != null) Clock.Changed += DraftSoon;
        status = Text("", 12, Muted);
        Input = Field(Data.Draft, T("便签正文","Note text"), 4);
        preview = Stack();
        timing = new Border { Child = Clock?.View };
        micButton = Icon("mic", T("开始普通话口述","Dictate in Mandarin"), () => { if (Recording) EndVoice(); else StartVoice(false); });
        timeButton = Icon("clock", T("设置时间","Set time"), ToggleClock);
        SaveButton = Hint(Btn(T("钉在桌面","Pin to desktop"), Save, true), T("保存  Ctrl + Enter", "Save  Ctrl + Enter"));
        var content = Stack(Header(T("新建便签","New note"), Icon("list", T("全部便签", "All notes"), () => Open())), Gap(10), Input,
            Gap(9), status, preview, timing, Gap(10),
            Row(H(micButton, timeButton, Gap(1,5),task), H(Btn(T("收起","Close"), HidePanel, quiet: true), SaveButton)));
        Input.TextChanged += (_, _) =>
        {
            literal = false;
            originalWords = null;
            SplitView = null;
            DraftSoon();
            if (!Recording) Preview();
        };
        Preview(Data.DraftParts);
        Display(content);
        Input.Focus();
        Input.CaretIndex = Input.Text.Length;
        if (startVoice) StartVoice(true);
    }

    private void Refit()
    {
        if (!IsVisible) return;
        UpdateLayout();
        Place(Left, Top);
    }

    private void DraftSoon()
    {
        draftDelay.Stop();
        draftDelay.Start();
        if (IsVisible) Dispatcher.BeginInvoke(new Action(Refit));
    }

    private void Preview(Note[] restored = null)
    {
        preview.Children.Clear();
        if (Input == null) return;
        SaveButton.IsEnabled = !Recording && !string.IsNullOrWhiteSpace(Input.Text);
        SplitView = null;
        if (Clock != null)
        {
            var plan = Clock.Snapshot();
            status.Text = clockOpen ? "" : plan == null ? T("请核对时间","Check time") : Times(plan);
            if (!clockOpen && string.IsNullOrEmpty(status.Text)) status.Text = T("无时间","No time");
            Refit();
            return;
        }
        var items = restored?.ToList() ?? (literal ? new List<Note>() : Mandarin.Split(Input.Text, DateTime.Now));
        bool review = Mandarin.NeedsReview(items);
        var first = items.FirstOrDefault();
        if (items.Count > 1 || first?.Edge != null || first?.Choices?.Length > 0)
        {
            status.Text = review ? T("请核对内容和时间，确认后再保存。","Check the text and times before saving.") : "";
            var title = items.Count > 1 ? T($"拆成 {items.Count} 张待办", $"Split into {items.Count} tasks") :
                first.Choices?.Length > 0 ? T("你指的是哪个时间？","Which time?") : T("已识别时间", "Time recognized");
            preview.Children.Add(Row(Text(title, 13, Ink, true), Btn(T("保留原文","Keep original"), () =>
            { literal = true; SplitView = null; Preview(); DraftSoon(); }, quiet: true)));
            if (items.Count > 1)
            {
                SplitView = new SplitPreview(items, restored != null, DraftSoon);
                preview.Children.Add(SplitView.View);
            }
            else if (first.Choices?.Length > 0)
            {
                var buttons = new WrapPanel();
                foreach (int i in Enumerable.Range(0,first.Choices.Length))
                    buttons.Children.Add(Btn(DateLabel(first.Choices[i]), () =>
                    {
                        if (first.Choices[i] <= DateTime.Now) { Preview(); return; }
                        var original = Input.Text;
                        first.UseChoice(i);
                        Input.Text = first.Text;
                        originalWords = original;
                        UseClock(first);
                    }));
                preview.Children.Add(buttons);
            }
            else
            {
                preview.Children.Add(Pad(Stack(Text(first.Title,14,Ink,true,true),Gap(4),Text(Times(first),12,Tone(Countdown.Level(first.Edge, DateTime.Now)))),10,8,Surface));
            }
        }
        else
        {
            status.Text = literal ? T("将保留原文，不拆分或自动设时。", "Keep the text without splitting or scheduling.") :
                review ? T("时间不明确。点时钟确认，或仅保存文字。","Time unclear. Set a time or save as text.") :
                T("试试「十分钟后提醒我取快递，然后买牛奶」。", "Type a note, or dictate a list in Mandarin.");
            if (literal) preview.Children.Add(Btn(T("重新识别","Recognize again"), () =>
            { literal = false; Preview(); DraftSoon(); }, quiet:true));
        }
        Refit();
    }

    private void UseClock(Note n, bool open = false)
    {
        clockOpen = open;
        Clock = new WhenEditor(n);
        Clock.Changed += DraftSoon;
        timing.Child = open ? Clock.View : null;
        if (open) Arrive(Clock.View);
        Preview();
        DraftSoon();
    }

    internal void ToggleClock()
    {
        if (Clock != null)
        {
            clockOpen = !clockOpen;
            timing.Child = clockOpen ? Clock.View : null;
            Preview();
            return;
        }
        var items = literal ? new List<Note>() : Mandarin.Split(Input.Text, DateTime.Now);
        if (items.Count > 1)
        {
            status.Text = T("点击每行右侧的时钟单独设时间。","Use the clock on each row to set its time.");
            Refit();
            return;
        }
        UseClock(items.FirstOrDefault() ?? new Note(), true);
    }

    internal void Save()
    {
        if (Recording || Input == null || string.IsNullOrWhiteSpace(Input.Text)) return;
        List<Note> items = literal ? new() { new Note { Text = Input.Text.Trim() } } : Mandarin.Split(Input.Text, DateTime.Now);
        if (Clock != null)
        {
            var single = items.Count == 1 ? items[0] : new Note { Text = Input.Text.Trim() };
            if (!Clock.ReadInto(single, single.Text, out string issue)) { if (!clockOpen) ToggleClock(); status.Text = issue; Refit(); return; }
            items = new() { single };
        }
        if (SplitView?.Edited == true)
        {
            var edited = SplitView.Read(true, out string error);
            if (edited == null) { status.Text = error; Refit(); return; }
            items = edited.ToList();
        }
        if (items.Count == 0) return;
        var original = originalWords ?? Input.Text.Trim();
        if (items[0].Text != original) items[0].Original = original;
        if (items.Count == 1) items[0].Marked = task?.IsChecked == true;
        draftDelay.Stop();
        if (!session.Add(items, true)) return;
        Input = null;
        Clock = null;
        page = Page.All;
        Hide();
    }

    private void StartVoice(bool autoSave)
    {
        if (Recording || Input == null) return;
        if (SplitView?.Edited == true)
        {
            status.Text = T("请先保存或取消当前拆分。","Save or cancel the current split first.");
            return;
        }
        bool empty = string.IsNullOrWhiteSpace(Input.Text);
        string original = Input.Text;
        status.Text = T("正在打开麦克风…","Opening microphone…");
        Input.IsReadOnly = true;
        SaveButton.IsEnabled = timeButton.IsEnabled = false;
        micButton.Content = Mark("stop", Accent);
        Hint(micButton, T("结束口述","Stop dictation"));
        preview.Children.Clear();
        voice.Start((text, final) =>
        {
            status.Text = final ? T("继续说，或点停止。", "Keep speaking or click Stop.") : text;
            if (!final) return;
            var plan = Clock?.Snapshot();
            var prior = plan ?? Mandarin.Parse(original, DateTime.Now);
            var anchor = prior.AllDay ? null : prior.Deadline;
            if (!anchor.HasValue && text.Contains("提前") && prior.Edge == null) anchor = Mandarin.EventTime(original, DateTime.Now);
            var addition = Mandarin.Parse(text, DateTime.Now, anchor);
            if (!empty && addition.Edge != null && Mandarin.Split(text,DateTime.Now).Count == 1)
            {
                var combined = prior.Copy();
                if (addition.Reminder.HasValue)
                {
                    combined.Reminder = addition.Reminder;
                    combined.LeadMinutes = addition.LeadMinutes;
                    if (addition.Repeat != Repeat.Once) combined.Repeat = addition.Repeat;
                }
                if (addition.Deadline.HasValue && !(addition.TimeOnly && prior.Deadline.HasValue && addition.LeadMinutes.HasValue))
                { combined.Deadline = addition.Deadline; combined.AllDay = addition.AllDay; }
                string content = plan == null && prior.Edge.HasValue ? prior.Text : original;
                Input.Text = addition.TimeOnly ? content : content + "\n" + addition.Text;
                originalWords = original + "\n" + text;
                UseClock(combined, clockOpen || combined.Reminder > combined.Deadline);
            }
            else Input.Text = empty ? text : original + "\n" + text;
            Input.CaretIndex = Input.Text.Length;
            Input.ScrollToEnd();
        }, error =>
        {
            Input.IsReadOnly = false;
            timeButton.IsEnabled = true;
            micButton.Content = Mark("mic");
            Hint(micButton, T("开始普通话口述","Dictate in Mandarin"));
            Preview();
            if (error != null)
            {
                status.Text = error;
                if (error == Dictation.Fallback) preview.Children.Add(Btn(T("麦克风设置…","Microphone settings…"), () =>
                    System.Diagnostics.Process.Start("ms-settings:privacy-microphone"),quiet:true));
                Input.Focus(); Refit(); return;
            }
            if (autoSave && empty && original != Input.Text && Clock == null &&
                !Mandarin.NeedsReview(Mandarin.Split(Input.Text, DateTime.Now))) Save();
        }, () => status.Text = T("正在听普通话，松开快捷键或点停止。", "Listening in Mandarin. Release the shortcut or click Stop."));
    }

    public void EndVoice() => voice.Finish();

    public void Welcome()
    {
        if (!Leave()) return;
        page = Page.Tour;
        void Start(bool example)
        {
            if (!session.Commit(b =>
            {
                b.TourDone = true;
                if (example && string.IsNullOrWhiteSpace(b.Draft)) b.Draft = Chinese ?
                    "十分钟后提醒我取快递，然后买牛奶，最后写周报。" : "Pick up a parcel";
            })) return;
            if (example) Compose();
            else Open();
        }
        var body = Stack(Header("Votely"), Gap(10),
            Text(T("一句话，三张便签","Turn a thought into a sticky note"), 21, Ink, true), Gap(8),
            Text(T("按住 Ctrl + Alt + V 口述普通话，松开后钉到桌面。也可以按 Ctrl + Alt + N 打字。",
                "Hold Ctrl + Alt + V to dictate in Mandarin and release to pin. Press Ctrl + Alt + N to type in any language."), 14, Muted),
            Gap(13), Pad(Stack(Text(T("十分钟后提醒我取快递，然后买牛奶，最后写周报。", "Try typing “Pick up a parcel”. Click the clock and choose In 10 min."), 16, Ink, true),
                Gap(7), Text(T("自动拆成三张，只给取快递设提醒。", "You can also split a spoken Mandarin list into separate notes."), 13, Muted)), 14, 13, Surface),
            Gap(14), Text(T("双击便签改字，点时钟改时间。滚动翻页，长按点阵后拖到另一张上稍停。",
                "Double-click to edit, click the clock to schedule or scroll to flip. Hold the grip and pause over another note to stack them."), 13, Muted),
            Gap(13), Text(T("保持 Votely 在托盘运行才能弹出提醒。", "Keep Votely running in the tray for alerts."), 12.5, Accent, true),
            Rule(), Row(H(Btn(Chinese ? "English" : "简体中文", () => { if (ChangeLanguage()) Welcome(); }, quiet: true)),
                H(Btn(T("开始使用","Get started"), () => Start(false)), Gap(1,5),
                Btn(T("试试示例","Try example"), () => Start(true), true))));
        Display(body);
    }

    private bool ChangeLanguage() => session.Commit(b => b.Chinese = !b.Chinese);

    public void Settings()
    {
        if (!Leave()) return;
        page = Page.Settings;
        var symbols = new System.Windows.Controls.Primitives.UniformGrid { Columns = 5 };
        foreach (Scale level in Enum.GetValues(typeof(Scale)))
        {
            var label = Text(ScaleText(level), 11, Tone(level), true);
            label.TextAlignment = TextAlignment.Center;
            symbols.Children.Add(Stack(Symbol(level, 19), Gap(8), label));
        }
        var body = Stack(Header(T("设置", "Settings"), Icon("list", T("全部便签", "All notes"), () => Open())),
            Gap(14), Row(Text(T("界面语言","Language"), 14, Ink, true),
                Btn(Chinese ? "English" : "简体中文", () => { if (ChangeLanguage()) Settings(); })), Gap(9),
            Row(Text(T("全部置顶","Keep all on top"), 14, Ink, true),
                Btn(Data.OnTop ? T("开","On") : T("关","Off"), () => { session.ToggleTop(); Settings(); })),
            Rule(), Text(T("提醒与时间","Reminders"), 14, Ink, true), Gap(),
            Pad(symbols, 4, 12, Surface), Gap(),
            Text(T("便签上方的线越短，剩余时间越少。只设截止时间不会弹窗。收起后仍能提醒，退出应用后暂停。",
                "The bar shortens as time runs out. Deadlines are silent. Alerts work with notes hidden while Votely is running."), 13, Muted),
            Rule(), Text(T("快速操作", "Shortcuts"), 14, Ink, true), Gap(9),
            Row(Text(T("新建便签","New note")), Text("Ctrl + Alt + N", 13, Muted)),
            Gap(6), Row(Text(T("按住口述","Hold to dictate")), Text("Ctrl + Alt + V", 13, Muted)),
            Gap(6), Row(Text(T("显示或收起便签","Show or hide notes")), Text(T("Alt 点托盘图标","Alt-click tray icon"), 13, Muted)),
            Rule(), Row(Text("Votely " + typeof(Program).Assembly.GetName().Version.ToString(3) + " · Windows", 12, Muted), H(Btn(T("新手引导","Tour"), Welcome),
            Btn(T("退出","Quit"), session.Quit, quiet:true))));
        if (Data.Active.Any(n => n.Example))
        {
            body.Children.Add(Gap(8));
            body.Children.Add(Btn(T("收起未改写的示例","Clear unedited examples"), () =>
            {
                session.Commit(b =>
                {
                    foreach (var item in b.Active.Where(n => n.Example).ToArray()) b.Complete(item.Id, DateTime.Now);
                });
                Settings();
            }));
        }
        Display(body);
    }

    public void Dispose()
    {
        draftDelay.Stop();
        undoDelay.Stop();
        voice.Dispose();
    }
}
