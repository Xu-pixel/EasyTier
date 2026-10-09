import Foundation
import EasyTierKit
import Darwin
import CryptoKit

/// Installs one privileged backend. Network switches thereafter use its private socket.
enum ServiceInstaller {
    static func client() throws -> NativeService {
        NativeService(executable: try CLIClient.binary("easytier-native-service", directory: ""))
    }

    static func ensure(rpcPort: Int, legacySession: CoreSession?) async throws -> NativeService {
        let service = try client()
        let owner = getuid()
        let label = "com.easytier.native.service.\(owner)"
        let directory = "/Library/Application Support/EasyTierNative/\(owner)"
        let executable = directory + "/easytier-native-service"
        if let state = try? await service.request("status") {
            guard state.rpc_port == rpcPort else { throw ClientError.message("后台服务使用 RPC 端口 \(state.rpc_port)，请将设置中的端口改回此值。") }
            let bundled = try Data(contentsOf: service.executable)
            if let installed = try? Data(contentsOf: URL(fileURLWithPath: executable)),
               SHA256.hash(data: bundled) == SHA256.hash(data: installed) {
                return service
            }
            guard state.instances.isEmpty else {
                throw ClientError.message("后台服务需要更新，请先停止当前网络，再重新开启以完成升级。")
            }
        }
        let plist = "/Library/LaunchDaemons/\(label).plist"
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "Label": label,
            "ProgramArguments": [executable, "serve", service.socket, String(owner), String(rpcPort)],
            "RunAtLoad": true, "KeepAlive": true,
            "SoftResourceLimits": ["NumberOfFiles": 65536],
            "StandardOutPath": directory + "/service.log",
            "StandardErrorPath": directory + "/service.log"
        ], format: .xml, options: 0)
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".plist")
        FileManager.default.createFile(atPath: staging.path, contents: data, attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: staging) }
        let q = NetworkProfile.shellQuote
        let retirement = legacySession.flatMap { $0.isRunning ? retire($0.pid, signature: $0.signature) : nil } ?? ""
        let command = """
        set -eu
        umask 077
        \(retirement)
        /bin/launchctl bootout system/\(label) 2>/dev/null || true
        /bin/mkdir -p \(q(directory))
        /usr/sbin/chown root:wheel '/Library/Application Support/EasyTierNative'
        /bin/chmod 755 '/Library/Application Support/EasyTierNative'
        /usr/sbin/chown root:wheel \(q(directory))
        /bin/chmod 755 \(q(directory))
        /bin/cp \(q(service.executable.path)) \(q(executable))
        /usr/sbin/chown root:wheel \(q(executable))
        /bin/chmod 755 \(q(executable))
        /usr/bin/touch \(q(directory + "/service.log"))
        /usr/sbin/chown \(owner) \(q(directory + "/service.log"))
        /bin/chmod 600 \(q(directory + "/service.log"))
        /bin/cp \(q(staging.path)) \(q(plist))
        /usr/sbin/chown root:wheel \(q(plist))
        /bin/chmod 644 \(q(plist))
        /bin/launchctl bootstrap system \(q(plist))
        """
        try await ManagedCore.authorize(command)
        for _ in 0..<30 {
            if (try? await service.request("status")) != nil { return service }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw ClientError.message("后台服务未就绪，请查看 /Library/Application Support/EasyTierNative/\(owner)/service.log。")
    }

    private static func retire(_ pid: Int32, signature: String) -> String {
        """
        expected=\(NetworkProfile.shellQuote(signature))
        current=$(/bin/ps -ww -p \(pid) -o lstart=,uid=,comm=) || current=''
        if [ "$current" = "$expected" ]; then
            /bin/kill -TERM \(pid) || true
            for attempt in 1 2 3 4 5 6 7 8 9 10; do
                /bin/sleep 0.5
                current=$(/bin/ps -ww -p \(pid) -o lstart=,uid=,comm=) || current=''
                [ "$current" = "$expected" ] || break
            done
            if [ "$current" = "$expected" ]; then /bin/kill -KILL \(pid); fi
        fi

        """
    }
}
