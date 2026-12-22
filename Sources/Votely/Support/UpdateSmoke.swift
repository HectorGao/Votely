#if DEBUG
import AppKit

/// Only the uniquely named debug fixture ever enters this branch, including
/// after Sparkle relaunches it without the first launch's command-line args.
@MainActor enum UpdateSmoke {
    static var directory: URL? {
        guard Bundle.main.bundleIdentifier?.hasPrefix("io.github.HectorGao.Votely.UpdateChecks.") == true else { return nil }
        return Bundle.main.bundleURL.deletingLastPathComponent()
    }

    static func run(_ app: Workspace, directory: URL) async {
        let file = directory.appendingPathComponent("progress.txt")
        let mode = Bundle.main.object(forInfoDictionaryKey: "VotelyCheckMode") as? String
        let draft = "编辑中的草稿必须在更新后保留"
        func report(_ message: String) {
            try? message.write(to: file, atomically: true, encoding: .utf8)
        }
        defer { NSApp.terminate(nil) }
        if Bundle.main.object(forInfoDictionaryKey: "VotelyUpdated") as? Bool == true {
            let ready = try? String(contentsOf: file, encoding: .utf8)
            guard mode == "valid", ready == "ready", app.board.drafts["new"]?.text == draft else {
                report("FAIL invalid installation, early restart or missing draft")
                return
            }
            report("PASS signed update installed, relaunched, draft preserved")
            return
        }
        guard app.testing, app.board.notes.isEmpty else { report("FAIL workspace"); return }
        app.compose(activate: false)
        app.editor.type(draft)
        let service = UpdateService(workspace: app)
        app.updateService = service
        if mode == "disabled" {
            service.setDownloads(false)
            service.setChecks(false)
            service.start()
            try? await Task.sleep(for: .seconds(2))
            guard !service.downloads, !service.checks, service.lastCheck == nil, service.canCheck else {
                report("FAIL update settings did not take effect")
                return
            }
            report("PASS checks disabled, manual check remains available")
            return
        }
        service.start()
        var received: Date?
        var released = false
        let deadline = Date().addingTimeInterval(55)
        while Date() < deadline {
            try? await Task.sleep(for: .milliseconds(150))
            if mode == "current", service.lastCheck != nil && service.canCheck &&
                (service.cycleError?.code == 1001 || service.status == "已完成检查") {
                report("PASS signed feed accepted, current build is up to date")
                return
            }
            if let error = service.cycleError {
                let good = (mode == "bad-feed" || mode == "bad-zip") && error.code != 1001
                let prefix = good ? "REJECT" : "FAIL"
                report("\(prefix) \(error.domain) \(error.code) \(error.localizedDescription)")
                return
            }
            if released { continue }
            let state = service.status ?? "started"
            report("\(state) checks=\(service.checks) downloads=\(service.downloads)")
            guard state.hasPrefix("已下载") else { continue }
            guard service.checks, service.downloads, !app.canRestartForUpdate else {
                report("FAIL automatic flags or editor guard")
                return
            }
            if received == nil { received = Date() }
            if let received, Date().timeIntervalSince(received) > 6 {
                app.hide()
                guard app.canRestartForUpdate else { report("FAIL idle check"); return }
                released = true
                report("ready")
            }
        }
        report("FAIL timeout \(service.status ?? "-")")
    }
}
#endif
