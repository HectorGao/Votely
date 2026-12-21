import Foundation

public struct Reminder: Equatable, Codable, Sendable {
    public static let prefix = "votely.note."
    public let id: UUID
    public let fire: Date
    public let text: String
    public let deadline: Date?
    public var identifier: String { Self.prefix + id.uuidString }
    public var lateIfSnoozed: Bool {
        guard let deadline else { return false }
        return deadline > fire && deadline < fire.addingTimeInterval(600)
    }

    public init?(_ note: Note) {
        guard note.active, let time = note.schedule.reminder else { return nil }
        id = note.id
        fire = time
        text = String(note.text.prefix(200))
        deadline = note.schedule.deadline
    }

    public static func upcoming(in board: Board, now: Date) -> [Self] {
        board.active.compactMap(Reminder.init).filter { $0.fire > now }.sorted { $0.fire < $1.fire }
    }
}

/// The app owns a single system request per active reminder. A changed request
/// replaces the previous request with the same identifier.
public struct ReminderPlan {
    public let remove: [String]
    public let schedule: [Reminder]

    public init(desired: [Reminder], pending: [String: Reminder]) {
        let keep = Set(desired.map(\.identifier))
        remove = pending.keys.filter { $0.hasPrefix(Reminder.prefix) && !keep.contains($0) }
        schedule = desired.filter { pending[$0.identifier] != $0 }
    }
}
