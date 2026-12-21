import AppKit
import Observation
import VotelyCore

@MainActor @Observable
final class Workspace {
    enum Page: Hashable { case list, completed, archive, compose }
    private(set) var board: Board
    private(set) var page: Page = .list
    private(set) var editor = Editor(Draft())
    private(set) var now = Date()
    private(set) var dirty = false
    private(set) var readError = false
    private(set) var storageNotice: String?
    var notificationNotice: String?
    var shortcutNotice: String?
    var stackTarget: UUID?
    var draggingID: UUID?
    var appearance: String {
        didSet {
            if !testing { UserDefaults.standard.set(appearance, forKey: "appearance") }
            windows?.styleChanged()
        }
    }
    let voice = VoiceSession()
    let file: BoardFile
    let testing: Bool

    @ObservationIgnored weak var windows: WindowManager?
    @ObservationIgnored var alerts: Alerts?
    @ObservationIgnored private var draftWrite: Task<Void, Never>?
    @ObservationIgnored private var forceHold = false

    init(file: BoardFile, testing: Bool = false) {
        self.file = file
        self.testing = testing
        appearance = testing ? "light" : UserDefaults.standard.string(forKey: "appearance") ?? "system"
        do { board = try file.read() }
        catch {
            board = Board()
            readError = true
            storageNotice = "便签文件无法读取，已保护原文件。请在 Finder 中检查。"
        }
        voice.onResult = { [weak self] text, auto in self?.received(text, auto: auto) }
        voice.onTransition = { [weak self] in self?.windows?.voiceChanged() }
    }

    func setupAlerts() {
        guard !testing && !readError else { return }
        let client = Alerts()
        alerts = client
        client.onResponse = { [weak self] reminder, action in
            guard let self, let note = board.note(reminder.id), note.active,
                  note.schedule.reminder == reminder.fire else { return }
            switch action {
            case .open: reveal(note.id)
            case .done: complete(note.id)
            case .later: snooze(note.id)
            }
        }
        client.onNotice = { [weak self] message in
            guard let self, message != notificationNotice else { return }
            notificationNotice = message
            windows?.refresh()
            if let message { windows?.toast(message, action: "设置") { self.settings(.notifications) } }
        }
        client.connect()
        client.reconcile(board: board, ask: false)
    }

    func tick(_ date: Date = Date(), reconcile: Bool = false) {
        let previous = now
        now = date
        let crossed = board.active.contains { note in
            note.schedule.alertDue(at: date) != note.schedule.alertDue(at: previous)
                || note.schedule.urgency(at: date) != note.schedule.urgency(at: previous)
        }
        if crossed || reconcile { windows?.refresh() }
        if reconcile { alerts?.reconcile(board: board, ask: false) }
    }

    @discardableResult
    private func commit(_ candidate: Board, ask: Bool = false) -> Bool {
        guard !readError else { return false }
        do {
            try file.write(candidate)
            let notesChanged = board.notes != candidate.notes
            let before = board.active.compactMap(Reminder.init).sorted { $0.id < $1.id }
            board = candidate
            draftWrite?.cancel()
            dirty = false
            storageNotice = nil
            let after = board.active.compactMap(Reminder.init).sorted { $0.id < $1.id }
            if before != after || ask { alerts?.reconcile(board: board, ask: ask) }
            if notesChanged { windows?.refresh() }
            return true
        } catch {
            storageNotice = "保存失败，原文件未覆盖。请检查磁盘和文件夹权限。"
            windows?.toast("未能写入磁盘", action: "查看") { [weak self] in self?.showList() }
            return false
        }
    }

    private func cache(_ draft: Draft) {
        guard !readError else { return }
        let clean: Bool
        if let id = draft.target, let note = board.note(id) {
            clean = draft.text == note.text && draft.marked == note.isMarked && draft.customSchedule == note.schedule
        } else {
            clean = draft.text.isEmpty && draft.customSchedule?.anchor == nil && !draft.marked
        }
        board.drafts[draft.key] = clean ? nil : draft
        dirty = true
        draftWrite?.cancel()
        draftWrite = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { _ = self?.flush() }
        }
    }

    @discardableResult
    func flush() -> Bool {
        guard dirty else { return true }
        return commit(board)
    }

    func showList(_ destination: Page = .list) {
        guard voice.phase == .ready else { windows?.showHub(); return }
        _ = flush()
        page = destination
        windows?.showHub()
    }

    func compose(_ target: UUID? = nil, timing: Bool = false, activate: Bool = true) {
        guard !readError else { showList(); return }
        guard voice.phase == .ready else { windows?.showHub(); return }
        let note = target.flatMap(board.note)
        if target != nil && note?.active != true { return }
        _ = flush()
        let base = Draft(note: note)
        let draft = board.drafts[base.key] ?? base
        let next = Editor(draft)
        next.changed = { [weak self, weak next] value in
            if self?.editor === next { self?.cache(value) }
        }
        editor = next
        if timing { next.beginTiming() }
        page = .compose
        voice.clearMessage()
        windows?.showHub(activate: activate)
    }

    func hide() {
        guard voice.phase == .ready else { cancelVoice(); return }
        _ = flush()
        windows?.closeHub()
    }

    func discard() {
        guard voice.phase == .ready else { return }
        var next = board
        next.drafts[editor.draft.key] = nil
        if commit(next) { windows?.closeHub() }
    }

    func save(_ source: Editor) {
        guard source === editor, page == .compose, voice.phase == .ready else { return }
        let draft = source.draft
        let previous = draft.target.flatMap(board.note)
        let date = Date()
        guard source.validate(now: date, previous: previous?.schedule) else { return }
        var candidate = board
        guard let id = candidate.save(draft, now: date), let note = candidate.note(id) else {
            source.issue = "这张便签已完成或收起，可先在列表中恢复。"
            return
        }
        if previous == nil, let windows { candidate.move(id, to: windows.freePoint(for: note)) }
        let ask = note.schedule.reminder != nil && note.schedule.reminder != previous?.schedule.reminder
        guard commit(candidate, ask: ask) else { return }
        source.changed = nil
        windows?.closeHub()
        if previous == nil {
            let message = source.parsed.caution != nil ? "已保留原话，时间待确认" : "已钉到桌面"
            windows?.toast(message, action: "撤销", view: { [weak self] in self?.reveal(id) }) { [weak self] in
                self?.archive(id)
            }
        } else {
            windows?.toast("便签已更新", action: "查看") { [weak self] in self?.reveal(id) }
        }
    }

    func complete(_ id: UUID, at time: Date = Date()) { close(id, completed: true, at: time) }
    func archive(_ id: UUID) { close(id, completed: false) }

    private func close(_ id: UUID, completed: Bool, at time: Date = Date()) {
        guard board.note(id)?.active == true else { return }
        var next = board
        if completed { next.complete(id, at: time) }
        else { next.archive(id, at: time) }
        guard commit(next) else { return }
        if page == .compose && editor.draft.target == id {
            cancelVoice()
            windows?.closeHub()
        }
        windows?.toast(completed ? "已完成" : "已收起", action: "撤销", completed: completed,
                       view: { [weak self] in self?.showList(completed ? .completed : .archive) }) { [weak self] in
            self?.restore(id)
        }
    }

    func restore(_ id: UUID) {
        guard let note = board.note(id), !note.active else { return }
        var next = board
        next.restore(id)
        if commit(next, ask: (note.schedule.reminder ?? .distantPast) > Date()) { windows?.peek(id) }
    }

    func snooze(_ id: UUID) {
        var next = board
        let date = Date()
        next.snooze(id, now: date)
        if commit(next, ask: true) {
            syncEditorTime(id)
            windows?.toast("10 分钟后再提醒", action: "调整") { [weak self] in self?.compose(id, timing: true) }
        }
    }

    private func syncEditorTime(_ id: UUID) {
        if page == .compose && editor.draft.target == id && !editor.timing {
            editor.draft.customSchedule = board.note(id)?.schedule
        }
    }

    func ignoreTime(_ id: UUID) {
        guard board.note(id)?.pendingReason != nil else { return }
        var next = board
        next.setSchedule(Schedule(), for: id)
        _ = commit(next)
    }

    func choose(_ choice: TimeChoice, for id: UUID) {
        guard choice.time > Date() else { compose(id, timing: true); return }
        var next = board
        next.setSchedule(choice.schedule, for: id)
        if commit(next, ask: choice.isReminder) { syncEditorTime(id) }
    }

    func reveal(_ id: UUID, preview: Bool = true) {
        guard board.note(id)?.active == true else { return }
        var next = board
        next.reveal(id)
        if next != board && !commit(next) { return }
        if preview {
            if voice.phase == .ready { windows?.closeHub() }
            windows?.peek(id)
        }
    }

    func toggleFloat(_ id: UUID) {
        var next = board
        next.toggleFloat(id, separatePosition: windows?.freePoint() ?? .zero)
        _ = commit(next)
    }

    func cycle(_ id: UUID, direction: StackDirection = .next) {
        var next = board
        next.cycle(id, direction: direction)
        if next != board { _ = commit(next) }
    }

    func move(_ id: UUID, to point: CGPoint) {
        guard board.note(id)?.position != point else { return }
        var next = board
        next.move(id, to: point)
        _ = commit(next)
    }

    func stack(_ from: UUID, onto to: UUID) {
        var next = board
        next.join(from, onto: to)
        _ = commit(next)
    }

    func detach(_ id: UUID) {
        var next = board
        next.detach(id, to: windows?.freePoint() ?? .zero)
        _ = commit(next)
    }

    func shortcut(_ key: Shortcuts.Key, pressed: Bool) {
        switch (key, pressed) {
        case (.type, true): compose()
        case (.voice, true):
            guard voice.phase == .ready && !readError && !forceHold else { return }
            forceHold = true
            if page != .compose || windows?.hub.isVisible != true { compose(activate: false) }
            beginVoice(held: true)
        case (.voice, false):
            guard forceHold else { return }
            forceHold = false
            if voice.held { voice.finish() }
        default: break
        }
    }

    func beginVoice(held: Bool = false) {
        guard page == .compose, voice.phase == .ready else { return }
        if editor.draft.text.isEmpty { editor.draft.reference = Date() }
        voice.begin(held: held)
    }

    private func received(_ text: String, auto: Bool) {
        let spokenPrefix = editor.draft.text
        // If a draft already exists, let the person review before pinning.
        let saveOnRelease = auto && editor.draft.target == nil &&
            spokenPrefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            editor.draft.customSchedule?.anchor == nil
        let warning = editor.draft.appendSpeech(text, now: Date())
        editor.issue = warning
        editor.focus = UUID()
        if saveOnRelease && warning == nil {
            // Ambiguous times are saved as text. The paper offers explicit choices.
            save(editor)
        } else {
            windows?.showHub()
        }
    }

    func cancelVoice() {
        let partial = voice.transcript
        voice.cancel()
        forceHold = false
        if !partial.isEmpty { received(partial, auto: false) }
    }

    enum SettingsPane { case microphone, notifications }
    func settings(_ pane: SettingsPane) {
        let path = pane == .microphone
            ? "com.apple.preference.security?Privacy_Microphone"
            : "com.apple.Notifications-Settings.extension?id=io.github.HectorGao.Votely"
        if let url = URL(string: "x-apple.systempreferences:" + path) { NSWorkspace.shared.open(url) }
    }

    func showFile() {
        if FileManager.default.fileExists(atPath: file.url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([file.url])
        } else {
            NSWorkspace.shared.open(file.url.deletingLastPathComponent().deletingLastPathComponent())
        }
    }
}
