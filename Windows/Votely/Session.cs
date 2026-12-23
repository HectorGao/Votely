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
    public readonly Tray Tray;
    public readonly bool Testing;
    public readonly Dictionary<Guid, SheetWindow> Sheets = new();
    public AlertWindow Alert { get; private set; }
    public string KeyWarning;
    public bool Closing { get; private set; }
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(350) };
    private DateTime lastTick;

    public Session(Library file, bool testing)
    {
        File = file;
        Testing = testing;
        Data = file.Read();
        Chinese = Data.Chinese;
        Hub = new HubWindow(this);
        Tray = new Tray(this, !testing);
        if (!Data.TourDone && !Data.Items.Any())
        {
            var when = DateTime.Now;
            var examples = new[]
            {
                new Note { Text = T("按住 Ctrl + Alt + V 说话","Hold Ctrl + Alt + V to speak"), Example = true },
                new Note { Text = T("双击正文修改便签","Double-click to edit this note"), Deadline = when.AddDays(7), Example = true },
                new Note { Text = T("滚动翻页，点圆圈完成","Scroll to flip. Click a circle to finish."), Deadline = when.AddHours(6), Example = true }
            };
            Add(examples);
        }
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
            if (clearDraft) { board.Draft = ""; board.DraftClock = null; board.KeepOriginal = false; }
        });
    }

    public void Complete(Guid id) => Commit(b => b.Complete(id, DateTime.Now));
    public void ToggleDesktop() => Commit(b => b.Hidden = !b.Hidden);
    public void ToggleTop() => Commit(b => b.OnTop = !b.OnTop);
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
                sheet.Hide();
                continue;
            }
            if (focused) stack = stack.Where(n => n.Id == Data.Focus).ToArray();
            sheet.Topmost = Data.OnTop || stack[0].Pinned;
            sheet.Render(stack);
            sheet.ScalePaper(Data.Zoom);
            if (!sheet.IsVisible) { sheet.Show(); Arrive(sheet); }
            sheet.Place(stack[0].X, stack[0].Y);
        }
        Hub.RefreshList();
        Tray.Refresh();
        CheckAlarm(DateTime.Now);
    }

    private void Tick()
    {
        var now = DateTime.Now;
        if ((now - lastTick).Duration().TotalSeconds >= 1 || now.Second != lastTick.Second)
        {
            foreach (var sheet in Sheets.Values.Where(s => s.IsVisible)) sheet.Tick(now);
            lastTick = now;
        }
        CheckAlarm(now);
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
        Alert = new AlertWindow(this, next, pending.Length);
        Alert.Show();
        var work = SystemParameters.WorkArea;
        Alert.Place(work.Right - Alert.Width - 7, work.Bottom - Alert.ActualHeight - 8);
        Arrive(Alert);
    }

    public void Quit()
    {
        if (!Hub.PersistDraft()) return;
        Closing = true;
        Application.Current.Shutdown();
    }

    public void Dispose()
    {
        Closing = true;
        timer.Stop();
        Hub.Dispose();
        Tray.Dispose();
    }
}
