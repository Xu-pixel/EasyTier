import Foundation
import Darwin

/// Each network's core configuration, including its secret, lives in a private TOML file.
public struct ConfigFileStore {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func configURL(for networkID: UUID) -> URL {
        directory.appendingPathComponent("networks", isDirectory: true)
            .appendingPathComponent("\(networkID.uuidString).toml")
    }

    public func save(_ profile: NetworkProfile, secret: String, networkID: UUID) throws {
        try profile.validate()
        let file = configURL(for: networkID)
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.deletingLastPathComponent().path)
        // Create the replacement with restrictive permissions before writing any secret.
        let temporary = file.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw ClientError.message("无法创建网络配置文件。")
        }
        defer { try? fm.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            try handle.write(contentsOf: Data(profile.toml(secret: secret, noTun: profile.noTun).utf8))
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        guard rename(temporary.path, file.path) == 0 else {
            throw ClientError.message("无法保存网络配置文件（\(errno)）。")
        }
    }

    public func readSecret(networkID: UUID, profile: NetworkProfile) throws -> String {
        let fm = FileManager.default
        let file = configURL(for: networkID)
        if fm.fileExists(atPath: file.path) { return try Self.secret(from: file) }

        // Earlier builds already wrote the user's complete configuration before launching.
        // Recover it locally without opening or changing any Keychain item.
        let candidates = ["network", "userspace"].map {
            directory.appendingPathComponent("\(networkID.uuidString)-\($0).toml")
        }.filter { fm.fileExists(atPath: $0.path) }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        guard let old = candidates.first else { return "" }
        let secret = try Self.secret(from: old)
        try save(profile, secret: secret, networkID: networkID)
        return secret
    }

    private static func secret(from file: URL) throws -> String {
        let text = try String(contentsOf: file, encoding: .utf8)
        var inIdentity = false
        var secret: String?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inIdentity = line == "[network_identity]"; continue }
            guard inIdentity, let equals = line.firstIndex(of: "="),
                  line[..<equals].trimmingCharacters(in: .whitespaces) == "network_secret" else { continue }
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            // Strings emitted by NetworkProfile.quote are also valid JSON strings.
            guard secret == nil, let decoded = try? JSONDecoder().decode(String.self, from: Data(value.utf8)) else {
                throw ClientError.message("网络配置中的密钥格式无效，原文件已保留。")
            }
            secret = decoded
        }
        guard let secret else { throw ClientError.message("网络配置缺少密钥，原文件已保留。") }
        return secret
    }
}
