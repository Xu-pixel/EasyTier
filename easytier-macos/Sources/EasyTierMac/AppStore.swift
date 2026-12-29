import SwiftUI
import AppKit
import EasyTierKit

enum AppPage: String, CaseIterable, Identifiable {
    case connection = "连接", settings = "设置"
    var id: Self { self }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var library: NetworkLibrary
    @Published var page: AppPage = .connection { didSet { updatePolling() } }
    @Published var editingDirty = false
    @Published var demoConnected = true
    var profile: NetworkProfile { library.selected.profile }
    var selectedNetworkID: UUID { library.selectedID }
    var networkEnabled: Bool { demo ? demoConnected : ownedCore || connected || working }
    @Published var peers: [Peer] = []
    @Published var demo: Bool
    @Published var connected = false
    @Published var refreshing = false
    @Published var error: String?
    private(set) var lastRefresh: Date?
    @Published var selectedPeer: Peer.ID?
    @Published var ownedCore = false
    @Published var working = false
    @Published var stopping = false
    @Published private(set) var quitting = false
    private let defaults: UserDefaults
    private let requestStatus: () async throws -> ServiceState
    private let requestPeers: (NetworkProfile) async throws -> [Peer]
    private var privilegedSession: CoreSession?
    private struct SavedSession: Codable { var networkID: UUID; var session: CoreSession }
    private var generation = 0
    private var pollingTask: Task<Void, Never>?
    private var networkTask: Task<Void, Never>?
    private var refreshInFlight = false
    private var pendingRefresh: Bool?
    private var deviceWindowVisible = false
    private var appActive = false
    private var systemSleeping = false
    private var pollingStarted = false
    private var scheduledPolicy: RefreshPolicy?

    private var refreshPolicy: RefreshPolicy {
        RefreshPolicy(deviceListVisible: deviceWindowVisible && page == .connection,
                      appActive: appActive, networkEnabled: ownedCore || connected,
                      lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                      refreshSeconds: profile.refreshSeconds)
    }

    func setDeviceWindowVisible(_ visible: Bool) {
        guard deviceWindowVisible != visible else { return }
        deviceWindowVisible = visible
        updatePolling()
    }

    func updateActivity(_ active: Bool) {
        appActive = active
        updatePolling()
    }

    func setSystemSleeping(_ sleeping: Bool) {
        systemSleeping = sleeping
        updatePolling(force: true)
    }

    func updatePolling(force: Bool = false) {
        guard pollingStarted else { return }
        let policy = refreshPolicy
        guard force || scheduledPolicy != policy else { return }
        pollingTask?.cancel()
        pollingTask = nil
        scheduledPolicy = policy
        guard !demo, !quitting, !systemSleeping else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh(automatic: true)
                guard !Task.isCancelled else { return }
                let policy = self.refreshPolicy
                self.scheduledPolicy = policy
                do {
                    try await Task.sleep(for: .seconds(policy.interval),
                                         tolerance: .seconds(policy.interval >= 30 ? 5 : 1))
                } catch { return }
            }
        }
    }

    var localPeer: Peer? { peers.first(where: \.isLocal) }
    var activePeer: Peer? { peers.first { $0.id == selectedPeer } }
    var connectionLabel: String {
        if demo { return demoConnected ? "已连接 · 演示" : "未连接 · 演示" }
        if stopping { return "正在断开" }
        if working { return "正在连接" }
        if connected {
            if !profile.noTun && profile.dhcp && (localPeer?.ipv4.isEmpty ?? true) {
                return "正在连接"
            }
            return "已连接"
        }
        return ownedCore ? "正在连接" : "未连接"
    }
    var status: String { demo ? "演示模式" : working ? "正在处理" : connected ? "服务已连接" : "服务未连接" }
    let supportDirectory: URL

    init(defaults: UserDefaults = .standard,
         supportDirectory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EasyTierMac"),
         requestStatus: @escaping () async throws -> ServiceState = { try await ServiceInstaller.client().request("status") },
         requestPeers: @escaping (NetworkProfile) async throws -> [Peer] = { try await CLIClient.peers(profile: $0) }) {
        self.supportDirectory = supportDirectory
        self.defaults = defaults
        self.requestStatus = requestStatus
        self.requestPeers = requestPeers
        demo = ProcessInfo.processInfo.arguments.contains("--demo")
        if let data = defaults.data(forKey: "networkLibrary"),
           let saved = try? JSONDecoder().decode(NetworkLibrary.self, from: data) {
            library = saved
        } else {
            let old = defaults.data(forKey: "networkProfile").flatMap { try? JSONDecoder().decode(NetworkProfile.self, from: $0) }
            library = NetworkLibrary(profile: old ?? NetworkProfile())
            if defaults.data(forKey: "networkLibrary") == nil {
                if let data = try? JSONEncoder().encode(library) { defaults.set(data, forKey: "networkLibrary") }
            } else {
                error = "网络配置读取失败，原始数据已保留。"
            }
        }
        // Retain legacy ownership until the one-time service migration has stopped it.
        if let data = defaults.data(forKey: "managedCore"),
           let saved = try? JSONDecoder().decode(SavedSession.self, from: data), saved.session.isRunning {
            privilegedSession = saved.session
            try? library.select(saved.networkID)
            ownedCore = true
        }
        if demo { loadDemo() }
    }

    func startPolling() {
        guard !pollingStarted || pollingTask == nil else { return }
        pollingStarted = true
        appActive = NSApp.isActive
        updatePolling(force: true)
    }

    func loadDemo() {
        peers = demoConnected ? Peer.samples : []
        lastRefresh = Date()
    }

    func refresh(automatic: Bool = false) async {
        guard !demo, !working, !quitting, !systemSleeping else { return }
        guard !refreshInFlight else {
            // Preserve an explicit refresh or a foreground transition while a status request finishes.
            if !automatic || refreshPolicy.fetchPeers {
                pendingRefresh = (pendingRefresh ?? true) && automatic
            }
            return
        }
        refreshInFlight = true
        if !automatic { refreshing = true }
        let requestGeneration = generation
        defer {
            refreshInFlight = false
            if refreshing { refreshing = false }
            if let pendingRefresh {
                self.pendingRefresh = nil
                Task { await refresh(automatic: pendingRefresh) }
            }
        }
        do {
            let state = try await requestStatus()
            guard requestGeneration == generation, !systemSleeping, !quitting else { return }
            if let active = state.instances.first(where: { instance in library.networks.contains { $0.id == instance.id } }),
               active.id != selectedNetworkID {
                try library.select(active.id)
            }
            let instance = state.instances.first { $0.id == selectedNetworkID }
            let ownsInstance = instance != nil
            if ownedCore != ownsInstance { ownedCore = ownsInstance }
            guard ownedCore else {
                clearPeerState()
                return
            }
            // Hidden/compact windows only need service state, not a CLI process and a full device list.
            if automatic && !refreshPolicy.fetchPeers {
                let running = instance?.running == true
                if connected != running { connected = running }
                return
            }
            let requestProfile = profile
            let result = try await requestPeers(requestProfile)
            guard requestGeneration == generation, !working, !systemSleeping, !quitting else { return }
            if peers != result { peers = result }
            if !connected { connected = true }
            lastRefresh = Date()
            if !stopping && error != nil { error = nil }
            if let selectedPeer, !peers.contains(where: { $0.id == selectedPeer }) { self.selectedPeer = nil }
        } catch {
            guard requestGeneration == generation, !systemSleeping, !quitting else { return }
            clearPeerState()
            // A failed status request is not proof that an owned instance stopped.
            if ownedCore && self.error != "后台控制暂不可用，连接状态尚未确认。" {
                self.error = "后台控制暂不可用，连接状态尚未确认。"
            }
        }
    }

    private func clearPeerState() {
        if connected { connected = false }
        if !peers.isEmpty { peers = [] }
        if selectedPeer != nil { selectedPeer = nil }
    }

    func save(_ profile: NetworkProfile, secret: String) throws {
        guard !working && !quitting else { throw ClientError.message("请等待网络操作完成。") }
        let running = ownedCore || connected
        if running {
            var allowed = self.profile
            allowed.peers = profile.peers
            guard profile == allowed, secret == (try readSecret()) else {
                throw ClientError.message("网络运行时只能修改引导节点。")
            }
        }
        var updated = library
        try updated.update(profile)
        let data = try JSONEncoder().encode(updated)
        try ConfigFileStore(directory: supportDirectory).save(profile, secret: secret, networkID: selectedNetworkID)
        defaults.set(data, forKey: "networkLibrary")
        generation += 1
        library = updated
        editingDirty = false
        if !running { resetConnectionView() }
    }

    func readSecret() throws -> String {
        try ConfigFileStore(directory: supportDirectory).readSecret(networkID: selectedNetworkID, profile: profile)
    }

    private func resetConnectionView() {
        peers = demo && demoConnected ? Peer.samples : []
        connected = false; error = nil; lastRefresh = nil; selectedPeer = nil
    }

    func navigate(to page: AppPage) {
        guard self.page != page else { return }
        guard !editingDirty else { error = "请先保存或还原设置。"; return }
        self.page = page
        error = nil
    }

    func selectNetwork(_ id: UUID) {
        do {
            guard id != selectedNetworkID else { return }
            try canChangeNetwork()
            var updated = library
            try updated.select(id)
            try commitLibrary(updated)
            page = .connection
        } catch { self.error = error.localizedDescription }
    }

    func addNetwork() {
        do {
            try canChangeNetwork()
            var updated = library
            updated.add()
            try commitLibrary(updated)
            page = .settings
        } catch { self.error = error.localizedDescription }
    }

    func removeNetwork() {
        do {
            try canChangeNetwork()
            var updated = library
            try updated.removeSelected()
            try commitLibrary(updated)
            // Keep the old configuration file available for recovery.
        } catch { self.error = error.localizedDescription }
    }

    private func canChangeNetwork() throws {
        guard !ownedCore && !working && !quitting else { throw ClientError.message("请先关闭当前网络。") }
        guard !editingDirty else { throw ClientError.message("请先保存或还原设置。") }
    }

    private func commitLibrary(_ library: NetworkLibrary) throws {
        defaults.set(try JSONEncoder().encode(library), forKey: "networkLibrary")
        generation += 1
        self.library = library
        resetConnectionView()
        Task { await refresh() }
    }

    func toggleNetwork(_ enabled: Bool) {
        guard !working, !quitting else { return }
        guard !editingDirty else { error = "请先保存或还原设置。"; return }
        if demo {
            demoConnected = enabled
            peers = enabled ? Peer.samples : []
            selectedPeer = nil
        } else if !enabled {
            if ownedCore { stopOwnedCore() }
        } else { networkTask = Task { await startSystemTunnel() } }
    }

    func prepareConfig(noTun: Bool) throws -> URL {
        try profile.validate()
        let fm = FileManager.default
        try fm.createDirectory(at: supportDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = supportDirectory.appendingPathComponent("\(selectedNetworkID.uuidString)-\(noTun ? "userspace" : "network").toml")
        let secret = try readSecret()
        try ConfigFileStore(directory: supportDirectory).save(profile, secret: secret, networkID: selectedNetworkID)
        try Data(profile.toml(secret: secret, noTun: noTun).utf8).write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return file
    }

    func startSystemTunnel() async {
        guard !working, !quitting else { return }
        working = true; error = nil; generation += 1
        defer {
            working = false
            Task {
                await refresh()
                updatePolling(force: true)
                for delay in [1, 2, 3, 5] {
                    try? await Task.sleep(for: .seconds(delay))
                    guard ownedCore, !working, !quitting, !systemSleeping else { break }
                    await refresh()
                }
            }
        }
        do {
            let config = try prepareConfig(noTun: profile.noTun)
            let service = try await ServiceInstaller.ensure(rpcPort: profile.rpcPort, legacySession: privilegedSession)
            privilegedSession = nil
            defaults.removeObject(forKey: "managedCore")
            let text = try String(contentsOf: config, encoding: .utf8)
            let state = try await service.request("start", id: selectedNetworkID, config: text)
            guard state.instances.contains(where: { $0.id == selectedNetworkID && $0.running }) else {
                throw ClientError.message("后台未确认网络实例启动。")
            }
            ownedCore = true; demo = false; connected = false; peers = []; error = nil
        } catch { self.error = error.localizedDescription }
    }

    func stopOwnedCore() {
        guard !working, !quitting else { return }
        generation += 1
        working = true; stopping = true; error = nil
        networkTask = Task {
            defer { working = false; stopping = false; updatePolling(force: true) }
            do {
                if let session = privilegedSession {
                    // One-time cleanup for versions which launched an external core.
                    try await ManagedCore.stop(session)
                    privilegedSession = nil
                    defaults.removeObject(forKey: "managedCore")
                } else {
                    let service = try ServiceInstaller.client()
                    let state = try await service.request("stop", id: selectedNetworkID)
                    guard !state.instances.contains(where: { $0.id == selectedNetworkID }) else {
                        throw ClientError.message("后台仍存在网络实例，尚未断开。")
                    }
                }
                ownedCore = false; connected = false; peers = []; selectedPeer = nil; error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    func disconnectForQuit() async throws {
        quitting = true
        generation += 1
        pollingTask?.cancel()
        pollingTask = nil
        // A start/stop already in flight must finish before shutdown queries the backend.
        await networkTask?.value
        working = true; stopping = true
        defer { working = false; stopping = false }
        do {
            if !demo {
                if let session = privilegedSession {
                    try await ManagedCore.stop(session)
                    privilegedSession = nil
                    defaults.removeObject(forKey: "managedCore")
                }
                if let service = try? ServiceInstaller.client() {
                    if ownedCore || FileManager.default.fileExists(atPath: service.socket) {
                        try await service.stopNetworks(Set(library.networks.map(\.id)))
                    }
                } else if ownedCore {
                    _ = try ServiceInstaller.client()
                }
            }
            ownedCore = false; connected = false; peers = []; selectedPeer = nil; error = nil
        } catch {
            quitting = false
            self.error = "断开失败，应用尚未退出：\(error.localizedDescription)"
            startPolling()
            throw error
        }
    }

    func openCoreLog() {
        let log = URL(fileURLWithPath: "/Library/Application Support/EasyTierNative/\(getuid())/service.log")
        if FileManager.default.fileExists(atPath: log.path) { NSWorkspace.shared.open(log) }
        else { error = "暂无核心日志。" }
    }

    func exportConfig() {
        do {
            try profile.validate()
            let secret = try readSecret()
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "easytier.toml"
            panel.message = "配置文件包含网络密钥，请妥善保管。"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try Data(profile.toml(secret: secret, noTun: profile.noTun).utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { self.error = error.localizedDescription }
    }

    func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}
