import Foundation
import UserNotifications

/// Fork feature: macOS notifications for the Claude login and fork updates.
@MainActor
final class ForkNotifications: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    static let loginCategory = "CLAUDE_LOGIN_EXPIRED"
    static let renewAction = "RENEW_LOGIN"
    static let ignoreAction = "IGNORE"

    private let center: UNUserNotificationCenter
    weak var renewer: ClaudeLoginRenewer?
    /// Set once the expired-login notification was posted, until Claude reads
    /// fine again, so one expiry notifies once.
    private var notifiedExpiry = false

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        super.init()
    }

    func start() {
        center.delegate = self
        let renew = UNNotificationAction(
            identifier: Self.renewAction,
            title: "Renew login",
            options: []
        )
        let ignore = UNNotificationAction(
            identifier: Self.ignoreAction,
            title: "Ignore",
            options: []
        )
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.loginCategory,
                actions: [renew, ignore],
                intentIdentifiers: [],
                options: [.customDismissAction]
            )
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Called after each refresh with whether Claude waits for a renewal.
    func claudeStateChanged(isWaiting: Bool, isHealthy: Bool) {
        if isWaiting, !notifiedExpiry, renewer?.isRenewing != true {
            notifiedExpiry = true
            post(
                id: "claude-login-expired",
                title: "Claude login expired",
                body: "Renew it now? Claude Code renews it in the background, no sign-in needed.",
                category: Self.loginCategory
            )
        } else if isHealthy {
            notifiedExpiry = false
        }
    }

    func postRenewed() {
        post(
            id: "claude-login-renewed",
            title: "Claude login renewed",
            body: "AI Usage is up to date again."
        )
    }

    func postRenewalFailed(_ message: String) {
        post(
            id: "claude-login-renew-failed",
            title: "Couldn't renew Claude login",
            body: message.replacingOccurrences(of: "`", with: "")
        )
    }

    func post(id: String, title: String, body: String, category: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let category {
            content.categoryIdentifier = category
        }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Removes AI Usage's notifications from Notification Center.
    func clearDelivered() {
        center.removeAllDeliveredNotifications()
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.notification.request.content.categoryIdentifier == Self.loginCategory,
              response.actionIdentifier == Self.renewAction else {
            return
        }
        await renewer?.renew(from: .notification)
    }
}
