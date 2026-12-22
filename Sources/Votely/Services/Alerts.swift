import Foundation
import UserNotifications
import VotelyCore

@MainActor
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    enum Response { case open, done, later }
    private let center = UNUserNotificationCenter.current()
    private var desired: [Reminder] = []
    private var acknowledged = Set<UUID>()
    private var revision = 0
    private var running = false
    private var shouldRequest = false
    var onResponse: ((Reminder, Response) -> Void)?
    var onNotice: ((String?) -> Void)?
    var onPermission: ((String) -> Void)?
    var showsReminderCard: (() -> Bool)?

    func refreshPermission() async {
        let settings = await center.notificationSettings()
        let summary: String
        switch settings.authorizationStatus {
        case .notDetermined: summary = "尚未授权 · 首次设置提醒时询问"
        case .denied: summary = "通知未开启"
        case .provisional: summary = "仅在通知中心显示"
        case .authorized:
            if settings.alertSetting != .enabled || settings.alertStyle == .none {
                summary = "已授权，系统横幅未开启"
            } else { summary = "已授权，允许显示通知" }
        default: summary = "请在系统设置中查看"
        }
        onPermission?(summary)
    }

    func connect() {
        center.delegate = self
        let finish = UNNotificationAction(identifier: "complete", title: L("完成"))
        func category(_ id: String, title: String) -> UNNotificationCategory {
            let later = UNNotificationAction(identifier: "later", title: title)
            return UNNotificationCategory(identifier: id, actions: [finish, later], intentIdentifiers: [])
        }
        center.setNotificationCategories([
            category("note", title: L("10 分钟后提醒")),
            category("short", title: L("10 分钟后提醒（晚于截止）"))
        ])
    }

    /// Serialize system changes. If an edit happens while a permission sheet is
    /// open, restart with the newest state before scheduling any requests.
    func reconcile(board: Board, ask: Bool) {
        desired = board.active.compactMap(Reminder.init)
        acknowledged = Set(board.active.compactMap { note in
            guard let fire = note.schedule.reminder, note.acknowledgedReminder == fire else { return nil }
            return note.id
        })
        shouldRequest = shouldRequest || ask
        revision += 1
        guard !running else { return }
        running = true
        Task {
            while true {
                let version = revision
                let request = shouldRequest
                shouldRequest = false
                await apply(version: version, ask: request)
                if version == revision { break }
            }
            running = false
        }
    }

    private func apply(version: Int, ask: Bool) async {
        var permission = await center.notificationSettings().authorizationStatus
        if permission == .notDetermined && ask && desired.contains(where: { $0.fire > Date() || $0.repetition != nil }) {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            permission = await center.notificationSettings().authorizationStatus
        }
        await refreshPermission()
        let requests = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        guard revision == version else { return }
        let now = Date()
        let upcoming = desired.flatMap { $0.requests(at: now) }
        var pending: [String: Reminder] = [:]
        var remove: [String] = []
        var relabel = Set<String>()
        for request in requests where request.identifier.hasPrefix(Reminder.prefix) {
            if let item = Self.item(request) {
                pending[request.identifier] = item
                if request.content.title != L("Votely · 提醒") { relabel.insert(request.identifier) }
            }
            else { remove.append(request.identifier) }
        }
        let plan = ReminderPlan(desired: upcoming, pending: pending)
        remove += plan.remove
        if !remove.isEmpty { center.removePendingNotificationRequests(withIdentifiers: remove) }
        let stale = delivered.compactMap { delivered -> String? in
            let request = delivered.request
            guard request.identifier.hasPrefix(Reminder.prefix) else { return nil }
            if let item = Self.item(request), !acknowledged.contains(item.id),
               desired.contains(where: { item.matches($0, deliveredAt: delivered.date) }) { return nil }
            return request.identifier
        }
        if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }
        guard !upcoming.isEmpty else { onNotice?(nil); return }
        guard permission == .authorized || permission == .provisional else {
            onNotice?("已保存，系统通知未开启")
            return
        }
        var failed = false
        // Updating the label in place never cancels a valid, imminent alert.
        let translations = upcoming.filter { relabel.contains($0.identifier) && pending[$0.identifier] == $0 }
        for item in plan.schedule + translations {
            guard version == revision else { return }
            let delay = (item.delivery ?? item.fire).timeIntervalSinceNow
            guard item.pattern != nil || delay > 0 else { continue }
            do {
                let request = try Self.request(for: item, delay: delay)
                try await center.add(request)
            } catch {
                // Do not let a previous request for a different time survive a failed replacement.
                if pending[item.identifier] != item {
                    center.removePendingNotificationRequests(withIdentifiers: [item.identifier])
                }
                failed = true
            }
        }
        guard version == revision else { return }
        onNotice?(failed ? "便签已保存，部分系统提醒未能安排" : nil)
    }

    static func request(for item: Reminder, delay: TimeInterval) throws -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = L("Votely · 提醒")
        content.body = item.text
        content.sound = .default
        content.categoryIdentifier = item.lateIfSnoozed ? "short" : "note"
        content.userInfo = ["note": try JSONEncoder().encode(item)]
        let trigger: UNNotificationTrigger
        if let pattern = item.pattern {
            trigger = UNCalendarNotificationTrigger(dateMatching: pattern, repeats: true)
        } else {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, delay), repeats: false)
        }
        return UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
    }

    nonisolated static func item(_ request: UNNotificationRequest) -> Reminder? {
        guard let data = request.content.userInfo["note"] as? Data,
              let reminder = try? JSONDecoder().decode(Reminder.self, from: data),
              request.identifier == reminder.identifier else { return nil }
        return reminder
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard let reminder = Self.item(notification.request) else { return [] }
        let date = notification.date
        return await MainActor.run {
            guard !acknowledged.contains(reminder.id), desired.contains(where: { reminder.matches($0, deliveredAt: date) }) else { return [] }
            return showsReminderCard?() == true ? [.list, .sound] : [.banner, .list, .sound]
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        guard let reminder = Self.item(response.notification.request) else { return }
        let action: Response
        switch response.actionIdentifier {
        case "complete": action = .done
        case "later": action = .later
        case UNNotificationDefaultActionIdentifier: action = .open
        default: return
        }
        let date = response.notification.date
        await MainActor.run {
            guard let current = desired.first(where: { reminder.matches($0, deliveredAt: date) }) else { return }
            onResponse?(current, action)
        }
    }
}
