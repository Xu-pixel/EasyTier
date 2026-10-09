import Foundation
import Darwin

public struct Peer: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var hostname: String
    public var ipv4: String
    public var cidr: String
    public var cost: String
    public var latMS: String
    public var lossRate: String
    public var rxBytes: String
    public var txBytes: String
    public var tunnelProto: String
    public var natType: String
    public var version: String
    public var isLocal: Bool { cost.lowercased() == "local" }
    public var isDirect: Bool { cost.lowercased() == "p2p" }
    public var name: String { hostname.isEmpty ? "设备 \(id)" : hostname }
    public var addressLabel: String { ipv4.isEmpty || ipv4 == "-" ? "—" : ipv4 }
    public var latencyLabel: String {
        guard !isLocal, let value = Double(latMS), value.isFinite, value >= 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + " ms"
    }

    enum CodingKeys: String, CodingKey {
        case id, hostname, ipv4, cidr, cost, version
        case latMS = "lat_ms", lossRate = "loss_rate", rxBytes = "rx_bytes"
        case txBytes = "tx_bytes", tunnelProto = "tunnel_proto", natType = "nat_type"
    }

    public static func decodeCLI(_ data: Data) throws -> [Peer] {
        let decoder = JSONDecoder()
        if let peers = try? decoder.decode([Peer].self, from: data) { return peers }
        struct Instance: Decodable { var instance_id: String; var result: [Peer] }
        return try decoder.decode([Instance].self, from: data).flatMap { instance in
            instance.result.map { peer in
                var peer = peer
                peer.id = instance.instance_id + ":" + peer.id
                return peer
            }
        }
    }

    // CLI table JSON intentionally carries no OS field. Do not infer an OS from a hostname.
    public static let samples: [Peer] = [
        Peer(id: "1", hostname: "MacBook Pro", ipv4: "10.144.0.1", cidr: "10.144.0.1/24", cost: "Local", latMS: "-", lossRate: "-", rxBytes: "-", txBytes: "-", tunnelProto: "-", natType: "FullCone", version: "2.7.0"),
        Peer(id: "2", hostname: "studio-mac-mini", ipv4: "10.144.0.2", cidr: "10.144.0.2/24", cost: "p2p", latMS: "4.28", lossRate: "0.0%", rxBytes: "128.4 MB", txBytes: "42.8 MB", tunnelProto: "udp", natType: "FullCone", version: "2.7.0"),
        Peer(id: "3", hostname: "home-server", ipv4: "10.144.0.3", cidr: "10.144.0.3/24", cost: "p2p", latMS: "12.56", lossRate: "0.0%", rxBytes: "856.2 MB", txBytes: "216.5 MB", tunnelProto: "tcp", natType: "Restricted", version: "2.7.0"),
        Peer(id: "4", hostname: "office-workstation", ipv4: "10.144.0.4", cidr: "10.144.0.4/24", cost: "p2p", latMS: "23.14", lossRate: "0.1%", rxBytes: "64.7 MB", txBytes: "18.2 MB", tunnelProto: "udp", natType: "PortRestricted", version: "2.7.0"),
        Peer(id: "5", hostname: "cloud-relay", ipv4: "", cidr: "", cost: "relay(2)", latMS: "48.62", lossRate: "0.0%", rxBytes: "12.6 MB", txBytes: "8.1 MB", tunnelProto: "tcp", natType: "NoPAT", version: "2.7.0")
    ]
}

public struct NetworkProfile: Codable, Equatable, Sendable {
    public var name = "my-network"
    public var hostname = Host.current().localizedName ?? "My Mac"
    public var ipv4 = ""
    public var dhcp = true
    public var peers = ""
    public var rpcPort = 15888
    public var instanceName = ""
    public var binaryDirectory = ""
    public var refreshSeconds = 5
    public var advanced: AdvancedOptions?
    public var prefix: Int?
    public var userspace: Bool?
    public init() {}

    public var options: AdvancedOptions {
        get { advanced ?? AdvancedOptions() }
        set { advanced = newValue }
    }
    public var prefixLength: Int {
        get { prefix ?? 24 }
        set { prefix = newValue }
    }
    public var noTun: Bool {
        get { userspace ?? false }
        set { userspace = newValue }
    }

    public func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ClientError.message("请填写网络名称。")
        }
        guard (1024...65535).contains(rpcPort) else { throw ClientError.message("RPC 端口应在 1024–65535 之间。") }
        guard (1...32).contains(prefixLength) else { throw ClientError.message("IPv4 前缀应在 1–32 之间。") }
        guard (576...9000).contains(options.mtu) else { throw ClientError.message("MTU 应在 576–9000 之间。") }
        guard [3, 5, 10, 30].contains(refreshSeconds) else { throw ClientError.message("刷新间隔无效。") }
        if !dhcp {
            var address = in_addr()
            guard ipv4.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else {
                throw ClientError.message("请填写有效的 IPv4 地址，例如 10.144.0.1。")
            }
        }
        for peer in peerURLs {
            guard let url = URLComponents(string: peer),
                  ["tcp", "udp", "ws", "wss", "quic", "wg"].contains(url.scheme ?? ""),
                  let host = url.host, !host.isEmpty,
                  url.port.map({ (1...65535).contains($0) }) ?? ["ws", "wss"].contains(url.scheme ?? "") else {
                throw ClientError.message("节点地址无效：\(peer)。请使用 tcp://host:11010 等格式。")
            }
        }
    }

    public var peerURLs: [String] {
        peers.split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public func toml(secret: String, noTun: Bool) -> String {
        var text = "instance_name = \(Self.quote(instanceName.isEmpty ? name : instanceName))\nhostname = \(Self.quote(hostname))\ndhcp = \(dhcp)\nlisteners = []\nroutes = []\nexit_nodes = []\n"
        if !dhcp { text += "ipv4 = \(Self.quote("\(ipv4)/\(prefixLength)"))\n" }
        text += "\n[network_identity]\nnetwork_name = \(Self.quote(name))\nnetwork_secret = \(Self.quote(secret))\n"
        for peer in peerURLs { text += "\n[[peer]]\nuri = \(Self.quote(peer))\n" }
        text += "\n[flags]\nmtu = \(options.mtu)\nlatency_first = \(options.latencyFirst)\nbind_device = \(options.bindDevice)\naccept_dns = \(options.acceptDNS)\nenable_exit_node = false\ndisable_relay_data = true\nrelay_network_whitelist = \"\"\nenable_ipv6 = \(options.ipv6)\nno_tun = \(noTun)\n"
        return text
    }

    public static func quote(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 34: result += "\\\""
            case 92: result += "\\\\"
            case 0...31, 127: result += String(format: "\\u%04X", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

public struct AdvancedOptions: Codable, Equatable, Sendable {
    public var mtu = 1380
    public var latencyFirst = false
    public var bindDevice = true
    public var acceptDNS = false
    public var ipv6 = true
    public init() {}
}

public enum ClientError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}
