using System;
using System.IO;
using System.Linq;

namespace Votely;

internal static class CoreChecks
{
    public static void Run(string folder, Action<string> log)
    {
        int count = 0;
        void Check(bool condition, string message)
        {
            if (!condition) throw new InvalidOperationException("FAIL " + message);
            count++;
            log("OK " + message);
        }
        DateTime now = new(2026, 12, 18, 9, 0, 0, DateTimeKind.Local); // Friday
        Note One(string input) => Mandarin.Split(input, now).Single();
        var series = Mandarin.Split("十分钟后提醒我取快递，然后买牛奶，最后写周报。", now);
        Check(series.Select(n => n.Text).SequenceEqual(new[] { "取快递", "买牛奶", "写周报" }), "spoken list");
        Check(series[0].Reminder == now.AddMinutes(10) && series.Skip(1).All(n => n.Reminder == null), "independent times");
        var pauses = Mandarin.Split("十分钟后提醒我取快递，买牛奶，写周报", now);
        Check(pauses.Select(n => n.Text).SequenceEqual(series.Select(n => n.Text)) &&
            pauses.Count(n => n.Reminder.HasValue) == 1, "speech with pauses and no conjunctions");
        Check(Mandarin.Split("买牛奶然后取快递再写周报", now).Count == 3, "speech without punctuation");
        Check(One("买牛奶、鸡蛋和面包").Text == "买牛奶、鸡蛋和面包", "a shopping list stays together");
        Check(Mandarin.Split("给花浇水，十分钟后提醒我；明天下午五点前交稿；买牛奶", now).Count == 3,
            "a trailing alarm stays with the task before it");
        Check(Mandarin.NeedsReview(Mandarin.Split("五点提醒我取快递", now)) &&
              Mandarin.NeedsReview(Mandarin.Split("一分钟后提醒我", now)) && !Mandarin.NeedsReview(pauses),
              "review ambiguous time or missing task before voice autosave");
        var minute = One("一分钟后提醒我喝水。");
        Check(minute.Text == "喝水" && minute.Reminder == now.AddMinutes(1) &&
            !minute.NeedsAlert(now.AddSeconds(59)) && minute.NeedsAlert(now.AddSeconds(60)), "one minute is not rounded");
        Check(One("1 分钟后提心我喝水").Text == "喝水", "spoken homophone");
        Check(One("给花浇水，半个小时之后提醒我。").Reminder == now.AddMinutes(30), "trailing reminder");
        Check(One("两个半小时后提醒我换水").Reminder == now.AddMinutes(150), "fractional hours");
        Check(One("一周后提醒我整理照片。").Reminder == now.AddDays(7), "one week");
        var jan8 = new DateTime(2027, 1, 8, 0, 0, 0, DateTimeKind.Local);
        var typed = One("2027年1月8号要做ppt汇报");
        Check(typed.Text == "做ppt汇报" && typed.Reminder == jan8.AddHours(9) && typed.AllDay &&
              typed.Deadline == jan8.AddDays(1) && typed.DisplayDeadline?.Date == jan8, "typed calendar task with morning reminder");
        var eventTime = One("2027-01-08 15:30 汇报，提前半小时提醒我");
        Check(eventTime.Reminder == jan8.AddHours(15) && eventTime.Deadline == jan8.AddHours(15.5), "typed exact time and custom lead");
        Check(One("2027年1月8日，做ppt汇报").AllDay && One("2027年1月8日做汇报，不用提醒").Reminder == null &&
              One("2027年1月8日做汇报，不用提醒").AllDay, "date stays with task and respects opt out");
        Check(One("2027年2月29日要做汇报").Edge == null && One("如果2027年1月8日要做汇报").Edge == null &&
              One("2027年1月8日已完成汇报").Edge == null, "no automatic time for invalid date, condition or history");
        var decision = One("2027年1月8日三点要做汇报");
        Check(decision.DisplayChoice(1) == jan8.AddHours(15),"clock choices show the event rather than the offset");
        decision.UseChoice(1);
        Check(decision.Text == "做汇报" && decision.Reminder == jan8.AddHours(14.75) && decision.Deadline == jan8.AddHours(15),
            "choosing PM applies the title, alert and deadline");
        var dayChoice = One("2027年1月8日做汇报，八点提醒我");
        dayChoice.UseChoice(0);
        Check(dayChoice.AllDay && dayChoice.Deadline == jan8.AddDays(1) && dayChoice.Reminder == jan8.AddHours(8),
            "confirm an ambiguous alarm on an all-day task");
        var custom = One("2027年1月8日15:00做汇报，14:00提醒我");
        Check(custom.Reminder == jan8.AddHours(14) && custom.Deadline == jan8.AddHours(15),"custom reminder overrides the inferred lead");
        Check(One("2027年1月8号要做ppt汇报，提前一天提醒我").Reminder == jan8.AddDays(-1).AddHours(9) &&
              One("2027-01-08 Present the slides").Reminder == jan8.AddHours(9), "custom day lead and English task");
        var silent = One("明天下午五点前交稿");
        Check(silent.Text == "交稿" && silent.Deadline == now.AddHours(32) && silent.Reminder == null, "silent deadline");
        var lead = One("明天下午三点开会，提前半个小时提醒我。");
        Check(lead.Reminder == now.AddHours(29.5) && lead.Deadline == null && lead.Text == "明天下午三点开会", "early warning");
        var both = One("明天下午四点半提醒我，五点前把评审稿发给林老师。");
        Check(both.Text == "把评审稿发给林老师" && both.Reminder == now.AddHours(31.5) &&
            both.Deadline == now.AddHours(32), "two clock times");
        var before = One("明天下午五点之前提醒我送件");
        Check(before.Reminder == now.AddHours(31.75) && before.Deadline == now.AddHours(32), "15 minutes before with deadline");
        var boundary = One("明天下午五点前提醒我交稿");
        Check(boundary.Reminder == now.AddHours(31.75) && boundary.Deadline == now.AddHours(32) &&
              boundary.Text == "交稿" && boundary.AlarmEdge, "spoken boundary keeps both times");
        var boundaryBoard = new Board();
        boundaryBoard.Add(new[] { boundary }, 40, 40);
        boundaryBoard.Dismiss(boundary.Id, boundary.Reminder.Value);
        Check(boundaryBoard.Find(boundary.Id).Edge == boundary.Deadline && !boundaryBoard.Find(boundary.Id).NeedsAlert(boundary.Deadline.Value),
            "edge advances to deadline without a duplicate popup");
        var cycles = new Board();
        var repeating = One("每天下午五点前提醒我交稿");
        cycles.Add(new[] { repeating }, 0, 0);
        cycles.Dismiss(repeating.Id, repeating.Reminder.Value);
        var firstDue = repeating.Deadline.Value;
        Check(cycles.Find(repeating.Id).Edge == firstDue, "acknowledging a daily reminder leaves today's deadline");
        cycles.AdvanceRepeats(now.AddDays(4).AddHours(8));
        Check(cycles.Find(repeating.Id).Deadline == firstDue.AddDays(4) &&
            cycles.Find(repeating.Id).NeedsAlert(firstDue.AddDays(4)), "resume on today's cycle after several days away");
        var alerts = new Board();
        alerts.Add(new[] { One("每天上午十点提醒我开会"), One("半小时后提醒我取快递"), One("明天上午九点前交稿") },0,0);
        var queued = alerts.Upcoming(now, 64).ToArray();
        Check(queued.Length == 64 && queued[0].Text == "取快递" && queued[1].Text == "开会" &&
              queued[2].Reminder == now.AddDays(1).AddHours(1) && alerts.Active.Count() == 3 &&
              alerts.Active.Single(n => n.Repeat == Repeat.Daily).Reminder == now.AddHours(1),
              "system queue includes upcoming occurrences and omits silent deadlines without mutating notes");
        Check(One("每周五下午四点提醒我写周报").Repeat == Repeat.Weekly, "weekly");
        var weekday = One("每个工作日上午九点提醒我打卡");
        Check(weekday.Repeat == Repeat.Weekdays && weekday.Reminder == now.AddDays(3), "skip weekend");
        Check(One("明天 17:05 提醒我交稿").Reminder == now.AddHours(32).AddMinutes(5), "24-hour time");
        Check(One("今天八点提醒我起床").Reminder == null && One("九十九点提醒我").Reminder == null &&
            One("6月10日下午三点提醒我交稿").Reminder == null, "no guesses on past or invalid clocks");
        Check(One("Call Alex, 3:30").Text == "Call Alex, 3:30" && One("买牛奶和水果").Reminder == null, "literal notes");
        Check(Countdown.Level(null, now) == Scale.None && Countdown.Level(now, now) == Scale.Due &&
            Countdown.Level(now.AddHours(1), now) == Scale.Minutes && Countdown.Level(now.AddHours(24), now) == Scale.Hours &&
            Countdown.Level(now.AddHours(25), now) == Scale.Days, "symbol thresholds");
        Check(Countdown.Fraction(3600) == .32 && Math.Abs(Countdown.Fraction(86400) - .64) < .001 &&
            Countdown.Fraction(600) < Countdown.Fraction(86400) && Countdown.Fraction(604800) > .92, "paper scale");
        Check(Board.Resize(1, 344, 190, 172, 95) == 1.5 && Board.Resize(1, 344, 190, -500, -500) == .8 &&
              Board.Resize(1, 344, 190, 3, 1) == 1 && Board.BoundZoom(double.NaN) == 1, "resize bounds and snap to 100%");
        var data = new Board();
        data.Add(series, 80, 130);
        var id = series[0].Id;
        var group = data.Find(id).Group;
        data.Reveal(series[2].Id);
        Check(data.Stack(group)[0].Id == series[2].Id && data.Stack(group)[0].Slot == 2, "flip to exposed sheet without renumbering");
        data.SpreadOrGather(id, 80, 130, 1500, 920);
        Check(data.Active.Select(n => n.Group).Distinct().Count() == 3, "spread");
        data.SpreadOrGather(id, 80, 130, 1500, 920);
        Check(data.Stack(data.Find(id).Group).Select(n => n.Id).SequenceEqual(new[] { series[2].Id, id, series[1].Id }), "gather in order");
        data.Add(new[] { weekday }, 1, 1);
        data.Snooze(weekday.Id, now.AddDays(3));
        Check(data.Find(weekday.Id).Reminder == now.AddDays(3).AddMinutes(10), "ten-minute snooze");
        data.Complete(weekday.Id, now.AddDays(3).AddMinutes(12));
        Check(data.Active.Single(n => n.Repeat != Repeat.Once).Reminder == now.AddDays(4), "snooze preserves series");
        Check(data.DeleteCompleted(id) == null && data.DeleteCompleted(Guid.NewGuid()) == null, "never delete active items");
        var token = data.DeleteCompleted(weekday.Id);
        Check(!data.History.Any() && data.Active.Count() == 4, "delete one completed occurrence");
        data.UndoDeletion(token);
        data.UndoDeletion(token);
        Check(data.History.Count() == 1 && data.Active.Count() == 4, "undo keeps history separate");
        data.Restore(weekday.Id, now);
        Check(data.Active.Count(n => n.Repeat != Repeat.Once) == 1, "restoring history never duplicates a series");
        var disk = new Library(Path.Combine(folder, "portable"));
        data.Hidden = true;
        data.TourDone = true;
        data.Find(id).Pinned = true;
        data.Draft = "Draft 草稿";
        data.KeepOriginal = true;
        data.DraftClock = new Note { Reminder = now.AddMinutes(5), Repeat = Repeat.Daily };
        disk.Write(data);
        var saved = disk.Read();
        Check(saved.KeepOriginal && saved.DraftClock?.Reminder == now.AddMinutes(5) &&
              saved.DraftClock.Repeat == Repeat.Daily && !saved.Active.Any(n => n.NeedsAlert(now.AddMinutes(6))),
              "draft time and keep-original preference survive a restart without an alert");
        Check(saved.Find(id).NeedsAlert(now.AddMinutes(11)), "hidden alert after restart");
        data.Dismiss(id, now.AddMinutes(11));
        disk.Write(data);
        var reopened = disk.Read();
        Check(reopened.Draft == data.Draft && reopened.TourDone && reopened.Find(id).Pinned && reopened.Hidden && !reopened.Find(id).NeedsAlert(now.AddMinutes(15)), "write and reopen without re-alert");
        var invalid = data.Copy();
        invalid.Items.Add(invalid.Find(id));
        try { disk.Write(invalid); throw new Exception("invalid file accepted"); }
        catch (InvalidDataException) { Check(disk.Read().Items.Count == data.Items.Count, "reject duplicate IDs before replacing files"); }
        var pins = new Board();
        pins.Add(new[] { new Note { Text = "A" }, new Note { Text = "B" }, new Note { Text = "C" } }, 12, 56);
        var pages = pins.Active.Select(n => n.Id).ToArray();
        var home = pins.Find(pages[0]).Group;
        pins.Hidden = true;
        pins.Focus = pages[2];
        Check(pins.Active.All(n => n.IsOnTop(pins.OnTop) && !n.HasOwnLevel), "all pages inherit the default level");
        pins.TogglePin(pages[1]);
        Check(pins.PinExceptions == 1 && pins.Hidden && pins.Focus == pages[2] && pins.Stack(home).Length == 2 &&
              !pins.Find(pages[1]).IsOnTop(pins.OnTop), "a single exception never reveals a hidden or focused sibling");
        var pinDisk = new Library(Path.Combine(folder, "pin-restore"));
        pinDisk.Write(pins);
        pins = pinDisk.Read();
        Check(pins.OnTop && pins.PinExceptions == 1 && pins.Find(pages[1]).HomeGroup == home &&
              !pins.Find(pages[1]).IsOnTop(pins.OnTop), "a desktop exception survives a relaunch");
        pins.Move(home, 350, 120);
        pins.SetAllPinned(true);
        Check(pins.PinExceptions == 0 && pins.Stack(home).Select(n => n.Id).SequenceEqual(pages) &&
              pins.Active.All(n => n.X == 350 && n.Y == 120 && n.IsOnTop(pins.OnTop)), "restore all follows the moved stack without reordering");
        pins.SetAllPinned(false);
        pins.TogglePin(pages[1]);
        pins.SetAllPinned(true);
        pins.SetAllPinned(false);
        Check(pins.Find(pages[1]).Pinned && pins.Active.Count(n => n.IsOnTop(pins.OnTop)) == 1, "global toggle preserves manual pin");
        pins.SetAllPinned(true);
        pins.TogglePin(pages[1]);
        Check(!pins.Find(pages[1]).Pinned && pins.PinExceptions == 1 && pins.Active.Count(n => n.IsOnTop(pins.OnTop)) == 2,
              "unpinning a previously manual note needs just one click");
        pins.TogglePin(pages[0]);
        pins.TogglePin(pages[2]);
        pins.SetAllPinned(false);
        Check(pins.PinExceptions == 0 && pins.Stack(home).Select(n => n.Id).SequenceEqual(pages) &&
              pins.Active.All(n => !n.IsOnTop(pins.OnTop)), "restore all slots after unpinning every page in turn");
        log("PASS " + count + " portable checks");
    }
}
