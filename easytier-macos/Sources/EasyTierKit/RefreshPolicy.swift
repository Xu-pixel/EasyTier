import Foundation

/// GUI observation only; this never changes the lifetime of a network instance.
public struct RefreshPolicy: Equatable, Sendable {
    public let interval: Int
    public let fetchPeers: Bool

    public init(deviceListVisible: Bool, appActive: Bool, networkEnabled: Bool,
                lowPower: Bool, refreshSeconds: Int) {
        fetchPeers = deviceListVisible && appActive
        if !networkEnabled {
            interval = 60
        } else if fetchPeers {
            interval = max(refreshSeconds, lowPower ? 15 : 3)
        } else {
            interval = lowPower ? 60 : 30
        }
    }
}
