import AppKit
import Observation
import SwiftUI
import VotelyCore

enum GuideStep: Int, CaseIterable {
    case reminder, split, stack, menu

    @MainActor var example: String? {
        switch self {
        case .reminder: L("一分钟后提醒我喝水")
        case .split: L("十分钟后提醒我取快递，然后买牛奶，最后写周报")
        default: nil
        }
    }
}

/// The guide has its own temporary inputs. The only route to saved notes is
/// the same transaction used by a successful hands-free recording.
@MainActor @Observable
final class GuideSession {
    let workspace: Workspace
    private(set) var step = GuideStep.reminder
    private var saved: [GuideStep: [Note]] = [:]
    private var entries: [GuideStep: String] = [:]
    private var problem: EntryIssue?
    var issue: String? { problem?.message }
    private(set) var editing = false
    private var holdingShortcut = false
    private(set) var closed = false
    var stackPage = 0
    var sampleHidden = false
    var sampleDone = false
    var voice: VoiceSession { workspace.voice }
    var busy: Bool { voice.phase != .ready }
    var receipt: [Note] { saved[step] ?? [] }
    var input: String {
        get { entries[step] ?? "" }
        set {
            guard newValue != input else { return }
            entries[step] = newValue
            problem = nil
        }
    }

    init(_ workspace: Workspace) { self.workspace = workspace }

    func move(_ delta: Int) {
        guard !closed, !busy, let next = GuideStep(rawValue: step.rawValue + delta) else { return }
        voice.clearMessage()
        holdingShortcut = false
        step = next
        problem = nil
        editing = !input.isEmpty && receipt.isEmpty
    }

    func toggleText() {
        guard !closed, !busy, step.example != nil, receipt.isEmpty else { return }
        editing.toggle()
        problem = nil
        voice.clearMessage()
    }

    func record() {
        guard !closed, step.example != nil, receipt.isEmpty else { return }
        switch voice.phase {
        case .ready:
            problem = nil
            editing = false
            voice.begin(held: true)
        case .listening: voice.finish()
        default: break
        }
    }

    func shortcut(_ down: Bool) {
        guard !closed, step.example != nil, receipt.isEmpty else { return }
        if down {
            guard !busy && !holdingShortcut else { return }
            holdingShortcut = true
            record()
        } else if holdingShortcut {
            holdingShortcut = false
            if voice.held { voice.finish() }
        }
    }

    func cancelRecording() {
        holdingShortcut = false
        guard busy else { return }
        let partial = voice.transcript
        voice.cancel()
        if !partial.isEmpty { receive(partial, final: false) }
    }

    func useExample() {
        guard !closed, !busy, let example = step.example, receipt.isEmpty else { return }
        if AppLanguage.shared.current == .chinese {
            receive(example, final: true)
            return
        }
        let tasks = step == .reminder ? [L("喝水")] : [L("取快递"), L("买牛奶"), L("写周报")]
        let reminder = Date().addingTimeInterval(step == .reminder ? 60 : 600)
        guard let preset = VoiceCapture(exampleTasks: tasks, firstReminder: reminder) else { return }
        voice.clearMessage()
        input = example
        save(preset)
    }

    func receive(_ text: String, final: Bool) {
        guard !closed, !busy, step.example != nil, receipt.isEmpty else { return }
        holdingShortcut = false
        input = text
        editing = true
        guard final else { problem = .notice("已保留听到的部分，核对后再生成。"); return }
        voice.clearMessage()
        save(VoiceCapture(text))
    }

    private func save(_ capture: VoiceCapture) {
        if let reason = capture.issue { problem = .speech(reason); return }
        if step == .split, capture.count < 2 {
            problem = .notice("只听到一件事。试着用「然后」分开两件事。")
            return
        }
        let result = workspace.storeCapture(capture)
        guard !result.isEmpty else {
            problem = .notice(workspace.storageNoticeKey ?? "时间已过，请换一个提醒时间。")
            return
        }
        saved[step] = result
        editing = false
    }

    func undo() {
        guard !closed, !busy, !receipt.isEmpty else { return }
        guard let count = workspace.undoCapture(receipt) else {
            problem = workspace.storageNoticeKey.map(EntryIssue.notice)
            return
        }
        let kept = receipt.count - count
        saved[step] = nil
        input = ""
        editing = false
        if kept > 0 { problem = .kept(kept) }
    }

    func finish() {
        closed = true
        if busy { voice.cancel() }
        voice.clearMessage()
    }
}

@MainActor
final class GuideWindow: NSWindow, NSWindowDelegate {
    static let presentationLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    let session: GuideSession
    let initial: Bool
    var resumeDraft: Bool
    private var scroll = StackScroll()

    init(workspace: Workspace, initial: Bool) {
        self.initial = initial
        resumeDraft = initial
        session = GuideSession(workspace)
        super.init(contentRect: NSRect(origin: .zero, size: GuideView.size),
                   styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        title = L("Votely 新手引导")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        level = Self.presentationLevel
        let host = NSHostingView(rootView: GuideView(session: session))
        host.sizingOptions = []
        host.safeAreaRegions = []
        contentView = host
        delegate = self
        center()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, session.step == .stack,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            let phase: StackScroll.Phase
            if !event.phase.intersection([.ended, .cancelled]).isEmpty { phase = .ended }
            else if event.phase.contains(.began) { phase = .began }
            else { phase = event.phase.isEmpty ? .unphased : .changed }
            if let turn = scroll.turn(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                     precise: event.hasPreciseScrollingDeltas, phase: phase,
                                     momentum: !event.momentumPhase.isEmpty, timestamp: event.timestamp) {
                session.stackPage = (session.stackPage + (turn == .next ? 1 : 2)) % 3
            }
            return
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        if session.busy { session.cancelRecording() }
        else if session.editing { session.toggleText() }
        else { close() }
    }

    func windowWillClose(_ notification: Notification) {
        session.finish()
        let workspace = session.workspace
        guard let windows = workspace.windows, windows.guideWindow === self else { return }
        windows.guideWindow = nil
        windows.refresh()
        if resumeDraft, workspace.board.drafts["new"] != nil { workspace.compose() }
    }
}

extension WindowManager {
    func openAfterLaunch() {
        if workspace.readError {
            workspace.showList()
            return
        }
        // A successful sample installation also records that this copy has
        // shown its guide. No second preference can drift out of sync.
        if workspace.board.exampleInstallation != Workspace.installationKey {
            showGuide(initial: true)
            workspace.installExamplesIfNeeded()
        }
        refresh()
        if guideWindow == nil && (workspace.board.notes.isEmpty || workspace.board.drafts["new"] != nil) {
            workspace.compose()
        }
    }

    func showGuide(initial: Bool = false) {
        if let guideWindow { guideWindow.makeKeyAndOrderFront(nil); return }
        guard !workspace.readError, workspace.voice.phase == .ready,
              workspace.finishInline(), workspace.flush() else { return }
        closeHub()
        settingsWindow?.orderOut(nil)
        workspace.voice.clearMessage()
        let window = GuideWindow(workspace: workspace, initial: initial)
        guideWindow = window
        if !workspace.testing { NSApp.activate() }
        window.makeKeyAndOrderFront(nil)
    }

    func dismissGuideForAction() {
        guideWindow?.resumeDraft = false
        guideWindow?.close()
    }
}
