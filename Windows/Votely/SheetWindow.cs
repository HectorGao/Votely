using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using static Votely.UI;

namespace Votely;

internal sealed class TimeRail : FrameworkElement
{
    private double fraction;
    private Scale scale;
    public TimeRail()
    {
        Height = 6;
        Margin = new Thickness(2, 0, 2, 0);
    }
    public void Update(double seconds, Scale level)
    {
        double value = Countdown.Fraction(seconds);
        if (scale == level && Math.Abs(fraction - value) * ActualWidth < .25) return;
        fraction = value;
        scale = level;
        InvalidateVisual();
    }
    protected override void OnRender(DrawingContext dc)
    {
        double width = ActualWidth;
        if (width < 8 || scale == Scale.None) return;
        dc.DrawRoundedRectangle(Edge, null, new Rect(0, 1.5, width, 3), 1.5, 1.5);
        if (scale == Scale.Due) dc.DrawEllipse(Tone(scale), null, new Point(3, 3), 3, 3);
        else dc.DrawRoundedRectangle(Tone(scale), null, new Rect(0, 1.5, Math.Max(3, width * fraction), 3), 1.5, 1.5);
        foreach (double at in new[] { .32, .64 })
            dc.DrawRectangle(Paper, null, new Rect(width * at, 1, 2, 4));
    }
}

internal sealed class SheetWindow : SurfaceWindow
{
    private readonly Session session;
    private readonly Guid group;
    private readonly List<Action<DateTime>> ticks = new();
    private Note[] notes;
    private Guid? editing;
    private bool keepInlineText;
    private bool retired;
    private long lastWheel;
    private TextBlock footer;
    private int turn;
    public bool Editing => editing.HasValue;
    internal bool Dragging => dragging;
    internal Guid? EditingId => editing;
    private int transition;
    internal void DesktopVisibility(bool visible)
    {
        int version = ++transition;
        if (!visible && !IsVisible) return;
        if (visible && !IsVisible) Show();
        if (!SystemParameters.ClientAreaAnimation)
        {
            if (!visible) Hide();
            return;
        }
        var scale = new ScaleTransform();
        var offset = new TranslateTransform();
        var transform = new TransformGroup();
        transform.Children.Add(scale); transform.Children.Add(offset);
        RenderTransformOrigin = new Point(.5, .5);
        RenderTransform = transform;
        var target = SystemParameters.WorkArea;
        var curve = new CubicEase { EasingMode = visible ? EasingMode.EaseOut : EasingMode.EaseIn };
        DoubleAnimation Move(double near, double far) =>
            new(visible ? far : near, visible ? near : far, TimeSpan.FromMilliseconds(visible ? 245 : 205))
            { EasingFunction = curve };
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, Move(1,.18));
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, Move(1,.18));
        offset.BeginAnimation(TranslateTransform.XProperty, Move(0, target.Right - 45 - Left - Width / 2));
        offset.BeginAnimation(TranslateTransform.YProperty, Move(0, target.Bottom - Top - ActualHeight / 2));
        var fade = Move(1,0);
        fade.Completed += (_, _) =>
        {
            if (retired || version != transition) return;
            if (!visible) Hide();
            BeginAnimation(OpacityProperty, null);
            RenderTransform = Transform.Identity;
        };
        BeginAnimation(OpacityProperty, fade);
    }
    public Guid Front => notes[0].Id;
    internal TextBlock PageLabel { get; private set; }
    internal TextBox BodyInput { get; private set; }
    internal Button KeepText { get; private set; }
    internal Button PinButton { get; private set; }
    internal WhenEditor Clock { get; private set; }

    public SheetWindow(Session app, Guid key) : base(344, "Votely")
    {
        session = app;
        group = key;
        PreviewMouseWheel += (_, e) =>
        {
            if (Editing || notes.Length < 2 || dragging || e.Delta == 0) return;
            e.Handled = true;
            long now = Stopwatch.GetTimestamp();
            if ((now - lastWheel) * 1000 / Stopwatch.Frequency < 250) return;
            lastWheel = now;
            Flip(e.Delta < 0 ? 1 : -1);
        };
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape && dragging) { FinishDrag(true); e.Handled = true; }
            else if (Editing && e.Key == Key.Escape) { ExitEdit(); e.Handled = true; }
            else if (Editing && e.Key == Key.Return && Keyboard.Modifiers.HasFlag(ModifierKeys.Control))
            { SaveEdit(); e.Handled = true; }
        };
        Closing += (_, e) =>
        {
            if (retired || session.Closing) return;
            e.Cancel = true;
            if (Editing) ExitEdit(); else session.ToggleDesktop();
        };
    }

    public void Retire()
    {
        retired = true;
        hover.Stop();
        draftTimer.Stop();
        Close();
    }

    public void Tick(DateTime now)
    {
        foreach (var tick in ticks) tick(now);
    }

    public void Render(Note[] stack)
    {
        notes = stack;
        if (Editing && stack.Any(n => n.Id == editing)) return;
        editing = null;
        ticks.Clear();
        Note n = notes[0];
        var grip = Hint(Pad(Mark("grip", Muted, 18), 0, 5, Brushes.Transparent),
            n.HasOwnLevel ? T("拖动便签","Drag to move") : T("拖动便签，长按后拖动叠放，快速来回摇动可拆叠", "Drag to move. Hold and drag to collect. Shake to spread."));
        grip.Cursor = Cursors.SizeAll;
        DragHandle(grip);
        var menu = StackMenu();
        var layers = Icon("layers", T("查看便签叠放", "Stack options"), () => menu.IsOpen = true);
        menu.PlacementTarget = layers;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
        PinButton = PinIcon(n.IsOnTop(session.Data.OnTop), () => session.TogglePin(n.Id));
        var actions = H(Icon("moon", session.Data.Focus == null ? T("只看这一张", "Focus on this note") :
                T("退出专注","Exit focus"), () => session.Focus(session.Data.Focus == null ? n.Id : (Guid?)null), session.Data.Focus != null),
            Icon("edit", T("编辑正文","Edit note"), () => Edit(n.Id, false)),
            Icon("clock", T("设置时间","Set time"), () => Edit(n.Id, true)),
            PinButton);
        int page = 1 + notes.Count(other => other.Slot < n.Slot);
        PageLabel = Text(notes.Length > 1 ? page + " / " + notes.Length : "", 11.5, Muted);
        string levelText = n.HasOwnLevel ? (n.IsOnTop(session.Data.OnTop) ? T("已置顶", "Pinned") :
            T("仅在桌面", "Desktop only")) : T("桌面便签","Desktop note");
        var heading = Row(grip, actions, H(layers, notes.Length > 1 ? PageLabel : Text(levelText,12,Muted,true)));
        int lineBreak = n.Text.IndexOf('\n');
        var title = Text(n.Title, 18, Ink, true);
        title.LineHeight = 25;
        title.MaxHeight = lineBreak < 0 ? 125 : 52;
        var content = Stack(title);
        if (lineBreak >= 0)
        {
            var bodyText = Text(n.Text.Substring(lineBreak + 1).Trim(), 14.5, Muted);
            bodyText.LineHeight = 21;
            bodyText.MaxHeight = 84;
            content.Children.Add(Gap(4));
            content.Children.Add(bodyText);
        }
        content.Background = Brushes.Transparent;
        content.MinHeight = 40;
        content.MouseLeftButtonDown += (_, e) => { if (e.ClickCount == 2) { Edit(n.Id, false); e.Handled = true; } };
        Hint(content, T("双击改字，按住顶部点阵拖动","Double-click to edit. Drag the dotted grip to move."));
        if (n.Choices?.Length > 0)
        {
            var choices = new WrapPanel();
            foreach (int index in Enumerable.Range(0,n.Choices.Length))
                if (n.Choices[index] > DateTime.Now)
                    choices.Children.Add(Btn(DateLabel(n.DisplayChoice(index)), () => session.Choose(n.Id, index)));
            content.Children.Add(Text(T("确认时间","Choose a time"), 12, Accent));
            content.Children.Add(choices);
        }
        else if (n.NeedsTime)
            content.Children.Add(Btn(T("请确认提醒时间","Check reminder time"), () => Edit(n.Id, true), quiet: true));
        footer = Text(notes.Length > 1 ? T("滚动翻页", "Scroll to flip") : n.Example ?
            T("示例便签", "Example note") : "", 12, Muted, false, true);
        if (notes.Length > 1) { footer.Cursor = Cursors.Hand; footer.MouseLeftButtonUp += (_, _) => Flip(1); }
        var lower = H(SpreadButton(n), !n.Task ? Icon("archive",T("收起到「已收起」","Move to archived notes"),
                () => session.Archive(n.Id)) : null,
            Btn(n.Repeat == Repeat.Once ? T("完成","Done") : T("完成本次","Done once"), () => session.Complete(n.Id)));
        var rail = new TimeRail();
        var timing = Timing(n, rail, false);
        var front = Pad(Stack(rail, Gap(4), heading, Gap(9), content, Gap(8), timing, Gap(6), Row(footer, lower)), 14, 7, Paper, 13);
        var body = Stack(front);
        int layer = 0;
        foreach (var other in notes.Skip(1).Take(2))
        {
            var previewRail = new TimeRail();
            var previewTitle = Hint(Text(other.Title, 13, Ink, true, true), T("翻到这一张", "Bring this note to the front"));
            previewTitle.Cursor = Cursors.Hand;
            previewTitle.MouseLeftButtonUp += (_, _) => session.Reveal(other.Id);
            var row = Row(previewTitle, Timing(other, previewRail, true),
                Icon("circle", T("完成这张便签","Mark this note done"), () => session.Complete(other.Id)));
            var behind = Pad(Stack(previewRail, row), 12, 5, Surface, 10);
            behind.BorderThickness = new Thickness(1);
            behind.BorderBrush = Edge;
            layer++;
            behind.Margin = new Thickness(5 * layer, -1, 5 * layer, 0);
            body.Children.Add(behind);
        }
        if (notes.Length > 3) body.Children.Add(Btn(T($"另有 {notes.Length - 3} 张", $"{notes.Length - 3} more notes"),
            () => menu.IsOpen = true, quiet: true));
        var paper = new Grid();
        paper.ContextMenu = StackMenu();
        paper.Children.Add(body);
        paper.Children.Add(ResizeGrip());
        SetBody(paper);
        Tick(DateTime.Now);
        if (turn != 0) { Arrive(body, turn); turn = 0; }
    }

    public void ScalePaper(double scale)
    {
        // Use the mouse-down dimensions for the entire gesture. Scaling both
        // the layout and the frame keeps hit targets aligned with the paper.
        double zoom = Editing ? 1 : Board.BoundZoom(scale);
        Width = 344 * zoom + 24;
        if (Frame.Child is FrameworkElement surface) surface.LayoutTransform = new ScaleTransform(zoom, zoom);
        UpdateLayout();
        if (IsVisible) Place(Left, Top);
    }

    private Border ResizeGrip()
    {
        var grip = Hint(Pad(Mark("resize", Muted, 12), 1, 1, Brushes.Transparent),
            T("拖动调整所有便签大小，双击恢复 100%", "Drag to resize all notes. Double-click for 100%."));
        grip.HorizontalAlignment = HorizontalAlignment.Right;
        grip.VerticalAlignment = VerticalAlignment.Bottom;
        grip.Margin = new Thickness(0, 0, 3, 2);
        grip.Cursor = Cursors.SizeNWSE;
        Point begin = default;
        double initial = 1, width = 0, height = 0, scale = 1;
        grip.MouseLeftButtonDown += (_, e) =>
        {
            e.Handled = true;
            if (e.ClickCount == 2) { session.Zoom(1, true); return; }
            begin = ScreenPoint(e);
            initial = scale = session.Data.Zoom;
            width = ActualWidth - 24;
            height = ActualHeight - 24;
            grip.CaptureMouse();
        };
        grip.MouseMove += (_, e) =>
        {
            if (!grip.IsMouseCaptured || e.LeftButton != MouseButtonState.Pressed) return;
            var movement = ScreenPoint(e) - begin;
            double next = Board.Resize(initial, width, height, movement.X, movement.Y);
            if (Math.Abs(next - scale) < .002) return;
            scale = next;
            session.Zoom(scale, false);
        };
        grip.MouseLeftButtonUp += (_, _) =>
        {
            if (!grip.IsMouseCaptured) return;
            if (Math.Abs(scale - initial) > .001) session.Zoom(scale, true);
            grip.ReleaseMouseCapture();
        };
        grip.LostMouseCapture += (_, _) => session.Zoom(session.Data.Zoom, false);
        return grip;
    }

    private UIElement SpreadButton(Note n)
    {
        if (session.Data.Focus.HasValue || (notes.Length == 1 && !n.Spread.HasValue)) return null;
        return Icon("layers", notes.Length > 1 ? T("摇散这叠便签","Spread this stack") : T("按原序叠回","Restack in order"),
            () => session.Spread(n.Id, Left, Top));
    }

    private ContextMenu StackMenu()
    {
        var menu = new ContextMenu();
        void Add(string caption, Action action)
        {
            var item = new MenuItem { Header = caption };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        foreach (var n in notes)
        {
            string title = n.Title.Length > 34 ? n.Title.Substring(0, 34) + "…" : n.Title;
            Add((n.Id == Front ? "✓  " : "    ") + title, () => session.Reveal(n.Id));
        }
        var front = notes[0];
        menu.Items.Add(new Separator());
        Add(T("复制文字", "Copy text"), () => UI.Copy(front.Text));
        if (front.Original != null) Add(T("复制最初的原话","Copy original words"), () => UI.Copy(front.Original));
        Add(PinAction(front.IsOnTop(session.Data.OnTop)), () => session.TogglePin(front.Id));
        Add(T("收起这张便签", "Archive this note"), () => session.Archive(front.Id));
        if (notes.Length > 1) Add(T("从叠放中取出","Take out of stack"), () => session.Commit(b => b.Detach(front.Id)));
        var otherGroups = session.Data.Active.Where(n => !n.HasOwnLevel && !front.HasOwnLevel)
            .GroupBy(n => n.Group).Where(g => g.Key != group).ToArray();
        if (otherGroups.Length > 0)
        {
            menu.Items.Add(new Separator());
            foreach (var g in otherGroups)
            {
                var name = g.OrderBy(n => n.Order).First().Title;
                Add(T("叠放 · ", "Stack with · ") + (name.Length > 24 ? name.Substring(0,24) + "…" : name),
                    () => session.Commit(b => b.Collect(group, new[] { g.Key }, Left, Top)));
            }
        }
        menu.Items.Add(new Separator());
        Add(T("全部便签", "All notes"), () => session.Hub.Open());
        return menu;
    }

    private FrameworkElement Timing(Note n, TimeRail rail, bool compact)
    {
        if (!n.Edge.HasValue) return null;
        var date = n.Edge.Value;
        var label = Text("", compact ? 12 : 13, Muted, true, true);
        string dueLabel = n.Deadline.HasValue ? DateLabel(n.DisplayDeadline.Value, n.AllDay) + T(" 截止", " due") : "";
        string alarmLabel = n.Reminder.HasValue ? DateLabel(n.Reminder.Value) + T(" 提醒"," reminder") : "";
        var kind = Text(n.Deadline.HasValue ? dueLabel : alarmLabel, 12.5, Muted, true, true);
        var symbol = new Border { Width = 19 };
        var content = compact ? (FrameworkElement)H(symbol, Gap(1,3), label) : Row(kind, label, H(symbol, Gap(1,4)));
        var row = Stack(content);
        row.VerticalAlignment = VerticalAlignment.Center;
        if (!compact && n.Deadline.HasValue && n.Reminder.HasValue)
            row.Children.Add(H(Mark("bell", Muted, 13), Gap(1,5), Text(alarmLabel, 12, Muted)));
        if (!compact && n.Repeat != Repeat.Once)
            row.Children.Add(H(Mark("update", Muted, 12), Gap(1,5),
                Text(new[] { "", T("每天重复","Daily"), T("工作日重复","Weekdays"), T("每周重复","Weekly") }[(int)n.Repeat] +
                    (n.Regular.HasValue ? T(" · 仅本次推迟", " · Snoozed once") : ""), 12, Muted)));
        row.Background = Brushes.Transparent;
        row.Cursor = Cursors.Hand;
        Hint(row, Times(n) + T(" · 点按修改"," · Click to edit"));
        row.MouseLeftButtonUp += (_, e) => { e.Handled = true; Edit(n.Id, true); };
        Scale? previous = null;
        ticks.Add(now =>
        {
            var level = Countdown.Level(date, now);
            double left = (date - now).TotalSeconds;
            if (previous != level)
            {
                previous = level;
                symbol.Child = Symbol(level, compact ? 13 : 15);
                label.Foreground = kind.Foreground = Tone(level);
            }
            var distance = !compact && n.Deadline.HasValue ? (n.Deadline.Value - now).TotalSeconds : left;
            if (!compact && n.Deadline.HasValue) kind.Foreground = Tone(Countdown.Level(n.Deadline, now));
            var next = distance > 0 ? (compact ? Countdown.Short(distance, Chinese) :
                T("还剩 " + Countdown.Short(distance, true), Countdown.Short(distance, false) + " left")) :
                n.Deadline.HasValue ? T("已截止", "Due") : T("已到点", "Due");
            if (label.Text != next) label.Text = next;
            rail.Update(left, level);
        });
        return row;
    }

    internal void Flip(int direction)
    {
        if (notes.Length < 2 || Editing) return;
        turn = direction;
        session.Commit(b => b.Reveal(notes[direction > 0 ? 1 : notes.Length - 1].Id));
    }

    internal void Edit(Guid id, bool time)
    {
        var n = session.Data.Find(id);
        if (n?.Active != true) return;
        ticks.Clear();
        editing = id;
        BodyInput = time ? null : Field(n.BodyDraft ?? n.Text, T("编辑便签","Edit note"), 4);
        Clock = time ? new WhenEditor(n.TimeDraft ?? n) : null;
        if (Clock != null) Clock.Changed += () =>
        {
            Dispatcher.BeginInvoke(new Action(() => { if (Editing) { UpdateLayout(); Place(Left,Top); } }));
            DraftSoon();
        };
        keepInlineText = false;
        var preview = Text("", 12, Muted);
        DockPanel suggestion = null;
        KeepText = Icon("close",T("仅保留文字","Keep text only"),() => { keepInlineText = true; PreviewTime(); });
        suggestion = Row(preview,KeepText);
        void PreviewTime()
        {
            var parsed = ParseEdit(n);
            preview.Text = Times(parsed ?? n);
            KeepText.Visibility = parsed == null ? Visibility.Collapsed : Visibility.Visible;
            suggestion.Visibility = preview.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            preview.Foreground = Tone(Countdown.Level((parsed ?? n).Edge, DateTime.Now));
        }
        if (BodyInput != null)
        {
            PreviewTime();
            BodyInput.TextChanged += (_, _) => { PreviewTime(); DraftSoon(); };
        }
        var title = Text(time ? n.Title : T("编辑便签","Edit note"), 15, Ink, true, true);
        var view = Stack(Row(title, Icon("close", T("取消修改","Cancel changes"), ExitEdit)), Gap(9),
            time ? (UIElement)Clock.View : Stack(BodyInput, Gap(5), suggestion), Gap(),
            Row(Text("Ctrl + Enter", 12, Muted), H(Btn(T("取消","Cancel"), ExitEdit, quiet: true),
                Btn(T("保存","Save"), SaveEdit, true))));
        SetBody(Pad(view, 16, 12));
        ScalePaper(1);
        Place(Left, Top);
        Arrive(view);
        Activate();
        if (BodyInput != null) { BodyInput.Focus(); BodyInput.CaretIndex = BodyInput.Text.Length; }
    }

    private readonly DispatcherTimer draftTimer = new() { Interval = TimeSpan.FromMilliseconds(700) };
    private void DraftSoon()
    {
        draftTimer.Stop();
        draftTimer.Tick -= SaveDraft;
        draftTimer.Tick += SaveDraft;
        draftTimer.Start();
    }
    private void SaveDraft(object sender, EventArgs e) => PersistDraft();
    internal bool PersistDraft()
    {
        draftTimer.Stop();
        if (!Editing || session.Data.Find(editing.Value)?.Active != true) return true;
        var snapshot = Clock?.Snapshot();
        if (Clock != null && snapshot == null) return false;
        return session.Commit(b =>
        {
            var n = b.Find(editing.Value);
            if (BodyInput != null) n.BodyDraft = BodyInput.Text == n.Text ? null : BodyInput.Text;
            if (Clock != null) n.TimeDraft = snapshot;
        }, false);
    }

    private void ExitEdit()
    {
        draftTimer.Stop();
        if (editing.HasValue) session.Commit(b => { var note = b.Find(editing.Value); if (note != null) { note.BodyDraft = null; note.TimeDraft = null; } }, false);
        editing = null;
        session.Refresh();
    }

    private Note ParseEdit(Note n)
    {
        if (keepInlineText || n.Edge.HasValue || BodyInput.Text == n.Text) return null;
        var parsed = Mandarin.Parse(BodyInput.Text, DateTime.Now);
        return parsed.Edge.HasValue && !Mandarin.NeedsReview(new[] { parsed }) ? parsed : null;
    }

    internal void SaveEdit()
    {
        if (!editing.HasValue) return;
        var n = session.Data.Find(editing.Value)?.Copy();
        if (n?.Active != true) return;
        if (Clock != null)
        {
            if (!Clock.ReadInto(n, n.Text, out string issue, editingExisting: true)) { MessageBox.Show(issue, "Votely"); return; }
        }
        else
        {
            if (string.IsNullOrWhiteSpace(BodyInput.Text)) { BodyInput.Focus(); return; }
            var parsed = ParseEdit(n);
            if (parsed != null)
            {
                n.Original ??= BodyInput.Text;
                n.Edit(parsed.Text, parsed.Reminder, parsed.Deadline, parsed.Repeat);
                n.AllDay = parsed.AllDay;
                n.LeadMinutes = parsed.LeadMinutes;
            }
            else n.Edit(BodyInput.Text, n.Reminder, n.Deadline, n.Repeat);
        }
        editing = null;
        if (!session.Commit(board =>
        {
            board.Items[board.Items.FindIndex(x => x.Id == n.Id)] = n;
            if (board.Focus != n.Id) board.Reveal(n.Id);
        })) editing = n.Id;
    }

    private readonly DispatcherTimer hover = new() { Interval = TimeSpan.FromMilliseconds(55) };
    private readonly Stopwatch elapsed = new();
    private readonly List<Guid> picked = new();
    private bool dragging, pickup, shake;
    private Point start, original, cursor;
    private int sign, reversals;
    private double extreme;
    private long lastReversal, entered;
    private Guid? candidate;
    private Border handle;

    private Point ScreenPoint(MouseEventArgs e)
    {
        var physical = PointToScreen(e.GetPosition(this));
        var dpi = VisualTreeHelper.GetDpi(this);
        return new Point(physical.X / dpi.DpiScaleX, physical.Y / dpi.DpiScaleY);
    }

    private void DragHandle(Border grip)
    {
        handle = grip;
        hover.Tick -= CheckHold;
        hover.Tick += CheckHold;
        grip.MouseLeftButtonDown += (_, e) =>
        {
            if (!grip.CaptureMouse()) return;
            e.Handled = true;
            BeginDrag(ScreenPoint(e));
        };
        grip.MouseMove += (_, e) =>
        {
            if (dragging && grip.IsMouseCaptured && e.LeftButton == MouseButtonState.Pressed)
                MoveDrag(ScreenPoint(e));
        };
        grip.MouseLeftButtonUp += (_, e) => { if (dragging) FinishDrag(false); };
        grip.LostMouseCapture += (_, _) => { if (dragging) FinishDrag(true); };
    }

    internal void BeginDrag(Point point)
    {
        start = cursor = point;
        original = new Point(Left, Top);
        dragging = true;
        shake = pickup = false;
        candidate = null;
        picked.Clear();
        sign = reversals = 0;
        extreme = start.X;
        lastReversal = 0;
        elapsed.Restart();
        hover.Start();
    }

    private void CheckHold(object source, EventArgs e)
    {
        if (!dragging) return;
        if (!pickup && !notes[0].HasOwnLevel && elapsed.ElapsedMilliseconds >= 500 && (cursor - start).Length < 7 && !session.Data.Focus.HasValue)
        {
            pickup = true;
            handle.Background = Surface;
            footer.Text = T("拖到另一张上稍停", "Pause over a note");
        }
        if (!pickup || shake) return;
        var over = session.Sheets.Values.FirstOrDefault(s => s != this && s.IsVisible && !s.Editing && !s.notes[0].HasOwnLevel &&
            !picked.Contains(s.group) && new Rect(s.Left + 12, s.Top + 12, s.ActualWidth - 24, s.ActualHeight - 24).Contains(cursor));
        if (candidate != over?.group)
        {
            if (candidate is Guid previous && session.Sheets.TryGetValue(previous, out var old)) old.Frame.BorderBrush = Edge;
            candidate = over?.group;
            entered = elapsed.ElapsedMilliseconds;
            if (over != null) over.Frame.BorderBrush = Accent;
        }
        else if (over != null && elapsed.ElapsedMilliseconds - entered >= 200)
        {
            picked.Add(over.group);
            over.Opacity = .45;
            over.Frame.BorderBrush = Edge;
            candidate = null;
            footer.Text = T($"松开叠放 · {picked.Count + 1}", $"Drop to stack · {picked.Count + 1}");
        }
    }

    internal void MoveDrag(Point point)
    {
        cursor = point;
        var delta = cursor - start;
        Place(original.X + delta.X, original.Y + delta.Y);
        if (pickup || session.Data.Focus.HasValue || (notes.Length == 1 && !notes[0].Spread.HasValue)) return;
        if (sign == 0 || Math.Sign(cursor.X - extreme) != sign)
        {
            if (Math.Abs(cursor.X - extreme) < 52) return;
            if (elapsed.ElapsedMilliseconds - lastReversal > 380) reversals = 0;
            if (sign != 0) reversals++;
            sign = Math.Sign(cursor.X - extreme);
            lastReversal = elapsed.ElapsedMilliseconds;
            if (reversals >= 3)
            {
                shake = true;
                footer.Text = notes.Length > 1 ? T("松开摇散","Release to spread") : T("松开叠回","Release to restack");
            }
        }
        extreme = cursor.X;
    }

    internal void FinishDrag(bool canceled)
    {
        dragging = false;
        hover.Stop();
        elapsed.Stop();
        if (handle.IsMouseCaptured) handle.ReleaseMouseCapture();
        handle.Background = Brushes.Transparent;
        foreach (var s in session.Sheets.Values)
        {
            s.Opacity = 1;
            s.Frame.BorderBrush = Edge;
        }
        if (canceled) { session.Refresh(); return; }
        double x = Left, y = Top;
        if (shake) session.Spread(Front, x, y);
        else if (picked.Count != 0) session.Commit(b => b.Collect(group, picked, x, y));
        else session.Commit(b => b.Move(group, x, y));
    }
}

internal sealed class AlertWindow : SurfaceWindow
{
    private readonly Note note;
    private readonly bool chinese;
    private readonly int count;
    private bool retired;
    internal readonly Button Done, Snooze, Dismiss;
    internal Guid NoteId => note.Id;

    public AlertWindow(Session app, Note n, int total, bool preview = false) : base(362, T("Votely 提醒", "Votely reminder"))
    {
        note = n;
        count = total;
        chinese = Chinese;
        Topmost = true;
        var wine = Tone(Scale.Due);
        var top = H(Hint(Mark("bell", wine), T("到点提醒", "Reminder")), Gap(1, 7),
            Text(T("到点提醒  ", "Reminder  ") + n.Reminder.Value.ToString("HH:mm") +
                (total > 1 ? "  ·  +" + (total - 1) : ""), 13, wine, true));
        void Confirm()
        {
            if (preview) Retire();
            else app.Commit(b => b.Dismiss(n.Id, DateTime.Now));
        }
        var title = Text(n.Text, 18, Ink, true);
        title.MaxHeight = 90;
        if (!preview)
        {
            title.MouseLeftButtonUp += (_, _) => { Confirm(); app.Reveal(n.Id); };
            title.Cursor = Cursors.Hand;
            Hint(title, T("显示这张便签","Reveal this note"));
        }
        Done = Btn(T("完成","Done"), preview ? Confirm : () => app.Complete(n.Id), true);
        Snooze = Btn(T("10 分钟后提醒","Snooze 10 min"), preview ? Confirm : () => app.Commit(b => b.Snooze(n.Id, DateTime.Now)));
        Dismiss = Btn(T("知道了","Dismiss"), Confirm, quiet: true);
        var warning = n.Deadline > DateTime.Now && n.Deadline < DateTime.Now.AddMinutes(10) ?
            Text(T("推迟 10 分钟将晚于截止时间","Snoozing will go past the deadline"), 12, wine) : null;
        SetBody(Pad(Stack(Row(top, Icon("close", T("关闭提醒", "Dismiss reminder"), Confirm)), Gap(7), title,
            n.Deadline.HasValue ? Text(T("截止 ","Due ") + DateLabel(n.DisplayDeadline.Value,n.AllDay), 13, Muted) : null,
            warning, Gap(14), Row(H(Dismiss), H(Snooze, Gap(1, 6), Done))), 16, 13));
        Frame.BorderBrush = wine;
        Closing += (_, e) =>
        {
            if (retired || app.Closing) return;
            e.Cancel = true;
            Dispatcher.BeginInvoke((Action)Confirm);
        };
    }

    public bool Matches(Note n, int total) => n.Id == note.Id && n.Reminder == note.Reminder &&
        n.Text == note.Text && n.Deadline == note.Deadline && total == count && chinese == Chinese;
    public void Retire() { retired = true; Close(); }
}
