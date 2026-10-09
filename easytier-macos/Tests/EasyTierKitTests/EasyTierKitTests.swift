import XCTest
@testable import EasyTierKit

final class EasyTierKitTests: XCTestCase {
    private let fixture = #"[{"id":"123","hostname":"test-mac","ipv4":"10.1.0.2","cidr":"10.1.0.2/24","cost":"p2p","lat_ms":"1.25","loss_rate":"0.0%","rx_bytes":"1.2 MB","tx_bytes":"42 KB","tunnel_proto":"udp","nat_type":"FullCone","version":"2.7.0"}]"#

    func testDecodesRealCLITableSchema() throws {
        let peers = try Peer.decodeCLI(Data(fixture.utf8))
        XCTAssertEqual(peers.count, 1)
        XCTAssertEqual(peers[0].ipv4, "10.1.0.2")
        XCTAssertTrue(peers[0].isDirect)
        XCTAssertEqual(peers[0].latMS, "1.25")
    }

    func testMultiInstanceIDsDoNotCollide() throws {
        let json = "[{\"instance_id\":\"a\",\"result\":\(fixture)},{\"instance_id\":\"b\",\"result\":\(fixture)}]"
        let peers = try Peer.decodeCLI(Data(json.utf8))
        XCTAssertEqual(peers.map(\.id), ["a:123", "b:123"])
    }

    func testMalformedOutputFailsInsteadOfInventingDevices() {
        XCTAssertThrowsError(try Peer.decodeCLI(Data("not JSON".utf8)))
        XCTAssertThrowsError(try Peer.decodeCLI(Data(#"[{"hostname":"partial"}]"#.utf8)))
    }

    func testTOMLAndShellEscapeUntrustedValues() {
        var profile = NetworkProfile()
        profile.name = "test\"\n[flags]\nno_tun=false"
        let toml = profile.toml(secret: "a\\b\"\n$HOME", noTun: true)
        XCTAssertTrue(toml.contains(#"network_secret = "a\\b\"\u000A$HOME""#))
        XCTAssertTrue(toml.contains(#"network_name = "test\"\u000A[flags]\u000Ano_tun=false""#))
        XCTAssertEqual(NetworkProfile.shellQuote("it's $(whoami)"), "'it'\\''s $(whoami)'")
        XCTAssertTrue(toml.hasSuffix("no_tun = true\n"))
    }

    func testValidatesAddressesAndPort() throws {
        var profile = NetworkProfile()
        profile.dhcp = false
        profile.ipv4 = "10.144.0.1"
        profile.peers = "tcp://localhost:11010\nudp://[::1]:11010"
        try profile.validate()
        profile.ipv4 = "999.1.1.1"
        XCTAssertThrowsError(try profile.validate())
        profile.dhcp = true
        profile.rpcPort = 70000
        XCTAssertThrowsError(try profile.validate())
        profile.rpcPort = 15888
        profile.peers = "file:///etc/passwd"
        XCTAssertThrowsError(try profile.validate())
    }

    func testCommandRunnerCapturesOutputAndFailsOnNonzeroExit() async throws {
        let data = try await CLIClient.run(URL(fileURLWithPath: "/bin/echo"), arguments: ["hello"])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "hello\n")
        do {
            _ = try await CLIClient.run(URL(fileURLWithPath: "/usr/bin/false"), arguments: [])
            XCTFail("Expected a process error")
        } catch { XCTAssertTrue(error.localizedDescription.contains("退出码")) }
    }

    func testCommandRunnerTimeout() async throws {
        let start = Date()
        do {
            _ = try await CLIClient.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"], timeout: 0.1)
            XCTFail("Expected timeout")
        } catch { XCTAssertTrue(error.localizedDescription.contains("超时")) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testNetworksKeepSeparateProfilesAndStableIdentities() throws {
        var first = NetworkProfile()
        first.name = "home"; first.peers = "tcp://home.example:11010"
        var library = NetworkLibrary(profile: first)
        let homeID = library.selectedID
        library.add()
        let workID = library.selectedID
        var work = library.selected.profile
        work.name = "work"; work.peers = "udp://work.example:11010"
        try library.update(work)
        try library.select(homeID)
        XCTAssertEqual(library.selected.profile, first)
        try library.select(workID)
        XCTAssertEqual(library.selected.profile, work)
        XCTAssertEqual(library.selectedID, workID)
        let restored = try JSONDecoder().decode(NetworkLibrary.self, from: JSONEncoder().encode(library))
        XCTAssertEqual(restored, library)
    }

    func testNetworkLibraryRejectsDuplicateNamesAndInvalidSelection() throws {
        var library = NetworkLibrary()
        let firstName = library.selected.profile.name
        library.add()
        var duplicate = library.selected.profile
        duplicate.name = firstName
        XCTAssertThrowsError(try library.update(duplicate))
        XCTAssertThrowsError(try library.select(UUID()))
        try library.removeSelected()
        XCTAssertEqual(library.networks.count, 1)
        XCTAssertThrowsError(try library.removeSelected())
    }

    func testInvalidPersistedLibraryDoesNotCrashOnSelection() throws {
        let invalid = "{\"networks\":[],\"selectedID\":\"\(UUID().uuidString)\"}"
        XCTAssertThrowsError(try JSONDecoder().decode(NetworkLibrary.self, from: Data(invalid.utf8)))
    }

    func testOldProfileDefaultsAndAdvancedTOML() throws {
        let data = try JSONEncoder().encode(NetworkProfile())
        let old = try JSONDecoder().decode(NetworkProfile.self, from: data)
        XCTAssertFalse(old.noTun)
        XCTAssertEqual(old.prefixLength, 24)
        XCTAssertTrue(old.options.bindDevice)
        var profile = old
        profile.dhcp = false; profile.ipv4 = "10.144.0.1"; profile.prefixLength = 16
        profile.options.acceptDNS = true
        let toml = profile.toml(secret: "", noTun: false)
        XCTAssertTrue(toml.contains("ipv4 = \"10.144.0.1/16\""))
        XCTAssertTrue(toml.contains("accept_dns = true"))
        profile.prefixLength = 33
        XCTAssertThrowsError(try profile.validate())
    }

    func testCLIRequestsOnlyTheSelectedNetwork() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cli = directory.appendingPathComponent("easytier-cli")
        let script = "#!/bin/sh\n[ \"$5\" = '--instance-name' ] && [ \"$6\" = 'work network' ] || exit 2\nprintf '%s' '\(fixture)'\n"
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        var profile = NetworkProfile()
        profile.binaryDirectory = directory.path; profile.name = "work network"
        let peers = try await CLIClient.peers(profile: profile)
        XCTAssertEqual(peers.first?.name, "test-mac")
    }
}
