import XCTest
import Darwin
@testable import EasyTierKit

final class NativeServiceTests: XCTestCase {
    func testQuitCleanupRejectsBackendWhichKeepsInstance() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let executable = directory.appendingPathComponent("service")
        // A successful RPC alone is not proof that the network has disconnected.
        let reply = "{\"ok\":true,\"error\":null,\"protocol\":2,\"rpc_port\":15888,\"instances\":[{\"id\":\"\(id.uuidString)\",\"dev\":\"utun-test\",\"running\":true}]}"
        try Data("#!/bin/sh\n/bin/cat >/dev/null\nprintf '%s' '\(reply)'\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let client = NativeService(executable: executable, socket: directory.appendingPathComponent("socket").path)
        do {
            try await client.stopNetworks([id])
            XCTFail("Quit must be cancelled when the backend still reports the instance")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("尚未断开"))
        }
    }

    func testOriginalManagerLifecycleKeepsServiceAndReleasesInstance() async throws {
        guard let binaries = ProcessInfo.processInfo.environment["EASYTIER_TEST_BIN_DIR"] else {
            throw XCTSkip("Set EASYTIER_TEST_BIN_DIR to test the real instance manager")
        }
        let executable = try CLIClient.binary("easytier-native-service", directory: binaries)
        let path = "/tmp/et-\(UUID().uuidString.prefix(8)).sock"
        let port = try freePort()
        let process = Process()
        process.executableURL = executable
        process.arguments = ["serve", path, String(getuid()), String(port)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer {
            if process.isRunning { process.terminate(); process.waitUntilExit() }
            try? FileManager.default.removeItem(atPath: path)
        }
        let client = NativeService(executable: executable, socket: path)
        var ready = false
        for _ in 0..<40 {
            if (try? await client.request("status")) != nil { ready = true; break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(ready)
        let id = UUID()
        var profile = NetworkProfile()
        profile.name = "manager-test-\(id)"
        profile.hostname = "manager-test"
        profile.rpcPort = port
        profile.binaryDirectory = binaries
        profile.dhcp = false
        profile.ipv4 = "10.233.103.1"
        profile.options.bindDevice = false
        let config = profile.toml(secret: UUID().uuidString, noTun: true)
            .replacingOccurrences(of: "\n[network_identity]", with: "\nstun_servers = []\nstun_servers_v6 = []\n[network_identity]")
        // Exercise stable IDs, idempotence, collision protection, and repeated stop/start
        // against the repository's actual NativeInstanceManager, not a mock process.
        for cycle in 0..<3 {
            let started = try await client.request("start", id: id, config: config)
            XCTAssertEqual(started.instances.map(\.id), [id])
            XCTAssertTrue(started.instances[0].running)
            let duplicate = try await client.request("start", id: id, config: config)
            XCTAssertEqual(duplicate.instances.count, 1)
            do {
                _ = try await client.request("start", id: UUID(), config: config)
                XCTFail("A second instance must be rejected")
            } catch {}
            var peers: [Peer] = []
            for _ in 0..<20 {
                peers = (try? await CLIClient.peers(profile: profile)) ?? []
                if peers.contains(where: \.isLocal) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(peers.filter(\.isLocal).count, 1)
            if cycle == 2 {
                // Quit only disconnects this application's saved networks.
                try await client.stopNetworks([UUID()])
                let unrelated = try await client.request("status")
                XCTAssertEqual(unrelated.instances.map(\.id), [id])
                try await client.stopNetworks([id])
            }
            let stopped = try await client.request("stop", id: id)
            XCTAssertTrue(stopped.instances.isEmpty)
            XCTAssertTrue(process.isRunning)
            let status = try await client.request("status")
            XCTAssertTrue(status.instances.isEmpty)
            let again = try await client.request("stop", id: id)
            XCTAssertTrue(again.instances.isEmpty)
        }
    }

    private func freePort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ClientError.message("socket failed") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        try withUnsafeMutablePointer(to: &address) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                guard Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 else { throw ClientError.message("bind failed") }
                var size = socklen_t(MemoryLayout<sockaddr_in>.size)
                guard getsockname(fd, $0, &size) == 0 else { throw ClientError.message("getsockname failed") }
            }
        }
        return Int(address.sin_port.bigEndian)
    }
}
