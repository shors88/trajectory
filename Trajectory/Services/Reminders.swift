import Foundation
import Observation
import UserNotifications

/// The daily check-in notification. It is scheduled on the phone, so no server is involved.
@MainActor @Observable
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    /// Turns true when the notification is tapped, which opens the check-in.
    var openCheckIn = false
    private(set) var blocked = false
    private static let id = "morning-check-in"

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func schedule(_ profile: Profile) async {
        let center = UNUserNotificationCenter.current()
        guard profile.reminderOn else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.id])
            blocked = false
            return
        }
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        blocked = !allowed
        guard allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "Morning check-in"
        content.body = "How did you sleep, and what's the plan today?"
        content.sound = .default
        let time = DateComponents(hour: profile.reminderHour, minute: profile.reminderMinute)
        // Same identifier, so this replaces the previous one.
        try? await center.add(UNNotificationRequest(identifier: Self.id, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { openCheckIn = true }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
