import Foundation
import CoreGraphics

public struct Board: Codable, Equatable, Sendable {
    public private(set) var notes: [Note] = []
    public var drafts: [String: Draft] = [:]
    public init() {}

    public var active: [Note] { notes.filter(\.active) }
    public var closed: [Note] {
        notes.filter { !$0.active }.sorted { $0.archivedAt! > $1.archivedAt! }
    }
    public var completed: [Note] { closed.filter(\.isCompleted) }
    public var shelved: [Note] { closed.filter { !$0.isCompleted } }
    public var visible: [Note] {
        var shown = Set<UUID>()
        return active.filter { shown.insert($0.groupKey).inserted }
    }
    public func note(_ id: UUID) -> Note? { notes.first { $0.id == id } }

    public func members(of note: Note) -> [Note] {
        active.filter { $0.groupKey == note.groupKey }
    }

    /// The array order is the explicit reading order. Clock ticks never reorder a stack.
    public mutating func reveal(_ id: UUID) {
        guard let item = note(id), item.active else { return }
        let slots = notes.indices.filter { notes[$0].active && notes[$0].groupKey == item.groupKey }
        guard let offset = slots.firstIndex(where: { notes[$0].id == id }), offset != 0 else { return }
        // Rotate this stack's slots in place. Selecting a title must not reverse
        // the next two pages or move other stacks in the menu bar list.
        let pages = slots.map { notes[$0] }
        for (index, slot) in slots.enumerated() {
            notes[slot] = pages[(index + offset) % pages.count]
        }
    }

    public mutating func cycle(_ id: UUID, direction: StackDirection = .next) {
        guard let item = note(id), item.active else { return }
        let pages = members(of: item)
        guard pages.count > 1, pages.first?.id == id else { return }
        reveal(pages[direction == .next ? 1 : pages.count - 1].id)
    }

    @discardableResult
    public mutating func save(_ draft: Draft, position: CGPoint = .zero,
                              now: Date = Date(), calendar: Calendar = .current) -> UUID? {
        let raw = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let parsed = draft.resolved(calendar: calendar)
        let id: UUID
        if let target = draft.target {
            guard let index = notes.firstIndex(where: { $0.id == target && $0.active }) else { return nil }
            id = target
            let changed = notes[index].text != parsed.text
            notes[index].text = parsed.text
            if notes[index].original == nil, let source = draft.sourceText, source != parsed.text {
                notes[index].original = source
            }
            notes[index].isMarked = draft.marked
            notes[index].schedule = parsed.schedule
            if notes[index].pendingReason == nil || parsed.schedule.anchor != nil || changed {
                notes[index].choices = parsed.choices
                notes[index].pendingReason = parsed.caution
            }
        } else {
            let original = draft.sourceText ?? raw
            var note = Note(text: parsed.text, original: original == parsed.text ? nil : original, marked: draft.marked,
                            schedule: parsed.schedule, position: position, now: now)
            note.choices = parsed.choices
            note.pendingReason = parsed.caution
            notes.insert(note, at: 0)
            id = note.id
        }
        drafts[draft.key] = nil
        return id
    }

    public mutating func complete(_ id: UUID, at now: Date) {
        close(id, as: .completed, at: now)
    }

    public mutating func archive(_ id: UUID, at now: Date) {
        close(id, as: .shelved, at: now)
    }

    private mutating func close(_ id: UUID, as reason: Note.Closure, at now: Date) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        notes[i].archivedAt = now
        notes[i].closedAs = reason
    }

    public mutating func restore(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id && !$0.active }) else { return }
        notes[i].archivedAt = nil
        notes[i].closedAs = nil
        followGroup(at: i)
        reveal(id)
    }

    public mutating func setSchedule(_ schedule: Schedule, for id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        let previous = notes[i].schedule
        notes[i].schedule = schedule
        notes[i].choices = []
        notes[i].pendingReason = nil
        if drafts[id.uuidString]?.customSchedule == previous {
            drafts[id.uuidString]?.customSchedule = schedule
        }
    }

    public mutating func snooze(_ id: UUID, now: Date) {
        guard var time = note(id)?.schedule else { return }
        time.reminder = now.addingTimeInterval(600)
        setSchedule(time, for: id)
    }

    public mutating func move(_ id: UUID, to point: CGPoint) {
        guard let item = note(id), item.active else { return }
        for i in notes.indices where notes[i].groupKey == item.groupKey {
            notes[i].position = point
        }
    }

    public mutating func toggleFloat(_ id: UUID, separatePosition: CGPoint) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        let separate = members(of: notes[i]).count > 1
        notes[i].isFloating.toggle()
        if notes[i].isFloating {
            if separate { notes[i].position = separatePosition }
        } else {
            followGroup(at: i)
        }
        reveal(id)
    }

    private mutating func followGroup(at index: Int) {
        let item = notes[index]
        if let peer = members(of: item).first(where: { $0.id != item.id }) {
            notes[index].position = peer.position
        }
    }

    /// Merge two desktop stacks. Floating cards stay independent until unpinned.
    public mutating func join(_ source: UUID, onto destination: UUID) {
        guard let from = note(source), let to = note(destination),
              from.active, to.active, !from.isFloating, !to.isFloating,
              from.groupKey != to.groupKey else { return }
        let group = to.group ?? UUID()
        for i in notes.indices {
            let item = notes[i]
            if item.groupKey == from.groupKey || item.groupKey == to.groupKey {
                notes[i].group = group
                notes[i].position = to.position
            } else if item.group == from.group, from.group != nil {
                notes[i].group = group
            }
        }
        reveal(source)
    }

    public mutating func detach(_ id: UUID, to point: CGPoint) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        notes[i].group = nil
        notes[i].position = point
    }
}

public struct BoardFile {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func read() throws -> Board {
        guard FileManager.default.fileExists(atPath: url.path) else { return Board() }
        let value = try JSONDecoder().decode(Board.self, from: Data(contentsOf: url))
        guard Set(value.notes.map(\.id)).count == value.notes.count,
              value.drafts.allSatisfy({ $0.key == $0.value.key }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return value
    }

    public func write(_ board: Board) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(board)
        try data.write(to: url, options: .atomic)
    }
}
