import Foundation
import UserNotifications

/// Posts the daily "still paused" notification, with a button that resumes.
@MainActor
final class ReminderNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderNotifier()
    static let enabledKey = "remindWhilePaused"
    private static let lastKey = "lastPauseReminder"
    private static let noteID = "paused"
    private static let resumeAction = "resume"

    private var center: UNUserNotificationCenter { .current() }
    private var isPosting = false

    func start() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
        center.delegate = self
        // One category per wording of the button.
        center.setNotificationCategories(Set(["Resume", "Resume All"].map { title in
            UNNotificationCategory(identifier: title,
                                   actions: [UNNotificationAction(identifier: Self.resumeAction, title: title)],
                                   intentIdentifiers: [])
        }))
        if UserDefaults.standard.bool(forKey: Self.enabledKey) { requestPermission() }
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func isDenied() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    /// Called on every refresh, so a reminder missed during sleep is posted after wake.
    func update(with snapshot: Snapshot) {
        let defaults = UserDefaults.standard
        let paused = snapshot.rows.filter(\.isPaused)
        guard !paused.isEmpty else {
            center.removeDeliveredNotifications(withIdentifiers: [Self.noteID])
            return
        }
        guard defaults.bool(forKey: Self.enabledKey), !isPosting,
              let since = paused.compactMap(\.pausedSince).min(),
              PauseReminder.isDue(oldestPause: since, lastReminder: defaults.object(forKey: Self.lastKey) as? Date)
        else { return }

        let content = UNMutableNotificationContent()
        content.title = snapshot.allPaused ? "Everything is still paused"
            : "Still paused: \(paused.map(\.label).joined(separator: ", "))"
        content.body = "Paused \(since.formatted(.relative(presentation: .named))). Resume if you’re done testing."
        content.sound = .default
        let only = !snapshot.allPaused && paused.count == 1 ? paused[0].id : nil
        content.categoryIdentifier = only == nil ? "Resume All" : "Resume"
        if let only { content.userInfo = ["id": only] }

        isPosting = true
        Task {
            defer { isPosting = false }
            // Counts as reminded only if macOS is allowed to show it; until then, try again.
            guard await center.notificationSettings().authorizationStatus == .authorized,
                  (try? await center.add(UNNotificationRequest(identifier: Self.noteID, content: content, trigger: nil))) != nil
            else { return }
            defaults.set(Date(), forKey: Self.lastKey)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo["id"] as? String
        let action = response.actionIdentifier
        await MainActor.run {
            switch action {
            case Self.resumeAction:
                if let id { WatchdogModel.shared.resume(id) } else { WatchdogModel.shared.resumeAll() }
            case UNNotificationDefaultActionIdentifier:
                AppWindow.settings.show()
            default: break
            }
        }
    }
}
