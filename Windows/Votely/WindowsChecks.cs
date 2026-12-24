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
            Check(w > 300 && w <= 808 && h >= 96 && h < 800, name + " " + w + "x" + h);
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

        // CryptoKit fixture signed with a disposable, unrelated test key.
        var key = Convert.FromBase64String("HcqgaBeGcumRCO7d1K6+8cuE0MsqAI0xuh2oJ1mVa+c=");
        const string envelope = "Votely/Windows/x64/v1\n0.9.1\n22\n" +
            "02b84c03e4c60f49906b310ede00a71e356bd435e39fd59b42a5cee2b8cd77e4\n" +
            "1ixGLRdVc9RCjluWX865cO7nwoZGQbxXPfgV5LFQWxpymqpTElr/Xr5Pw4dWY2RBRr+JLhT8NTz3895RNqXCAQ==\n";
        var update = ReleaseInfo.Verify(envelope, key);
        var incoming = Path.Combine(folder, "incoming.test");
        var installed = Path.Combine(folder, "current.test");
        File.WriteAllText(incoming, "Votely upgrade fixture");
        File.WriteAllText(installed, "previous binary");
        Check(update.Matches(incoming) && !update.Matches(installed) && update.Asset == "Votely-0.9.1-Windows-x64.exe",
            "standalone EXE verifies a signed release and checks the payload");
        bool Rejects(Action action)
        {
            try { action(); return false; }
            catch (InvalidDataException) { return true; }
        }
        Check(Rejects(() => ReleaseInfo.Read(envelope)) &&
            Rejects(() => ReleaseInfo.Verify(envelope.Replace("0.9.1", "9.9.9"), key)), "reject unrelated signer and changed metadata");
        WindowsUpdate.Replace(incoming, installed);
        Check(update.Matches(installed) && File.ReadAllText(installed + ".previous") == "previous binary",
            "updater keeps the previous version on disk");
        try { Log("Local speech engines: " + string.Join(", ", SpeechRecognitionEngine.InstalledRecognizers().Select(r => r.Culture.Name))); }
        catch (Exception e) { Log("Speech inventory unavailable " + e.GetType().Name); }
        Log("Physical microphone not used");
        UI.Dark = false;
        Check(app.Guide.IsVisible && app.Data.Active.Count() == 3 && app.Sheets.Count == 1 &&
            app.Data.Active.All(n => n.Example && n.Reminder == null), "first launch shows welcome and three silent examples");
        app.Commit(b =>
        {
            b.Chinese = false;
            b.TourDone = true;
            b.Items.RemoveAll(n => n.Example);
        });
        if (Environment.GetEnvironmentVariable("VOTELY_TEST_NOTIFICATIONS") == "1")
        {
            var service = app.SystemAlerts;
            Log("Notification host · interactive " + Environment.UserInteractive + " · explorer " + Process.GetProcessesByName("explorer").Length);
            var enabled = service.Enable();
            if (!enabled)
            {
                Log("Initial registration · " + service.LastFailure);
                await Task.Delay(1800);
                enabled = service.Enable();
            }
            if (enabled)
            {
                try
                {
                    var isolated = new Board { SystemReminders = true };
                    var soon = new Note { Text = "Reminder & <sample>", Reminder = DateTime.Now.AddSeconds(5).AddTicks(17) };
                    var later = new Note { Text = "Later", Reminder = DateTime.Now.AddHours(2) };
                    isolated.Add(new[] { soon, later }, 1, 1);
                    var disk = new Library(Path.Combine(folder, "notification-check"));
                    disk.Write(isolated);
                    Check(service.Schedule(isolated) == 2, "Windows stores both scheduled notifications · " + service.LastFailure);
                    await Task.Delay(14000);
                    var reopened = disk.Read();
                    service.Resume(reopened);
                    Check(reopened.Find(soon.Id).Acknowledged && !reopened.Find(later.Id).Acknowledged,
                        "Windows delivered only the first scheduled alert and resume prevents a duplicate · " + service.LastFailure);
                }
                finally { service.Resume(); }
                Check(service.LastFailure == null, "clear scheduled test notification");
            }
            else Log("SKIP system notifications unavailable here · " + service.LastFailure);
        }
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
        var guide = app.Guide;
        guide.Dismiss();
        hub.Welcome();
        await Snap(guide, "welcome");
        Press(guide.Example);
        Check(app.Data.Active.Single().Reminder > DateTime.Now.AddSeconds(55), "tutorial pins a real one-minute test");
        Press(guide.Undo);
        Check(!app.Data.Active.Any(),"tutorial undo removes only this trial");
        Press(guide.Next);
        Press(guide.Example);
        Check(app.Data.Active.Count() == 3 && app.Data.Active.Count(n => n.Reminder != null) == 1, "guide splits three tasks");
        await Snap(guide,"guide-split");
        Press(guide.Undo);
        if (examples)
        {
            hub.voice.Fixture = WaveFile.Read(Path.Combine(audio, "list.wav"));
            hub.voice.HoldFixture = false;
            Press(guide.MicrophoneButton);
            var timer = Stopwatch.StartNew();
            while (guide.Capturing && timer.Elapsed.TotalSeconds < 20) await Task.Delay(30);
            Log("ASR tutorial => " + hub.voice.LastTranscript);
            Check(!guide.Capturing && app.Data.Active.Count() == 3 && app.Data.Active.Count(n => n.Reminder != null) == 1,
                "onboarding captures and splits streamed Mandarin");
            Press(guide.Undo);
            Check(!app.Data.Active.Any(), "undo the tutorial speech and its alarm");
        }
        Press(guide.Next);
        await Snap(guide,"guide-stack");
        Press(guide.Next);
        Press(guide.Toggle);
        Check(app.Data.Hidden,"guide toggles the actual desktop");
        Press(guide.Next);
        Check(!app.Data.Hidden && !guide.IsVisible && app.File.Read().TourDone,"guide finishes with visible desktop");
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
            Check(hub.Input.Text.StartsWith("Keep a draft") && hub.Input.Text.Contains("价格太高") &&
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
        row.CalendarAt(row.Fields[2]);
        row.CalendarView.SelectedDate = start.Date.AddDays(1);
        Check(row.TryRead(out var dateChange) && dateChange == start.AddDays(1), "calendar preserves time while changing day");
        row.Fill(start);
        hub.Clock.Due.Enabled.IsChecked = true;
        hub.Clock.Due.Fill(start.AddDays(1));
        hub.Clock.DayOnly.IsChecked = true;
        Check(hub.Clock.Snapshot().Deadline == start.Date.AddDays(2) && hub.Clock.Snapshot().AllDay, "date-only ends after the selected day");
        hub.Clock.DayOnly.IsChecked = false;
        hub.Clock.Due.Fill(start.AddHours(-1));
        Check(!hub.Clock.ReadInto(new Note(),"Invalid",out _), "do not save a reminder after the deadline");
        hub.Clock.Due.Enabled.IsChecked = false;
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
        hub.Compose();
        hub.Input.Text = "十分钟后提醒我取快递，然后买牛奶，最后写周报";
        Check(hub.SplitView != null, "editable split preview");
        hub.SplitView.FieldAt(1).Text = "买燕麦奶";
        await Snap(hub,"split-edited");
        hub.HidePanel();
        Check(app.File.Read().DraftParts?[1].Text == "买燕麦奶" && !app.Data.Active.Any(), "store edited rows without scheduling a draft");
        hub.Compose();
        Check(hub.SplitView.FieldAt(1).Text == "买燕麦奶", "reload edited split preview");
        Press(hub.SaveButton);
        var revised = app.Data.Active.ToArray();
        Check(revised.Length == 3 && revised[0].Reminder.HasValue && revised[1].Text == "买燕麦奶" &&
              !revised[1].Reminder.HasValue && app.Data.DraftParts == null, "editing row two preserves the reminder on row one");
        var chosenId = revised[1].Id;
        var originGroup = revised[0].Group;
        var baseIds = app.Data.Stack(originGroup).Select(n => n.Id).ToArray();
        bool ShowsPin(Button button, bool state) =>
            System.Windows.Automation.AutomationProperties.GetName(button) == UI.PinAction(state);
        hub.Open();
        Check(app.Data.OnTop && app.Sheets[originGroup].Topmost && ShowsPin(app.Sheets[originGroup].PinButton, true) &&
              hub.NotePins.Count == 3 && hub.NotePins.Values.All(button => ShowsPin(button, true)), "global pin is shown on cards and in the overview");
        Press(hub.NotePins[chosenId]);
        var separate = app.Sheets[app.Data.Find(chosenId).Group];
        Check(app.Sheets.Count == 2 && !separate.Topmost && app.Sheets[originGroup].Topmost &&
              app.File.Read().PinExceptions == 1 && app.Data.OnTop && hub.IsVisible &&
              ShowsPin(separate.PinButton, false) && ShowsPin(hub.NotePins[chosenId], false), "unpin just one page via the overview");
        await Snap(hub, "pins-mixed");
        await Snap(separate, "pin-off");
        Press(hub.AllPins);
        Check(app.Sheets.Count == 1 && app.Data.OnTop && app.Data.PinExceptions == 0 &&
              app.Data.Stack(originGroup).Select(n => n.Id).SequenceEqual(baseIds) &&
              hub.NotePins.Values.All(button => ShowsPin(button, true)), "mixed pin control restores every note in order");
        Press(hub.AllPins);
        Check(!app.Data.OnTop && !app.Sheets[originGroup].Topmost && ShowsPin(app.Sheets[originGroup].PinButton, false),
              "turning all off updates the desktop button");
        Press(hub.NotePins[chosenId]);
        Check(app.Sheets.Count == 2 && app.Data.Find(chosenId).Pinned && app.Sheets.Values.Count(s => s.Topmost) == 1,
              "pinning one card leaves its siblings together");
        Press(hub.AllPins);
        Check(app.Sheets.Values.All(s => s.Topmost) && hub.NotePins.Values.All(button => ShowsPin(button, true)),
              "global pin lights all individual controls");
        Press(app.Sheets[app.Data.Find(chosenId).Group].PinButton);
        Check(!app.Data.Find(chosenId).Pinned && !app.Sheets[app.Data.Find(chosenId).Group].Topmost &&
              ShowsPin(hub.NotePins[chosenId], false), "one desktop click unpins even a previously pinned note");
        Press(hub.NotePins[chosenId]);
        Check(app.Sheets.Count == 1 && app.Data.Find(chosenId).Group == originGroup, "pinning again returns to the original stack");
        Press(app.Sheets[originGroup].PinButton);
        Check(app.Sheets.Count == 2 && !app.Sheets[app.Data.Find(baseIds[0]).Group].Topmost &&
              app.Sheets[originGroup].Topmost, "desktop unpin separates only the front page");
        Press(hub.AllPins);
        app.ToggleDesktop();
        await Task.Delay(330);
        Press(hub.NotePins[chosenId]);
        Check(app.Data.Hidden && app.Sheets.Values.All(w => !w.IsVisible) && app.Data.PinExceptions == 1,
              "pinning from the overview keeps a hidden desktop hidden");
        Press(hub.NotePins[chosenId]);
        app.ToggleDesktop();
        await Task.Delay(330);
        Check(app.Sheets.Count == 1 && app.Sheets[originGroup].Topmost && app.Sheets[originGroup].IsVisible &&
              app.Data.Stack(originGroup).Select(n => n.Id).SequenceEqual(baseIds), "restored desktop keeps level and stack");
        hub.HidePanel();
        app.Archive(revised[1].Id);
        Check(app.Data.Archived.Count() == 1 && app.Data.History.Count() == 1, "archived and completed notes remain distinct");
        app.Commit(b => b.Restore(revised[1].Id, DateTime.Now));
        foreach (var n in revised) app.Complete(n.Id);

        app.ChangeLanguage(true);
        var jan8 = new DateTime(DateTime.Now.Year + 1, 1, 8, 0, 0, 0, DateTimeKind.Local);
        var rawDate = jan8.Year + "年1月8号要做ppt汇报";
        hub.Compose();
        hub.Input.Text = rawDate;
        await Snap(hub, "typed-preview");
        Press(hub.SaveButton);
        var written = app.File.Read().Active.Single();
        Check(written.Text == "做ppt汇报" && written.Original == rawDate && written.Reminder == jan8.AddHours(9) &&
            written.AllDay && written.DisplayDeadline?.Date == jan8, "typed date sets the reminder and all-day deadline on disk");
        paper = app.Sheets[written.Group];
        await Snap(paper, "typed-paper");
        paper.Edit(written.Id, false);
        paper.BodyInput.Text = jan8.Year + "年1月12日做汇报";
        paper.SaveEdit();
        Check(app.Data.Find(written.Id).Reminder == jan8.AddHours(9), "editing a timed title never changes the chosen time");
        app.Complete(written.Id);
        hub.Compose();
        hub.Input.Text = "准备讲稿";
        Press(hub.SaveButton);
        var plain = app.Data.Active.Single();
        paper = app.Sheets[plain.Group];
        paper.Edit(plain.Id, false);
        paper.BodyInput.Text = rawDate;
        await Snap(paper, "typed-inline");
        paper.SaveEdit();
        var inline = app.Data.Find(plain.Id);
        Check(inline.AllDay && inline.Text == written.Text && inline.Reminder == written.Reminder &&
            inline.Deadline == written.Deadline, "inline editor recognizes the same calendar task");
        app.Complete(plain.Id);
        hub.Compose();
        hub.Input.Text = "汇报原文";
        Press(hub.SaveButton);
        var literal = app.Data.Active.Single();
        paper = app.Sheets[literal.Group];
        paper.Edit(literal.Id, false);
        paper.BodyInput.Text = rawDate;
        Check(paper.KeepText.Visibility == Visibility.Visible, "inline date suggestion can be dismissed");
        Press(paper.KeepText);
        paper.SaveEdit();
        var textOnly = app.File.Read().Active.Single();
        Check(textOnly.Text == rawDate && textOnly.Edge == null, "keep text saves the full date without scheduling");
        app.Complete(literal.Id);
        hub.Compose();
        hub.Input.Text = rawDate;
        hub.ToggleClock();
        Check(hub.Input.Text == "做ppt汇报" && hub.Clock.Snapshot()?.Deadline == jan8.AddDays(1), "open recognized calendar date in clock");
        hub.Clock.Alarm.Fill(jan8.AddHours(10));
        Press(hub.SaveButton);
        var adjusted = app.Data.Active.Single();
        Check(adjusted.Reminder == jan8.AddHours(10) && adjusted.Original == rawDate, "manually chosen reminder takes priority");
        app.Complete(adjusted.Id);
        app.ChangeLanguage(false);
        hub.Compose();
        hub.Input.Text = jan8.Year + "-01-08 Present the slides";
        await Snap(hub, "typed-en");
        Press(hub.SaveButton);
        var englishTask = app.Data.Active.Single();
        Check(englishTask.Text == "Present the slides" && englishTask.AllDay && englishTask.Reminder == jan8.AddHours(9),
            "typed ISO calendar date and English task");
        await Snap(app.Sheets[englishTask.Group], "typed-paper-en");
        app.Complete(englishTask.Id);
        if (examples)
        {
            hub.Compose();
            hub.Input.Text = "交稿";
            await Speak("before", true);
            var proposed = hub.Clock?.Snapshot();
            var due = DateTime.Today.AddDays(1).AddHours(17);
            Check(hub.IsVisible && hub.Input.Text == "交稿" && proposed?.Reminder == due.AddMinutes(-15) &&
                proposed.Deadline == due && !app.Data.Active.Any(), "spoken time adds reminder and deadline without auto-saving an existing task");
            await Snap(hub, "before-preview");
            Press(hub.SaveButton);
            var report = app.File.Read().Active.Single();
            Check(report.Text == "交稿" && report.Reminder == due.AddMinutes(-15) && report.Deadline == due,
                "typed task plus spoken boundary persisted");
            await Snap(app.Sheets[report.Group], "before-paper");
            app.Complete(report.Id);
            await Speak("meeting");
            var meeting = app.Data.Active.Single();
            Check(meeting.Text == "明天下午三点开会" && meeting.Deadline == null &&
                meeting.Reminder == DateTime.Today.AddDays(1).AddHours(14.5), "spoken meeting keeps its start and sets the requested early alarm");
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
        Press(hub.NotePins[samples[1].Id]);
        await Snap(hub, "pins-mixed-en");
        Press(hub.AllPins);
        hub.Settings();
        var settings = app.Settings;
        Check(!hub.IsVisible && settings.IsVisible, "settings have their own window");
        await Snap(settings, "settings");
        settings.Zoom.Value = 1.2;
        Check(Math.Abs(app.File.Read().Zoom - 1.2) < 0.0001, "resize all notes from settings");
        settings.Zoom.Value = 1;
        settings.Select(Preference.Shortcuts);
        await Snap(settings, "settings-keys");
        settings.Select(Preference.Updates);
        await Snap(settings, "settings-updates");
        Press(settings.ToggleInstall);
        Check(app.File.Read().ManualInstall && !app.Data.SkipUpdateChecks, "manual update preference");
        Press(settings.ToggleInstall);
        Press(settings.ToggleCheck);
        Check(!settings.ToggleInstall.IsEnabled && app.Data.SkipUpdateChecks, "stop automatic update checks");
        Press(settings.ToggleCheck);
        settings.Select(Preference.Reminders);
        await Snap(settings, "settings-time");
        int countBeforePreview = app.Data.Items.Count;
        Press(settings.TryCard);
        await Task.Delay(3400);
        Check(settings.Preview?.IsVisible == true && app.Alert == null, "settings preview after three seconds");
        Press(settings.Preview.Done);
        Check(settings.Preview == null && app.Data.Items.Count == countBeforePreview, "preview never writes tasks");
        Press(settings.SwitchLanguage);
        Check(app.Data.Chinese && UI.Chinese, "language applies immediately");
        Press(settings.SwitchLanguage);
        settings.Dismiss();
        app.ToggleTop();
        Check(app.Sheets.Values.All(s => !s.Topmost), "global pin off");
        app.ToggleTop();
        app.Tray.Click(true);
        await Task.Delay(330);
        Check(app.Data.Hidden && app.Sheets.Values.All(s => !s.IsVisible), "Alt-click hides all notes");
        app.Tray.Click(true);
        await Task.Delay(330);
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
        settings.Select(Preference.General);
        await Snap(settings, "settings-zh-dark");
        settings.Select(Preference.Reminders);
        await Snap(settings, "settings-time-zh");
        settings.Dismiss();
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
        app.ChangeLanguage(true);
        var near = DateTime.Now.AddSeconds(68);
        var targetTime = new DateTime(near.Year, near.Month, near.Day, near.Hour, near.Minute, 0, DateTimeKind.Local);
        var dueTime = targetTime.AddMinutes(15);
        hub.Compose();
        hub.Input.Text = dueTime.ToString("yyyy年M月d日 HH:mm", System.Globalization.CultureInfo.InvariantCulture) + " 要做ppt汇报";
        Press(hub.SaveButton);
        var ppt = app.File.Read().Active.Single(n => n.Text == "做ppt汇报");
        Check(ppt.Reminder == targetTime && ppt.Deadline == dueTime && app.Alert == null, "typed event and inferred 15 min reminder");
        while (app.Alert == null && DateTime.Now < targetTime.AddSeconds(5)) await Task.Delay(80);
        Check(app.Alert?.NoteId == ppt.Id && app.Alert.IsVisible && DateTime.Now >= targetTime,
            $"actual typed reminder after {(DateTime.Now - targetTime).TotalSeconds:F2}s past target");
        await Snap(app.Alert, "typed-alert");
        Press(app.Alert.Dismiss);
        var afterDismiss = app.File.Read().Find(ppt.Id);
        Check(app.Alert == null && afterDismiss.Edge == dueTime && !afterDismiss.NeedsAlert(dueTime), "dismiss keeps the typed deadline with no second alert");
        Log("PASS Windows desktop checks");
    }
}
