import Foundation
import Darwin

public enum CLIClient {
    public static func binary(_ name: String, directory: String) throws -> URL {
        let paths = directory.isEmpty
            ? [
                Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers").path,
                "/Applications/EasyTier.app/Contents/Helpers",
                "/Library/Application Support/EasyTierNative/\(getuid())",
                "/opt/homebrew/bin",
                "/usr/local/bin"
            ] + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
            : [NSString(string: directory).expandingTildeInPath]
        for path in paths where !path.isEmpty {
            let url = URL(fileURLWithPath: path).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        throw ClientError.message("找不到 \(name)。请在设置中选择 EasyTier 可执行文件所在文件夹。")
    }

    public static func peers(profile: NetworkProfile) async throws -> [Peer] {
        let executable = try binary("easytier-cli", directory: profile.binaryDirectory)
        var arguments = ["-p", "127.0.0.1:\(profile.rpcPort)", "-o", "json"]
        arguments += ["--instance-name", profile.instanceName.isEmpty ? profile.name : profile.instanceName]
        arguments += ["peer"]
        return try Peer.decodeCLI(await run(executable, arguments: arguments))
    }

    public static func run(_ executable: URL, arguments: [String], timeout: Double = 8, input: Data? = nil) async throws -> Data {
        try await Task.detached(priority: .utility) {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: directory) }
            let output = directory.appendingPathComponent("stdout")
            let errors = directory.appendingPathComponent("stderr")
            FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600])
            FileManager.default.createFile(atPath: errors.path, contents: nil, attributes: [.posixPermissions: 0o600])
            let stdout = try FileHandle(forWritingTo: output)
            let stderr = try FileHandle(forWritingTo: errors)
            defer { try? stdout.close(); try? stderr.close() }
            var stdin: FileHandle?
            if let input {
                let file = directory.appendingPathComponent("stdin")
                FileManager.default.createFile(atPath: file.path, contents: input, attributes: [.posixPermissions: 0o600])
                stdin = try FileHandle(forReadingFrom: file)
            }
            defer { try? stdin?.close() }
            let process = Process()
            process.standardInput = stdin ?? FileHandle.nullDevice
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = stdout
            process.standardError = stderr
            try process.run()
            let deadline = DispatchWorkItem {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
            process.waitUntilExit()
            deadline.cancel()
            if process.terminationReason == .uncaughtSignal {
                throw ClientError.message("EasyTier CLI 请求超时或异常退出，请检查本地服务和 RPC 端口。")
            }
            guard process.terminationStatus == 0 else {
                // Avoid exposing daemon configuration or secrets in error output.
                throw ClientError.message("无法读取 EasyTier 服务（CLI 退出码 \(process.terminationStatus)）。请检查服务、端口及实例名称。")
            }
            return try Data(contentsOf: output)
        }.value
    }
}
