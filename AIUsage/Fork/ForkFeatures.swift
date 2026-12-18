import Foundation

/// Fork features, kept in this folder so the fork's changes to upstream files
/// stay small and merge cleanly with new upstream releases.
@MainActor
final class ForkFeatures {
    static let shared = ForkFeatures()

    let notifications = ForkNotifications()
    private(set) var renewer: ClaudeLoginRenewer?

    private init() {}

    func start(store: UsageStore) {
        guard renewer == nil else { return }
        let renewer = ClaudeLoginRenewer(store: store)
        renewer.notifications = notifications
        notifications.renewer = renewer
        self.renewer = renewer
        notifications.start()

        store.didApplyFetchResults = { [weak self, weak store] in
            guard let self, let store, let renewer = self.renewer else { return }
            let claude = store.states[.claude]
            let isTracked = store.trackedProviderIDs.contains(.claude)
            renewer.storeDidRefresh()
            self.notifications.claudeStateChanged(
                isWaiting: isTracked && claude?.failure == ClaudeProvider.waitingForRenewal,
                isHealthy: claude?.failure == nil && claude?.snapshot != nil
            )
        }

        ForkUpdater.reportFinishedUpdate(notifications: notifications)
    }
}
