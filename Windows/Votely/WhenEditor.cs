using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Controls.Primitives;
using System.Windows.Markup;
using static Votely.UI;

namespace Votely;

internal sealed class TimeRow
{
    public readonly StackPanel View;
    public readonly CheckBox Enabled;
    public readonly TextBox[] Fields = new TextBox[5];
    private DateTime last;
    internal event Action Changed;
    internal System.Windows.Controls.Calendar CalendarView { get; private set; }
    private Popup popup;
    private readonly bool alarm;
    private readonly StackPanel line;
    private bool changed;
    private static readonly string[] Formats = { "yyyy", "MM", "dd", "HH", "mm" };

    public TimeRow(bool alert, DateTime? value)
    {
        alarm = alert;
        string caption = alert ? T("提醒我", "Remind") : T("最晚完成", "Due");
        string hint = alert ? T("到点弹出提醒卡", "Show an alert at this time") : T("只改变颜色，不弹出提醒", "Set a silent deadline");
        Enabled = new CheckBox { IsChecked = value.HasValue, Foreground = Ink, VerticalContentAlignment = VerticalAlignment.Center,
            Content = H(Mark(alert ? "bell" : "calendar", Muted, 14), Gap(1, 6), Text(caption, 13, Ink, true)) };
        Hint(Enabled, hint);
        line = H();
        var names = new[] { T("年","Year"), T("月","Month"), T("日","Day"), T("小时","Hour"), T("分钟","Minute") };
        for (int i = 0; i < Fields.Length; i++)
        {
            int part = i;
            if (i == 3) line.Children.Add(Gap(1, 14));
            else if (i != 0) line.Children.Add(Pad(Text(i == 4 ? ":" : "/", 13, Muted), 4));
            var box = Field("", caption + " · " + names[i]);
            box.MaxLength = i == 0 ? 4 : 2;
            box.Width = i == 0 ? 54 : 37;
            box.Padding = new Thickness(2,5,2,5);
            box.TextAlignment = TextAlignment.Center;
            box.FontSize = 14;
            box.PreviewMouseLeftButtonDown += (_, e) =>
            {
                Enabled.IsChecked = true;
                if (part < 3 && e.ClickCount >= 2)
                {
                    e.Handled = true;
                    CalendarAt(box);
                    return;
                }
                if (box.IsKeyboardFocused) return;
                e.Handled = true;
                box.Focus();
            };
            box.GotKeyboardFocus += (_, _) => { box.SelectAll(); box.Background = Hover; };
            box.LostKeyboardFocus += (_, _) => box.Background = Surface;
            box.TextChanged += (_, _) =>
            {
                changed = true;
                if (box.IsKeyboardFocused) Enabled.IsChecked = true;
                Changed?.Invoke();
            };
            box.PreviewMouseWheel += (_, e) =>
            {
                if (!box.IsKeyboardFocused || e.Delta == 0) return;
                Step(part, Math.Sign(e.Delta));
                e.Handled = true;
            };
            box.PreviewKeyDown += (_, e) =>
            {
                if (e.Key != Key.Up && e.Key != Key.Down) return;
                Step(part, e.Key == Key.Up ? 1 : -1);
                e.Handled = true;
            };
            Fields[i] = box;
            line.Children.Add(Hint(box, names[i] + T(" · 点选后滚动调整", " · Click and scroll to adjust") +
                (i < 3 ? T("，双击打开日历", ". Double-click for the calendar") : "")));
        }
        var calendar = Icon("calendar", T("选择日期，也可双击日期数字", "Choose a date or double-click a date field"),
            () => CalendarAt(Fields[2]));
        var pad = Pad(Row(line, calendar), 0, 4);
        void Refresh() => pad.Opacity = Enabled.IsChecked == true ? 1 : .58;
        Enabled.Checked += (_, _) => Refresh();
        Enabled.Unchecked += (_, _) => Refresh();
        View = Stack(Enabled, pad);
        Fill(value ?? DateTime.Now.AddMinutes(alert ? 10 : 60));
        Refresh();
    }

    public void Fill(DateTime time)
    {
        last = time;
        for (int i = 0; i < Fields.Length; i++) Fields[i].Text = time.ToString(Formats[i], CultureInfo.InvariantCulture);
        changed = false;
        Changed?.Invoke();
    }

    internal void DateOnly(bool value)
    {
        if (alarm) return;
        for (int i = 5; i < line.Children.Count; i++)
            line.Children[i].Visibility = value ? Visibility.Collapsed : Visibility.Visible;
    }

    internal void CalendarAt(TextBox box)
    {
        Enabled.IsChecked = true;
        var current = TryRead(out var date) && date.HasValue ? date.Value : last;
        if (popup != null) popup.IsOpen = false;
        CalendarView = new System.Windows.Controls.Calendar
        {
            Language = XmlLanguage.GetLanguage(Chinese ? "zh-CN" : "en-US"),
            DisplayDate = current.Date, SelectedDate = current.Date,
            FirstDayOfWeek = Chinese ? DayOfWeek.Monday : DayOfWeek.Sunday,
            DisplayDateStart = new DateTime(1900, 1, 1), DisplayDateEnd = new DateTime(9998, 12, 31)
        };
        popup = new Popup { Child = Pad(CalendarView, 6, 6, Paper), PlacementTarget = box, StaysOpen = false,
            Placement = PlacementMode.Bottom, AllowsTransparency = true, PopupAnimation = PopupAnimation.Fade };
        CalendarView.SelectedDatesChanged += (_, _) =>
        {
            if (!CalendarView.SelectedDate.HasValue) return;
            Fill(DateTime.SpecifyKind(CalendarView.SelectedDate.Value.Date + current.TimeOfDay, DateTimeKind.Local));
            popup.IsOpen = false;
            box.Focus();
        };
        popup.IsOpen = true;
    }

    public void Step(int part, int delta)
    {
        Enabled.IsChecked = true;
        if (!TryRead(out var date) || !date.HasValue) date = last;
        try
        {
            var current = date.Value;
            var next = part switch
            {
                0 => current.AddYears(delta), 1 => current.AddMonths(delta), 2 => current.AddDays(delta),
                3 => current.AddHours(delta), _ => current.AddMinutes(delta)
            };
            if (next.Year >= 1900 && next.Year < 9999 && !TimeZoneInfo.Local.IsInvalidTime(next)) Fill(next);
        }
        catch (ArgumentOutOfRangeException) { Fill(last); }
        Fields[part].SelectAll();
    }

    public bool TryRead(out DateTime? result)
    {
        result = null;
        if (Enabled.IsChecked != true) return true;
        if (!changed) { result = last; return true; }
        var data = new int[5];
        for (int i = 0; i < data.Length; i++)
            if (!int.TryParse(Fields[i].Text, out data[i])) return false;
        if (data[0] < 1900 || data[0] >= 9999) return false;
        try
        {
            var value = new DateTime(data[0], data[1], data[2], data[3], data[4], 0, DateTimeKind.Local);
            if (TimeZoneInfo.Local.IsInvalidTime(value)) return false;
            result = value;
            return true;
        }
        catch (ArgumentOutOfRangeException) { return false; }
    }
}

internal sealed class WhenEditor
{
    public readonly TimeRow Alarm, Due;
    public readonly StackPanel View;
    public readonly ComboBox Cycle;
    public readonly CheckBox DayOnly;
    public event Action Changed;
    private readonly TextBlock advice;
    private readonly WrapPanel shortcuts;
    private readonly int? lead;
    private readonly DateTime? initialReminder, initialDeadline;

    public WhenEditor(Note note)
    {
        Alarm = new TimeRow(true, note.Reminder);
        Due = new TimeRow(false, note.DisplayDeadline);
        lead = note.LeadMinutes;
        initialReminder = note.Reminder;
        initialDeadline = note.Deadline;
        DayOnly = new CheckBox { Content = T("只设日期","Date only"), IsChecked = note.AllDay, Foreground = Ink,
            HorizontalAlignment = HorizontalAlignment.Right, FontSize = 12, VerticalContentAlignment = VerticalAlignment.Center };
        Hint(DayOnly, T("在所选日期结束时截止，不会额外提醒", "Due at the end of the selected day, without an extra alert"));
        Cycle = new ComboBox { Width = 154, ItemsSource = new[] { T("仅一次","Once"), T("每天","Daily"),
            T("工作日","Weekdays"), T("每周","Weekly") }, SelectedIndex = (int)note.Repeat, FontSize = 13,
            Padding = new Thickness(6,4,6,4) };
        AutomationProperties.SetName(Cycle, T("重复提醒","Repeat reminder"));
        var repeat = Row(Text(T("重复","Repeat"), 13, Muted), Cycle);
        shortcuts = new WrapPanel();
        advice = Text("", 12, Muted);
        void Refresh()
        {
            repeat.Visibility = Alarm.Enabled.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
            DayOnly.Visibility = Due.Enabled.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
            Due.DateOnly(DayOnly.IsChecked == true);
            var plan = Snapshot();
            shortcuts.Children.Clear();
            void Quick(string title, Func<DateTime> time)
            {
                var button = Btn(title, () =>
                {
                    var when = time();
                    Alarm.Fill(when);
                    Alarm.Enabled.IsChecked = true;
                    Refresh();
                });
                button.Padding = new Thickness(7, 5, 7, 5);
                shortcuts.Children.Add(button);
            }
            Quick(T("10 分钟后","In 10 min"), () => DateTime.Now.AddMinutes(10));
            if (plan?.Deadline != null && !plan.AllDay)
            {
                var date = plan.Deadline.Value;
                if (date > DateTime.Now.AddMinutes(15)) Quick(T("提前 15 分钟","15 min early"), () => date.AddMinutes(-15));
                if (date > DateTime.Now) Quick(T("截止时提醒","At deadline"), () => date);
            }
            else
            {
                Quick(T("1 天后","In 1 day"), () => DateTime.Now.AddDays(1));
                Quick(T("1 周后","In 1 week"), () => DateTime.Now.AddDays(7));
            }
            string problem = Issue(plan);
            advice.Foreground = problem != null ? Accent : Muted;
            advice.Text = problem ?? (plan?.Reminder != null ? T("到点提醒，截止时间只改变纸边的颜色。","Only the reminder shows an alert.") :
                plan?.Deadline != null ? T("仅设截止，便签会变色，不会弹出提醒。","A deadline colors the paper without an alert.") :
                T("点选数字后滚动调整，双击日期打开日历。","Click a field and scroll. Double-click a date for the calendar."));
            Changed?.Invoke();
        }
        Alarm.Enabled.Checked += (_, _) => Refresh();
        Alarm.Enabled.Unchecked += (_, _) => Refresh();
        Due.Enabled.Checked += (_, _) => Refresh();
        Due.Enabled.Unchecked += (_, _) => Refresh();
        Alarm.Changed += Refresh;
        Due.Changed += Refresh;
        Cycle.SelectionChanged += (_, _) =>
        {
            if ((Repeat)Cycle.SelectedIndex == Repeat.Weekdays && Alarm.TryRead(out var date) && date != null)
            {
                var next = date.Value;
                while (Note.Weekend(next)) next = next.AddDays(1);
                if (next != date)
                {
                    if (Due.TryRead(out var end) && end.HasValue) Due.Fill(end.Value.AddDays((next.Date - date.Value.Date).Days));
                    Alarm.Fill(next);
                }
            }
            Refresh();
        };
        DayOnly.Checked += (_, _) => Refresh();
        DayOnly.Unchecked += (_, _) =>
        {
            if (Due.TryRead(out var date) && date.HasValue) Due.Fill(date.Value.Date.AddHours(17));
            Refresh();
        };
        View = Stack(Alarm.View, repeat, Gap(11), Due.View, DayOnly, Gap(9), shortcuts, Gap(8), advice);
        Refresh();
    }

    public Note Snapshot()
    {
        if (!Alarm.TryRead(out var alarm) || !Due.TryRead(out var due)) return null;
        bool allDay = DayOnly.IsChecked == true && due.HasValue;
        if (allDay) due = due.Value.Date.AddDays(1);
        return new Note { Reminder = alarm, Deadline = due, AllDay = allDay,
            LeadMinutes = alarm == initialReminder && due == initialDeadline ? lead : null,
            Repeat = alarm.HasValue ? (Repeat)Cycle.SelectedIndex : Repeat.Once };
    }

    private string Issue(Note plan)
    {
        if (plan == null) return T("请核对日期和时间。","Check the date and time.");
        if (plan.Reminder > plan.Deadline)
            return T("提醒晚于截止，请调整时间。","Choose a reminder no later than the deadline.");
        if (plan.Reminder <= DateTime.Now)
            return T("提醒时间已过，请选未来的时间。","Choose a future reminder.");
        if (plan.Reminder.HasValue && plan.Repeat == Repeat.Weekdays && Note.Weekend(plan.Reminder.Value))
            return T("工作日提醒需要从周一至周五开始。","Start a weekday reminder on Monday–Friday.");
        return null;
    }

    public bool ReadInto(Note target, string text, out string problem, bool editingExisting = false)
    {
        var plan = Snapshot();
        problem = Issue(plan);
        if (problem != null && (plan == null || !editingExisting || plan.Reminder != target.Reminder || plan.Deadline != target.Deadline || plan.Repeat != target.Repeat))
            return false;
        target.Edit(text, plan.Reminder, plan.Deadline, plan.Repeat);
        target.AllDay = plan.AllDay;
        target.LeadMinutes = plan.LeadMinutes;
        problem = null;
        return true;
    }
}
