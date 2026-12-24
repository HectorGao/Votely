using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Threading;
using static Votely.UI;

namespace Votely;

internal sealed class Session : IDisposable
{
    public Board Data { get; private set; }
    internal readonly Library File;
    public readonly HubWindow Hub;
    public readonly GuideWindow Guide;
    public readonly WindowsUpdate Updates;
    internal readonly SettingsWindow Settings;
    internal readonly SystemAlerts SystemAlerts;
    internal bool RestartSafe => !Closing && !Hub.Recording && !Guide.IsVisible && !Sheets.Values.Any(s => s.Editing || s.Dragging)
        && Alert == null && !Data.Active.Any(n => !n.Acknowledged && n.Reminder <= DateTime.Now.AddMinutes(3));
    internal bool CanRestart => RestartSafe && !Hub.IsVisible && !Settings.IsVisible && Settings.Preview == null;
    public readonly Tray Tray;
    public readonly bool Testing;
    public readonly Dictionary<Guid, SheetWindow> Sheets = new();
    public AlertWindow Alert { get; private set; }
    public string KeyWarning;
    public bool Closing { get; private set; }
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(350) };
    private DateTime lastTick;
    private bool animateVisibility;

    internal static string[] Examples(bool zh) => zh ? new[]
    {
        "说一句，留在桌面上\n按住 Ctrl + Alt + V 说「去买牛奶，然后取快递」。Ctrl + Alt + N 打字。拖右下角统一调大小。",
        "让便签准时提醒你\n试说「一分钟后提醒我喝水」。点时钟设置每天、工作日或每周重复。只设截止会变色。",
        "摇散，再按你的顺序叠好\n滚动翻页。按住顶部点阵快速来回摇动。长按片刻，再拖到其他便签上稍停，就能逐张带走。"
    } : new[]
    {
        "Speak and pin a note\nHold Ctrl + Alt + V to dictate a list in Mandarin. Type with Ctrl + Alt + N. Drag the corner to resize all notes.",
        "Get a timely reminder\nClick the clock to repeat daily, on weekdays, or weekly. A deadline alone changes the color without an alert.",
        "Shake apart and stack again\nScroll to flip. Shake the dotted grip to spread the stack. Hold, drag and pause over another note to collect it."
    };

    internal void ChangeLanguage(bool zh)
    {
        Commit(b =>
        {
            b.Chinese = zh;
            var titles = Examples(zh);
            foreach (var n in b.Items.Where(n => n.Example && n.BodyDraft == null && n.TimeDraft == null))
            {
                int slot = n.DemoSlot ?? n.Slot;
                if (slot >= 0 && slot < titles.Length) n.Text = titles[slot];
            }
        });
    }

    internal void ShowExamples()
    {
        var area = SystemParameters.WorkArea;
        Commit(b => b.ShowExamples(Examples(b.Chinese), area.Right - 395, area.Top + 34));
    }

    internal void HideExamples() => Commit(b =>
    {
        foreach (var n in b.Active.Where(n => n.Example).ToArray())
        {
            if (n.BodyDraft != null || n.TimeDraft != null) n.Example = false;
            else b.Archive(n.Id, DateTime.Now);
        }
    });
    internal void Choose(Guid id, int index)
    {
        var item = Data.Find(id);
        if (item?.Active == true && item.Choices != null && index >= 0 && index < item.Choices.Length &&
            item.Choices[index] > DateTime.Now) Commit(b => b.Find(id).UseChoice(index));
    }

    public Session(Library file, bool testing)
    {
        File = file;
        Testing = testing;
        Data = file.Read();
        UpdateDay(DateTime.Now);
        Chinese = Data.Chinese;
        SystemAlerts = new SystemAlerts(testing);
        if (Data.SystemReminders) Commit(SystemAlerts.Resume,false);
        Dark = Data.Theme == Appearance.Dark || (Data.Theme == Appearance.System && IsDark());
        Hub = new HubWindow(this);
        Guide = new GuideWindow(this);
        Updates = new WindowsUpdate(this);
        Settings = new SettingsWindow(this);
        Tray = new Tray(this, !testing);
        if (!Data.TourDone && !Data.Items.Any()) ShowExamples();
        Refresh();
        if (!Data.TourDone) Hub.Welcome();
        timer.Tick += (_, _) => Tick();
        timer.Start();
    }

    public bool Commit(Action<Board> change, bool refresh = true)
    {
        var next = Data.Copy();
        change(next);
        try { File.Write(next); }
        catch (Exception)
        {
            if (Testing) throw;
            MessageBox.Show(T("未能保存。请检查剩余磁盘空间或文件夹权限，原便签已保留。",
                "Could not save. Check disk space or folder access. Your previous notes are intact."),
                "Votely", MessageBoxButton.OK, MessageBoxImage.Warning);
            return false;
        }
        if (next.Theme != Data.Theme) Dark = next.Theme == Appearance.Dark || (next.Theme == Appearance.System && IsDark());
        Data = next;
        Chinese = Data.Chinese;
        if (refresh) Refresh();
        return true;
    }

    public bool Add(IEnumerable<Note> notes, bool clearDraft = false)
    {
        var work = SystemParameters.WorkArea;
        int step = Sheets.Count % 6;
        return Commit(board =>
        {
            board.Add(notes, work.Right - 395 - 32 * step, work.Top + 30 + step * 42);
            if (clearDraft) { board.Draft = ""; board.DraftClock = null; board.KeepOriginal = false; board.DraftParts = null; board.DraftMarked = false; board.DraftSource = null; }
        });
    }

    public void Complete(Guid id) => Commit(b => b.Complete(id, DateTime.Now));
    public void Archive(Guid id) => Commit(b => b.Archive(id, DateTime.Now));
    public void ToggleDesktop()
    {
        animateVisibility = true;
        try { Commit(b => b.Hidden = !b.Hidden); }
        finally { animateVisibility = false; }
    }
    public void ToggleTop() => SetAllPinned(!Data.OnTop || Data.PinExceptions > 0);
    public void SetAllPinned(bool value)
    {
        if (Sheets.Values.Any(s => s.Editing && !s.PersistDraft())) return;
        Commit(b => b.SetAllPinned(value));
    }

    public void TogglePin(Guid id)
    {
        var note = Data.Find(id);
        if (note?.Active != true) return;
        if (Sheets.TryGetValue(note.Group, out var sheet) && sheet.Editing && !sheet.PersistDraft()) return;
        Commit(b =>
        {
            b.TogglePin(id);
            var page = b.Find(id);
            if (!page.HasOwnLevel || page.Group == note.Group) return;
            // A newly unpinned page must not disappear under its topmost siblings.
            var work = SystemParameters.WorkArea;
            double w = 344 * b.Zoom + 24, h = 232 * b.Zoom + 24;
            var occupied = b.Active.Where(n => n.Id != id).GroupBy(n => n.Group).Select(g =>
                Sheets.TryGetValue(g.Key, out var window) && window.IsVisible
                    ? new Rect(window.Left, window.Top, window.ActualWidth, window.ActualHeight)
                    : new Rect(g.First().X, g.First().Y, w, h)).ToArray();
            double Overlap(Rect candidate) => occupied.Sum(other =>
            {
                var overlap = Rect.Intersect(candidate, other);
                return overlap.IsEmpty ? 0 : overlap.Width * overlap.Height;
            });
            var choices = new[] { new Point(note.X - w, note.Y), new Point(note.X + w, note.Y),
                new Point(note.X, note.Y + h), new Point(note.X, note.Y - h), work.TopLeft,
                new Point(work.Right - w, work.Top), new Point(work.Left, work.Bottom - h),
                new Point(work.Right - w, work.Bottom - h) };
            var best = choices.Select(p => new Rect(Math.Max(work.Left, Math.Min(p.X,work.Right - w)),
                Math.Max(work.Top,Math.Min(p.Y,work.Bottom - h)), w, h)).OrderBy(Overlap).First();
            page.X = best.Left; page.Y = best.Top;
        });
    }
    public void Focus(Guid? id) => Commit(b => { b.Focus = id; b.Hidden = false; });
    public void Reveal(Guid id)
    {
        if (!Commit(b => b.Reveal(id))) return;
        var active = Data.Find(id);
        if (active != null && Sheets.TryGetValue(active.Group, out var sheet))
        {
            sheet.Activate();
            Arrive(sheet);
        }
    }
    public void Spread(Guid id, double x, double y)
    {
        var screen = SystemParameters.WorkArea;
        Commit(b => b.SpreadOrGather(id, x, y, screen.Width, screen.Height));
    }
    public void Zoom(double value, bool save)
    {
        if (save && !Commit(b => b.Zoom = Board.BoundZoom(value), false)) value = Data.Zoom;
        foreach (var sheet in Sheets.Values.Where(s => s.IsVisible)) sheet.ScalePaper(value);
    }

    public void Refresh()
    {
        var groups = Data.Active.Select(n => n.Group).Distinct().ToArray();
        foreach (var key in Sheets.Keys.Except(groups).ToList())
        {
            Sheets[key].Retire();
            Sheets.Remove(key);
        }
        foreach (var key in groups)
        {
            var stack = Data.Stack(key);
            if (!Sheets.TryGetValue(key, out var sheet)) Sheets[key] = sheet = new SheetWindow(this, key);
            bool focused = Data.Focus.HasValue;
            if (Data.Hidden || (focused && stack.All(n => n.Id != Data.Focus)))
            {
                if (animateVisibility) sheet.DesktopVisibility(false); else sheet.Hide();
                continue;
            }
            if (focused) stack = stack.Where(n => n.Id == Data.Focus).ToArray();
            sheet.Topmost = stack[0].IsOnTop(Data.OnTop);
            sheet.Render(stack);
            sheet.ScalePaper(Data.Zoom);
            sheet.Place(stack[0].X, stack[0].Y);
            if (animateVisibility) sheet.DesktopVisibility(true);
            else if (!sheet.IsVisible) { sheet.Show(); Arrive(sheet); }
            sheet.Place(stack[0].X, stack[0].Y);
        }
        Hub.RefreshList();
        Tray.Refresh();
        CheckAlarm(DateTime.Now);
    }

    private DateTime cycleDay;
    private void UpdateDay(DateTime now)
    {
        if (cycleDay == now.Date) return;
        cycleDay = now.Date;
        if (Data.Active.Any(n => n.Repeat != Repeat.Once && n.Reminder < now.Date))
            Commit(b => b.AdvanceRepeats(now), false);
    }

    private void Tick()
    {
        var now = DateTime.Now;
        if (cycleDay != now.Date) { UpdateDay(now); Refresh(); }
        if ((now - lastTick).Duration().TotalSeconds >= 1 || now.Second != lastTick.Second)
        {
            foreach (var sheet in Sheets.Values.Where(s => s.IsVisible)) sheet.Tick(now);
            lastTick = now;
        }
        CheckAlarm(now);
        Updates.Tick();
    }

    private void CheckAlarm(DateTime now)
    {
        var pending = Data.Active.Where(n => n.NeedsAlert(now)).OrderBy(n => n.Reminder).ToArray();
        var next = pending.FirstOrDefault();
        if (Alert != null && (next == null || !Alert.Matches(next, pending.Length)))
        {
            var old = Alert;
            Alert = null;
            old.Retire();
        }
        if (next == null || Alert != null || Closing) return;
        if (Data.SystemOnly && SystemAlerts.TryShow(next) && Commit(b => b.Dismiss(next.Id, now), false)) return;
        Settings.Preview?.Retire();
        Alert = new AlertWindow(this, next, pending.Length);
        Alert.Show();
        var work = SystemParameters.WorkArea;
        Alert.Place(work.Right - Alert.Width - 7, work.Bottom - Alert.ActualHeight - 8);
        Arrive(Alert);
    }

    public void Quit()
    {
        if (!Hub.PersistDraft() || Sheets.Values.Any(s => !s.PersistDraft())) return;
        Closing = true;
        if (!Testing) SystemAlerts.Schedule(Data);
        Application.Current.Shutdown();
    }

    public void Dispose()
    {
        Closing = true;
        timer.Stop();
        Updates.Dispose();
        Hub.Dispose();
        Tray.Dispose();
    }
}
