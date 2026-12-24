using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Text;

namespace Votely;

internal enum Repeat { Once, Daily, Weekdays, Weekly }
internal enum Appearance { System, Light, Dark }
internal enum Section { Now, Today, Later, Tasks, Notes }
internal enum Scale { None, Days, Hours, Minutes, Due }

[DataContract]
internal sealed class Note
{
    [DataMember] public Guid Id = Guid.NewGuid();
    [DataMember] public Guid Group;
    [DataMember] public int Order;
    // Flipping rotates the visible order, while the ordinal on the paper stays fixed.
    [DataMember] public int Slot;
    [DataMember] public Guid? Spread;
    [DataMember] public int OriginalOrder;
    [DataMember] public double X, Y;
    [DataMember] public bool Pinned; // Manual pin in older boards too.
    [DataMember(EmitDefaultValue = false)] public bool DesktopOnly;
    public bool HasOwnLevel => Pinned || DesktopOnly;
    public bool IsOnTop(bool allPinned) => Pinned || (allPinned && !DesktopOnly);
    [DataMember] public Guid? HomeGroup;
    [DataMember] public int? DemoSlot;
    [DataMember] public string BodyDraft;
    [DataMember] public Note TimeDraft;
    [DataMember] public string Text = "";
    [DataMember] public DateTime? Reminder, Deadline, Completed, Regular;
    [DataMember] public Repeat Repeat;
    [DataMember] public bool Acknowledged;
    [DataMember] public bool Example;
    [DataMember] public bool HasSuccessor;
    [DataMember] public Guid? Successor;
    [DataMember] public bool AllDay;
    [DataMember] public bool Marked;
    [DataMember] public bool Shelved;
    [DataMember] public string Original = null;
    [DataMember] public int? LeadMinutes;
    [DataMember] public DateTime[] Choices;
    [DataMember] public bool AlarmChoice;
    [DataMember] public bool NeedsTime;
    [DataMember] public bool TimeOnly;
    [DataMember] public string ChoiceText;
    [DataMember] public DateTime? ChoiceDayEnd;
    public DateTime DisplayChoice(int index) => Choices[index].AddMinutes(ChoiceOffsets?[index] ?? LeadMinutes ?? 0);

    public DateTime? DisplayDeadline => AllDay ? Deadline?.AddSeconds(-1) : Deadline;
    public bool Task => Marked || Reminder.HasValue || Deadline.HasValue;

    public Note() { Group = Id; }
    public Note Copy() => (Note)MemberwiseClone();
    public Section SectionAt(DateTime now)
    {
        if (Deadline <= now || (Reminder <= now && !Acknowledged)) return Section.Now;
        if (DisplayDeadline?.Date == now.Date || Reminder?.Date == now.Date) return Section.Today;
        if (Deadline.HasValue || Reminder.HasValue) return Section.Later;
        return Marked ? Section.Tasks : Section.Notes;
    }

    public bool Unchanged(Note original) => Active && Text == original.Text && Group == original.Group &&
        Marked == original.Marked && X == original.X && Y == original.Y && Pinned == original.Pinned && DesktopOnly == original.DesktopOnly &&
        Reminder == original.Reminder && Repeat == original.Repeat && Deadline == original.Deadline &&
        AllDay == original.AllDay && BodyDraft == null && TimeDraft == null;

    public void UseChoice(int index)
    {
        var time = Choices[index];
        var lead = ChoiceOffsets?[index] ?? LeadMinutes;
        var title = string.IsNullOrEmpty(ChoiceText) ? Text : ChoiceText;
        if (title != Text) Original ??= Text;
        var end = ChoiceDayEnd;
        Edit(title, AlarmChoice ? time : null, AlarmChoice ? time.AddMinutes(lead ?? 0) : time, Repeat.Once);
        if (AlarmChoice && !lead.HasValue) Deadline = null;
        if (end.HasValue) { AllDay = true; Deadline = end; }
        LeadMinutes = lead;
        ChoiceOffsets = null;
    }
    [DataMember] public int?[] ChoiceOffsets;
    public bool Active => !Completed.HasValue;
    public bool NeedsAlert(DateTime now) => Active && !Acknowledged && Reminder <= now;
    public string Title => Text.Split('\n')[0].Trim();
    public DateTime? Edge => Deadline.HasValue && (!Reminder.HasValue || Acknowledged || Deadline <= Reminder)
        ? Deadline : Reminder;
    public bool AlarmEdge => Edge.HasValue && Edge == Reminder && !Acknowledged;

    public void Edit(string text, DateTime? reminder, DateTime? deadline, Repeat repeat)
    {
        if (string.IsNullOrWhiteSpace(text)) throw new ArgumentException(nameof(text));
        Text = text.Trim();
        if (reminder != Reminder || repeat != Repeat) { Acknowledged = false; Regular = null; LeadMinutes = null; }
        NeedsTime = TimeOnly = false; Choices = null; ChoiceText = null; ChoiceDayEnd = null;
        if (deadline != Deadline) AllDay = false;
        Reminder = reminder;
        Deadline = deadline;
        Repeat = Reminder.HasValue ? repeat : Repeat.Once;
        Example = false;
        BodyDraft = null;
        TimeDraft = null;
    }

    // Keep the original wall-clock time after a snooze, including across weekends.
    public void Advance(DateTime now)
    {
        if (!Reminder.HasValue || Repeat == Repeat.Once) return;
        DateTime previous = Regular ?? Reminder.Value;
        var step = Repeat == Repeat.Weekly ? 7 : 1;
        var jumps = Math.Max(1, (now.Date - previous.Date).Days / step);
        var next = previous.AddDays(step * jumps);
        while (next <= now || (Repeat == Repeat.Weekdays && Weekend(next))) next = next.AddDays(step);
        if (Deadline.HasValue) Deadline = Deadline.Value.AddDays((next.Date - previous.Date).Days);
        Reminder = next;
        Regular = null;
        Acknowledged = false;
    }

    public static bool Weekend(DateTime day) => day.DayOfWeek == DayOfWeek.Saturday || day.DayOfWeek == DayOfWeek.Sunday;
}

// The same absolute scale as the Mac paper edge, including the one-hour and one-day stops.
internal static class Countdown
{
    public static Scale Level(DateTime? time, DateTime now)
    {
        if (!time.HasValue) return Scale.None;
        double s = (time.Value - now).TotalSeconds;
        return s <= 0 ? Scale.Due : s <= 3600 ? Scale.Minutes : s <= 86400 ? Scale.Hours : Scale.Days;
    }

    public static double Fraction(double s)
    {
        if (s <= 0) return 0;
        if (s <= 60) return .04 * s / 60;
        if (s <= 600) return .04 + .10 * (s - 60) / 540;
        if (s <= 3600) return .14 + .18 * (s - 600) / 3000;
        if (s <= 86400) return .32 + .32 * Math.Log(s / 3600) / Math.Log(24);
        if (s <= 604800) return .64 + .30 * Math.Log(s / 86400) / Math.Log(7);
        return 1 - .06 * 604800 / s;
    }

    public static string Short(double seconds, bool zh)
    {
        if (seconds <= 0) return zh ? "已到点" : "Due";
        if (seconds < 60) return Math.Ceiling(seconds) + (zh ? " 秒" : "s");
        int minutes = (int)Math.Ceiling(seconds / 60);
        if (minutes < 60) return minutes + (zh ? " 分钟" : "m");
        if (minutes < 1440) return minutes / 60 + (zh ? " 小时" : "h")
            + (minutes % 60 == 0 ? "" : " " + minutes % 60 + (zh ? " 分" : "m"));
        return minutes / 1440 + (zh ? " 天" : "d")
            + (minutes / 60 % 24 == 0 ? "" : " " + minutes / 60 % 24 + (zh ? " 小时" : "h"));
    }
}

[DataContract]
internal sealed class Board
{
    [DataMember] public List<Note> Items = new();
    [DataMember] public bool Hidden;
    [DataMember] public bool OnTop = true;
    [DataMember] public double Zoom = 1;
    [DataMember] public Guid? Focus;
    [DataMember] public bool Chinese = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh";
    [DataMember] public string Draft = "";
    [DataMember] public Note DraftClock;
    [DataMember] public bool KeepOriginal;
    [DataMember] public bool TourDone;
    [DataMember] public bool DraftMarked = false;
    [DataMember] public string DraftSource = null;
    [DataMember] public Note[] DraftParts = null;
    [DataMember] public Appearance Theme = Appearance.System;
    [DataMember] public bool SystemReminders = false;
    [DataMember] public bool SystemOnly = false;
    [DataMember] public bool SkipUpdateChecks = false;
    [DataMember] public bool ManualInstall = false;

    public IEnumerable<Note> Active => Items.Where(n => n.Active);
    public IEnumerable<Note> History => Items.Where(n => !n.Active && !n.Shelved).OrderByDescending(n => n.Completed);
    public IEnumerable<Note> Archived => Items.Where(n => !n.Active && n.Shelved).OrderByDescending(n => n.Completed);
    public Note Find(Guid id) => Items.FirstOrDefault(n => n.Id == id);
    public Note[] Stack(Guid group) => Active.Where(n => n.Group == group).OrderBy(n => n.Order).ToArray();

    public Board Copy()
    {
        var next = (Board)MemberwiseClone();
        next.DraftClock = DraftClock?.Copy();
        next.DraftParts = DraftParts?.Select(n => n.Copy()).ToArray();
        next.Items = Items.Select(n => n.Copy()).ToList();
        return next;
    }

    public void Add(IEnumerable<Note> notes, double left, double top)
    {
        int index = 0;
        Guid group = Guid.NewGuid();
        foreach (var template in notes)
        {
            Note note = template.Copy();
            note.Group = group; note.Order = note.Slot = index++;
            note.X = left; note.Y = top;
            Items.Add(note);
        }
        if (index > 0) { Focus = null; Hidden = false; }
    }

    public void ShowExamples(string[] titles, double x, double y)
    {
        foreach (var old in Items.Where(n => n.Example).ToArray())
        {
            if (old.BodyDraft != null || old.TimeDraft != null) old.Example = false;
            else Items.Remove(old);
        }
        Add(titles.Select((title, index) => new Note { Text = title, DemoSlot = index, Example = true }), x, y);
    }

    public int PinExceptions => Active.Count(n => n.DesktopOnly);

    public void SetAllPinned(bool enabled)
    {
        foreach (var item in Items.Where(note => note.DesktopOnly))
        {
            item.DesktopOnly = false;
            ReturnToStack(item);
        }
        OnTop = enabled;
    }

    public void TogglePin(Guid id)
    {
        var n = Find(id);
        if (n?.Active != true) return;
        bool pin = !n.IsOnTop(OnTop);
        n.Pinned = pin && !OnTop;
        n.DesktopOnly = !pin && OnTop;
        if (!n.HasOwnLevel) { ReturnToStack(n); return; }

        // One native window per stack. Only the selected page gets a
        // separate window, keeping its slot in the stack it came from.
        n.Spread = null;
        if (n.HomeGroup.HasValue) return;
        bool shared = Stack(n.Group).Length > 1;
        if (shared || Items.Any(item => item.Id != id && (item.Group == n.Group || item.HomeGroup == n.Group)))
        {
            n.HomeGroup = n.Group;
            n.Group = Guid.NewGuid();
            if (shared) { n.X -= 36; n.Y += 40; }
        }
    }

    private void ReturnToStack(Note n)
    {
        if (!n.HomeGroup.HasValue) return;
        n.Group = n.HomeGroup.Value;
        n.HomeGroup = null;
        var sibling = Stack(n.Group).FirstOrDefault(p => p.Id != n.Id);
        if (sibling != null) { n.X = sibling.X; n.Y = sibling.Y; }
    }

    public void Detach(Guid id)
    {
        var n = Find(id);
        if (n?.Active != true || Stack(n.Group).Length < 2) return;
        n.Group = Guid.NewGuid(); n.Order = n.Slot = 0;
        n.X -= 32; n.Y += 46;
        n.Spread = null;
        Reveal(id);
    }

    public int UndoCapture(IEnumerable<Note> created)
    {
        int count = 0;
        foreach (var original in created)
        {
            var n = Find(original.Id);
            if (n != null && n.Unchanged(original)) { Items.Remove(n); count++; }
        }
        return count;
    }

    public void Complete(Guid id, DateTime now)
    {
        Note note = Find(id);
        if (note?.Active != true) return;
        if (note.Repeat != Repeat.Once && note.Reminder.HasValue)
        {
            var next = note.Copy();
            next.Id = Guid.NewGuid();
            next.BodyDraft = null; next.TimeDraft = null;
            next.Advance(now);
            next.Order = Stack(note.Group).Max(n => n.Order) + 1;
            Items.Add(next);
            note.HasSuccessor = true;
            note.Successor = next.Id;
        }
        note.Completed = now;
        if (Focus == id) Focus = null;
    }

    public void Archive(Guid id, DateTime now)
    {
        var n = Find(id);
        if (n?.Active != true) return;
        n.Shelved = true;
        n.Completed = now;
        if (Focus == id) Focus = null;
    }

    public void Restore(Guid id, DateTime now)
    {
        Note note = Find(id);
        if (note?.Completed == null) return;
        note.Shelved = false;
        if (note.Successor.HasValue)
        {
            var next = Find(note.Successor.Value);
            var expected = note.Copy();
            expected.Advance(note.Completed.Value);
            if (next?.Active == true && next.Text == note.Text && next.Group == note.Group &&
                next.X == note.X && next.Y == note.Y && next.Pinned == note.Pinned && next.DesktopOnly == note.DesktopOnly && next.Marked == note.Marked &&
                next.Reminder == expected.Reminder && next.Deadline == expected.Deadline && next.Repeat == expected.Repeat &&
                next.AllDay == expected.AllDay && !next.Acknowledged && next.BodyDraft == null && next.TimeDraft == null)
            {
                Items.Remove(next);
                note.HasSuccessor = false;
            }
            note.Successor = null;
        }
        var siblings = Stack(note.Group);
        if (siblings.Any(other => other.Slot == note.Slot))
            note.Slot = siblings.Max(other => other.Slot) + 1;
        if (siblings.Length > 0) { note.X = siblings[0].X; note.Y = siblings[0].Y; }
        note.Completed = null;
        if (note.HasSuccessor)
        {
            note.Repeat = Repeat.Once;
            note.Regular = null;
            note.Reminder = null;
            note.HasSuccessor = false;
        }
        note.Acknowledged = note.Reminder <= now;
        note.Spread = null;
        Reveal(id);
    }

    public Note DeleteCompleted(Guid id)
    {
        Note n = Find(id);
        if (n?.Completed == null || n.Shelved) return null;
        Items.Remove(n);
        return n;
    }

    public void UndoDeletion(Note n)
    {
        if (n?.Completed != null && !n.Shelved && Find(n.Id) == null) Items.Add(n.Copy());
    }

    public void Snooze(Guid id, DateTime now)
    {
        var n = Find(id);
        if (n?.Active != true || !n.Reminder.HasValue) return;
        if (n.Repeat != Repeat.Once && !n.Regular.HasValue) n.Regular = n.Reminder;
        n.Reminder = now.AddMinutes(10);
        n.Acknowledged = false;
    }

    // Keep the current deadline visible through the rest of the day.
    // On returning after a break, only today's occurrence can be overdue.
    public void AdvanceRepeats(DateTime now)
    {
        foreach (var n in Active.Where(n => n.Repeat != Repeat.Once && n.Reminder < now.Date))
            n.Advance(now.Date.AddTicks(-1));
    }

    // Merge the nearest occurrences so a single daily series cannot crowd
    // other notes out of the Windows notification queue.
    public IEnumerable<Note> Upcoming(DateTime now, int capacity)
    {
        var queue = Active.Where(n => n.Reminder.HasValue).Select(n => n.Copy()).ToList();
        foreach (var item in queue)
        {
            if (!item.Acknowledged && item.Reminder > now) continue;
            if (item.Repeat == Repeat.Once || item.Reminder.Value.Year >= 9998) item.Reminder = null;
            else item.Advance(now);
        }
        for (int i = 0; i < capacity; i++)
        {
            var first = queue.Where(n => n.Reminder > now).OrderBy(n => n.Reminder).FirstOrDefault();
            if (first == null) yield break;
            yield return first.Copy();
            if (first.Repeat == Repeat.Once || first.Reminder.Value.Year >= 9998) queue.Remove(first);
            else first.Advance(first.Reminder.Value);
        }
    }

    public void Dismiss(Guid id, DateTime now)
    {
        var n = Find(id);
        if (n?.NeedsAlert(now) != true) return;
        n.Acknowledged = true;
    }

    public void Reveal(Guid id)
    {
        var n = Find(id);
        if (n?.Active != true) return;
        Hidden = false; Focus = null;
        var stack = Stack(n.Group);
        var front = stack[0];
        var start = Array.IndexOf(stack, n);
        for (int i = 0; i < stack.Length; i++)
        {
            var item = stack[(start + i) % stack.Length];
            item.Order = i;
            item.X = front.X; item.Y = front.Y;
        }
    }

    public void Move(Guid group, double x, double y)
    {
        foreach (var item in Stack(group)) { item.X = x; item.Y = y; }
    }

    public void Collect(Guid group, IEnumerable<Guid> others, double x, double y)
    {
        int order = 0;
        var pages = new[] { group }.Concat(others).Distinct().SelectMany(Stack).ToArray();
        if (pages.Any(n => n.HasOwnLevel)) return;
        foreach (var note in pages)
        {
            note.Group = group; note.Order = note.Slot = order++; note.X = x; note.Y = y; note.Spread = null;
        }
        Focus = null;
    }

    public static double BoundZoom(double zoom) => double.IsNaN(zoom) || double.IsInfinity(zoom) || zoom <= 0 ?
        1 : Math.Min(1.5, Math.Max(.8, zoom));

    public static double Resize(double original, double width, double height, double dx, double dy)
    {
        if (width <= 0 || height <= 0) return BoundZoom(original);
        double projected = (dx * width + dy * height) / (width * width + height * height);
        double next = BoundZoom(Math.Max(.8, original * (1 + projected)));
        return Math.Abs(next - 1) < .012 ? 1 : next;
    }

    public void SpreadOrGather(Guid id, double x, double y, double width, double height)
    {
        var origin = Find(id);
        if (origin?.Active != true || origin.HasOwnLevel) return;
        var stack = Stack(origin.Group);
        if (stack.Length == 1 && origin.Spread.HasValue)
        {
            var original = Active.Where(n => n.Spread == origin.Spread).OrderBy(n => n.OriginalOrder).ToList();
            Collect(original[0].Group, original.Skip(1).Select(n => n.Group), x, y);
        }
        else if (stack.Length > 1)
        {
            var key = Guid.NewGuid();
            double stepX = 350 * Zoom, stepY = 210 * Zoom;
            int columns = Math.Max(1, (int)(width / stepX));
            int rows = Math.Max(1, (int)(height / stepY));
            double left = Math.Max(8, Math.Min(x, width - Math.Min(stack.Length, columns) * stepX));
            double top = Math.Max(8, Math.Min(y, height - Math.Min(rows, Math.Ceiling((double)stack.Length / columns)) * stepY));
            for (int i = 0; i < stack.Length; i++)
            {
                Note note = stack[i];
                note.Spread = key; note.OriginalOrder = i;
                note.Order = note.Slot = 0; note.Group = note.Id;
                note.X = left + i % columns * stepX + i / (columns * rows) * 11;
                note.Y = top + i / columns % rows * stepY + i / (columns * rows) * 24;
            }
        }
    }
}

internal sealed class Library
{
    private readonly string path;
    internal string Folder => Path.GetDirectoryName(path);
    public Library(string folder) { path = Path.Combine(folder, "board.json"); }
    private static DataContractJsonSerializer Codec() => new(typeof(Board),
        new DataContractJsonSerializerSettings { MaxItemsInObjectGraph = 2_000_000 });

    public Board Read()
    {
        if (!File.Exists(path)) return new Board();
        using var stream = File.OpenRead(path);
        var board = (Board)Codec().ReadObject(stream);
        Validate(board);
        return board;
    }

    private static void Validate(Board data)
    {
        if (data?.Items == null || data.Items.Any(n => n == null || string.IsNullOrWhiteSpace(n.Text) ||
            n.Id == Guid.Empty || !Enum.IsDefined(typeof(Repeat), n.Repeat) ||
            !IsCoordinate(n.X) || !IsCoordinate(n.Y)) ||
            data.Items.Select(n => n.Id).Distinct().Count() != data.Items.Count)
            throw new InvalidDataException("The notes file is not valid.");
        data.Zoom = Board.BoundZoom(data.Zoom);
        if (data.Focus.HasValue && data.Find(data.Focus.Value)?.Active != true) data.Focus = null;
    }

    private static bool IsCoordinate(double x) => !double.IsInfinity(x) && !double.IsNaN(x);

    public void Write(Board data)
    {
        Validate(data);
        Directory.CreateDirectory(Path.GetDirectoryName(path));
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        using (var file = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            Codec().WriteObject(file, data);
            file.Flush(true);
        }
        if (File.Exists(path)) File.Replace(temp, path, null);
        else File.Move(temp, path);
    }
}
