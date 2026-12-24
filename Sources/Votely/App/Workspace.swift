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
    private(set) var storageNoticeKey: String?
    private var notificationNoticeKey: String?
    var storageNotice: String? { storageNoticeKey.map { L($0) } }
    var notificationNotice: String? { notificationNoticeKey.map { L($0) } }
    var unavailableShortcuts: [String] = []
    var shortcutNotice: String? {
        guard !unavailableShortcuts.isEmpty else { return nil }
        let separator = AppLanguage.shared.current == .english ? ", " : "、"
        return L("%@ 不可用，请从菜单栏操作。", unavailableShortcuts.joined(separator: separator))
    }
    var stackTarget: UUID?
    var draggingID: UUID?
    var pickup: PaperPickup?
    let paperSize: PaperSizing
    private(set) var focusID: UUID?
    private(set) var inlineEditor: Editor?
    @ObservationIgnored private var beforeInline: Draft?
    private(set) var desktopHidden: Bool
    private var pinByDefault: Bool
    var alwaysOnTop: Bool {
        get { pinByDefault }
        set {
            var next = board
            next.clearPinExceptions()
            guard next == board || commit(next) else { return }
            pinByDefault = newValue
            if !testing { UserDefaults.standard.set(newValue, forKey: "alwaysOnTop") }
            windows?.updateLevels()
        }
    }
    var hasPinExceptions: Bool { alwaysOnTop && board.pinExceptions > 0 }
    func toggleAllPins() {
        // With an incomplete selection, the first click restores all pages.
        alwaysOnTop = hasPinExceptions || !alwaysOnTop
    }
    func isOnTop(_ item: Note) -> Bool { item.isOnTop(allPinned: alwaysOnTop) }

    var reminderCards: Bool {
        didSet {
            if !testing { UserDefaults.standard.set(reminderCards, forKey: "reminderCards") }
            if !reminderCards { cancelReminderPreview() }
            windows?.refreshReminder()
        }
    }
    private(set) var reminderPreview: Note?
    private(set) var waitingForPreview = false
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    var systemNotificationStatus = "正在读取系统权限…"
    var updateService: UpdateService?
    var availableVersion: String? {
        didSet { windows?.updateStatus() }
    }
    var desktop: [Note] {
        if desktopHidden { return [] }
        if let focusID, let note = board.note(focusID), note.active { return [note] }
        return board.visible
    }
    var appearance: String {
        didSet {
            if !testing { UserDefaults.standard.set(appearance, forKey: "appearance") }
            windows?.styleChanged()
        }
    }
    let voice = VoiceSession()
    let file: BoardFile
    let testing: Bool
    #if DEBUG
    var testReducedMotion = false
    #endif

    var reduceMotion: Bool {
        #if DEBUG
        if testing && testReducedMotion { return true }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    @ObservationIgnored weak var windows: WindowManager?
    @ObservationIgnored var languageChanged: (() -> Void)?
    @ObservationIgnored var alerts: Alerts?
    @ObservationIgnored private var draftWrite: Task<Void, Never>?
    @ObservationIgnored private var alarmWake: Task<Void, Never>?
    @ObservationIgnored private var runningClock = false
    @ObservationIgnored private var forceHold = false

    init(file: BoardFile, testing: Bool = false) {
        self.file = file
        self.testing = testing
        let prefs = UserDefaults.standard
        let selection = LanguageChoice(rawValue: prefs.string(forKey: LanguageChoice.preferenceKey) ?? "") ?? .system
        AppLanguage.shared.select(testing ? .chinese : selection)
        paperSize = PaperSizing(defaults: testing ? nil : prefs)
        desktopHidden = !testing && prefs.bool(forKey: "desktopHidden")
        pinByDefault = testing || (prefs.object(forKey: "alwaysOnTop") as? Bool ?? true)
        reminderCards = testing || (prefs.object(forKey: "reminderCards") as? Bool ?? true)
        if testing { systemNotificationStatus = "测试环境 · 不发送系统通知" }
        appearance = testing ? "light" : UserDefaults.standard.string(forKey: "appearance") ?? "system"
        do {
            board = try file.read()
            if !pinByDefault { board.clearPinExceptions() }
            board.localizeExamples(Board.examples.map { L($0) })
        }
        catch {
            board = Board()
            readError = true
            storageNoticeKey = "便签文件无法读取，已保护原文件。请在 Finder 中检查。"
        }
        #if DEBUG
        if testing { voice.testSource = .unavailable(.microphone) }
        #endif
        voice.onResult = { [weak self] text, auto in self?.received(text, auto: auto) }
        voice.onTransition = { [weak self] in self?.windows?.voiceChanged() }
    }

    func setLanguage(_ choice: LanguageChoice) {
        guard voice.phase == .ready else { return }
        let old = AppLanguage.shared.current
        AppLanguage.shared.select(choice)
        if !testing { UserDefaults.standard.set(choice.rawValue, forKey: LanguageChoice.preferenceKey) }
        guard old != AppLanguage.shared.current else { return }
        board.localizeExamples(Board.examples.map { L($0) })
        windows?.languageChanged()
        languageChanged?()
        alerts?.connect()
        alerts?.reconcile(board: board, ask: false)
    }

    func setupAlerts() {
        guard !testing && !readError else { return }
        advanceRepeats(at: Date())
        let client = Alerts()
        alerts = client
        client.onPermission = { [weak self] description in self?.systemNotificationStatus = description }
        client.showsReminderCard = { [weak self] in self?.reminderCards ?? false }
        client.onResponse = { [weak self] reminder, action in
            guard let self, let note = board.note(reminder.id), note.active,
                  note.schedule.reminder == reminder.fire, note.schedule.repetition == reminder.repetition else { return }
            switch action {
            case .open: acknowledge(note.id, fire: reminder.fire); reveal(note.id)
            case .done: complete(note.id)
            case .later: snooze(note.id)
            }
        }
        client.onNotice = { [weak self] message in
            guard let self, message != notificationNoticeKey else { return }
            notificationNoticeKey = message
            windows?.refresh()
            if let message { windows?.toast(L(message), action: L("设置")) { self.windows?.showSettings(.reminders) } }
        }
        client.connect()
        client.reconcile(board: board, ask: false)
    }

    func previewReminderCard() {
        guard reminderCards, !waitingForPreview, reminderPreview == nil,
              board.remindersDue(at: now).isEmpty else { return }
        waitingForPreview = true
        previewTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self else { return }
            waitingForPreview = false
            guard reminderCards, board.remindersDue(at: Date()).isEmpty else { return }
            reminderPreview = Note(text: "喝口水，休息一下", schedule: Schedule(reminder: Date()))
            windows?.refreshReminder()
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            cancelReminderPreview()
        }
    }

    func cancelReminderPreview() {
        previewTask?.cancel()
        previewTask = nil
        waitingForPreview = false
        reminderPreview = nil
        windows?.refreshReminder()
    }

    func watchReminders() {
        runningClock = true
        armNextAlarm()
    }

    private func armNextAlarm() {
        guard runningClock else { return }
        alarmWake?.cancel()
        let reference = Date()
        guard let target = board.active.flatMap({ [$0.schedule.reminder, $0.schedule.deadline] })
            .compactMap({ $0 }).filter({ $0 > reference }).min()
        else { return }
        alarmWake = Task { @MainActor [weak self] in
            do {
                let delay = max(0, target.timeIntervalSinceNow)
                try await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(20))
                try Task.checkCancellation()
            } catch { return }
            self?.tick()
            self?.windows?.refreshReminder()
            self?.armNextAlarm()
        }
    }

    /// Only count seconds while a visible sheet is in its final minute.
    var needsSeconds: Bool {
        guard !desktopHidden else { return false }
        return board.active.contains { item in
            if let focusID, item.id != focusID { return false }
            guard let value = Countdown(note: item, at: now) else { return false }
            return value.seconds > 0 && value.seconds < 66
        }
    }

    func tick(_ date: Date = Date(), reconcile: Bool = false) {
        let previous = now
        now = date
        let newDay = !Calendar.current.isDate(previous, inSameDayAs: date)
        if newDay || reconcile { advanceRepeats(at: date) }
        let crossed = board.active.contains { note in
            note.schedule.alertDue(at: date) != note.schedule.alertDue(at: previous)
                || note.edgeSignal(at: date) != note.edgeSignal(at: previous)
                || note.schedule.urgency(at: date) != note.schedule.urgency(at: previous)
        }
        if crossed || reconcile { windows?.refresh() }
        if reconcile || newDay {
            armNextAlarm()
            alerts?.reconcile(board: board, ask: false)
        }
    }

    private func advanceRepeats(at date: Date) {
        var updated = board
        updated.advanceRepeats(at: date)
        guard updated != board else { return }
        let oldTime = editor.draft.target.flatMap(board.note)?.schedule
        let inlineID = inlineEditor?.draft.target
        let inlineTime = inlineID.flatMap(board.note)?.schedule
        guard commit(updated) else { return }
        if let id = editor.draft.target, editor.draft.customSchedule == oldTime { syncEditorTime(id) }
        if let inlineID, inlineEditor?.draft.customSchedule == inlineTime { syncEditorTime(inlineID) }
    }

    @discardableResult
    private func commit(_ candidate: Board, ask: Bool = false, turn: StackDirection? = nil,
                        move: PaperMove? = nil) -> Bool {
        guard !readError else { return false }
        do {
            try file.write(candidate)
            let notesChanged = board.notes != candidate.notes
            let before = board.active.compactMap(Reminder.init).sorted { $0.id < $1.id }
            board = candidate
            if let focusID, board.note(focusID)?.active != true { self.focusID = nil }
            if let id = inlineEditor?.draft.target, board.note(id)?.active != true { clearInline() }
            if !testing && notesChanged { now = Date() }
            draftWrite?.cancel()
            dirty = false
            storageNoticeKey = nil
            let after = board.active.compactMap(Reminder.init).sorted { $0.id < $1.id }
            if notesChanged || ask { armNextAlarm() }
            if before != after || ask { alerts?.reconcile(board: board, ask: ask) }
            if notesChanged { windows?.refresh(turn: turn, move: move) }
            return true
        } catch {
            storageNoticeKey = "保存失败，原文件未覆盖。请检查磁盘和文件夹权限。"
            windows?.toast(L("未能写入磁盘"), action: L("查看")) { [weak self] in self?.showList() }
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
        board.drafts[draft.key] = clean && draft.splitRows == nil ? nil : draft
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
        windows?.dismissGuideForAction()
        guard voice.phase == .ready else { windows?.showHub(); return }
        guard finishInline() else { return }
        _ = flush()
        page = destination
        windows?.showHub()
    }

    // A same-version reinstall can keep the .app directory and only replace
    // its executable. A normal launch or move preserves the executable inode.
    static var installationKey: String {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let file = bundle.executableURL ?? bundle.bundleURL
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let fileNumber = (attributes?[.systemFileNumber] as? NSNumber)?.stringValue ?? "bundle"
        return version + "-" + fileNumber
    }

    func installExamplesIfNeeded(force: Bool = false) {
        guard !readError, let windows else { return }
        let key = Self.installationKey
        guard force || board.exampleInstallation != key else { return }
        var candidate = board
        candidate.showExamples(installation: key, at: windows.freePoint(stacked: true, replacingExamples: true),
                               now: Date(), force: force)
        candidate.localizeExamples(Board.examples.map { L($0) })
        if commit(candidate), force {
            if desktopHidden { setDesktopHidden(false) }
            setFocus(nil)
            windows.closeHub()
        }
    }

    func hideExamples() {
        var candidate = board
        candidate.hideExamples(at: Date())
        if commit(candidate) {
            windows?.toast(L("已收起示例"), action: L("重看")) { [weak self] in self?.installExamplesIfNeeded(force: true) }
        }
    }

    func setFocus(_ id: UUID?) {
        guard id == nil || id.flatMap(board.note)?.active == true else { return }
        guard finishInline() else { return }
        if id != nil && desktopHidden { setDesktopHidden(false) }
        focusID = id
        windows?.refresh()
    }

    func setDesktopHidden(_ value: Bool) {
        guard desktopHidden != value, finishInline() else { return }
        desktopHidden = value
        if !testing { UserDefaults.standard.set(value, forKey: "desktopHidden") }
        windows?.changeVisibility(hidden: value)
    }

    func acknowledge(_ id: UUID, fire: Date) {
        var next = board
        next.acknowledge(id, fire: fire)
        if next != board, commit(next) { alerts?.reconcile(board: board, ask: false) }
    }

    func editInPlace(_ id: UUID, timing: Bool = false) {
        windows?.dismissGuideForAction()
        guard voice.phase == .ready, !readError, draggingID == nil, paperSize.resizingID == nil,
              inlineEditor?.draft.target != id, finishInline(),
              let note = board.note(id), note.active else { return }
        let base = Draft(note: note)
        let saved = board.drafts[base.key]
        if !timing && saved?.splitRows != nil { compose(id); return }
        windows?.closeHub()
        if !desktop.contains(where: { $0.id == id }) {
            if desktopHidden { setDesktopHidden(false) }
            if focusID != nil { setFocus(id) }
            var next = board
            next.reveal(id)
            if next != board, !commit(next) { return }
        }
        // A clock edits only the saved schedule. Never commit an unrelated
        // text draft, re-parse its words or disturb an unfinished split.
        let local = Editor(timing ? base : saved ?? base)
        beforeInline = saved
        if timing {
            local.beginTiming()
        } else {
            local.changed = { [weak self, weak local] value in
                if self?.inlineEditor === local { self?.cache(value) }
            }
        }
        inlineEditor = local
        windows?.refresh()
        windows?.cards[id]?.makeKeyAndOrderFront(nil)
    }

    private func clearInline() {
        inlineEditor?.changed = nil
        inlineEditor = nil
        beforeInline = nil
    }

    @discardableResult
    func finishInline(cancel: Bool = false) -> Bool {
        guard let local = inlineEditor, let id = local.draft.target else { return true }
        var next = board
        var ask = false
        if local.timing {
            guard let old = board.note(id), old.active else { return false }
            if !cancel, local.schedule != old.schedule {
                guard local.validate(now: Date(), previous: old.schedule) else { return false }
                next.setSchedule(local.schedule, for: id)
                ask = local.schedule.reminder != nil && (local.schedule.reminder != old.schedule.reminder
                    || local.schedule.repetition != old.schedule.repetition)
            }
        } else if cancel {
            next.drafts[local.draft.key] = beforeInline
        } else {
            let date = Date()
            guard let old = board.note(id), local.validate(now: date, previous: old.schedule) else { return false }
            var draft = local.draft
            if local.keepInlineText { draft.customSchedule = old.schedule }
            else if let parsed = draft.inlineReminder(for: old, now: date) {
                draft.sourceText = draft.text
                draft.text = parsed.text
                draft.customSchedule = parsed.schedule
            }
            guard next.save(draft, now: date) == id else { return false }
            ask = draft.customSchedule?.reminder != nil && draft.customSchedule?.reminder != old.schedule.reminder
        }
        if next != board || dirty, !commit(next, ask: ask) { return false }
        clearInline()
        windows?.refresh()
        return true
    }

    var canRestartForUpdate: Bool {
        voice.phase == .ready && inlineEditor == nil && draggingID == nil && paperSize.resizingID == nil &&
            !dirty && !readError &&
            !waitingForPreview && windows?.guideWindow == nil &&
            windows?.hub.isVisible != true && windows?.reminderPanel.isVisible != true &&
            windows?.settingsWindow?.isVisible != true && !board.active.contains {
                guard let date = $0.schedule.reminder else { return false }
                return date >= now && date.timeIntervalSince(now) < 90
            }
    }

    func compose(_ target: UUID? = nil, timing: Bool = false, activate: Bool = true) {
        windows?.dismissGuideForAction()
        guard !readError else { showList(); return }
        guard voice.phase == .ready else { windows?.showHub(); return }
        guard finishInline() else { return }
        let note = target.flatMap(board.note)
        if target != nil && note?.active != true { return }
        _ = flush()
        let base = Draft(note: note)
        let draft = board.drafts[base.key] ?? base
        let next = Editor(draft, recognizeFirstEdit: note != nil && draft == base && note?.schedule.anchor == nil)
        next.changed = { [weak self, weak next] value in
            if self?.editor === next { self?.cache(value) }
        }
        editor = next
        if timing && draft.splitRows == nil { next.beginTiming() }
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
        if source.draft.splitRows != nil { saveSplit(source); return }
        let draft = source.draft
        let previous = draft.target.flatMap(board.note)
        let date = Date()
        guard source.validate(now: date, previous: previous?.schedule) else { return }
        var candidate = board
        guard let id = candidate.save(draft, now: date), let note = candidate.note(id) else {
            source.problem = .notice("这张便签已完成或收起，可先在列表中恢复。")
            return
        }
        if previous == nil, let windows { candidate.move(id, to: windows.freePoint(for: note)) }
        let ask = note.schedule.reminder != nil && (note.schedule.reminder != previous?.schedule.reminder
            || note.schedule.repetition != previous?.schedule.repetition)
        guard commit(candidate, ask: ask) else { return }
        source.changed = nil
        windows?.closeHub()
        if previous == nil {
            let message = source.parsed.caution != nil ? L("已保留原话，时间待确认")
                : desktopHidden ? L("已保存，桌面便签已收起")
                : focusID == nil ? L("已钉到桌面") : L("已保存，退出专注后显示")
            windows?.toast(message, action: L("撤销"), view: { [weak self] in self?.reveal(id) }) { [weak self] in
                self?.archive(id)
            }
        } else {
            windows?.toast(L("便签已更新"), action: L("查看")) { [weak self] in self?.reveal(id) }
        }
    }

    private func saveSplit(_ source: Editor) {
        let date = Date()
        let pieces = source.draft.splitParts()
        guard pieces.count > 1 else { return }
        for (index, piece) in pieces.enumerated() {
            let check = Editor(piece)
            if !check.validate(now: date, previous: piece.target.flatMap(board.note)?.schedule) {
                source.problem = .row(index + 1, check.problem ?? .notice("请核对内容和时间。"))
                return
            }
        }
        var next = board
        let point = windows?.freePoint(stacked: true) ?? .zero
        let ids = next.saveSplit(source.draft, position: point, now: date)
        guard let first = ids.first else { source.problem = .notice("原便签状态已改变，请重新打开。"); return }
        let ask = ids.contains { next.note($0)?.schedule.reminder != nil }
        guard commit(next, ask: ask) else { return }
        source.changed = nil
        windows?.closeHub()
        let message = focusID == nil ? L("已拆成 %ld 张便签", ids.count) : L("已保存 %ld 张，退出专注后全部显示", ids.count)
        windows?.toast(message, action: L("查看")) { [weak self] in self?.reveal(first) }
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
        let done = next.note(id)?.nextOccurrenceID == nil ? L("已完成") : L("本次已完成，已安排下次")
        windows?.toast(completed ? done : L("已收起"), action: L("撤销"), completed: completed,
                       view: { [weak self] in self?.showList(completed ? .completed : .archive) }) { [weak self] in
            self?.restore(id)
        }
    }

    func restore(_ id: UUID) {
        guard let note = board.note(id), !note.active else { return }
        var next = board
        next.restore(id)
        next.advanceRepeats(at: Date())
        if commit(next, ask: (note.schedule.reminder ?? .distantPast) > Date()) { windows?.peek(id) }
    }

    func deleteCompleted(_ id: UUID) {
        var next = board
        guard let deletion = next.deleteCompleted(id), commit(next) else { return }
        windows?.toast(L("已删除完成记录"), action: L("撤销")) { [weak self] in
            guard let self else { return }
            var current = self.board
            current.undoDeletion(deletion)
            _ = self.commit(current)
        }
    }

    func snooze(_ id: UUID) {
        var next = board
        let date = Date()
        next.snooze(id, now: date)
        if commit(next, ask: true) {
            syncEditorTime(id)
            windows?.toast(L("10 分钟后再提醒"), action: L("调整")) { [weak self] in self?.compose(id, timing: true) }
        }
    }

    private func syncEditorTime(_ id: UUID) {
        if let local = inlineEditor, local.draft.target == id {
            local.draft.customSchedule = board.note(id)?.schedule
            beforeInline?.customSchedule = board.note(id)?.schedule
        }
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
        guard choice.time > Date() else { editInPlace(id, timing: true); return }
        var next = board
        next.choose(choice, for: id)
        if commit(next, ask: choice.isReminder) { syncEditorTime(id) }
    }

    func reveal(_ id: UUID, preview: Bool = true) {
        guard board.note(id)?.active == true else { return }
        guard finishInline() else { return }
        if desktopHidden { setDesktopHidden(false) }
        if focusID != nil {
            setFocus(id)
        } else {
            var next = board
            next.reveal(id)
            if next != board && !commit(next, turn: .next) { return }
        }
        if preview {
            if voice.phase == .ready { windows?.closeHub() }
            windows?.peek(id)
        }
    }

    func toggleFloat(_ id: UUID) {
        var next = board
        next.toggleFloat(id, separatePosition: windows?.freePoint() ?? .zero, allPinned: alwaysOnTop)
        if next != board && commit(next) { windows?.updateLevels() }
    }

    func cycle(_ id: UUID, direction: StackDirection = .next) {
        guard focusID == nil else { return }
        var next = board
        next.cycle(id, direction: direction)
        if next != board { _ = commit(next, turn: direction) }
    }

    func move(_ id: UUID, to point: CGPoint) {
        guard board.note(id)?.position != point else { return }
        var next = board
        next.move(id, to: point)
        _ = commit(next)
    }

    func stack(_ from: UUID, onto to: UUID) {
        guard finishInline() else { return }
        var next = board
        next.join(from, onto: to)
        if next != board { _ = commit(next, move: .gather(front: from, sheets: [from, to])) }
    }

    /// Show prospective pages without writing anything while a hand is down.
    func pickupPages(for source: UUID) -> [Note] {
        guard let pickup, pickup.source == source, !pickup.returning else { return [] }
        let ids = pickup.collected + [stackTarget].compactMap { $0 }
        return ids.compactMap(board.note).flatMap { board.members(of: $0) }
    }

    func collect(_ from: UUID, targets: [UUID], at point: CGPoint) {
        guard finishInline() else { windows?.refresh(); return }
        var next = board
        next.collect(from, targets: targets, at: point)
        guard next != board else { windows?.refresh(); return }
        _ = commit(next, move: .gather(front: from, sheets: [from] + targets))
    }

    @discardableResult
    func spread(_ id: UUID) -> Bool {
        guard focusID == nil, !desktopHidden, finishInline(), let windows,
              let note = board.note(id), !note.hasOwnLevel else { return false }
        let pages = board.members(of: note)
        guard pages.count > 1, pages.first?.id == id else { return false }
        var next = board
        next.spread(id, positions: windows.spreadPositions(pages))
        return next != board && commit(next, move: .spread(front: id, sheets: pages.map(\.id)))
    }

    func gather(_ id: UUID) {
        guard focusID == nil, !desktopHidden, finishInline() else { return }
        let pages = board.looseSheets(for: id)
        guard pages.count > 1, let first = pages.first else { return }
        var next = board
        if let anchor = windows?.cards[id]?.top { next.move(id, to: anchor) }
        next.gather(id)
        if next != board {
            _ = commit(next, move: .gather(front: first.id, sheets: pages.map(\.id)))
        }
    }

    func detach(_ id: UUID) {
        var next = board
        next.detach(id, to: windows?.freePoint() ?? .zero)
        _ = commit(next)
    }

    func shortcut(_ key: Shortcuts.Key, pressed: Bool) {
        if let guide = windows?.guideWindow, key == .voice {
            guide.session.shortcut(pressed)
            return
        }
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
        guard page == .compose, voice.phase == .ready, editor.draft.splitRows == nil else { return }
        if editor.draft.text.isEmpty { editor.draft.reference = Date() }
        voice.begin(held: held)
    }

    /// The guide and hands-free capture both enter through the same board
    /// transaction, including persistence, alarm scheduling and panel refresh.
    func storeCapture(_ capture: VoiceCapture) -> [Note] {
        guard !readError, capture.issue == nil, let windows else { return [] }
        var next = board
        let point = windows.freePoint(stacked: capture.count > 1)
        let saved = next.insert(capture, at: point, now: Date())
        guard !saved.isEmpty, commit(next, ask: saved.contains { $0.schedule.reminder != nil }) else { return [] }
        return saved
    }

    @discardableResult
    func undoCapture(_ notes: [Note]) -> Int? {
        var next = board
        let count = next.undoCapture(notes)
        return count == 0 || commit(next) ? count : nil
    }

    private func received(_ text: String, auto: Bool) {
        if let guide = windows?.guideWindow {
            guide.session.receive(text, final: auto)
            return
        }
        let spokenPrefix = editor.draft.text
        let fresh = auto && editor.draft.target == nil && spokenPrefix.isEmpty &&
            editor.draft.customSchedule == nil && editor.draft.splitRows == nil &&
            !editor.draft.marked && board.drafts["new"] == nil
        let capture = VoiceCapture(text)
        if capture.count > 1 {
            if fresh, capture.issue == nil {
                let notes = storeCapture(capture)
                if let first = notes.first {
                    windows?.closeHub()
                    let message = desktopHidden ? L("已拆为 %ld 张，桌面已收起", notes.count) : L("已拆成 %ld 张便签", notes.count)
                    windows?.toast(message, action: L("撤销"), view: { [weak self] in self?.reveal(first.id) }) {
                        [weak self] in self?.undoCapture(notes)
                    }
                    return
                }
            }
            let separator = spokenPrefix.isEmpty || spokenPrefix.hasSuffix("\n") ? "" : "\n"
            editor.type(spokenPrefix + separator + text)
            editor.beginSplit()
            editor.problem = capture.issue.map(EntryIssue.speech)
            windows?.showHub()
            return
        }
        let warning = editor.draft.appendSpeech(text, now: Date())
        editor.problem = (warning ?? (fresh ? capture.issue : nil)).map(EntryIssue.speech)
        editor.focus = UUID()
        if fresh && editor.issue == nil {
            save(editor)
        } else {
            windows?.showHub()
        }
    }

    func cancelVoice() {
        if let guide = windows?.guideWindow {
            guide.session.cancelRecording()
            return
        }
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
