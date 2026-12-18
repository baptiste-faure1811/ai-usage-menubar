import AppKit
import Foundation

/// Fork feature: updates the fork from upstream releases instead of
/// installing the official build, which wouldn't have the fork's changes.
///
/// It checks upstream's latest GitHub release. Updating runs
/// `scripts/fork-update.sh` from the project folder: it merges that release
/// into main, builds the app, replaces this app, reopens it and pushes main
/// to the fork.
enum ForkUpdater {
    static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/burakgon/ai-usage-menubar/releases/latest"
    )!

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The project folder the app was built from.
    static var repositoryPath: String {
        let built = Bundle.main.object(forInfoDictionaryKey: "AIUsageForkRepository") as? String
        if let built, !built.isEmpty, !built.contains("$(") {
            return built
        }
        return expandHome("~/Developer/ai-usage-menubar")
    }

    static var scriptPath: String {
        repositoryPath + "/scripts/fork-update.sh"
    }

    static var statusFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AI Usage Fork/update-status.json")
    }

    static var logPath: String {
        expandHome("~/Library/Logs/AI Usage Fork/update.log")
    }

    /// The latest upstream release tag, such as `v0.6.2`.
    static func latestReleaseTag() async throws -> String {
        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AIUsage-fork-updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String else {
            throw URLError(.badServerResponse)
        }
        return tag
    }

    /// Whether `candidate` (like `v0.6.2`) is newer than `current` (`0.6.1`).
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ version: String) -> [Int] {
            version.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: ".")
                .map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let lhs = parts(candidate), rhs = parts(current)
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    enum PrepareOutcome {
        case built(String)
        case failed(String)
    }

    /// Merges and builds; the app keeps running meanwhile.
    static func prepare(tag: String) async -> PrepareOutcome {
        await Task.detached(priority: .userInitiated) {
            guard FileManager.default.isReadableFile(atPath: scriptPath) else {
                return .failed("The project folder wasn't found at \(repositoryPath).")
            }
            do {
                let result = try SystemProcessRunner().run(
                    executable: "/bin/bash",
                    arguments: [scriptPath, "prepare", tag],
                    environment: ["GIT_TERMINAL_PROMPT": "0"],
                    timeout: 45 * 60
                )
                let lines = result.stdout.split(whereSeparator: \.isNewline)
                if result.succeeded, let path = lines.last.map(String.init),
                   FileManager.default.fileExists(atPath: path) {
                    return .built(path)
                }
                let reason = result.stderr.split(whereSeparator: \.isNewline).last
                    .map(String.init) ?? "The update failed."
                return .failed(reason)
            } catch {
                return .failed("The update took too long and was stopped.")
            }
        }.value
    }

    /// Hands over to the script, which replaces and reopens the app, then quits.
    @MainActor
    static func installAndRelaunch(builtApp: String, tag: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            scriptPath, "install", builtApp, Bundle.main.bundlePath,
            String(ProcessInfo.processInfo.processIdentifier), tag
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        NSApplication.shared.terminate(nil)
    }

    /// After an update, the new app says how it went.
    @MainActor
    static func reportFinishedUpdate(notifications: ForkNotifications) {
        guard let data = try? Data(contentsOf: statusFileURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        try? FileManager.default.removeItem(at: statusFileURL)
        let version = object["version"] as? String ?? currentVersion
        let pushed = object["pushed"] as? Bool ?? true
        let message = object["message"] as? String ?? ""
        notifications.post(
            id: "fork-updated",
            title: "AI Usage updated to \(version)",
            body: pushed ? "Your GitHub fork is up to date too." : message
        )
    }
}
