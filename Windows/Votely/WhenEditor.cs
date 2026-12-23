using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using static Votely.UI;

namespace Votely;

internal sealed class TimeRow
{
    public readonly StackPanel View;
    public readonly CheckBox Enabled;
    public readonly TextBox[] Fields = new TextBox[5];
    private DateTime last;
    private bool changed;
    private static readonly string[] Formats = { "yyyy", "MM", "dd", "HH", "mm" };

    public TimeRow(bool alert, DateTime? value)
    {
        string caption = alert ? T("提醒我", "Remind") : T("最晚完成", "Due");
        string hint = alert ? T("到点弹出提醒卡", "Show an alert at this time") : T("只改变颜色，不弹出提醒", "Set a silent deadline");
        Enabled = new CheckBox { IsChecked = value.HasValue, Foreground = Ink, VerticalContentAlignment = VerticalAlignment.Center,
            Content = H(Mark(alert ? "bell" : "calendar", Muted, 14), Gap(1, 6), Text(caption, 13, Ink, true)) };
        Hint(Enabled, hint);
        var line = H();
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
            line.Children.Add(Hint(box, names[i] + T(" · 点选后上下滚动调整", " · Click, then scroll to adjust")));
        }
        var pad = Pad(line, 0, 4);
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
    }

    public void Step(int part, int delta)
    {
        Enabled.IsChecked = true;
        if (!TryRead(out var date)) date = last;
        try
        {
            var current = date.Value;
            var next = part switch
            {
                0 => current.AddYears(delta), 1 => current.AddMonths(delta), 2 => current.AddDays(delta),
                3 => current.AddHours(delta), _ => current.AddMinutes(delta)
            };
            if (next.Year >= 1900 && next.Year < 9999) Fill(next);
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

    public WhenEditor(Note note)
    {
        Alarm = new TimeRow(true, note.Reminder);
        Due = new TimeRow(false, note.Deadline);
        Cycle = new ComboBox { Width = 154, ItemsSource = new[] { T("仅一次","Once"), T("每天","Daily"),
            T("工作日","Weekdays"), T("每周","Weekly") }, SelectedIndex = (int)note.Repeat, FontSize = 13,
            Padding = new Thickness(6,4,6,4) };
        AutomationProperties.SetName(Cycle, T("重复提醒","Repeat reminder"));
        var repeat = Row(Text(T("重复","Repeat"), 13, Muted), Cycle);
        void Enable() => repeat.Visibility = Alarm.Enabled.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
        Alarm.Enabled.Checked += (_, _) => Enable();
        Alarm.Enabled.Unchecked += (_, _) => Enable();
        Enable();
        void SetAlarm(DateTime date)
        {
            Alarm.Fill(date);
            Alarm.Enabled.IsChecked = true;
        }
        var early = Btn(T("提前 15 分钟","15 min early"), () =>
        {
            if (Due.TryRead(out var due) && due.HasValue) SetAlarm(due.Value.AddMinutes(-15));
        });
        Due.Enabled.Checked += (_, _) => early.IsEnabled = true;
        Due.Enabled.Unchecked += (_, _) => early.IsEnabled = false;
        early.IsEnabled = Due.Enabled.IsChecked == true;
        View = Stack(Alarm.View, repeat, Gap(12), Due.View, Gap(5),
            H(Btn(T("10 分钟后","In 10 min"), () => SetAlarm(DateTime.Now.AddMinutes(10))), Gap(1,4), early));
    }

    public Note Snapshot()
    {
        if (!Alarm.TryRead(out var alarm) || !Due.TryRead(out var due)) return null;
        return new Note { Reminder = alarm, Deadline = due, Repeat = alarm.HasValue ? (Repeat)Cycle.SelectedIndex : Repeat.Once };
    }

    public bool ReadInto(Note target, string text, out string problem)
    {
        problem = null;
        if (!Alarm.TryRead(out var alarm) || !Due.TryRead(out var due))
            problem = T("请核对日期和时间。","Check the date and time.");
        else if (alarm != target.Reminder && alarm <= DateTime.Now)
            problem = T("提醒时间已过，请选未来的时间。","Choose a future reminder.");
        else if (alarm != null && (Repeat)Cycle.SelectedIndex == Repeat.Weekdays && Note.Weekend(alarm.Value))
            problem = T("工作日提醒需要从周一至周五开始。","Start a weekday reminder on Monday–Friday.");
        else target.Edit(text, alarm, due, (Repeat)Cycle.SelectedIndex);
        return problem == null;
    }
}
