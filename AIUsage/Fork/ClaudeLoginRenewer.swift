import Foundation
import Observation

/// Fork feature: renews Claude Code's login by running the `claude` CLI once.
///
/// AI Usage never renews Claude's login itself, because that would retire the
/// refresh token Claude Code holds (upstream #44). Sessions run by the Claude
/// desktop app don't renew the `Claude Code-credentials` login either, so a
/// desktop-only user waits forever (upstream #49). Running the CLI once lets
/// Claude Code renew its own login with its own refresh token: no browser, no
/// sign-in, and the rotated token is saved by Claude Code itself.
@MainActor
@Observable
final class ClaudeLoginRenewer {
    enum Phase: Equatable {
        case idle
        case renewing
        case failed(String)
    }

    enum Origin {
        case panel
        case notification
    }

    private(set) var phase: Phase = .idle

    @ObservationIgnored private weak var store: UsageStore?
    @ObservationIgnored private let runner: ProcessRunning
    @ObservationIgnored private let environment: LoginShellEnvironment
    @ObservationIgnored var notifications: ForkNotifications?

    init(
        store: UsageStore?,
        runner: ProcessRunning = SystemProcessRunner(),
        environment: LoginShellEnvironment = .shared
    ) {
        self.store = store
        self.runner = runner
        self.environment = environment
    }

    var isRenewing: Bool { phase == .renewing }

    var failureMessage: String? {
        if case .failed(let message) = phase { return message }
        return nil
    }

    /// Whether Claude is waiting for its login to be renewed.
    var isClaudeWaiting: Bool {
        store?.states[.claude]?.failure == ClaudeProvider.waitingForRenewal
    }

    func renew(from origin: Origin) async {
        guard phase != .renewing else { return }
        phase = .renewing

        let outcome = await Self.runClaude(runner: runner, environment: environment)
        var failure: String?
        switch outcome {
        case .success:
            break
        case .failure(let message):
            failure = message
        }

        // Read Claude again at once: the new login is read immediately. A
        // refresh already in flight is awaited instead, so read once more.
        await store?.refresh(providerIDs: [.claude])
        if isClaudeWaiting {
            try? await Task.sleep(for: .seconds(1))
            await store?.refresh(providerIDs: [.claude])
        }

        if failure == nil, isClaudeWaiting {
            failure = Self.fullLoginMessage
        }

        if let failure {
            phase = .failed(failure)
            notifications?.postRenewalFailed(failure)
        } else {
            phase = .idle
            notifications?.clearDelivered()
            if origin == .notification {
                notifications?.postRenewed()
            }
        }
    }

    /// Called after each refresh: clears a past failure once Claude reads fine.
    func storeDidRefresh() {
        guard phase != .renewing else { return }
        if store?.states[.claude]?.failure == nil, case .failed = phase {
            phase = .idle
        }
    }

    // MARK: - Running the CLI

    nonisolated static let fullLoginMessage =
        "Claude Code couldn't renew the login. Run `claude` in Terminal, then `/login`."

    /// A tiny request on the cheapest model, without tools, MCP servers, skills
    /// or a saved session, so it is fast and costs almost nothing.
    nonisolated static let arguments = [
        "-p", "Reply with OK",
        "--model", "haiku",
        "--tools", "",
        "--strict-mcp-config",
        "--disable-slash-commands",
        "--no-session-persistence"
    ]

    nonisolated static let timeout: TimeInterval = 120

    enum Outcome: Equatable {
        case success
        case failure(String)
    }

    nonisolated static func runClaude(
        runner: ProcessRunning,
        environment: LoginShellEnvironment
    ) async -> Outcome {
        await Task.detached(priority: .userInitiated) {
            let searchPath = Self.searchPath(loginPath: environment.value(for: "PATH"))
            guard let executable = Self.findExecutable(in: searchPath) else {
                return .failure("Claude Code's `claude` command wasn't found.")
            }
            var overrides = ["PATH": searchPath]
            if let configDirectory = environment.value(for: "CLAUDE_CONFIG_DIR") {
                overrides["CLAUDE_CONFIG_DIR"] = configDirectory
            }
            do {
                let result = try runner.run(
                    executable: executable,
                    arguments: Self.arguments,
                    environment: overrides,
                    timeout: Self.timeout
                )
                return Self.classify(result)
            } catch {
                return .failure("Claude Code didn't answer in time. Try again later.")
            }
        }.value
    }

    nonisolated static func classify(_ result: ProcessResult) -> Outcome {
        if result.succeeded { return .success }
        let output = (result.stdout + "\n" + result.stderr).lowercased()
        let needsLogin = ["/login", "log in", "login", "authenticate", "401", "oauth"]
            .contains { output.contains($0) }
        return .failure(
            needsLogin ? fullLoginMessage
                : "Claude Code couldn't renew the login (exit \(result.exitCode))."
        )
    }

    nonisolated static func searchPath(loginPath: String?) -> String {
        let fallbacks = [
            "~/.local/bin",
            "~/.claude/local",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "~/.npm-global/bin",
            "~/.bun/bin",
            "/usr/bin",
            "/bin"
        ].map(expandHome)
        var seen = Set<String>()
        let directories = (loginPath ?? "")
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { expandHome(String($0)) } + fallbacks
        return directories.filter { seen.insert($0).inserted }.joined(separator: ":")
    }

    nonisolated static func findExecutable(in searchPath: String) -> String? {
        for directory in searchPath.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory))
                .appendingPathComponent("claude").path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}
