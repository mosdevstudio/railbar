import Foundation
import UserNotifications
import ServiceManagement

@MainActor
final class ArrivalNotifier {
    private var notifiedKey: String?

    func requestPermissionIfNeeded() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Fires a one-shot macOS notification when <= 10 minutes remain before the passenger's stop.
    func checkAndNotify(
        enabled: Bool,
        trainLabel: String,
        destinationLabel: String,
        remainingSeconds: TimeInterval?
    ) {
        guard enabled, let remaining = remainingSeconds else { return }
        let minutes = Int((remaining / 60.0).rounded())
        guard minutes > 0 && minutes <= 10 else { return }

        let key = "\(trainLabel)-\(destinationLabel)"
        guard notifiedKey != key else { return }
        notifiedKey = key

        let content = UNMutableNotificationContent()
        content.title = L10n.arrivalNotifTitle(destinationLabel)
        content.body = L10n.arrivalNotifBody(minutes, train: trainLabel)
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "railbar-arrival-\(key)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func reset() {
        notifiedKey = nil
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}
