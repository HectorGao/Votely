import Foundation
import Observation
import VotelyCore

/// One immutable destination per editor. A panel switch replaces this object
/// instead of rebinding its save button to whichever card happens to be visible.
@MainActor @Observable
final class Editor: Identifiable {
    let id = UUID()
    var draft: Draft {
        didSet {
            if oldValue != draft {
                problem = nil
                changed?(draft)
            }
        }
    }
    var timing = false
    var keepInlineText = false
    var problem: EntryIssue?
    var issue: String? { problem?.message }
    var focus = UUID()
    @ObservationIgnored var changed: ((Draft) -> Void)?
    @ObservationIgnored private var beforeTiming: Schedule?
    @ObservationIgnored private var beforeText: String?
    @ObservationIgnored private var timingText: String?

    @ObservationIgnored private var recognizeFirstEdit: Bool
    init(_ draft: Draft, recognizeFirstEdit: Bool = false) {
        self.draft = draft
        self.recognizeFirstEdit = recognizeFirstEdit
    }
    var parsed: Interpretation { draft.resolved() }
    var schedule: Schedule { draft.customSchedule ?? parsed.schedule }
    var suggestions: [String] { TaskSplitter.suggest(draft.text, now: draft.reference) }

    func beginSplit() {
        let rows = suggestions
        guard rows.count >= 2 else { return }
        timing = false
        draft.splitRows = rows
    }

    func cancelSplit() {
        draft.splitRows = nil
        focus = UUID()
    }

    func type(_ value: String) {
        if recognizeFirstEdit && draft.text != value {
            recognizeFirstEdit = false
            if !timing && draft.customSchedule?.anchor == nil {
                draft.reference = Date()
                draft.customSchedule = nil
            }
        }
        if draft.text.isEmpty && !value.isEmpty { draft.reference = Date() }
        draft.text = value
    }

    func beginTiming() {
        guard !timing else { return }
        recognizeFirstEdit = false
        beforeTiming = draft.customSchedule
        beforeText = draft.text
        useParsedTime()
        timingText = draft.text
        timing = true
    }

    func cancelTiming() {
        draft.customSchedule = beforeTiming
        // "Cancel" belongs to the clock. Text typed while adjusting a time
        // still belongs to the user.
        if draft.text == timingText, let beforeText {
            draft.text = beforeText
            if beforeTiming == nil { draft.sourceText = nil }
        }
        timing = false
        focus = UUID()
    }

    func useParsedTime() {
        let suggestion = parsed
        if draft.customSchedule == nil && suggestion.schedule.anchor != nil {
            draft.sourceText = draft.text
            draft.text = suggestion.text
        }
        draft.customSchedule = suggestion.schedule
    }

    func setReminder(_ date: Date?) {
        var plan = schedule
        plan.reminder = date
        plan.setRepeat(plan.repetition)
        draft.customSchedule = plan
    }

    func setRepeat(_ rule: RepeatRule?, now: Date) {
        var plan = schedule
        plan.setRepeat(rule)
        if let alarm = plan.reminder, alarm <= now, let next = plan.nextCycle(after: now) { plan = next }
        draft.customSchedule = plan
    }

    func setDeadline(_ value: Date?, allDay: Bool) {
        var plan = schedule
        plan.allDay = value != nil && allDay
        if let value, allDay {
            let cal = Calendar.current
            plan.deadline = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: value))
        } else {
            plan.deadline = value
        }
        draft.customSchedule = plan
    }

    func validate(now: Date, previous: Schedule?) -> Bool {
        if draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problem = .notice("先写下一句话，或点麦克风口述。")
            return false
        }
        if let reminder = schedule.reminder, reminder <= now, reminder != previous?.reminder {
            problem = .notice("提醒时间已过，点时钟改期或取消提醒。")
            return false
        }
        return true
    }
}
