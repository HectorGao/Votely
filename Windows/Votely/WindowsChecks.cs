using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Speech.Recognition;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Votely;

// Invoked on the shipped, standalone EXE with its own temporary data directory.
// Exercise WPF controls, dispatcher, saving, stack gestures and a real timer.
// Do not activate a microphone or take screenshots of the surrounding desktop.
internal static class WindowsChecks
{
    public static async Task Run(Session app, string folder, string output)
    {
        void Log(string text) => File.AppendAllText(Path.Combine(output, "result.txt"), text + Environment.NewLine);
        void Check(bool result, string name)
        {
            if (!result) throw new InvalidOperationException(name);
            Log("OK " + name);
        }
        static void Press(Button button)
        {
            if (!button.IsEnabled) throw new InvalidOperationException("Disabled button");
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));
        }
        async Task Snap(Window window, string name)
        {
            await Task.Delay(320);
            if (window == null || !window.IsVisible) throw new InvalidOperationException("No window " + name);
            window.UpdateLayout();
            // Include the frame margin. Rendering only the card clips the right and bottom shadows.
            int w = (int)Math.Ceiling(window.ActualWidth);
            int h = (int)Math.Ceiling(window.ActualHeight);
            Check(w > 300 && w <= 450 && h >= 96 && h < 800, name + " " + w + "x" + h);
            var bitmap = new RenderTargetBitmap(w * 2, h * 2, 192, 192, PixelFormats.Pbgra32);
            bitmap.Render(window);
            byte[] pixel = new byte[4];
            bitmap.CopyPixels(new Int32Rect(w, h, 1, 1), pixel, 4, 0);
            if (pixel[3] < 128) throw new InvalidOperationException("Empty snapshot " + name);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bitmap));
            using var target = File.Create(Path.Combine(output, name + ".png"));
            encoder.Save(target);
        }

        Log("Windows " + Environment.OSVersion.Version + " CLR " + Environment.Version + " x64 " + Environment.Is64BitProcess);
        Check(Environment.Is64BitProcess, "64-bit process");
        CoreChecks.Run(folder, Log);
        try { Log("Local speech engines: " + string.Join(", ", SpeechRecognitionEngine.InstalledRecognizers().Select(r => r.Culture.Name))); }
        catch (Exception e) { Log("Speech inventory unavailable " + e.GetType().Name); }
        Log("Physical microphone not used");
        UI.Dark = false;
        Check(app.Hub.IsVisible && app.Data.Active.Count() == 3 && app.Sheets.Count == 1 &&
            app.Data.Active.All(n => n.Example && n.Reminder == null), "first launch shows welcome and three silent examples");
        app.Commit(b =>
        {
            b.Chinese = false;
            b.TourDone = true;
            b.Items.RemoveAll(n => n.Example);
        });
        var hub = app.Hub;
        string audio = Environment.GetEnvironmentVariable("VOTELY_TEST_AUDIO");
        bool examples = !string.IsNullOrEmpty(audio) && File.Exists(Path.Combine(audio, "minute.wav"));
        async Task Speak(string name, bool hold = false)
        {
            hub.voice.Fixture = WaveFile.Read(Path.Combine(audio, name + ".wav"));
            hub.voice.HoldFixture = hold;
            hub.Compose(true);
            var timer = Stopwatch.StartNew();
            if (hold)
            {
                while (hub.Recording && hub.voice.PartialCount == 0 && timer.Elapsed.TotalSeconds < 8) await Task.Delay(25);
                hub.EndVoice();
            }
            while (hub.Recording && timer.Elapsed.TotalSeconds < 20) await Task.Delay(25);
            if (hub.voice.LastFailure != null) throw new Exception(hub.voice.LastFailure);
            Log("ASR " + name + " => " + hub.voice.LastTranscript);
            Check(!hub.Recording && hub.voice.PartialCount > 0 && !string.IsNullOrWhiteSpace(hub.voice.LastTranscript),
                "offline incremental and final recognition " + name);
        }
        hub.Welcome();
        await Snap(hub, "welcome");
        hub.Compose();
        hub.Input.Text = "Keep a draft";
        hub.HidePanel();
        Check(app.File.Read().Draft == "Keep a draft", "draft saved on close");
        hub.Compose();
        Check(hub.Input.Text == "Keep a draft", "draft reopened");
        hub.Compose(true);
        Check(!hub.Recording && !hub.Input.IsReadOnly && hub.CaptureStatus == Dictation.Fallback &&
              hub.Input.Text == "Keep a draft", "missing microphone preserves the draft and explains permissions");
        if (!string.IsNullOrEmpty(audio))
        {
            var assets = await Task.Run(() => SpeechAssets.Prepare(folder, false));
            File.WriteAllText(Path.Combine(assets, "tokens.txt"), "simulated damaged cache");
            await Speak("TEST_MEETING_T0000000351", true);
            Check(hub.Input.Text.StartsWith("Keep a draft ") && hub.Input.Text.Contains("价格太高") &&
                  !app.Data.Active.Any() && hub.IsVisible, "cold start repairs the model cache, recognizes Mandarin and appends to an existing draft");
            hub.Input.Text = "Keep a draft";
            hub.voice.Fixture = new short[SpeechDecoder.Rate * 2];
            hub.Compose(true);
            for (int i = 0; hub.Recording && i < 250; i++) await Task.Delay(30);
            Check(!hub.Recording && hub.Input.Text == "Keep a draft" && hub.CaptureStatus == Dictation.NoSpeech, "silence never creates a note");
            hub.voice.Fixture = WaveFile.Read(Path.Combine(audio, "DEV_T0000000000.wav"));
            hub.Compose(true);
            hub.HidePanel();
            await Task.Delay(400);
            Check(!app.Data.Active.Any() && app.File.Read().Draft == "Keep a draft", "cancelled audio cannot overwrite or publish the draft");
            hub.Compose();
        }
        hub.Input.Text = "Pick up a parcel";
        hub.ToggleClock();
        var row = hub.Clock.Alarm;
        var start = DateTime.Now.Date.AddDays(2).AddHours(16);
        row.Enabled.IsChecked = true;
        row.Fill(start);
        await Task.Delay(300);
        var field = row.Fields[4];
        field.Focus();
        await Task.Delay(100);
        if (field.IsKeyboardFocused)
            field.RaiseEvent(new MouseWheelEventArgs(Mouse.PrimaryDevice, Environment.TickCount, 120)
                { RoutedEvent = UIElement.PreviewMouseWheelEvent });
        else { Log("No system focus on hosted worker. Testing the same step handler."); row.Step(4, 1); }
        Check(row.TryRead(out var changed) && changed == start.AddMinutes(1), "minute wheel changes the selected field");
        row.Fill(new DateTime(2028, 2, 29, 12, 35, 0, DateTimeKind.Local));
        row.Step(0, 1);
        Check(row.TryRead(out var leap) && leap.Value.Day == 28 && leap.Value.Month == 2, "leap year adjustment");
        row.Fields[1].Text = "14";
        Check(!row.TryRead(out _), "invalid dates rejected");
        row.Fill(start);
        await Snap(hub, "compose-time");
        hub.Clock.Cycle.SelectedIndex = (int)Repeat.Daily;
        hub.ToggleClock();
        hub.HidePanel();
        var saved = app.File.Read();
        Check(saved.DraftClock?.Reminder == start && saved.DraftClock?.Repeat == Repeat.Daily &&
              !saved.Active.Any() && app.Alert == null, "collapsed time and repeat saved only as a draft");
        hub.Compose();
        Check(hub.Clock.Alarm.TryRead(out var recovered) && recovered == start &&
              hub.Clock.Cycle.SelectedIndex == (int)Repeat.Daily, "restore time draft before pinning");
        hub.Clock.Cycle.SelectedIndex = (int)Repeat.Once;
        Press(hub.SaveButton);
        var first = app.Data.Active.Single();
        Check(first.Reminder == start && app.File.Read().Draft == "" && app.File.Read().DraftClock == null, "save from the tray");
        var paper = app.Sheets[first.Group];
        paper.Edit(first.Id, false);
        paper.BodyInput.Text = "Collect the prototype";
        paper.SaveEdit();
        Check(app.File.Read().Find(first.Id).Text == "Collect the prototype", "inline text edit");
        paper.Edit(first.Id, true);
        paper.Clock.Alarm.Step(3, -1);
        await Snap(paper, "paper-time");
        paper.SaveEdit();
        Check(app.Data.Find(first.Id).Reminder == start.AddHours(-1), "inline time adjustment");
        app.Complete(first.Id);
        hub.Open(true);
        await Snap(hub, "completed");
        var menu = (ContextMenu)ItemsControl.ItemsControlFromItemContainer(hub.DeleteItem);
        menu.IsOpen = true;
        await Task.Delay(180);
        Check(menu.IsVisible && hub.DeleteItem.IsVisible && hub.DeleteItem.IsEnabled, "delete available in completed context menu");
        hub.DeleteItem.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent, hub.DeleteItem));
        menu.IsOpen = false;
        Check(!app.File.Read().Items.Any(), "completed context-menu deletion persisted");
        Press(hub.UndoButton);
        Check(app.Data.History.Single().Id == first.Id && !app.Data.Active.Any(), "undo goes to history only");
        if (examples)
        {
            await Speak("meeting");
            var meeting = app.Data.Active.Single();
            Check(meeting.Text == "开会" && meeting.Deadline == DateTime.Today.AddDays(1).AddHours(15) &&
                meeting.Reminder == meeting.Deadline.Value.AddMinutes(-30), "speech sets an early alarm and a separate deadline");
            app.Complete(meeting.Id);
            await Speak("list", true);
        }
        else
        {
            Log("No reminder recordings supplied. Running typed examples.");
            hub.Compose();
            hub.Input.Text = "十分钟后提醒我取快递，然后买牛奶，最后写周报。";
            Press(hub.SaveButton);
        }
        Check(app.Data.Active.Count() == 3 && app.Data.Active.Count(n => n.Reminder.HasValue) == 1, "live composer splits a Mandarin transcript");
        var group = app.Data.Active.First().Group;
        var set = app.Data.Stack(group);
        Check(set.Select(n => n.Text).SequenceEqual(new[] { "取快递", "买牛奶", "写周报" }) &&
            set[0].Reminder > DateTime.Now.AddMinutes(9.8), "three ordered tasks, only the first is timed");
        foreach (var n in set) app.Complete(n.Id);
        var reference = DateTime.Now;
        var samples = new[] {
            new Note { Text = "Sort the trip photos\nChoose ten to share with family.", Reminder = reference.AddDays(7) },
            new Note { Text = "Mail the postcards", Deadline = reference.AddDays(1) },
            new Note { Text = "Pick up coffee", Reminder = reference.AddMinutes(10) }
        };
        app.Add(samples);
        paper = app.Sheets.Values.Single();
        await Snap(paper, "desktop");
        paper.RaiseEvent(new MouseWheelEventArgs(Mouse.PrimaryDevice, Environment.TickCount, -120)
            { RoutedEvent = UIElement.PreviewMouseWheelEvent });
        Check(paper.Front == samples[1].Id && paper.PageLabel.Text == "2 / 3", "scroll flips to 2 / 3");
        await Snap(paper, "desktop-second");
        paper.Flip(-1);
        Check(paper.PageLabel.Text == "1 / 3", "previous page restores 1 / 3");
        var point = new Point(paper.Left + 65, paper.Top + 27);
        paper.BeginDrag(point);
        foreach (var delta in new[] { -85, 8, -84, 5 }) paper.MoveDrag(new Point(point.X + delta, point.Y));
        paper.FinishDrag(false);
        Check(app.Sheets.Count == 3, "shake spreads three notes");
        app.Zoom(1.25, true);
        Check(app.File.Read().Zoom == 1.25 && app.Sheets.Values.All(w => Math.Abs(w.Width - 454) < 1),
              "one scale resizes and persists across all three notes");
        app.Zoom(1, true);
        Check(app.Sheets.Values.All(w => w.Width == 368), "restore 100% size");
        app.Spread(samples[2].Id, point.X, point.Y);
        Check(app.Data.Stack(app.Data.Find(samples[0].Id).Group).Select(n => n.Id).SequenceEqual(samples.Select(n => n.Id)), "shake restores the order");
        app.Spread(samples[0].Id, 40, 80);
        paper = app.Sheets[app.Data.Find(samples[0].Id).Group];
        var to = app.Sheets[app.Data.Find(samples[1].Id).Group];
        point = new Point(paper.Left + 66, paper.Top + 27);
        paper.BeginDrag(point);
        await Task.Delay(720);
        paper.MoveDrag(new Point(to.Left + 60, to.Top + 70));
        await Task.Delay(450);
        paper.FinishDrag(false);
        Check(app.Sheets.Count == 2, "hold, hover and drop collects a note");
        app.Focus(samples[2].Id);
        Check(app.Sheets.Values.Count(s => s.IsVisible) == 1, "focus one note");
        app.Focus(null);
        app.Tray.Click(false);
        Check(hub.IsVisible && !app.Data.Hidden, "normal tray click opens the list");
        await Snap(hub, "library");
        hub.Settings();
        await Snap(hub, "settings");
        hub.HidePanel();
        app.ToggleTop();
        Check(app.Sheets.Values.All(s => !s.Topmost), "global pin off");
        app.ToggleTop();
        app.Tray.Click(true);
        Check(app.Data.Hidden && app.Sheets.Values.All(s => !s.IsVisible), "Alt-click hides all notes");
        app.Tray.Click(true);
        Check(!app.Data.Hidden && app.Sheets.Values.All(s => s.IsVisible), "Alt-click restores notes");
        UI.Dark = true;
        app.Commit(b => b.Chinese = true);
        var localized = new[] {
            new Note { Text = "整理旅行照片\n选出十张，寄给家人。", Reminder = DateTime.Now.AddDays(7) },
            new Note { Text = "寄出明信片", Deadline = DateTime.Now.AddDays(1) },
            new Note { Text = "出门取咖啡", Reminder = DateTime.Now.AddMinutes(10) }
        };
        app.Add(localized);
        await Snap(app.Sheets[app.Data.Find(localized[0].Id).Group], "desktop-zh");
        hub.Settings();
        await Snap(hub, "settings-zh-dark");
        hub.HidePanel();
        UI.Dark = false;
        app.Commit(b => b.Chinese = false);
        if (examples) await Speak("minute", true);
        else
        {
            hub.Compose();
            hub.Input.Text = "一分钟后提醒我喝水";
            Press(hub.SaveButton);
        }
        var watch = Stopwatch.StartNew();
        var water = app.Data.Active.Single(n => n.Text == "喝水");
        Check((water.Reminder.Value - DateTime.Now).TotalSeconds > 57, "the clock starts at save");
        if (!examples) app.Commit(b => b.Find(water.Id).Text = "Drink water");
        app.Tray.Click(true);
        await Task.Delay(1000);
        Check(app.Alert == null && app.Data.Hidden, "no early popup");
        while (app.Alert == null && watch.Elapsed.TotalSeconds < 70) await Task.Delay(100);
        double seconds = watch.Elapsed.TotalSeconds;
        Check(app.Alert?.NoteId == water.Id && app.Alert.IsVisible && app.Data.Hidden &&
            seconds >= 59 && seconds < 70, $"actual hidden-desktop reminder after {seconds:F2}s");
        await Snap(app.Alert, "reminder");
        Press(app.Alert.Snooze);
        Check(app.Alert == null && app.File.Read().Find(water.Id).Reminder > DateTime.Now.AddMinutes(9.8), "snooze saved");
        app.Commit(b => b.Find(water.Id).Reminder = DateTime.Now.AddSeconds(-2));
        Check(app.Alert != null, "overdue alert delivered");
        Press(app.Alert.Done);
        Check(app.Alert == null && app.File.Read().Find(water.Id).Completed.HasValue, "done on alert");
        Log("PASS Windows desktop checks");
    }
}
