import AppKit
import VotelyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let shortcuts = Shortcuts()
    private var windows: WindowManager!
    private var workspace: Workspace!
    private var tick: Timer?
    private var testFolder: URL?
    private var duplicate = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        #if DEBUG
        testFolder = UpdateSmoke.directory
        let args = CommandLine.arguments
        if args.count == 3 && args[1] == "--smoke" {
            testFolder = URL(fileURLWithPath: args[2], isDirectory: true)
        }
        #endif
        if testFolder == nil, let identifier = Bundle.main.bundleIdentifier,
           let previous = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
              .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            duplicate = true
            if let url = previous.bundleURL { NSWorkspace.shared.open(url) }
            return
        }
        let directory = testFolder ?? URL.applicationSupportDirectory.appending(path: "Votely", directoryHint: .isDirectory)
        let file = BoardFile(url: directory.appendingPathComponent("board.json"))
        workspace = Workspace(file: file, testing: testFolder != nil)
        windows = WindowManager(workspace)
        workspace.languageChanged = { [weak self] in self?.configureMainMenu() }
        workspace.setupAlerts()
        configureMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !duplicate else { NSApp.terminate(nil); return }
        windows.installStatus(target: self, action: #selector(statusPressed))
        #if DEBUG
        if let testFolder {
            windows.refresh()
            if let directory = UpdateSmoke.directory {
                Task { await UpdateSmoke.run(workspace, directory: directory) }
                return
            }
            let mode = ProcessInfo.processInfo.environment["VOTELY_CHECK_MODE"]
            if ["--check-minute", "--check-guide", "--check-wheel", "--check-english"].contains(mode) { startClock() }
            Task {
                await Smoke.run(workspace, windows: windows, folder: testFolder)
                NSApp.terminate(nil)
            }
            return
        }
        #endif
        windows.openAfterLaunch()
        let updates = UpdateService(workspace: workspace)
        workspace.updateService = updates
        updates.start()
        shortcuts.action = { [weak self] key, down in self?.workspace.shortcut(key, pressed: down) }
        workspace.unavailableShortcuts = shortcuts.register()

        startClock()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep),
            name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(didWake),
            name: NSNotification.Name.NSSystemTimeZoneDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func startClock() {
        workspace.watchReminders()
        tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let app = self?.workspace, app.needsSeconds || abs(app.now.timeIntervalSinceNow) >= 4.9 else { return }
                app.tick()
            }
        }
        if let tick { tick.tolerance = 0.12; RunLoop.main.add(tick, forMode: .common) }
    }

    @objc private func statusPressed() {
        let event = NSApp.currentEvent
        // Some menu bar events arrive without device flags. Also consult
        // the current session flags, which include either Option key.
        let option = event?.modifierFlags.contains(.option) == true ||
            NSEvent.modifierFlags.contains(.option) ||
            CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate)
        if option {
            workspace.setDesktopHidden(!workspace.desktopHidden)
            if windows.hub.isVisible && workspace.page != .compose { workspace.hide() }
        } else if let guide = windows.guideWindow, guide.session.busy {
            guide.makeKeyAndOrderFront(nil)
        } else if event?.type == .rightMouseDown || event?.type == .rightMouseUp {
            workspace.compose()
        } else if windows.hub.isVisible && workspace.page == .list && workspace.voice.phase == .ready {
            workspace.hide()
        } else {
            workspace.showList()
        }
    }

    @objc private func didWake() { workspace.tick(reconcile: true) }
    @objc private func willSleep() {
        if workspace.voice.phase != .ready { workspace.cancelVoice() }
        _ = workspace.flush()
    }
    @objc private func displaysChanged() {
        windows.refresh()
        if windows.hub.isVisible { windows.hub.measure() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let guide = windows?.guideWindow { guide.makeKeyAndOrderFront(nil) }
        else { workspace?.compose() }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if testFolder == nil && !duplicate { workspace?.tick(reconcile: true) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let workspace else { return .terminateNow }
        if workspace.voice.phase != .ready { workspace.cancelVoice() }
        if workspace.flush() { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("草稿尚未保存")
        alert.informativeText = L("请检查本地存储。现在退出将丢失最后一次未写入的修改。")
        alert.addButton(withTitle: L("返回编辑"))
        alert.addButton(withTitle: L("仍然退出"))
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        tick?.invalidate()
        shortcuts.unregister()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func newNote() { workspace.compose() }
    @objc private func preferences() { windows.showSettings() }
    @objc private func closePanel() {
        if let guide = windows.guideWindow { guide.performClose(nil) }
        else if windows.settingsWindow?.isKeyWindow == true { windows.settingsWindow?.performClose(nil) }
        else if workspace.inlineEditor != nil { workspace.finishInline() }
        else { workspace.hide() }
    }

    private func configureMainMenu() {
        let menu = NSMenu()
        let app = NSMenu(title: "Votely")
        app.addItem(withTitle: L("设置…"), action: #selector(preferences), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L("退出 Votely"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: app.title, action: nil, keyEquivalent: "").submenu = app
        let file = NSMenu(title: L("文件"))
        file.addItem(withTitle: L("新建便签"), action: #selector(newNote), keyEquivalent: "n").target = self
        file.addItem(withTitle: L("关闭"), action: #selector(closePanel), keyEquivalent: "w").target = self
        menu.addItem(withTitle: file.title, action: nil, keyEquivalent: "").submenu = file
        let edit = NSMenu(title: L("编辑"))
        edit.addItem(withTitle: L("撤销"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("重做"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: edit.title, action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
    }
}
