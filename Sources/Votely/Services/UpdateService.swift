import AppKit
import Combine
@preconcurrency import Sparkle

/// Sparkle verifies both the feed and the archive. Only restart when there
/// is no editor, dictation, drag or upcoming reminder to interrupt.
@MainActor
final class UpdateService: NSObject, ObservableObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var checks = false
    @Published private(set) var downloads = false
    @Published private(set) var lastCheck: Date?
    @Published private var statusKey: String?
    private var version: String = ""
    var status: String? {
        guard let statusKey else { return nil }
        return statusKey.contains("%@") ? L(statusKey, version) : L(statusKey)
    }
    #if DEBUG
    private(set) var cycleError: NSError?
    #endif
    private weak var workspace: Workspace?
    private var controller: SPUStandardUpdaterController!
    private var installTask: Task<Void, Never>?

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self,
                                                  userDriverDelegate: self)
        let engine = controller.updater
        engine.publisher(for: \.canCheckForUpdates).receive(on: RunLoop.main).assign(to: &$canCheck)
        engine.publisher(for: \.automaticallyChecksForUpdates).receive(on: RunLoop.main).assign(to: &$checks)
        engine.publisher(for: \.automaticallyDownloadsUpdates).receive(on: RunLoop.main).assign(to: &$downloads)
        engine.publisher(for: \.lastUpdateCheckDate).receive(on: RunLoop.main).assign(to: &$lastCheck)
    }

    func start() {
        controller.startUpdater()
        // Let Sparkle own the hourly schedule. Also catch up immediately
        // after being offline or quitting Votely for a few days.
        if controller.updater.automaticallyChecksForUpdates {
            controller.updater.checkForUpdatesInBackground()
        }
    }
    func checkNow() {
        guard canCheck, let workspace else { return }
        guard workspace.voice.phase == .ready, workspace.finishInline(), workspace.flush() else {
            statusKey = "请先完成编辑或口述。"
            return
        }
        if workspace.availableVersion == nil { statusKey = "正在检查 GitHub…" }
        workspace.windows?.setShowingUpdater(true)
        controller.checkForUpdates(nil)
    }
    func setChecks(_ value: Bool) { controller.updater.automaticallyChecksForUpdates = value }
    func setDownloads(_ value: Bool) { controller.updater.automaticallyDownloadsUpdates = value }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Keep recording and writing uninterrupted. The menu bar provides
        // the entry point to Sparkle's pending offer when approval is needed.
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate item: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
        if !handleShowingUpdate {
            workspace?.availableVersion = item.displayVersionString
        } else if state.userInitiated {
            workspace?.windows?.setShowingUpdater(true)
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        workspace?.availableVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        workspace?.availableVersion = nil
        workspace?.windows?.setShowingUpdater(false)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        version = item.displayVersionString
        statusKey = "发现新版本 %@"
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: Error?) {
        standardUserDriverWillFinishUpdateSession()
        if let error {
            let failure = error as NSError
            #if DEBUG
            cycleError = failure
            #endif
            statusKey = failure.domain == SUSparkleErrorDomain && failure.code == 1001
                ? "已是最新版本" : "暂时无法更新，请稍后重试。"
        } else if installTask == nil { statusKey = "已完成检查" }
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        guard updater.automaticallyDownloadsUpdates, updater.automaticallyChecksForUpdates else { return false }
        version = item.displayVersionString
        statusKey = "已下载 %@，空闲时自动重启安装。"
        installTask?.cancel()
        installTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, let workspace = self.workspace, !Task.isCancelled else { return }
                guard self.checks && self.downloads else {
                    self.statusKey = "已下载，将在退出时安装。"
                    self.installTask = nil
                    return
                }
                guard workspace.canRestartForUpdate, workspace.flush() else { continue }
                self.installTask = nil
                install()
                return
            }
        }
        return true
    }
}
