using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace Votely;

// The same input path handles a typed sentence and a final dictation result.
// Unrecognized or ambiguous times remain text, never a guessed alert.
internal static class Mandarin
{
    private const string Digits = @"[0-9零〇一二两三四五六七八九十百]{1,4}";
    private const string Units = @"(?:个?半小时|分钟|分|小时|个小时|天|个?星期|周|秒)";
    private const string Amount = @"(?<amount>" + Digits + "|半)(?<unit>" + Units + ")";
    private static Regex Pattern(string pattern) => new(pattern, RegexOptions.CultureInvariant, TimeSpan.FromMilliseconds(300));
    private const string ActionWord = @"(?:把|去|给|发|交|提交|写|做|买|带|取|拿|订|预订|预约|整理|检查|查|核对|确认|处理|联系|回复|回|更新|准备|打印|寄|开会|看|读|完成|付|还|打|备份|安排|问|修改|复核|发送|洗|换|修|吃|喝|接|送|浇|收|跑|练|记得|提醒我)";
    private static readonly Regex ActionStart = Pattern(@"^(?:先|记得|我要|需要)?" + ActionWord);
    private static readonly Regex Parts = Pattern(@"(?:[，,、。；;\n]\s*)?(?:然后再?|接着|接下来|最后再?|另外再?|还有一件事|还有|还要|第[二三四五]件事|再(?=" + ActionWord + @"))|[，,、。；;\n]+");
    private static readonly Regex AlarmWords = Pattern(@"提[醒心]|闹钟|截止|(?:点|时)(?:之|以)?前|(?:分钟|小时|天|日)(?:之|以)?后");
    private static readonly Regex Delay = Pattern(@"(?:过)?(?:" + Amount + @"|(?<half>半个小时|半小时|一刻钟))(?:以|之)?后");
    private static readonly Regex Early = Pattern(@"提前(?:" + Amount + @"|(?<half>半个小时|半小时|一刻钟))(?:提醒我?)?");
    private static readonly Regex Clock = Pattern(
        @"(?<day>今天|今晚|明天|明早|明晚|后天|大后天|每天|每日|每晚|每早|每个?工作日|(?:每|下|本|这)?(?:周|星期)[一二三四五六日天])?" +
        @"(?<period>凌晨|早上|上午|中午|下午|傍晚|晚上|夜里)?" +
        @"(?<![0-9])(?<hour>" + Digits + @")(?:[:：](?<minute>\d{2})(?!\d)|[点时](?:钟)?(?:(?<half>半)|(?<minute>" + Digits + @")分?)?)" +
        @"(?<before>(?:之|以)?前)?");
    private static readonly Regex Verb = Pattern(@"(?:请)?(?:记得)?提[醒心]我?");
    private static readonly char[] Trim = " ，。,.；;、！!：:\r\n\t".ToCharArray();

    // ASR pauses are only useful before an independent action, never in
    // the middle of a time phrase ("十分钟 … 后提醒我") or a shopping list.
    internal static string PunctuateSpeech(string speech)
    {
        var clauses = speech.Split('，');
        if (clauses.Length == 1) return speech;
        string text = clauses[0];
        foreach (var clause in clauses.Skip(1))
        {
            if (ActionStart.IsMatch(clause) && !BareTime(text.Split('，').Last()) &&
                !clause.StartsWith("提醒") && !Regex.IsMatch(text, @"(?:然后|最后|接着|记得|给|把|去|请|和|再)$"))
                text += "，";
            text += clause;
        }
        return text;
    }

    public static List<Note> Split(string input, DateTime now)
    {
        var line = input.Trim();
        if (line.Length == 0) return new List<Note>();
        if (line.Length > 4096) return new() { Plain(line) };
        try
        {
            if (!Regex.IsMatch(line, @"[\u3400-\u9fff]")) return new() { Plain(line) };
            var parts = new List<string>();
            int cursor = 0;
            string join = "";
            bool pending = false;
            void Add(string piece)
            {
                string part = piece.Trim(Trim);
                if (part.Length == 0) return;
                bool strong = join.Any(ch => char.IsLetter(ch) || "；;\n".Contains(ch));
                bool timeOnly = BareTime(part);
                if (parts.Count == 0 || (!timeOnly && !pending && (strong || ActionStart.IsMatch(Parse(part, now).Text))))
                    parts.Add(part);
                else parts[parts.Count - 1] += join + part;
                pending = timeOnly && parts[parts.Count - 1] == part;
            }
            foreach (Match next in Parts.Matches(line))
            {
                Add(line.Substring(cursor, next.Index - cursor));
                join = next.Value;
                cursor = next.Index + next.Length;
                if (parts.Count > 12) return new() { Plain(line) };
            }
            Add(line.Substring(cursor));
            if (parts.Count < 2 || parts.Count > 12) return new() { Parse(line, now) };
            return parts.Select(p => Parse(p, now)).ToList();
        }
        catch (RegexMatchTimeoutException) { return new() { Plain(line) }; }
        catch (ArgumentOutOfRangeException) { return new() { Plain(line) }; }
    }

    private static bool BareTime(string clause)
    {
        if (clause.StartsWith("提前") || clause.StartsWith("截止前")) return true;
        var words = Verb.Replace(Early.Replace(Delay.Replace(Clock.Replace(clause, ""), ""), ""), "");
        return words.Trim(Trim).Length == 0;
    }

    public static bool NeedsReview(IEnumerable<Note> items) => items.Any(n =>
        (!n.Edge.HasValue && AlarmWords.IsMatch(n.Text)) ||
        (n.Edge.HasValue && (n.Text.Length < 2 || BareTime(n.Text))));

    private static Note Plain(string input) => new() { Text = input };

    private static int Number(string word)
    {
        if (int.TryParse(word, out int parsed)) return parsed;
        int total = 0, current = 0;
        foreach (char ch in word.Replace('两', '二').Replace('〇', '零'))
        {
            if (ch == '十' || ch == '百')
            {
                total += Math.Max(1, current) * (ch == '十' ? 10 : 100);
                current = 0;
            }
            else
            {
                int digit = "零一二三四五六七八九".IndexOf(ch);
                if (digit < 0) return -1;
                current = current * 10 + digit;
            }
        }
        return total + current;
    }

    private static TimeSpan Span(Match match)
    {
        if (match.Groups["half"].Success) return TimeSpan.FromMinutes(match.Groups["half"].Value == "一刻钟" ? 15 : 30);
        var amount = match.Groups["amount"].Value;
        double number = amount == "半" ? .5 : Number(amount);
        string unit = match.Groups["unit"].Value;
        if (number <= 0) return TimeSpan.Zero;
        if (unit.Contains("小时")) return TimeSpan.FromHours(number + (unit.Contains("半") ? .5 : 0));
        if (unit.Contains("分")) return TimeSpan.FromMinutes(number);
        if (unit == "秒") return TimeSpan.FromSeconds(number);
        return TimeSpan.FromDays(number * (unit == "天" ? 1 : 7));
    }

    private static DateTime? WallTime(Match match, DateTime now, DateTime? previous, out Repeat repeat)
    {
        string day = match.Groups["day"].Value;
        string period = match.Groups["period"].Value;
        repeat = day.Contains("工作日") ? Repeat.Weekdays
            : day.StartsWith("每") ? (day.Contains("周") || day.Contains("星期") ? Repeat.Weekly : Repeat.Daily) : Repeat.Once;
        int hour = Number(match.Groups["hour"].Value);
        int minute = match.Groups["half"].Success ? 30 : Number(match.Groups["minute"].Value);
        if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
        if (period.Length == 0 && previous == null && hour > 0 && hour < 12 &&
            !day.EndsWith("早") && !day.EndsWith("晚") && !match.Value.Contains(":") && !match.Value.Contains("："))
            return null;
        bool later = day.Contains("晚") || period == "下午" || period == "傍晚" || period == "晚上" ||
                     period == "夜里" || (period == "中午" && hour < 11);
        if (later && hour < 12) hour += 12;
        if (hour == 12 && (period == "凌晨" || period == "上午")) hour = 0;
        if (period == "" && previous?.Hour >= 12 && hour < 12 && day.Length == 0) hour += 12;
        DateTime date = previous?.Date ?? now.Date;
        bool weekly = day.Contains("周") || day.Contains("星期");
        if (weekly)
        {
            int weekday = "日一二三四五六天".IndexOf(day[day.Length - 1]) % 7;
            int delta = (weekday - (int)now.DayOfWeek + 7) % 7;
            if (day.StartsWith("下")) delta = (weekday + 6) % 7 - ((int)now.DayOfWeek + 6) % 7 + 7;
            date = now.Date.AddDays(delta);
        }
        else if (day.Length > 0)
            date = now.Date.AddDays(day.StartsWith("明") ? 1 : day == "后天" ? 2 : day == "大后天" ? 3 : 0);
        DateTime result = date.AddHours(hour).AddMinutes(minute);
        if (result <= now)
        {
            if (day.StartsWith("今") || day.StartsWith("本") || day.StartsWith("这") || previous != null) return null;
            result = result.AddDays(weekly ? 7 : 1);
        }
        if (repeat == Repeat.Weekdays) while (Note.Weekend(result)) result = result.AddDays(1);
        if (TimeZoneInfo.Local.IsInvalidTime(result)) return null;
        return result;
    }

    private static Note Parse(string input, DateTime now)
    {
        if (!Regex.IsMatch(input, @"[\u3400-\u9fff]")) return Plain(input);
        // Speech engines may insert spaces between a numeral and its unit.
        string raw = Regex.Replace(input.Trim(Trim), @"(?<=[\u3400-\u9fff0-9]) +(?=[\u3400-\u9fff0-9])", "");
        bool explicitAlarm = Verb.IsMatch(raw);
        var early = Early.Match(raw);
        string body = early.Success ? raw.Remove(early.Index, early.Length) : raw;
        DateTime? alarm = null, due = null;
        Repeat rule = Repeat.Once;
        var delay = Delay.Match(body);
        if (delay.Success)
        {
            TimeSpan length = Span(delay);
            if (length <= TimeSpan.Zero || length.TotalDays > 3650 || early.Success) return Plain(input);
            alarm = now.Add(length);
            body = body.Remove(delay.Index, delay.Length);
            if (Delay.IsMatch(body) || Clock.IsMatch(body)) return Plain(input);
        }
        else
        {
            var clocks = Clock.Matches(body);
            if (clocks.Count == 0 || clocks.Count > 2) return Plain(input);
            // Avoid assigning today's date to an unsupported explicit calendar date.
            if (Regex.IsMatch(body, @"(?:\d{1,4}[-/]\d|[0-9一二三四五六七八九十]月|[0-9一二三四五六七八九十][日号])"))
                return Plain(input);
            var time = WallTime(clocks[0], now, null, out rule);
            if (time == null || (time - now)?.TotalDays > 3650) return Plain(input);
            bool before = clocks[0].Groups["before"].Success;
            if (clocks.Count == 2)
            {
                if (!explicitAlarm || early.Success || !clocks[1].Groups["before"].Success) return Plain(input);
                due = WallTime(clocks[1], now, time, out _);
                if (!due.HasValue || due < time) return Plain(input);
                alarm = time;
            }
            else if (early.Success || before)
            {
                due = time;
                if (early.Success || explicitAlarm)
                {
                    var lead = early.Success ? Span(early) : TimeSpan.FromMinutes(15);
                    if (lead <= TimeSpan.Zero || time - lead <= now) return Plain(input);
                    alarm = time - lead;
                }
            }
            else if (explicitAlarm || rule != Repeat.Once) alarm = time;
            else return Plain(input);
            body = Clock.Replace(body, "");
        }
        string text = Verb.Replace(body, "").Trim(Trim);
        if (text.StartsWith("请在") || text.StartsWith("定在")) text = text.Substring(2).Trim(Trim);
        if (text == "" || text == "在") text = input.Trim(Trim);
        if (text.Length == 0) return Plain(input);
        return new Note { Text = text, Reminder = alarm, Deadline = due, Repeat = alarm == null ? Repeat.Once : rule };
    }
}
