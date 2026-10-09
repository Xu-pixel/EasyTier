import XCTest
@testable import EasyTierKit

final class ConfigFileStoreTests: XCTestCase {
    private func withStore(_ body: (ConfigFileStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(ConfigFileStore(directory: directory))
    }

    func testPrivateFilesPersistIndependentSecretsAndReplaceAtomically() throws {
        try withStore { store in
            var profile = NetworkProfile()
            profile.name = "file-backed-network"
            let first = UUID(), second = UUID()
            let secret = "密钥\"\\\n\u{0}\t😀"
            try store.save(profile, secret: secret, networkID: first)
            try store.save(profile, secret: "other-secret", networkID: second)
            XCTAssertEqual(try store.readSecret(networkID: first, profile: profile), secret)
            XCTAssertEqual(try store.readSecret(networkID: second, profile: profile), "other-secret")
            for (url, expected) in [(store.directory, 0o700),
                                    (store.configURL(for: first).deletingLastPathComponent(), 0o700),
                                    (store.configURL(for: first), 0o600)] {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, expected)
            }
            try store.save(profile, secret: "replacement", networkID: first)
            let reopened = ConfigFileStore(directory: store.directory)
            XCTAssertEqual(try reopened.readSecret(networkID: first, profile: profile), "replacement")
            XCTAssertEqual(try reopened.readSecret(networkID: second, profile: profile), "other-secret")
            let contents = try FileManager.default.contentsOfDirectory(atPath: store.configURL(for: first).deletingLastPathComponent().path)
            XCTAssertEqual(contents.count, 2)
        }
    }

    func testRecoversExistingRuntimeConfigWithoutChangingOriginal() throws {
        try withStore { store in
            let id = UUID(), profile = NetworkProfile()
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            let legacy = store.directory.appendingPathComponent("\(id.uuidString)-network.toml")
            let original = Data(profile.toml(secret: "saved\"密钥", noTun: false).utf8)
            try original.write(to: legacy)
            XCTAssertEqual(try store.readSecret(networkID: id, profile: profile), "saved\"密钥")
            XCTAssertTrue(FileManager.default.fileExists(atPath: store.configURL(for: id).path))
            XCTAssertEqual(try Data(contentsOf: legacy), original)
        }
    }

    func testCorruptConfigIsPreservedAndDoesNotFallBackToAnEmptySecret() throws {
        try withStore { store in
            let id = UUID(), profile = NetworkProfile()
            XCTAssertEqual(try store.readSecret(networkID: id, profile: profile), "")
            try store.save(profile, secret: "valid", networkID: id)
            let file = store.configURL(for: id)
            for invalid in ["[network_identity]\nnetwork_secret = broken",
                            "[network_identity]\nnetwork_name = \"missing\"",
                            "[network_identity]\nnetwork_secret = \"a\"\nnetwork_secret = \"b\""] {
                let data = Data(invalid.utf8)
                try data.write(to: file)
                XCTAssertThrowsError(try store.readSecret(networkID: id, profile: profile))
                XCTAssertEqual(try Data(contentsOf: file), data)
            }
        }
    }
}
