import SwiftUI
import AppKit
import EasyTierKit

@MainActor
final class AppStore: ObservableObject {
    @Published var library: NetworkLibrary
    @Published var page: AppPage = .connection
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
    @Published var lastRefresh: Date?
    @Published var selectedPeer: Peer.ID?
    @Published var ownedCore = false
    @Published var working = false
    @Published var stopping = false
    @Published private(set) var quitting = false
    private var privilegedSession: CoreSession?
    private struct SavedSession: Codable { var networkID: UUID; var session: CoreSession }
    private var generation = 0
    private var pollingTask: Task<Void, Never>?
    private var networkTask: Task<Void, Never>?

    var localPeer: Peer? { peers.first(where: \.isLocal) }
    var activePeer: Peer? { peers.first { $0.id == selectedPeer } }
    var connectionLabel: String {
        if demo { return demoConnected ? "已连接 · 演示" : "未连接 · 演示" }
        if stopping { return "正在断开" }
        if working { return "正在连接" }
        if connected { return "已连接" }
        return ownedCore ? "正在连接" : "未连接"
    }
    var status: String { demo ? "演示模式" : working ? "正在处理" : connected ? "服务已连接" : "服务未连接" }
    var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("EasyTierMac")
    }

    init() {
        demo = ProcessInfo.processInfo.arguments.contains("--demo")
        let defaults = UserDefaults.standard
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
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let interval = self?.profile.refreshSeconds ?? 5
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func loadDemo() {
        peers = demoConnected ? Peer.samples : []
        lastRefresh = Date()
    }

    func refresh() async {
        guard !demo, !refreshing, !working, !quitting else { return }
        refreshing = true
        let requestGeneration = generation
        defer { refreshing = false }
        do {
            let service = try ServiceInstaller.client()
            let state = try await service.request("status")
            guard requestGeneration == generation else { return }
            if let active = state.instances.first(where: { instance in library.networks.contains { $0.id == instance.id } }),
               active.id != selectedNetworkID {
                try library.select(active.id)
            }
            ownedCore = state.instances.contains { $0.id == selectedNetworkID }
            guard ownedCore else {
                connected = false; peers = []; selectedPeer = nil
                return
            }
            let requestProfile = profile
            let result = try await CLIClient.peers(profile: requestProfile)
            guard requestGeneration == generation, !working else { return }
            peers = result; connected = true; lastRefresh = Date()
            if !stopping { error = nil }
            if !peers.contains(where: { $0.id == selectedPeer }) { selectedPeer = nil }
        } catch {
            guard requestGeneration == generation else { return }
            connected = false; peers = []; selectedPeer = nil
            // A failed status request is not proof that an owned instance stopped.
            if ownedCore { self.error = "后台控制暂不可用，连接状态尚未确认。" }
        }
    }

    func save(_ profile: NetworkProfile, secret: String) throws {
        guard !ownedCore && !working && !connected && !quitting else { throw ClientError.message("请先停止当前网络再修改配置。") }
        var updated = library
        try updated.update(profile)
        let data = try JSONEncoder().encode(updated)
        try ConfigFileStore(directory: supportDirectory).save(profile, secret: secret, networkID: selectedNetworkID)
        UserDefaults.standard.set(data, forKey: "networkLibrary")
        generation += 1
        library = updated
        editingDirty = false
        resetConnectionView()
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
        UserDefaults.standard.set(try JSONEncoder().encode(library), forKey: "networkLibrary")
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
        defer { working = false; Task { await refresh() } }
        do {
            let config = try prepareConfig(noTun: profile.noTun)
            let service = try await ServiceInstaller.ensure(rpcPort: profile.rpcPort, legacySession: privilegedSession)
            privilegedSession = nil
            UserDefaults.standard.removeObject(forKey: "managedCore")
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
            defer { working = false; stopping = false }
            do {
                if let session = privilegedSession {
                    // One-time cleanup for versions which launched an external core.
                    try await ManagedCore.stop(session)
                    privilegedSession = nil
                    UserDefaults.standard.removeObject(forKey: "managedCore")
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
                    UserDefaults.standard.removeObject(forKey: "managedCore")
                }
                let service = try ServiceInstaller.client()
                if ownedCore || FileManager.default.fileExists(atPath: service.socket) {
                    try await service.stopNetworks(Set(library.networks.map(\.id)))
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
