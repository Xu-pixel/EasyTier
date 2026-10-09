import XCTest
import Darwin
@testable import EasyTierKit

final class RealCoreIntegrationTests: XCTestCase {
    func testTwoRealCoresConnectAndStop() async throws {
        guard let binaries = ProcessInfo.processInfo.environment["EASYTIER_TEST_BIN_DIR"] else {
            throw XCTSkip("Set EASYTIER_TEST_BIN_DIR to run real core integration checks")
        }
        let core = try CLIClient.binary("easytier-core", directory: binaries)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("EasyTier test ' \(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let rpcA = try freePort(), rpcB = try freePort(), listener = try freePort()
        var a = NetworkProfile()
        a.name = "native-test-\(UUID())"; a.instanceName = "native-instance-a"
        a.hostname = "native-test-a"; a.dhcp = false; a.ipv4 = "10.233.101.1"
        a.binaryDirectory = binaries; a.rpcPort = rpcA; a.options.bindDevice = false
        var b = a
        b.hostname = "native-test-b"; b.instanceName = "native-instance-b"; b.ipv4 = "10.233.101.2"; b.rpcPort = rpcB
        b.peers = "tcp://127.0.0.1:\(listener)"
        let configA = directory.appendingPathComponent("a.toml"), configB = directory.appendingPathComponent("b.toml")
        let secret = UUID().uuidString
        let extra = "\nstun_servers = []\nstun_servers_v6 = []\n"
        let textA = a.toml(secret: secret, noTun: true)
            .replacingOccurrences(of: "listeners = []", with: "listeners = [\"tcp://127.0.0.1:\(listener)\"]")
            .replacingOccurrences(of: "\n[network_identity]", with: extra + "\n[network_identity]")
        let textB = b.toml(secret: secret, noTun: true)
            .replacingOccurrences(of: "\n[network_identity]", with: extra + "\n[network_identity]")
        try Data(textA.utf8).write(to: configA)
        try Data(textB.utf8).write(to: configB)
        // Parse the exact app-generated configuration with the shipped Rust core.
        _ = try await CLIClient.run(core, arguments: ["--config-file", configA.path, "--check-config", "--disable-env-parsing"])
        _ = try await CLIClient.run(core, arguments: ["--config-file", configB.path, "--check-config", "--disable-env-parsing"])
        let first = try await ManagedCore.start(executable: core, config: configA, rpcPort: rpcA,
                                                log: directory.appendingPathComponent("a.log"), administrator: false)
        defer { if first.isRunning { kill(first.pid, SIGTERM) } }
        XCTAssertThrowsError(try ManagedCore.checkRPCPort(rpcA))
        let second = try await ManagedCore.start(executable: core, config: configB, rpcPort: rpcB,
                                                 log: directory.appendingPathComponent("b.log"), administrator: false)
        defer { if second.isRunning { kill(second.pid, SIGTERM) } }
        var peers: [Peer] = []
        for _ in 0..<25 {
            peers = (try? await CLIClient.peers(profile: a)) ?? []
            if peers.count == 2 { break }
            try await Task.sleep(for: .milliseconds(400))
        }
        XCTAssertEqual(Set(peers.map(\.hostname)), ["native-test-a", "native-test-b"])
        XCTAssertEqual(peers.filter(\.isLocal).count, 1)
        XCTAssertEqual(peers.filter(\.isDirect).count, 1)
        let cli = try CLIClient.binary("easytier-cli", directory: binaries)
        let configOutput = try await CLIClient.run(cli, arguments: ["-p", "127.0.0.1:\(rpcA)", "--instance-name", a.instanceName, "node", "config"])
        let activeConfig = String(decoding: configOutput, as: UTF8.self)
        // Verify the actual core retained the endpoint policy, including an empty
        // route list rather than its automatic-route default.
        XCTAssertTrue(activeConfig.contains("routes = []"))
        XCTAssertTrue(activeConfig.contains("disable_relay_data = true"))
        XCTAssertTrue(activeConfig.contains("relay_network_whitelist = \"\""))
        let restored = try JSONDecoder().decode(CoreSession.self, from: JSONEncoder().encode(first))
        XCTAssertTrue(restored.isRunning)
        try await ManagedCore.stop(second, administrator: false)
        try await ManagedCore.stop(first, administrator: false)
        XCTAssertFalse(first.isRunning)
        XCTAssertFalse(second.isRunning)
        try ManagedCore.checkRPCPort(rpcA)
    }

    private func freePort() throws -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ClientError.message("socket failed") }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        try withUnsafeMutablePointer(to: &address) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                guard Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 else {
                    throw ClientError.message("bind failed")
                }
                var size = socklen_t(MemoryLayout<sockaddr_in>.size)
                guard getsockname(descriptor, $0, &size) == 0 else { throw ClientError.message("getsockname failed") }
            }
        }
        return Int(address.sin_port.bigEndian)
    }
}
