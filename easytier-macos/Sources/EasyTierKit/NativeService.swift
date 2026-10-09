import Foundation
import Darwin

public struct ServiceInstance: Decodable, Sendable {
    public let id: UUID
    public let dev: String
    public let running: Bool
}
public struct ServiceState: Decodable, Sendable {
    public let ok: Bool
    public let error: String?
    public let `protocol`: Int
    public let rpc_port: Int
    public let instances: [ServiceInstance]
}

public struct NativeService: Sendable {
    public let executable: URL
    public let socket: String
    public init(executable: URL, socket: String = "/var/run/easytier-native-\(getuid()).sock") {
        self.executable = executable; self.socket = socket
    }
    public func request(_ action: String, id: UUID? = nil, config: String? = nil) async throws -> ServiceState {
        struct Request: Encodable { let action: String; let id: UUID?; let config: String? }
        let input = try JSONEncoder().encode(Request(action: action, id: id, config: config))
        let data = try await CLIClient.run(executable, arguments: ["request", socket], timeout: 30, input: input)
        let response = try JSONDecoder().decode(ServiceState.self, from: data)
        guard response.protocol == 2 else { throw ClientError.message("后台服务需要更新。") }
        guard response.ok else { throw ClientError.message(response.error ?? "后台服务操作失败。") }
        return response
    }

    /// Query the backend even before the GUI's first refresh has adopted an instance.
    public func stopNetworks(_ ids: Set<UUID>) async throws {
        let state = try await request("status")
        for instance in state.instances where ids.contains(instance.id) {
            let stopped = try await request("stop", id: instance.id)
            guard !stopped.instances.contains(where: { $0.id == instance.id }) else {
                throw ClientError.message("后台仍存在网络实例，尚未断开。")
            }
        }
        let final = try await request("status")
        guard !final.instances.contains(where: { ids.contains($0.id) }) else {
            throw ClientError.message("后台仍存在网络实例，尚未断开。")
        }
    }
}
