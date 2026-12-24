// Generate the cross-platform acceptance table using the shipping Mac grammar.
// Compile this file alongside Sources/VotelyCore/*.swift. No app state is read.
import Foundation

@main
struct Reference {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))!
        func minutes(_ d: Date?) -> String {
            d.map { String(Int($0.timeIntervalSince(now) / 60)) } ?? "-"
        }
        while let line = readLine() {
            let input = String(line.prefix { $0 != "\t" })
            let text = input.replacingOccurrences(of: "\\n", with: "\n")
            let capture = VoiceCapture(text, now: now, calendar: calendar)
            let draft = capture.draft
            let parts = draft.splitRows == nil ? [draft] : draft.splitParts()
            let values = parts.map { part -> String in
                let result = part.resolved(calendar: calendar)
                let plan = result.schedule
                return [
                    result.text.replacingOccurrences(of: "\n", with: "\\n"),
                    minutes(plan.reminder), minutes(plan.deadline),
                    plan.repetition?.rawValue ?? "once",
                    plan.allDay ? "day" : "time",
                    result.choices.map { minutes($0.time) }.joined(separator: "/")
                ].joined(separator: "|")
            }
            print(([input, capture.issue == nil ? "save" : "review"] + values).joined(separator: "\t"))
        }
    }
}
