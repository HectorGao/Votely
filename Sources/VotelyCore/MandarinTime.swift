import Foundation

public struct TimeChoice: Equatable, Codable, Sendable {
    public let time: Date
    public let isReminder: Bool
    public var leadMinutes: Int?
    public var taskText: String?
    public var dayEnd: Date?
    public var displayedTime: Date { time.addingTimeInterval(Double(leadMinutes ?? 0) * 60) }
    public var schedule: Schedule {
        var plan = isReminder ? Schedule(reminder: time) : Schedule(deadline: time)
        if isReminder, leadMinutes != nil { plan.deadline = displayedTime }
        if let dayEnd { plan.deadline = dayEnd; plan.allDay = true }
        plan.leadMinutes = leadMinutes
        return plan
    }
}

public struct Interpretation: Equatable, Sendable {
    public var text: String
    public var schedule = Schedule()
    public var choices: [TimeChoice] = []
    public var caution: String?
    public var timeOnly = false
    public init(text: String) { self.text = text }
}

extension Draft {
    public func resolved(calendar: Calendar = .current) -> Interpretation {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let customSchedule {
            var result = Interpretation(text: raw)
            result.schedule = customSchedule
            return result
        }
        return MandarinTime.parse(raw, now: reference, calendar: calendar)
    }

    public mutating func choose(_ choice: TimeChoice) {
        if let title = choice.taskText {
            sourceText = text
            text = title
        }
        customSchedule = choice.schedule
    }

    /// Only a previously untimed card may acquire a time during inline editing.
    public func inlineReminder(for note: Note, now: Date, calendar: Calendar = .current) -> Interpretation? {
        guard target == note.id, text != note.text, note.schedule.anchor == nil,
              customSchedule?.anchor == nil else { return nil }
        let parsed = MandarinTime.parse(text, now: now, calendar: calendar)
        guard !parsed.timeOnly, parsed.caution == nil, parsed.schedule.anchor != nil,
              !parsed.text.isEmpty else { return nil }
        return parsed
    }

    /// Parse the utterance independently. A date in the typed text is not
    /// necessarily part of a later voice command, and the draft may be hours old.
    @discardableResult
    public mutating func appendSpeech(_ speech: String, now: Date, calendar: Calendar = .current) -> SpeechIssue? {
        let spoken = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spoken.isEmpty else { return nil }
        let base = resolved(calendar: calendar)
        let prior = base.schedule
        var anchor = prior.allDay ? nil : prior.deadline
        if anchor == nil, spoken.contains("提前"), prior.anchor == nil {
            anchor = MandarinTime.eventTime(in: base.text, now: now, calendar: calendar)
        }
        let input = MandarinTime.parse(spoken, now: now, calendar: calendar, existingDeadline: anchor)
        let separator = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        let transcript = text + separator + spoken
        if prior.anchor == nil { reference = now }
        guard input.schedule.anchor != nil else {
            text = transcript
            if let reason = input.caution {
                if prior.anchor == nil { customSchedule = nil }
                else { return SpeechIssue(reason: reason, keptTime: true) }
            }
            return nil
        }
        var merged = prior
        if let alarm = input.schedule.reminder {
            merged.reminder = alarm
            merged.leadMinutes = input.schedule.leadMinutes
            merged.setRepeat(input.schedule.repetition ?? prior.repetition, calendar: calendar)
        }
        // A time-only addendum can fill a missing deadline. Preserve a
        // separately chosen deadline on an existing note.
        if let due = input.schedule.deadline,
           !(prior.deadline != nil && input.timeOnly && input.schedule.leadMinutes != nil) {
            merged.deadline = due
            merged.allDay = input.schedule.allDay
        }
        let content = prior.anchor != nil && customSchedule == nil ? base.text : text
        sourceText = transcript
        if input.timeOnly && !base.text.isEmpty {
            text = content
        } else {
            text = content + (content.isEmpty || content.hasSuffix("\n") ? "" : "\n") + input.text
        }
        customSchedule = merged
        if let alarm = merged.reminder, let due = merged.deadline, alarm > due {
            return SpeechIssue(reason: "提醒晚于截止，请点时钟核对。")
        }
        return nil
    }
}

/// A conservative grammar for Chinese reminders. An unparsed sentence stays intact.
public enum MandarinTime {
    private static let digit = "[0-9零〇一二两三四五六七八九十]"
    private static let day = "(?:今天|今日|明天|明日|后天|大后天|今晚|明晚|今早|明早|(?:下个?|本|这)?(?:周|星期|礼拜)[一二三四五六日天1-7]|(?:[0-9]{4}\\s*年\\s*)?[0-9]{1,2}\\s*月\\s*[0-9]{1,2}\\s*[号日])"
    private static let period = "(?:凌晨|清晨|早上|上午|中午|下午|傍晚|晚上|晚间)"
    private static let alert = "(?:提醒(?:一下)?我?(?:一下)?|通知我|叫我)"
    private static let limit = "(?:最晚(?:在)?|截至|截止(?:到)?|不晚于)"
    private static let count = "\(digit){1,3}"
    private static let duration = "(?:(?:\(count)(?:\\.5)?\\s*个?\\s*半?|半个?)\\s*(?:小时|钟头)(?:\\s*(?:半|\(count)\\s*分钟?))?|\(count)\\s*(?:分钟?|刻钟|天|(?:个\\s*)?(?:周|星期|礼拜)))"
    private static let advance = try! NSRegularExpression(
        pattern: "(?:请)?(?:提前|(?:在)?(?:截止(?:时间)?|到期)(?:之)?前)\\s*(\(duration))\\s*[,，]?\\s*\(alert)[。，,.！!\\s]*$")
    private static let expression: NSRegularExpression = {
        let start = "(?<![0-9:：])((?:请)?(?:\(alert)|\(limit)))?\\s*(?:(?<!现)在|于)?\\s*"
        let relative = "(?:(?:再)?过\\s*(\(duration))\\s*(?:(?:之|以)?后)?|(\(duration))\\s*(?:之|以)?后)"
        let clock = "(\(day))?\\s*(\(period))?\\s*(\(digit){1,3})\\s*(?:[点时]\\s*(半|一刻|三刻|\(digit){1,3}(?:\\s*分)?)?|[:：]\\s*([0-9]{2}))(?![0-9])"
        let before = "(?:之前|以前|前)"
        let end = "\\s*([,，。]?\\s*(?:\(before)\\s*(\(duration))?\\s*[,，]?\\s*(?:请|再)?\(alert)|(?:请|再)?\(alert)|\(before)|截止|到期))?"
        let pattern = start + "(?:" + relative + "|" + clock + ")" + end
        // Whitespace belongs to exactly one token. Never backtrack over all
        // possible splits of the same run of spaces in a pasted note.
        return try! NSRegularExpression(pattern: pattern.replacingOccurrences(of: "\\s*", with: "\\s*+"))
    }()
    private static let wholeDay = try! NSRegularExpression(pattern: "^(\(limit))?(\(day))(之前|前|截止|到期)?")
    private static let directTask = try! NSRegularExpression(pattern: "^[，, ]*(?:交(?:摘要|稿|作业|材料|计划|报告|表|预算|申请|文件|款|费|论文|任务)|上交|提交|完成|发出|发给|寄出|还清|交付|付清|还书|结清)")
    private static let recurring = try! NSRegularExpression(pattern: "每(?:天|日|周|星期|礼拜|早|晚|月|年|次|隔|个|小时|分钟)|工作日|隔周|每逢")
    private static let supportedRepeat = try! NSRegularExpression(
        pattern: "(?:每个?)?工作日|每天|每日|每晚|每早|每(?:周|星期|礼拜)[一二三四五六日天1-7]")
    private static let unparsedDate = try! NSRegularExpression(
        pattern: "下下|(?:上|下|本|这)个?月|周末|年底|月底|月末|月初|(?:去|今|明|后|[0-9])年|(?:[0-9]|[一二三四五六七八九十])\\s*(?:号|日|月)|今天|明天|后天|明早|明晚|今晚|下周|下星期|下礼拜|\\d{1,2}[/.-]\\d{1,2}|(?:[0-9]+|[一二三四五六七八九十]+)天后")
    private static let conditional = try! NSRegularExpression(pattern: "如果|要是|有空|也许|可能|(?:不必|不用|不要|取消|别|无需|不需要|不想)(?!忘).{0,30}?(?:提醒|通知我|叫我)|假如|是不是|要不要|再考虑|比如|例如")
    private static let reminderWords = ["提醒", "通知我", "叫我"]
    private static let reminderIntent = ["提醒我", "提醒一下", "请提醒", "通知我", "叫我"]

    public static func parse(_ text: String, now: Date, calendar: Calendar = .current,
                             existingDeadline: Date? = nil) -> Interpretation {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.utf16.count <= 480, let task = datedTask(raw, now: now, calendar: calendar) { return task }
        return explicitTime(raw, now: now, calendar: calendar, existingDeadline: existingDeadline)
    }

    private static func explicitTime(_ raw: String, now: Date, calendar: Calendar, existingDeadline: Date? = nil) -> Interpretation {
        let source = raw as NSString
        let full = NSRange(location: 0, length: source.length)
        var result = Interpretation(text: raw)
        guard !raw.isEmpty, conditional.firstMatch(in: raw, range: full) == nil else { return result }
        // Accept a common dictation homophone only when it actually resolves
        // to a timed reminder. Keep all other text (and the transcript) intact.
        if raw.contains("提心我"), source.length <= 480 {
            let repaired = parse(raw.replacingOccurrences(of: "提心我", with: "提醒我"),
                                 now: now, calendar: calendar, existingDeadline: existingDeadline)
            if repaired.schedule.reminder != nil { return repaired }
        }
        func uncertain(_ reason: String, choices: [TimeChoice] = []) -> Interpretation {
            var value = Interpretation(text: raw)
            value.caution = reason
            value.choices = choices
            return value
        }
        // Keep pasted documents verbatim. They may mention many unrelated times.
        if source.length > 480 {
            return reminderIntent.contains(where: raw.contains) ? uncertain("请点时钟单独设置提醒") : result
        }
        if recurring.firstMatch(in: raw, range: full) != nil {
            guard reminderIntent.contains(where: raw.contains) else { return result }
            guard let repeatMatch = supportedRepeat.firstMatch(in: raw, range: full) else {
                return uncertain("支持每天、工作日或每周，请点时钟确认")
            }
            let token = source.substring(with: repeatMatch.range)
            let rule: RepeatRule
            let dayText: String
            if token.contains("工作日") { rule = .weekdays; dayText = "明天" }
            else if token.contains("周") || token.contains("星期") || token.contains("礼拜") {
                rule = .weekly
                dayText = String(token.dropFirst())
            } else {
                rule = .daily
                dayText = token == "每晚" ? "明晚" : token == "每早" ? "明早" : "明天"
            }
            // Use a reference one day earlier to read the wall clock, even if
            // today's instance has passed. Schedule the next matching day.
            let plain = source.replacingCharacters(in: repeatMatch.range, with: dayText)
            let plainRange = NSRange(plain.startIndex..., in: plain)
            let clocks = expression.matches(in: plain, range: plainRange)
            guard recurring.firstMatch(in: plain, range: plainRange) == nil,
                  clocks.count == 1, let clock = clocks.first, clock.range(at: 4).location == repeatMatch.range.location,
                  let reference = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else {
                return uncertain("请确认重复日期和时间")
            }
            var parsed = parse(plain, now: reference, calendar: calendar)
            guard let anchor = parsed.schedule.reminder,
                  parsed.schedule.deadline == nil || parsed.schedule.leadMinutes != nil,
                  let fire = rule.next(after: now, matching: anchor, calendar: calendar) else {
                return uncertain("请点时钟确认重复提醒的具体时刻")
            }
            let lead = parsed.schedule.leadMinutes
            parsed.schedule.reminder = fire
            if let lead, parsed.schedule.deadline != nil {
                parsed.schedule.deadline = fire.addingTimeInterval(Double(lead) * 60)
            }
            parsed.schedule.leadMinutes = lead
            parsed.schedule.setRepeat(rule, calendar: calendar)
            if parsed.timeOnly { parsed.text = raw }
            return parsed
        }
        // “五点前交稿，提前十分钟提醒我” and a separate spoken addendum
        // “截止前十分钟提醒我” share the same explicit deadline.
        if let offset = advance.firstMatch(in: raw, range: full) {
            let prefix = clean(source.substring(to: offset.range.location), fallback: "")
            var base = parse(prefix, now: now, calendar: calendar)
            let event = raw.contains("提前") ? eventTime(in: prefix, now: now, calendar: calendar) : nil
            guard let minutes = durationMinutes(source.substring(with: offset.range(at: 1))),
                  let deadline = base.schedule.deadline ?? event ?? (prefix.isEmpty ? existingDeadline : nil),
                  !base.schedule.allDay, base.schedule.reminder == nil, base.caution == nil else {
                return uncertain("请先确认具体的截止时间")
            }
            let fire = deadline.addingTimeInterval(-Double(minutes * 60))
            guard fire > now else { return uncertain("提前提醒的时间已过，请重新选择") }
            base.schedule.reminder = fire
            base.schedule.leadMinutes = minutes
            if prefix.isEmpty { base.timeOnly = true; base.text = raw }
            return base
        }
        let matches = expression.matches(in: raw, range: full)
        guard !matches.isEmpty else {
            if reminderIntent.contains(where: raw.contains) {
                return uncertain("未确定提醒时间，先保留原话")
            }
            if let match = wholeDay.firstMatch(in: raw, range: full) {
                let rest = source.substring(from: NSMaxRange(match.range))
                let action = directTask.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest))
                if (match.range(at: 1).location != NSNotFound || match.range(at: 3).location != NSNotFound || action != nil),
                   let date = dateFor(source.substring(with: match.range(at: 2)), now: now, calendar: calendar),
                   let midnight = calendar.date(byAdding: .day, value: 1, to: date), midnight > now {
                    result.schedule = Schedule(deadline: midnight, allDay: true)
                    result.timeOnly = clean(rest, fallback: "").isEmpty
                    result.text = clean(rest, fallback: raw)
                }
            }
            return result
        }
        guard matches.count <= 2 else { return uncertain("有多个时间，请点时钟确认") }
        let remaining = NSMutableString(string: raw)
        for match in matches.reversed() { remaining.deleteCharacters(in: match.range) }
        let rest = remaining as String
        let unmatched = unparsedDate.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) != nil
        let lastPrefix = source.substring(to: matches[0].range.location)
        if unmatched || lastPrefix.hasSuffix("下") || lastPrefix.hasSuffix("每") {
            return uncertain("日期需要确认，点时钟选择")
        }
        var previous: Date?
        for match in matches {
            func part(_ index: Int) -> String {
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            let markers = part(1) + part(9)
            let alarm = reminderWords.contains(where: markers.contains)
            let before = alarm && part(9).contains("前")
            let due = ["最晚", "截止", "截至", "不晚于", "到期"].contains(where: markers.contains)
                || (!alarm && markers.contains("前"))
            let explicitLead = durationMinutes(part(10))
            if !part(10).isEmpty && explicitLead == nil { return uncertain("请确认提前多长时间") }
            func reminderTime(_ boundary: Date) -> TimeChoice {
                let minutes = before ? (explicitLead ?? (boundary.timeIntervalSince(now) > 900 ? 15 : 1)) : nil
                return TimeChoice(time: boundary.addingTimeInterval(-Double((minutes ?? 0) * 60)),
                                  isReminder: alarm, leadMinutes: minutes)
            }
            guard alarm != due else {
                if !markers.isEmpty || reminderIntent.contains(where: raw.contains) {
                    return uncertain("这几个时间需要确认，请点时钟选择")
                }
                return result
            }
            if (alarm && result.schedule.reminder != nil) || ((due || before) && result.schedule.deadline != nil) {
                return uncertain("一次只设一个提醒和一个截止，请点时钟选择")
            }
            let date: Date
            if !part(2).isEmpty || !part(3).isEmpty {
                let words = part(2) + part(3)
                guard let minutes = durationMinutes(words) else { return uncertain("请确认时间") }
                // Days and weeks keep local wall time, just like the clock's
                // quick actions, including across daylight-saving changes.
                if ["天", "周", "星期", "礼拜"].contains(where: words.hasSuffix) {
                    guard let future = calendar.date(byAdding: .day, value: minutes / 1440, to: now) else {
                        return uncertain("请确认日期")
                    }
                    date = future
                } else { date = now.addingTimeInterval(Double(minutes * 60)) }
            } else {
                let dayText = part(4)
                var period = part(5)
                if period.isEmpty && dayText.hasSuffix("晚") { period = "晚上" }
                if period.isEmpty && dayText.hasSuffix("早") { period = "早上" }
                let base = dayText.isEmpty ? calendar.startOfDay(for: previous ?? now) : dateFor(dayText, now: now, calendar: calendar)
                let minutes = part(7).isEmpty ? part(8) : part(7)
                guard var start = base, var hour = number(part(6)), hour < 24,
                      let minute = minuteValue(minutes), minute < 60 else {
                    return uncertain("请检查日期和时间")
                }
                func makeTime(_ h: Int, on date: Date) -> Date? {
                    guard let time = calendar.date(bySettingHour: h, minute: minute, second: 0, of: date),
                          calendar.isDate(time, inSameDayAs: date), calendar.component(.hour, from: time) == h else { return nil }
                    return time
                }
                if !period.isEmpty {
                    guard (1...12).contains(hour) || (hour >= 13 && ["下午","晚上","傍晚","晚间"].contains(period)) || (hour == 0 && period == "凌晨") else {
                        return uncertain("时段与小时不一致，请确认")
                    }
                    if hour == 12 && ["晚上", "晚间"].contains(period) {
                        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) else {
                            return uncertain("请确认午夜时间")
                        }
                        start = tomorrow
                        hour = 0
                    } else if ["下午","晚上","傍晚","晚间"].contains(period) && hour < 12 { hour += 12 }
                    if period == "中午" && hour < 6 { hour += 12 }
                    if ["凌晨","早上","上午","清晨"].contains(period) && hour == 12 { hour = 0 }
                } else if hour > 0 && hour < 12 && !part(6).hasPrefix("0") {
                    let am = makeTime(hour, on: start)
                    let pm = makeTime(hour + 12, on: start)
                    // The recognizer can normalize 五点 to "5:00" in 下午四点半提醒我，五点前…
                    if let previous, dayText.isEmpty, due,
                       let next = [am,pm].compactMap({ $0 }).first(where: { $0 >= previous && $0.timeIntervalSince(previous) < 6 * 3600 }) {
                        hour = calendar.component(.hour, from: next)
                    } else {
                        if matches.count > 1 { return uncertain("请确认两个时间的上午或下午") }
                        var options = [am, pm].compactMap { $0 }.filter { $0 > now }
                        if dayText.isEmpty, options.count < 2, let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) {
                            options += [makeTime(hour, on: tomorrow), makeTime(hour + 12, on: tomorrow)].compactMap { $0 }
                        }
                        let choices = Array(options.map(reminderTime).filter { $0.time > now }.prefix(2))
                        return uncertain(choices.isEmpty ? "时间已过，请点时钟调整" : "你指的是哪个时间？", choices: choices)
                    }
                }
                guard let candidate = makeTime(hour, on: start) else { return uncertain("请重新选择时间") }
                date = candidate
            }
            guard date > now else { return uncertain("时间已过，不自动改到明天") }
            if alarm {
                let choice = reminderTime(date)
                guard choice.time > now else { return uncertain("提前提醒的时间已过，请重新选择") }
                result.schedule.reminder = choice.time
                if before { result.schedule.deadline = date }
                result.schedule.leadMinutes = choice.leadMinutes
            } else { result.schedule.deadline = date }
            previous = date
        }
        if let reminder = result.schedule.reminder, let due = result.schedule.deadline, reminder > due {
            return uncertain("提醒晚于截止，请确认两个时间")
        }
        if reminderIntent.contains(where: rest.contains) {
            return uncertain("请确认具体提醒时间")
        }
        result.timeOnly = clean(rest, fallback: "").isEmpty
        result.text = clean(rest, fallback: raw)
        return result
    }

    /// "明天下午三点开会" alone is plain text. Only an explicit "提前…提醒我"
    /// authorizes using its one unambiguous clock as the reference time.
    fileprivate static func eventTime(in text: String, now: Date, calendar: Calendar) -> Date? {
        let source = text as NSString
        let full = NSRange(location: 0, length: source.length)
        guard source.length <= 480, conditional.firstMatch(in: text, range: full) == nil,
              recurring.firstMatch(in: text, range: full) == nil,
              !reminderIntent.contains(where: text.contains) else { return nil }
        let matches = expression.matches(in: text, range: full)
        guard matches.count == 1, let match = matches.first, match.range(at: 6).location != NSNotFound,
              match.range(at: 1).location == NSNotFound, match.range(at: 9).location == NSNotFound else { return nil }
        let rest = source.replacingCharacters(in: match.range, with: "")
        guard unparsedDate.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) == nil,
              !source.substring(to: match.range.location).hasSuffix("下") else { return nil }
        let clock = source.substring(with: match.range)
        return parse(clock + "提醒我", now: now, calendar: calendar).schedule.reminder
    }

    private static func clean(_ string: String, fallback: String) -> String {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。；;：:、.!！")))
        return trimmed.isEmpty ? fallback : trimmed
    }

    private static func durationMinutes(_ text: String) -> Int? {
        let value = text.filter { !$0.isWhitespace && $0 != "个" }.replacingOccurrences(of: "钟头", with: "小时")
        let minutes: Int
        if let hour = value.range(of: "小时") {
            let amount = String(value[..<hour.lowerBound]).replacingOccurrences(of: ".5", with: "半")
            let half = amount.hasSuffix("半")
            guard let whole = amount == "半" ? 0 : number(half ? String(amount.dropLast()) : amount) else { return nil }
            let rest = String(value[hour.upperBound...])
            guard !half || rest.isEmpty else { return nil }
            let extra = rest.isEmpty ? 0 : minuteValue(rest.replacingOccurrences(of: "分钟", with: "分"))
            guard let extra, extra < 60 else { return nil }
            minutes = whole * 60 + (half ? 30 : 0) + extra
        } else {
            guard let valueUnit = ["分钟", "刻钟", "天", "分", "周", "星期", "礼拜"].first(where: value.hasSuffix),
                  let count = number(String(value.dropLast(valueUnit.count))) else { return nil }
            switch valueUnit {
            case "周", "星期", "礼拜": minutes = count * 7 * 1440
            case "天": minutes = count * 1440
            case "刻钟": minutes = count * 15
            default: minutes = count
            }
        }
        return minutes > 0 ? minutes : nil
    }

    private static func minuteValue(_ text: String) -> Int? {
        switch text {
        case "": 0
        case "半": 30
        case "一刻": 15
        case "三刻": 45
        default: number(text.replacingOccurrences(of: "分", with: "").trimmingCharacters(in: .whitespaces))
        }
    }

    private static func number(_ text: String) -> Int? {
        if let value = Int(text) { return value }
        let digits: [Character: Int] = ["零":0, "〇":0, "一":1, "二":2, "两":2, "三":3, "四":4, "五":5, "六":6, "七":7, "八":8, "九":9]
        if let ten = text.firstIndex(of: "十") {
            let left = text[..<ten], right = text[text.index(after: ten)...]
            guard left.count <= 1, right.count <= 1,
                  let tens = left.isEmpty ? 1 : digits[left.first!],
                  let units = right.isEmpty ? 0 : digits[right.first!] else { return nil }
            return tens * 10 + units
        }
        var result = 0
        for char in text {
            guard let value = digits[char] else { return nil }
            result = result * 10 + value
        }
        return text.isEmpty ? nil : result
    }

    private static func dateFor(_ label: String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let offset: Int
        switch label {
        case "今天","今日","今晚","今早": offset = 0
        case "明天","明日","明晚","明早": offset = 1
        case "后天": offset = 2
        case "大后天": offset = 3
        default:
            if label.contains("月") {
                let nums = label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                guard nums.count == 2 || nums.count == 3 else { return nil }
                let year = nums.count == 3 ? nums[0] : calendar.component(.year, from: now)
                let parts = DateComponents(year: year, month: nums[nums.count-2], day: nums[nums.count-1])
                guard parts.isValidDate(in: calendar) else { return nil }
                return calendar.date(from: parts)
            }
            let mapping: [Character:Int] = ["一":0,"二":1,"三":2,"四":3,"五":4,"六":5,"日":6,"天":6]
            guard let last = label.last, let weekday = mapping[last] ?? last.wholeNumberValue.map({ $0 - 1 }) else { return nil }
            let diff = weekday - (calendar.component(.weekday, from: today) + 5) % 7
            offset = diff + (label.hasPrefix("下") || (diff < 0 && !label.hasPrefix("本") && !label.hasPrefix("这")) ? 7 : 0)
        }
        return calendar.date(byAdding: .day, value: offset, to: today)
    }
}

// Calendar tasks are common when typing without a microphone. Reuse the
// explicit-clock parser for periods, AM/PM choices and reminder offsets.
extension MandarinTime {
    private static let writtenDate = try! NSRegularExpression(
        pattern: #"(?<![0-9年月])(?:[0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}(?![0-9./-])|\#(day))"#)
    private static let quiet = try! NSRegularExpression(
        pattern: "[（(]?(?:只设(?:置)?截止(?:日期|时间)?|只要截止|(?:不要|不用|不必|无需|不需要|别)提醒我?)[）)]?")
    private static let planWords = try! NSRegularExpression(pattern: "^(?:我要|我得|需要|要|计划|记得|请|有一个|有一场|有个|有场)(?!是|不要|求|约|点|素|闻|件|下雨|下雪|降温)")
    private static let occasion = try! NSRegularExpression(
        pattern: "^(?:汇报|演讲|答辩|参加|出差|面试|参会|演示|汇款|开题|考试|复诊|签约|缴费|报名|提交|召开)|(?:汇报|会议|答辩|面试|路演|演示|考试|复诊|预约|评审|开会|截止)$")
    private static let englishTask = try! NSRegularExpression(
        pattern: #"(?i)^(?:present|prepare|send|call|meet|review|finish|submit|book|pay|write|buy|pick up|take|update|check|renew|return|attend|bring|email|visit|deliver|schedule|collect|meeting|appointment)\b|\b(?:meeting|appointment|presentation|review|interview)$"#)
    private static let historical = try! NSRegularExpression(
        pattern: "(?:已经|已完成|了[，。！!]|取消|不再|不做|不打算|不要|不用|改期|原定|[？?]|[；;\\n]|了$)")
    private static let incompleteClock = try! NSRegularExpression(pattern: #"(?:[0-9]{1,2}\s*[:：]\s*[0-9]{0,2}|[0-9]{1,2}点[0-9]+)"#)
    private static let dateConnector = try! NSRegularExpression(pattern: "(?:在|于|定于|安排在|计划在)$")

    static func isDatePrefix(_ clause: String) -> Bool {
        let range = NSRange(clause.startIndex..., in: clause)
        return writtenDate.firstMatch(in: clause, range: range)?.range == range ||
            expression.firstMatch(in: clause, range: range)?.range == range
    }

    private static func datedTask(_ raw: String, now: Date, calendar: Calendar) -> Interpretation? {
        func range(_ value: String) -> NSRange { NSRange(value.startIndex..., in: value) }
        func trim(_ s: String) -> String { clean(s, fallback: "") }
        func review(_ reason: String = "日期需要确认，点时钟选择") -> Interpretation {
            var result = Interpretation(text: raw)
            result.caution = reason
            return result
        }
        let dates = writtenDate.matches(in: raw, range: range(raw))
        guard dates.count == 1, let match = dates.first,
              recurring.firstMatch(in: raw, range: range(raw)) == nil else { return nil }
        let string = raw as NSString
        let label = string.substring(with: match.range).filter { !$0.isWhitespace }
        let absolute = label.first?.isNumber == true
        let parts = label.split(whereSeparator: { !$0.isNumber })
        let date = absolute && !label.contains("月") && parts.count == 3
            ? "\(parts[0])年\(parts[1])月\(parts[2])日" : label
        let normalized = string.replacingCharacters(in: match.range, with: date)
        let silent = quiet.firstMatch(in: normalized, range: range(normalized)) != nil
        let request = quiet.stringByReplacingMatches(in: normalized, range: range(normalized), withTemplate: "")
        guard conditional.firstMatch(in: request, range: range(request)) == nil,
              historical.firstMatch(in: request, range: range(request)) == nil else { return nil }
        func fallback() -> Interpretation? {
            if normalized == raw { return nil }
            var parsed = explicitTime(normalized, now: now, calendar: calendar)
            if parsed.schedule.anchor == nil || parsed.timeOnly { parsed.text = raw }
            return parsed
        }
        guard let location = request.range(of: date) else { return nil }
        let prefix = trim(String(request[..<location.lowerBound]))
        let suffix = trim(String(request[location.upperBound...]))
        let before = trim(dateConnector.stringByReplacingMatches(in: prefix, range: range(prefix), withTemplate: ""))
        // A date buried in a quoted title, a range or a pasted document isn't a task.
        guard suffix.isEmpty || before.isEmpty || ["我", "我要", "需要", "要", "计划", "我计划"].contains(before)
            else { return fallback() }
        var body = suffix.isEmpty ? before : suffix
        // An explicit "by" is a silent deadline. Let the original parser
        // handle it, including its time-only and custom reminder forms.
        if ["之前","以前","前","截止","到期"].contains(where: body.hasPrefix) { return fallback() }
        let lead = advance.firstMatch(in: body, range: range(body))
        let offset = lead.map { (body as NSString).substring(with: $0.range(at: 1)) }
        if let lead { body = trim((body as NSString).substring(to: lead.range.location)) }
        var clocks = expression.matches(in: body, range: range(body))
        // "15:00 做汇报，14:00 提醒我" gives both times. A stated
        // reminder takes priority over the default lead.
        var additionalAlarm: String?
        if clocks.count == 2, let last = clocks.last, !silent, offset == nil,
           last.range(at: 6).location != NSNotFound, NSMaxRange(last.range) == (body as NSString).length {
            let alarm = (body as NSString).substring(with: last.range)
            if reminderWords.contains(where: alarm.contains), !alarm.contains("前") {
                additionalAlarm = alarm
                body = trim((body as NSString).substring(to: last.range.location))
                clocks = expression.matches(in: body, range: range(body))
            }
        }
        guard clocks.count <= 1 else { return fallback() }
        var clock: String?
        var explicitAlarm = false
        if let time = clocks.first {
            let trailing = NSMaxRange(time.range) == (body as NSString).length
            let head = trim((body as NSString).substring(to: time.range.location))
            guard time.range(at: 6).location != NSNotFound, time.range(at: 1).location == NSNotFound,
                  head.isEmpty || trailing else { return fallback() }
            let end = time.range(at: 9)
            let marker = end.location == NSNotFound ? "" : (body as NSString).substring(with: end)
            explicitAlarm = !head.isEmpty && reminderWords.contains(where: marker.contains) && !marker.contains("前")
            guard marker.isEmpty || explicitAlarm else { return fallback() }
            clock = trim((body as NSString).substring(with: time.range)).trimmingCharacters(in: CharacterSet(charactersIn: "在于"))
            body = trim((body as NSString).replacingCharacters(in: time.range, with: ""))
            if explicitAlarm && body.hasSuffix("请") { body = trim(String(body.dropLast())) }
        }
        let intent = planWords.firstMatch(in: body, range: range(body))
        if let intent { body = trim((body as NSString).substring(from: NSMaxRange(intent.range))) }
        guard !body.isEmpty, !reminderWords.contains(where: body.contains),
              !body.contains("提心我"), !body.contains("截止"), !body.contains("到期"),
              unparsedDate.firstMatch(in: body, range: range(body)) == nil,
              absolute || intent != nil || (!before.isEmpty && !suffix.isEmpty) || silent,
              intent != nil || TaskSplitter.action.firstMatch(in: body, range: range(body)) != nil ||
              occasion.firstMatch(in: body, range: range(body)) != nil ||
              (date != label && englishTask.firstMatch(in: body, range: range(body)) != nil) else { return fallback() }
        if incompleteClock.firstMatch(in: body, range: range(body)) != nil { return review("请检查日期和时间") }
        guard let start = dateFor(date, now: now, calendar: calendar),
              let end = calendar.date(byAdding: .day, value: 1, to: start), end > now else { return review() }
        var result = Interpretation(text: body)
        if let clock {
            if silent && (explicitAlarm || offset != nil) { return review() }
            let marker = additionalAlarm.map { "截止，" + $0 } ?? (explicitAlarm ? "" : silent ? "截止" : "前\(offset ?? "")提醒我")
            var parsed = explicitTime(date + clock + marker, now: now, calendar: calendar)
            if parsed.caution != nil {
                parsed.text = raw
                for i in parsed.choices.indices {
                    parsed.choices[i].taskText = body
                    if explicitAlarm { parsed.choices[i].dayEnd = end }
                }
                return parsed
            }
            guard parsed.schedule.anchor != nil else { return review() }
            result.schedule = parsed.schedule
            if !explicitAlarm { return result }
        }
        result.schedule.deadline = end
        result.schedule.allDay = true
        if !silent && !explicitAlarm {
            guard let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: start) else { return review() }
            if let offset {
                guard let minutes = durationMinutes(offset), minutes.isMultiple(of: 1440),
                      let fire = calendar.date(byAdding: .day, value: -(minutes / 1440), to: morning),
                      fire > now else { return review("请确认具体提醒时间") }
                result.schedule.reminder = fire
            } else {
                result.schedule.reminder = morning > now ? morning : now.addingTimeInterval(600)
            }
        }
        if let fire = result.schedule.reminder, fire >= end { return review("请确认具体提醒时间") }
        return result
    }
}
