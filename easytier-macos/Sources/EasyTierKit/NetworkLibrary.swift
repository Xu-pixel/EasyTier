import Foundation

public struct SavedNetwork: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var profile: NetworkProfile
    public init(id: UUID = UUID(), profile: NetworkProfile) { self.id = id; self.profile = profile }
}

public struct NetworkLibrary: Codable, Equatable, Sendable {
    public private(set) var networks: [SavedNetwork]
    public private(set) var selectedID: UUID
    public var selected: SavedNetwork { networks.first { $0.id == selectedID }! }

    public init(profile: NetworkProfile = NetworkProfile()) {
        let network = SavedNetwork(profile: profile)
        networks = [network]; selectedID = network.id
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        networks = try values.decode([SavedNetwork].self, forKey: .networks)
        selectedID = try values.decode(UUID.self, forKey: .selectedID)
        guard !networks.isEmpty, Set(networks.map(\.id)).count == networks.count,
              networks.contains(where: { $0.id == selectedID }) else {
            throw DecodingError.dataCorruptedError(forKey: .networks, in: values, debugDescription: "Invalid network library")
        }
    }

    public mutating func select(_ id: UUID) throws {
        guard networks.contains(where: { $0.id == id }) else { throw ClientError.message("网络不存在。") }
        selectedID = id
    }

    public mutating func add() {
        var profile = NetworkProfile()
        profile.binaryDirectory = selected.profile.binaryDirectory
        profile.rpcPort = selected.profile.rpcPort
        profile.refreshSeconds = selected.profile.refreshSeconds
        var number = networks.count + 1
        while networks.contains(where: { $0.profile.name == "network-\(number)" }) { number += 1 }
        profile.name = "network-\(number)"
        let network = SavedNetwork(profile: profile)
        networks.append(network); selectedID = network.id
    }

    public mutating func update(_ profile: NetworkProfile) throws {
        try profile.validate()
        guard !networks.contains(where: { $0.id != selectedID && $0.profile.name == profile.name }) else {
            throw ClientError.message("已有同名网络，请换一个名称。")
        }
        let index = networks.firstIndex { $0.id == selectedID }!
        networks[index].profile = profile
    }

    public mutating func removeSelected() throws {
        guard networks.count > 1 else { throw ClientError.message("至少保留一个网络。") }
        networks.removeAll { $0.id == selectedID }
        selectedID = networks[0].id
    }
}
