import Foundation
import Darwin

/// Identifies one authorized process, including its birth time to reject reused PIDs.
public struct CoreSession: Codable, Equatable, Sendable {
    public let pid: Int32
    public let signature: String
    public let config: URL

    public var isRunning: Bool {
        // macOS denies proc_pidinfo across user IDs. The system ps utility can
        // inspect root-owned cores without another authorization prompt.
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-ww", "-p", String(pid), "-o", "lstart=,uid=,comm="]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 &&
                String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines) == signature
        } catch { return false }
    }
}

public enum ManagedCore {
    public static func launchCommand(executable: URL, config: URL, rpcPort: Int) -> String {
        let q = NetworkProfile.shellQuote
        return """
        set -eu
        umask 077
        ulimit -S -n 65536 || ulimit -S -n "$(ulimit -H -n)"
        exec \(q(executable.path)) --config-file \(q(config.path)) --rpc-portal \(q("127.0.0.1:\(rpcPort)")) --disable-env-parsing
        """
    }

    public static func start(executable: URL, config: URL, rpcPort: Int, log: URL,
                             administrator: Bool = true) async throws -> CoreSession {
        let q = NetworkProfile.shellQuote
        let command = """
        set -eu
        umask 077
        cd /private/tmp
        (
            trap '' HUP
            \(launchCommand(executable: executable, config: config, rpcPort: rpcPort))
        ) >> \(q(log.path)) 2>&1 < /dev/null &
        core_pid=$!
        /bin/sleep 0.3
        /bin/kill -0 "$core_pid" 2>/dev/null || exit 70
        /usr/bin/printf '%s\\n' "$core_pid"
        /bin/ps -ww -p "$core_pid" -o lstart=,uid=,comm=
        """
        let output = try await shell(command, administrator: administrator)
        let lines = output.split(whereSeparator: \.isNewline)
        guard lines.count == 2, let pid = Int32(lines[0]), pid > 1 else {
            throw ClientError.message("核心启动失败，请查看核心日志。")
        }
        return CoreSession(pid: pid, signature: String(lines[1]), config: config)
    }

    public static func stop(_ session: CoreSession, administrator: Bool = true) async throws {
        guard session.isRunning else { return }
        // Recheck identity inside the authorized shell before sending any signal.
        let command = """
        set -eu
        expected=\(NetworkProfile.shellQuote(session.signature))
        is_same_process() {
            current=$(/bin/ps -ww -p \(session.pid) -o lstart=,uid=,comm=) || return 1
            [ "$current" = "$expected" ] || return 1
            state=$(/bin/ps -p \(session.pid) -o stat=) || return 1
            case "$state" in *Z*) return 1 ;; esac
        }
        is_same_process || exit 0
        /bin/kill -TERM \(session.pid) || { is_same_process && exit 72; exit 0; }
        for attempt in 1 2 3 4 5 6 7 8 9 10; do
            /bin/sleep 0.5
            is_same_process || exit 0
        done
        # A stuck core must not leave the network connected after a stop request.
        # Recheck the saved identity immediately before escalation.
        is_same_process || exit 0
        /bin/kill -KILL \(session.pid) || { is_same_process && exit 72; exit 0; }
        for attempt in 1 2 3 4; do
            /bin/sleep 0.25
            is_same_process || exit 0
        done
        exit 72
        """
        _ = try await shell(command, administrator: administrator)
    }

    public static func authorize(_ command: String) async throws {
        _ = try await shell(command, administrator: true)
    }

    private static func shell(_ command: String, administrator: Bool) async throws -> String {
        let data: Data
        if administrator {
            // Pass shell text as an argument rather than interpolating it into AppleScript.
            let script = """
            on run argv
                try
                    return do shell script (item 1 of argv) with administrator privileges without altering line endings
                on error messageText number errorNumber
                    return "EASYTIER_AUTH_ERROR:" & errorNumber
                end try
            end run
            """
            data = try await CLIClient.run(URL(fileURLWithPath: "/usr/bin/osascript"),
                                           arguments: ["-e", script, command], timeout: 180)
        } else {
            data = try await CLIClient.run(URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", command], timeout: 15)
        }
        let result = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        if result.hasPrefix("EASYTIER_AUTH_ERROR:") {
            let code = result.dropFirst("EASYTIER_AUTH_ERROR:".count)
            if code == "-128" { throw ClientError.message("已取消管理员授权。") }
            if code == "72" { throw ClientError.message("核心未能退出，控制信息已保留，请重试停止。") }
            throw ClientError.message("无法完成核心操作（\(code)）。请查看核心日志。")
        }
        return result
    }

    public static func checkRPCPort(_ port: Int) throws {
        guard (1024...65535).contains(port) else { throw ClientError.message("RPC 端口无效。") }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ClientError.message("无法检查 RPC 端口。") }
        defer { close(descriptor) }
        var reuse: Int32 = 1
        _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else { throw ClientError.message("RPC 端口 \(port) 已被占用，请在高级设置中更换。") }
    }
}
