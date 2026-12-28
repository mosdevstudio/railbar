import Foundation
import UserNotifications
import ServiceManagement

@MainActor
final class ArrivalNotifier {
    private var notifiedKey: String?
    private var notifiedG30Key: String?

    private var canUseNotificationCenter: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    func requestPermissionIfNeeded() {
        guard canUseNotificationCenter else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Fires a one-shot macOS notification when <= 10 minutes remain before the passenger's stop.
    func checkAndNotify(
        enabled: Bool,
        trainLabel: String,
        destinationLabel: String,
        remainingSeconds: TimeInterval?
    ) {
        guard enabled, canUseNotificationCenter, let remaining = remainingSeconds, remaining.isFinite else { return }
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

    /// Fires a one-shot macOS notification when arrival delay reaches the SNCF G30 threshold (>= 30 min).
    func checkAndNotifyG30(
        enabled: Bool,
        trainLabel: String,
        destinationLabel: String,
        delayMinutes: Int
    ) {
        guard enabled, canUseNotificationCenter, G30Claim.isEligible(delayMinutes: delayMinutes) else { return }

        let key = "\(trainLabel)-\(destinationLabel)"
        guard notifiedG30Key != key else { return }
        notifiedG30Key = key

        let content = UNMutableNotificationContent()
        content.title = L10n.g30NotifTitle
        content.body = L10n.g30NotifBody(trainLabel, delay: delayMinutes, destination: destinationLabel)
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "railbar-g30-\(key)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func reset() {
        notifiedKey = nil
        notifiedG30Key = nil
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
