import Observation
import Foundation

/// Fork: updates come from upstream releases merged into this fork and built
/// on this Mac (see `ForkUpdater`), not from the official Sparkle feed, which
/// would replace the fork with the official build.
@MainActor
@Observable
final class UpdateController: NSObject {
    private(set) var availableVersion: String?
    /// True while checking, and while an update is being built.
    private(set) var isChecking = false
    private(set) var isUpdating = false
    /// The last result shown in Settings, such as "AI Usage is up to date."
    private(set) var statusMessage: String?

    @ObservationIgnored private var availableTag: String?
    @ObservationIgnored private var dailyCheck: Task<Void, Never>?

    init(startingUpdater: Bool = true) {
        super.init()
        guard startingUpdater else { return }
        dailyCheck = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check(showingResult: false)
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
            }
        }
    }

    var isUpdateAvailable: Bool {
        availableVersion != nil
    }

    /// Updates when a new version is known, otherwise checks for one.
    func checkForUpdates() {
        Task {
            if availableTag != nil {
                await update()
            } else {
                await check(showingResult: true)
            }
        }
    }

    private func check(showingResult: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let tag = try await ForkUpdater.latestReleaseTag()
            if ForkUpdater.isNewer(tag, than: ForkUpdater.currentVersion) {
                availableTag = tag
                availableVersion = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                statusMessage = "Version \(availableVersion ?? tag) is available."
            } else {
                availableTag = nil
                availableVersion = nil
                if showingResult { statusMessage = "AI Usage is up to date." }
            }
        } catch {
            if showingResult { statusMessage = "Couldn't check for updates." }
        }
    }

    private func update() async {
        guard let tag = availableTag, !isUpdating else { return }
        isUpdating = true
        isChecking = true
        statusMessage = "Building version \(availableVersion ?? tag)…"
        let outcome = await ForkUpdater.prepare(tag: tag)
        switch outcome {
        case .built(let path):
            statusMessage = "Installing…"
            do {
                try ForkUpdater.installAndRelaunch(builtApp: path, tag: tag)
            } catch {
                fail("Couldn't start the installer.")
            }
        case .failed(let reason):
            fail(reason)
        }
    }

    private func fail(_ reason: String) {
        isUpdating = false
        isChecking = false
        statusMessage = reason
        ForkFeatures.shared.notifications.post(
            id: "fork-update-failed",
            title: "AI Usage update failed",
            body: reason + " Details: ~/Library/Logs/AI Usage Fork/update.log"
        )
    }
}
