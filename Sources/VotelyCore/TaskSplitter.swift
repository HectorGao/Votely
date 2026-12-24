import Foundation

/// Suggestions remain editable. Only clear, complete tasks qualify for hands-free capture.
public enum TaskSplitter {
    private static let verb = "(?:把|去|给|发|交|提交|写|做|买|带|取|拿|订|预订|预约|整理|检查|查|核对|确认|处理|联系|回复|回|更新|准备|打印|寄|交付|开会|看|读|完成|付|还|打|备份|安排|问|修改|复核|发送|洗|换|修|吃|喝|接|送|浇|收|跑|练|记得|提醒我)"
    static let action = try! NSRegularExpression(pattern: "^(?:先|记得|我要|需要)?\(verb)")
    private static let boundary = try! NSRegularExpression(
        pattern: "(?:[，,、。；;\\n]\\s*)?(?:然后再?|接着|接下来|最后再?|另外再?|还有|还要|再(?=\(verb)))|[，,、。；;\\n]+")
    private static let number = try! NSRegularExpression(
        pattern: "(?:^|[\\n，,。；; ]+)(?:第[一二三四五六七八九十]+[件项个]?|[1-9][0-9]?[、.．)](?!\\d)|[-•])\\s*[:：、，,]?\\s*")

    public static func suggest(_ text: String, now: Date, calendar: Calendar = .current) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        guard range.length <= 1200, range.length >= 4 else { return [] }
        let numbered = number.numberOfMatches(in: text, range: range) >= 2
        let raw = numbered ? number.stringByReplacingMatches(in: text, range: range, withTemplate: "\n") : text
        let source = raw as NSString
        let separators = boundary.matches(in: raw, range: NSRange(location: 0, length: source.length))
        guard !separators.isEmpty else { return [] }
        var pieces: [String] = []
        var start = 0
        var joiner = ""
        var previousIsTimeOnly = false
        for index in 0...separators.count {
            let end = index < separators.count ? separators[index].range.location : source.length
            let clause = source.substring(with: NSRange(location: start, length: end - start))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !clause.isEmpty {
                let interpretation = MandarinTime.parse(clause, now: now, calendar: calendar)
                let content = interpretation.text
                let beginsAction = action.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)) != nil
                let explicit = joiner.contains(where: { "；;\n".contains($0) || $0.isLetter })
                let currentIsTimeOnly = interpretation.timeOnly || MandarinTime.isDatePrefix(clause)
                    || clause.hasPrefix("提前") || clause.hasPrefix("截止前")
                if pieces.isEmpty || ((explicit || beginsAction) && !previousIsTimeOnly && !currentIsTimeOnly) {
                    pieces.append(clause)
                } else {
                    pieces[pieces.count - 1] += joiner + clause
                }
                previousIsTimeOnly = pieces.count == 1 && currentIsTimeOnly && pieces[0] == clause
            }
            if index < separators.count {
                let match = separators[index].range
                joiner = source.substring(with: match)
                start = NSMaxRange(match)
            }
        }
        return (2...12).contains(pieces.count) ? pieces : []
    }
}

extension Draft {
    public func splitParts() -> [Draft] {
        guard let rows = splitRows, (2...12).contains(rows.count) else { return [] }
        return rows.enumerated().map { index, row in
            var part = index == 0 ? self : Draft(now: reference)
            part.text = row.trimmingCharacters(in: .whitespacesAndNewlines)
            part.splitRows = nil
            part.marked = true
            if index == 0 {
                part.sourceText = sourceText ?? text
                if customSchedule?.anchor == nil { part.customSchedule = nil }
            }
            return part
        }
    }
}


/// Keep context separate from the reason so the UI can translate the whole
/// message without trying to parse an already formatted sentence.
public struct SpeechIssue: Sendable, Equatable {
    public let reason: String
    public var task: Int? = nil
    public var keptTime = false
}

/// Parse all clauses against one clock. A single uncertain row keeps the
/// entire utterance available to edit, without leaving partial alarms behind.
public struct VoiceCapture: Sendable {
    public let draft: Draft
    public let issue: SpeechIssue?
    public var count: Int { draft.splitRows?.count ?? 1 }

    public init(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        var draft = Draft(now: now)
        draft.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = TaskSplitter.suggest(draft.text, now: now, calendar: calendar)
        if !rows.isEmpty { draft.splitRows = rows }
        self.draft = draft
        let parts = rows.isEmpty ? [draft] : draft.splitParts()
        for (index, part) in parts.enumerated() {
            let parsed = part.resolved(calendar: calendar)
            let number = rows.isEmpty ? nil : index + 1
            if let reason = parsed.caution {
                issue = SpeechIssue(reason: parsed.choices.isEmpty ? reason : "请说清上午或下午。", task: number)
                return
            }
            if parsed.timeOnly || !parsed.text.contains(where: { $0.isLetter || $0.isNumber }) {
                issue = SpeechIssue(reason: "请补充要做的事。", task: number)
                return
            }
            if !rows.isEmpty, parsed.schedule.anchor == nil,
               TaskSplitter.action.firstMatch(in: parsed.text, range: NSRange(parsed.text.startIndex..., in: parsed.text)) == nil {
                issue = SpeechIssue(reason: "请用动作开头，例如「取快递」。", task: number)
                return
            }
        }
        issue = nil
    }

    /// A translated tour preset is already structured. It uses the same
    /// save, scheduling and undo transaction as a successful dictation.
    public init?(exampleTasks: [String], firstReminder: Date, now: Date = Date()) {
        guard (1...12).contains(exampleTasks.count), firstReminder > now,
              exampleTasks.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        var draft = Draft(now: now)
        draft.text = exampleTasks.joined(separator: "\n")
        draft.customSchedule = Schedule(reminder: firstReminder)
        if exampleTasks.count > 1 { draft.splitRows = exampleTasks }
        self.draft = draft
        issue = nil
    }
}
