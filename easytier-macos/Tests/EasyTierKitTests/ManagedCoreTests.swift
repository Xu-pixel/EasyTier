import XCTest
import Darwin
@testable import EasyTierKit

final class ManagedCoreTests: XCTestCase {
    func testStopTerminatesOwnedProcessEvenWhenItIgnoresTERM() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("ignore-term")
        let limits = directory.appendingPathComponent("limits")
        let script = "#!/bin/sh\ntrap '' TERM\nulimit -S -n > \(NetworkProfile.shellQuote(limits.path))\nwhile :; do /bin/sleep 1; done\n"
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let session = try await ManagedCore.start(executable: executable, config: directory.appendingPathComponent("unused.toml"),
                                                  rpcPort: 15888, log: directory.appendingPathComponent("test.log"), administrator: false)
        defer { if session.isRunning { kill(session.pid, SIGKILL) } }
        XCTAssertTrue(session.isRunning)
        for _ in 0..<50 {
            if FileManager.default.fileExists(atPath: limits.path) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: limits.path))
        let restored = try JSONDecoder().decode(CoreSession.self, from: JSONEncoder().encode(session))
        try await ManagedCore.stop(restored, administrator: false)
        XCTAssertFalse(restored.isRunning)
        let limit = try String(contentsOf: limits, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertGreaterThanOrEqual(Int(limit) ?? Int.max, 65536)
    }

    func testMismatchedIdentityCannotStopAnotherProcess() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) }; process.waitUntilExit() }
        let unrelated = CoreSession(pid: process.processIdentifier, signature: "different process", config: URL(fileURLWithPath: "/tmp/unused.toml"))
        try await ManagedCore.stop(unrelated, administrator: false)
        XCTAssertTrue(process.isRunning)
    }
}
