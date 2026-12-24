using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using static Votely.UI;

namespace Votely;

// Changes are held in the draft until the entire group can be saved atomically.
internal sealed class SplitPreview
{
    private readonly Note[] notes;
    private readonly TextBox[] fields;
    private readonly WhenEditor[] clocks;
    private readonly Action changed;
    private readonly Border[] hosts;
    internal readonly StackPanel View = Stack();
    internal bool Edited { get; private set; }
    internal TextBox FieldAt(int index) => fields[index];
    internal WhenEditor ClockAt(int index) => clocks[index];

    internal SplitPreview(IList<Note> items, bool restored, Action changed)
    {
        this.changed = changed;
        Edited = restored;
        notes = items.Select(n => n.Copy()).ToArray();
        clocks = new WhenEditor[notes.Length];
        fields = new TextBox[notes.Length];
        hosts = new Border[notes.Length];
        for (int i = 0; i < notes.Length; i++) AddRow(i);
    }

    private void AddRow(int i)
    {
        var n = notes[i];
        var field = fields[i] = Field(n.Text, T($"第 {i + 1} 张便签", $"Note {i + 1}"));
        field.FontSize = 14;
        field.FontWeight = FontWeights.SemiBold;
        field.Padding = new Thickness(4, 4, 4, 4);
        var host = hosts[i] = new Border();
        var timing = Text("", 12, Muted);
        void ShowTime()
        {
            var note = clocks[i] != null ? clocks[i].Snapshot() : notes[i];
            timing.Text = note == null || note.NeedsTime ? T("请核对时间", "Check time") : Times(note);
            timing.Visibility = timing.Text.Length != 0 ? Visibility.Visible : Visibility.Collapsed;
            timing.Foreground = note == null || note.NeedsTime ? Accent : Tone(Countdown.Level(note.Edge,DateTime.Now));
        }
        ShowTime();
        var button = Icon("clock", T("单独修改这张便签的时间","Set time for this note"), () => ToggleTime(i, ShowTime));
        var line = Row(field, button, Text((i + 1).ToString("00"), 11.5, Muted));
        field.TextChanged += (_, _) =>
        {
            Edited = true;
            var parsed = Mandarin.Parse(field.Text, DateTime.Now);
            if (clocks[i] == null && parsed.Edge != null) notes[i] = parsed;
            else
            {
                notes[i].Text = field.Text.Trim();
                notes[i].NeedsTime = parsed.NeedsTime;
                notes[i].TimeOnly = parsed.TimeOnly;
                notes[i].Choices = parsed.Choices;
                notes[i].AlarmChoice = parsed.AlarmChoice;
                notes[i].ChoiceText = parsed.ChoiceText;
                notes[i].ChoiceOffsets = parsed.ChoiceOffsets;
            }
            ShowTime();
            changed();
        };
        View.Children.Add(Pad(Stack(line, timing, host), 9, 7, Surface));
        View.Children.Add(Gap(6));
    }

    private void ToggleTime(int index, Action show)
    {
        bool opening = hosts[index].Child == null;
        foreach (var host in hosts) host.Child = null;
        if (opening)
        {
            if (clocks[index] == null)
            {
                clocks[index] = new WhenEditor(notes[index]);
                clocks[index].Changed += () => { Edited = true; show(); changed(); };
            }
            var view = clocks[index].View;
            hosts[index].Child = Pad(view, 8, 9, Paper);
            Arrive(view);
            view.Dispatcher.BeginInvoke(new Action(() => view.BringIntoView()));
        }
        changed();
    }

    internal Note[] Read(bool save, out string issue)
    {
        var result = new List<Note>();
        issue = null;
        for (int i = 0; i < notes.Length; i++)
        {
            var n = notes[i].Copy();
            if (string.IsNullOrWhiteSpace(n.Text))
            {
                issue = T($"第 {i + 1} 张缺少内容。", $"Enter text for note {i + 1}.");
                return null;
            }
            n.Marked = true;
            if (clocks[i] != null)
            {
                var plan = clocks[i].Snapshot();
                if (plan == null) { issue = T("请核对日期和时间。","Check date and time."); return null; }
                if (save)
                {
                    if (!clocks[i].ReadInto(n,n.Text,out issue)) return null;
                }
                else
                {
                    n.Reminder = plan.Reminder; n.Deadline = plan.Deadline;
                    n.AllDay = plan.AllDay; n.Repeat = plan.Repeat;
                }
            }
            if (save && n.Reminder <= DateTime.Now)
            {
                issue = T($"第 {i + 1} 张的提醒时间已过。", $"The reminder for note {i + 1} is in the past.");
                return null;
            }
            result.Add(n);
        }
        return result.ToArray();
    }
}
