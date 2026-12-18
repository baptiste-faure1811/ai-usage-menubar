@testable import AIUsage
import XCTest

final class ForkTests: XCTestCase {
    func testVersionComparison() {
        XCTAssertTrue(ForkUpdater.isNewer("v0.6.2", than: "0.6.1"))
        XCTAssertTrue(ForkUpdater.isNewer("v0.7.0", than: "0.6.9"))
        XCTAssertTrue(ForkUpdater.isNewer("v1.0", than: "0.9.9"))
        XCTAssertFalse(ForkUpdater.isNewer("v0.6.1", than: "0.6.1"))
        XCTAssertFalse(ForkUpdater.isNewer("v0.6.0", than: "0.6.1"))
        XCTAssertFalse(ForkUpdater.isNewer("v0.6", than: "0.6.0"))
    }

    func testRenewSucceedsOnZeroExit() {
        let result = ProcessResult(exitCode: 0, stdout: "OK", stderr: "")
        XCTAssertEqual(ClaudeLoginRenewer.classify(result), .success)
    }

    func testRenewAsksForFullLoginWhenClaudeCodeIsLoggedOut() {
        let result = ProcessResult(
            exitCode: 1,
            stdout: "",
            stderr: "Invalid API key · Please run /login"
        )
        XCTAssertEqual(
            ClaudeLoginRenewer.classify(result),
            .failure(ClaudeLoginRenewer.fullLoginMessage)
        )
    }

    func testRenewReportsOtherFailures() {
        let result = ProcessResult(exitCode: 2, stdout: "", stderr: "boom")
        XCTAssertEqual(
            ClaudeLoginRenewer.classify(result),
            .failure("Claude Code couldn't renew the login (exit 2).")
        )
    }

    func testSearchPathKeepsLoginPathFirstWithoutDuplicates() {
        let path = ClaudeLoginRenewer.searchPath(loginPath: "/custom/bin:/opt/homebrew/bin")
        let directories = path.split(separator: ":").map(String.init)
        XCTAssertEqual(directories.first, "/custom/bin")
        XCTAssertEqual(directories.filter { $0 == "/opt/homebrew/bin" }.count, 1)
        XCTAssertTrue(directories.contains("/usr/local/bin"))
    }

    func testRenewRunsAQuietRequestWithoutTools() {
        let arguments = ClaudeLoginRenewer.arguments
        XCTAssertEqual(arguments.first, "-p")
        XCTAssertTrue(arguments.contains("--no-session-persistence"))
        XCTAssertTrue(arguments.contains("--strict-mcp-config"))
    }
}
