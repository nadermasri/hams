import AppKit
import UserNotifications

/// "Your notes are ready" notifications. Clicking one opens the note.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    func setUp() {
        UNUserNotificationCenter.current().delegate = self
    }

    static func notesReady(_ session: Session) {
        guard AppSettings.shared.notifyWhenReady, !Demo.isOn else { return }
        // Only worth a banner when you're looking at something else.
        if NSApp.isActive, HamsController.shared.selectedSessionID == session.id { return }
        let center = UNUserNotificationCenter.current()
        let id = session.id.uuidString
        let title = session.title.isEmpty ? "Your notes" : session.title
        let body = session.flashcards.isEmpty
            ? "Your notes are ready."
            : "Your notes and \(session.flashcards.count) flashcards are ready."
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = ["session": id]
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }

    /// Says why a recording ended when you didn't stop it yourself.
    static func stoppedByItself(_ session: Session, minutes: Int) {
        guard !Demo.isOn else { return }
        let center = UNUserNotificationCenter.current()
        let id = session.id.uuidString
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Hams stopped recording"
            content.body = "Almost nothing was said for \(minutes) minutes. Everything before that is saved."
            content.userInfo = ["session": id]
            try? await center.add(UNNotificationRequest(identifier: id + "-stopped", content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo["session"] as? String
        await MainActor.run {
            if let id, let uuid = UUID(uuidString: id) { HamsController.shared.selectedSessionID = uuid }
            HamsController.shared.showMainWindow()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
