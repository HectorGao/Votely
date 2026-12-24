import Foundation
import CoreGraphics

public struct Board: Codable, Equatable, Sendable {
    public private(set) var notes: [Note] = []
    public private(set) var exampleInstallation: String?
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

    public func remindersDue(at date: Date) -> [Note] {
        notes.filter { $0.needsPrompt(at: date) }.sorted {
            ($0.schedule.reminder ?? .distantFuture) < ($1.schedule.reminder ?? .distantFuture)
        }
    }

    public mutating func acknowledge(_ id: UUID, fire: Date) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active && $0.schedule.reminder == fire }) else { return }
        notes[i].acknowledgedReminder = fire
    }

    /// A page keeps its number as the reading order rotates. On older boards
    /// take the first visible order as the baseline, then persist it on turn.
    public func pageNumbers(for item: Note) -> [UUID: Int] {
        let pages = members(of: item)
        let ordered = pages.allSatisfy({ $0.stackOrder != nil })
            ? pages.sorted { ($0.stackOrder ?? 0) < ($1.stackOrder ?? 0) } : pages
        return Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element.id, $0.offset + 1) })
    }

    private mutating func numberStack(_ key: UUID) {
        var number = 0
        for i in notes.indices where notes[i].active && notes[i].groupKey == key {
            number += 1
            notes[i].stackOrder = number
        }
    }

    /// The array order is the explicit reading order. Clock ticks never reorder a stack.
    public mutating func reveal(_ id: UUID) {
        guard let item = note(id), item.active else { return }
        let slots = notes.indices.filter { notes[$0].active && notes[$0].groupKey == item.groupKey }
        guard let offset = slots.firstIndex(where: { notes[$0].id == id }), offset != 0 else { return }
        if slots.contains(where: { notes[$0].stackOrder == nil }) { numberStack(item.groupKey) }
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
        guard draft.splitRows == nil else { return nil }
        let raw = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let parsed = draft.resolved(calendar: calendar)
        let id: UUID
        if let target = draft.target {
            guard let index = notes.firstIndex(where: { $0.id == target && $0.active }) else { return nil }
            id = target
            let changed = notes[index].text != parsed.text
            if changed || notes[index].schedule != parsed.schedule || notes[index].isMarked != draft.marked {
                notes[index].example = nil
            }
            notes[index].text = parsed.text
            if notes[index].original == nil, (draft.sourceText ?? raw) != parsed.text {
                notes[index].original = draft.sourceText ?? raw
            }
            notes[index].isMarked = draft.marked
            if notes[index].schedule.reminder != parsed.schedule.reminder { notes[index].acknowledgedReminder = nil }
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

    /// A single transaction keeps the original identity, preserves other
    /// drafts and inserts all new cards together in spoken order.
    public mutating func saveSplit(_ draft: Draft, position: CGPoint, now: Date,
                                   calendar: Calendar = .current) -> [UUID] {
        let parts = draft.splitParts()
        guard let first = parts.first, parts.allSatisfy({ !$0.text.isEmpty }) else { return [] }
        var updated = self
        guard let id = updated.save(first, position: position, now: now, calendar: calendar),
              let index = updated.notes.firstIndex(where: { $0.id == id }) else { return [] }
        let primary = updated.notes[index]
        let group = primary.hasOwnLevel ? UUID() : primary.group ?? UUID()
        if !primary.hasOwnLevel {
            updated.notes[index].group = group
            updated.notes[index].spreadID = nil
        }
        var children: [Note] = []
        for piece in parts.dropFirst() {
            let parsed = piece.resolved(calendar: calendar)
            var note = Note(text: parsed.text, original: parsed.text == piece.text ? nil : piece.text,
                            marked: true, schedule: parsed.schedule,
                            position: primary.hasOwnLevel ? position : primary.position, now: now)
            note.group = group
            note.choices = parsed.choices
            note.pendingReason = parsed.caution
            children.append(note)
        }
        updated.notes.insert(contentsOf: children, at: index + 1)
        updated.reveal(id)
        updated.numberStack(group)
        self = updated
        return [id] + children.map(\.id)
    }

    /// A guide capture owns no editor, even when a new-note draft is open.
    public mutating func insert(_ capture: VoiceCapture, at point: CGPoint, now: Date,
                                calendar: Calendar = .current) -> [Note] {
        guard capture.issue == nil else { return [] }
        var candidate = self
        let draft = capture.draft
        let ids: [UUID]
        if draft.splitRows != nil {
            ids = candidate.saveSplit(draft, position: point, now: now, calendar: calendar)
        } else if let id = candidate.save(draft, position: point, now: now, calendar: calendar) {
            ids = [id]
        } else { return [] }
        let created = ids.compactMap(candidate.note)
        guard created.count == capture.count,
              created.allSatisfy({ $0.pendingReason == nil && ($0.schedule.firstEvent ?? .distantFuture) > now }) else {
            return []
        }
        candidate.drafts["new"] = drafts["new"]
        self = candidate
        return created
    }

    /// Undo only untouched, active cards from this specific capture. Acknowledging
    /// the alert is safe, but keep edits, new drafts, snoozes and completed tasks.
    @discardableResult
    public mutating func undoCapture(_ created: [Note]) -> Int {
        let undoable = Set(created.compactMap { original -> UUID? in
            guard original.active, let current = note(original.id), drafts[original.id.uuidString] == nil else { return nil }
            var expected = original
            expected.acknowledgedReminder = current.acknowledgedReminder
            return expected == current ? original.id : nil
        })
        notes.removeAll { undoable.contains($0.id) }
        return undoable.count
    }

    public mutating func complete(_ id: UUID, at now: Date, calendar: Calendar = .current) {
        guard let index = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        let current = notes[index]
        close(id, as: .completed, at: now)
        guard let plan = current.schedule.nextCycle(after: now, calendar: calendar) else { return }
        var next = Note(text: current.text, original: current.original, marked: current.isMarked,
                        schedule: plan, position: current.position, now: now)
        next.group = current.group
        next.stackOrder = current.stackOrder
        next.isFloating = current.isFloating
        next.desktopOnly = current.desktopOnly
        notes[index].nextOccurrenceID = next.id
        // Let the next item in a stack come forward after completion.
        let last = notes.lastIndex { $0.groupKey == current.groupKey } ?? index
        notes.insert(next, at: last + 1)
    }

    public mutating func archive(_ id: UUID, at now: Date) {
        close(id, as: .shelved, at: now)
    }

    /// An undo token for one completed occurrence. A later occurrence may have
    /// been edited or completed since, so never roll the whole board back.
    public struct DeletedCompletion: Sendable {
        fileprivate let note: Note
        fileprivate let draft: Draft?
        fileprivate let index: Int
    }

    @discardableResult
    public mutating func deleteCompleted(_ id: UUID) -> DeletedCompletion? {
        guard let index = notes.firstIndex(where: { $0.id == id && $0.isCompleted }) else { return nil }
        // Keep the previous occurrence's link. Restoring it must not create
        // a second repeating series when this occurrence no longer exists.
        return DeletedCompletion(note: notes.remove(at: index),
                                 draft: drafts.removeValue(forKey: id.uuidString), index: index)
    }

    public mutating func undoDeletion(_ deletion: DeletedCompletion) {
        let note = deletion.note
        guard !notes.contains(where: { $0.id == note.id }) else { return }
        notes.insert(note, at: min(deletion.index, notes.count))
        if let draft = deletion.draft { drafts[draft.key] = draft }
    }

    private mutating func close(_ id: UUID, as reason: Note.Closure, at now: Date) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        notes[i].archivedAt = now
        notes[i].closedAs = reason
    }

    public mutating func restore(_ id: UUID, calendar: Calendar = .current) {
        guard let old = note(id), !old.active else { return }
        var ordinary = false
        if let link = old.nextOccurrenceID {
            // Undo a generated next occurrence only while it is still pristine.
            // Older history never spawns a duplicate repeating series.
            if let successor = notes.firstIndex(where: { $0.id == link && $0.active }),
               let date = old.archivedAt, notes[successor].text == old.text,
               notes[successor].schedule == old.schedule.nextCycle(after: date, calendar: calendar),
               notes[successor].group == old.group, notes[successor].position == old.position,
               notes[successor].isFloating == old.isFloating, notes[successor].desktopOnly == old.desktopOnly,
               notes[successor].isMarked == old.isMarked, drafts[link.uuidString] == nil {
                notes.remove(at: successor)
            } else { ordinary = true }
        }
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].nextOccurrenceID = nil
        if ordinary { notes[i].schedule.setRepeat(nil) }
        notes[i].archivedAt = nil
        notes[i].closedAs = nil
        followGroup(at: i)
        reveal(id)
    }

    public mutating func choose(_ choice: TimeChoice, for id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }), notes[i].choices.contains(choice) else { return }
        if let title = choice.taskText {
            if notes[i].original == nil { notes[i].original = notes[i].text }
            notes[i].text = title
        }
        setSchedule(choice.schedule, for: id)
    }

    public mutating func setSchedule(_ schedule: Schedule, for id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        let previous = notes[i].schedule
        if previous != schedule { notes[i].example = nil }
        if previous.reminder != schedule.reminder { notes[i].acknowledgedReminder = nil }
        notes[i].schedule = schedule
        notes[i].choices = []
        notes[i].pendingReason = nil
        if drafts[id.uuidString]?.customSchedule == previous {
            drafts[id.uuidString]?.customSchedule = schedule
        }
    }

    public mutating func snooze(_ id: UUID, now: Date) {
        guard var time = note(id)?.schedule else { return }
        let regular = time.regularReminder ?? time.reminder
        time.reminder = now.addingTimeInterval(600)
        if time.repetition != nil { time.regularReminder = regular }
        setSchedule(time, for: id)
    }

    public mutating func advanceRepeats(at now: Date, calendar: Calendar = .current) {
        for item in active where item.schedule.repetition != nil {
            let current = item.schedule.currentCycle(on: now, calendar: calendar)
            if current != item.schedule { setSchedule(current, for: item.id) }
        }
    }

    public mutating func move(_ id: UUID, to point: CGPoint) {
        guard let item = note(id), item.active else { return }
        for i in notes.indices where notes[i].groupKey == item.groupKey {
            notes[i].position = point
        }
    }

    /// Each stack is one window. Lift only the page that needs its own
    /// level, keeping its old group and reading slot for the return trip.
    public mutating func toggleFloat(_ id: UUID, separatePosition: CGPoint, allPinned: Bool = false) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        let separate = members(of: notes[i]).count > 1
        let pin = !notes[i].isOnTop(allPinned: allPinned)
        notes[i].isFloating = pin && !allPinned
        notes[i].desktopOnly = allPinned && !pin ? true : nil
        if notes[i].hasOwnLevel {
            if notes[i].spreadID != nil {
                notes[i].spreadID = nil
                notes[i].stackOrder = nil
            }
            if separate { notes[i].position = separatePosition }
        } else {
            followGroup(at: i)
        }
    }

    public var pinExceptions: Int { notes.count { $0.active && $0.desktopOnly == true } }

    public mutating func clearPinExceptions() {
        for i in notes.indices where notes[i].desktopOnly == true {
            notes[i].desktopOnly = nil
            followGroup(at: i)
        }
    }

    private mutating func followGroup(at index: Int) {
        let item = notes[index]
        if let peer = members(of: item).first(where: { $0.id != item.id }) {
            notes[index].position = peer.position
        }
    }

    /// Merge two desktop stacks. Cards with their own window level stay independent.
    public mutating func join(_ source: UUID, onto destination: UUID) {
        guard let from = note(source), let to = note(destination),
              from.active, to.active, !from.hasOwnLevel, !to.hasOwnLevel,
              from.groupKey != to.groupKey else { return }
        let group = to.group ?? UUID()
        // A sheet lands on top of the destination. Unrelated menu slots and
        // the reading order within each half stay intact, even after turns.
        let pages = members(of: from) + members(of: to)
        let keys = Set(pages.map(\.id))
        let slots = notes.indices.filter { keys.contains(notes[$0].id) }
        for (offset, i) in slots.enumerated() {
            notes[i] = pages[offset]
            notes[i].group = group
            notes[i].position = to.position
            notes[i].spreadID = nil
        }
        if let former = from.group {
            for i in notes.indices where notes[i].group == former { notes[i].group = group }
        }
        numberStack(group)
    }

    /// Validate the whole pickup first. A stale or re-pinned target should
    /// never cause a partial drop.
    public mutating func collect(_ source: UUID, targets: [UUID], at point: CGPoint) {
        guard !targets.isEmpty, let first = note(source), !first.hasOwnLevel, first.active else { return }
        var groups = Set([first.groupKey])
        for id in targets {
            guard let item = note(id), item.active, !item.hasOwnLevel,
                  groups.insert(item.groupKey).inserted else { return }
        }
        for id in targets { join(source, onto: id) }
        move(source, to: point)
    }

    /// Array slots retain the front sheet and current reading order. Keep
    /// stackOrder separately so a turn before shaking doesn't renumber pages.
    public mutating func spread(_ id: UUID, positions: [CGPoint]) {
        guard let front = note(id), front.active, !front.hasOwnLevel, let group = front.group else { return }
        let slots = notes.indices.filter { notes[$0].active && notes[$0].groupKey == group }
        guard slots.count > 1, slots.count == positions.count, notes[slots[0]].id == id else { return }
        if slots.contains(where: { notes[$0].stackOrder == nil }) { numberStack(group) }
        for (offset, i) in slots.enumerated() {
            notes[i].group = nil
            notes[i].spreadID = group
            notes[i].position = positions[offset]
        }
    }

    public func looseSheets(for id: UUID) -> [Note] {
        guard let item = note(id), item.active, let key = item.spreadID else { return [] }
        return active.filter { $0.spreadID == key && $0.group == nil && !$0.hasOwnLevel }
    }

    public mutating func gather(_ id: UUID) {
        let loose = looseSheets(for: id)
        guard loose.count > 1, let anchor = loose.first(where: { $0.id == id }),
              let former = anchor.spreadID else { return }
        let group = active.contains { $0.group == former && !$0.hasOwnLevel } ? UUID() : former
        let ids = Set(loose.map(\.id))
        for i in notes.indices where ids.contains(notes[i].id) {
            notes[i].group = group
            notes[i].spreadID = nil
            notes[i].position = anchor.position
        }
    }

    public mutating func detach(_ id: UUID, to point: CGPoint) {
        guard let i = notes.firstIndex(where: { $0.id == id && $0.active }) else { return }
        notes[i].group = nil
        notes[i].spreadID = nil
        notes[i].stackOrder = nil
        notes[i].position = point
    }

    public static let examples = [
        "说一句，留在桌面上\n按住 ⌃⌥V 说「去买牛奶，然后取快递」，可拆成两张。⌃⌥N 打字。拖右下角统一调大小。",
        "让便签准时提醒你\n试说「一分钟后提醒我喝水」。点时钟可设每天、工作日或每周重复。只设截止会变色。",
        "摇散，再按你的顺序叠好\n滚动翻页。按住正文快速来回摇动可散开。长按片刻，再拖到其他便签上，停一下就能逐张带走。"
    ]

    /// Only the three built-in samples can be relabeled. Any edit or pending
    /// draft makes the text personal, even if it matches a sample verbatim.
    public mutating func localizeExamples(_ labels: [String]) {
        for i in notes.indices {
            guard let slot = notes[i].example, labels.indices.contains(slot),
                  drafts[notes[i].id.uuidString] == nil else { continue }
            notes[i].text = labels[slot]
        }
    }

    /// Sample cards are isolated from personal stacks. Reuse each slot on
    /// reinstall and keep drafts intact, including an unsaved edit to a sample.
    public mutating func showExamples(installation: String, at point: CGPoint, now: Date, force: Bool = false) {
        guard force || exampleInstallation != installation else { return }
        let group = UUID()
        var pages: [Note] = []
        for i in notes.indices where notes[i].example != nil && drafts[notes[i].id.uuidString] != nil {
            notes[i].example = nil
        }
        for (index, text) in Self.examples.enumerated() {
            let existing = notes.firstIndex { $0.example == index }
            let id = existing.map { notes.remove(at: $0).id } ?? UUID()
            var page = Note(id: id, text: text, position: point, now: now)
            page.example = index
            page.stackOrder = index + 1
            page.group = group
            pages.append(page)
        }
        notes.append(contentsOf: pages)
        exampleInstallation = installation
    }

    public mutating func hideExamples(at date: Date) {
        for i in notes.indices where notes[i].active && notes[i].example != nil {
            if drafts[notes[i].id.uuidString] != nil {
                notes[i].example = nil
            } else {
                notes[i].archivedAt = date
                notes[i].closedAs = .shelved
            }
        }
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
