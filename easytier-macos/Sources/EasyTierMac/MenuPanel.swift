import SwiftUI
import EasyTierKit

struct MenuPanel: View {
    @EnvironmentObject private var store: AppStore
    @State private var copiedIP: String?
    private let listHeaderHeight: CGFloat = 36
    private let footerHeight: CGFloat = 48

    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 4) { content }
            } else {
                content
            }
        }
        .disabled(store.quitting)
        .buttonStyle(.plain)
        .frame(width: 320, height: 420)
        .onAppear {
            store.updateActivity(true)
            store.setDeviceWindowVisible(true)
        }
        .onDisappear {
            store.setDeviceWindowVisible(false)
            copiedIP = nil
        }
        .task(id: copiedIP) {
            guard copiedIP != nil else { return }
            do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
            copiedIP = nil
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack {
                Text("EasyTier").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("网络配置", systemImage: "gearshape") {
                    ConfigWindowController.shared.show(store: store)
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 15))
                .buttonBorderShape(.circle)
                .panelButtonStyle()
                .help("网络配置")
            }
            .frame(height: 48)
            .padding(.horizontal, 18)

            network
                .padding(.horizontal, 12)

            devices(store.remotePeers)
        }
    }

    private var footer: some View {
        HStack {
            Button("日志", systemImage: "doc.text") { store.openCoreLog() }
                .help("查看核心日志")
            Spacer()
            Button("退出", systemImage: "power") { NSApp.terminate(nil) }
                .help("断开并退出 EasyTier")
        }
        .buttonBorderShape(.capsule)
        .panelButtonStyle()
        .frame(height: footerHeight)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
    }

    private var network: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if store.library.networks.count > 1 && !store.networkEnabled {
                    Menu {
                        Picker("当前网络", selection: Binding(
                            get: { store.selectedNetworkID }, set: { store.selectNetwork($0) }
                        )) {
                            ForEach(store.library.networks) { network in
                                Text(network.profile.name).tag(network.id)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        HStack(spacing: 4) {
                            Text(store.profile.name)
                            Image(systemName: "chevron.down").font(.caption)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize(horizontal: false, vertical: true)
                    .disabled(store.editingDirty)
                } else {
                    Text(store.profile.name).help(store.profile.name)
                }
                networkDetail
                    .font(.callout)
                    .frame(height: 17)
            }
            .lineLimit(1)
            .font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 0)
            Toggle("激活网络", isOn: Binding(
                get: { store.networkEnabled && !store.stopping },
                set: { store.toggleNetwork($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(.green)
            .disabled(store.working || store.editingDirty)
            .help(store.networkEnabled ? "关闭网络" : "激活网络")
        }
        .padding(.horizontal, 12)
        .frame(height: 60)
        .networkSurface(active: store.networkEnabled && !store.stopping)
    }

    // Reserve the same second line for the address, connection state and errors.
    @ViewBuilder
    private var networkDetail: some View {
        if let error = store.error {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(error).lineLimit(1)
                Button("关闭提示", systemImage: "xmark.circle.fill") { store.error = nil }
                    .labelStyle(.iconOnly)
                    .help("关闭提示")
            }
            .foregroundStyle(.red)
            .help(error)
        } else if let local = store.localPeer, local.hasIP, !store.working {
            Button {
                copy(local.ipv4)
            } label: {
                HStack(spacing: 6) {
                    Text(local.ipv4).monospacedDigit()
                    Image(systemName: copiedIP == local.ipv4 ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
            }
            .help("复制本机 IP")
        } else {
            Text(store.connectionLabel).foregroundStyle(.secondary)
        }
    }

    private func devices(_ peers: [Peer]) -> some View {
        ZStack(alignment: .top) {
            if peers.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: store.networkEnabled ? "desktopcomputer" : "network.slash")
                        .font(.system(size: 26, weight: .light))
                    Text(store.networkEnabled ? "暂无其他设备" : "网络未激活")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, listHeaderHeight)
                .padding(.bottom, footerHeight)
            } else {
                deviceList(peers)
            }

            HStack {
                Text("其他设备").fontWeight(.medium)
                Text("\(peers.count)").monospacedDigit()
                Spacer()
                Button("刷新设备", systemImage: "arrow.clockwise") {
                    Task { await store.refresh() }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .panelButtonStyle()
                .disabled(!store.networkEnabled || store.demo || store.refreshing || store.working)
                .help("刷新设备")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(height: listHeaderHeight)
            .padding(.horizontal, 18)
            .contentShape(Rectangle())
        }
        .overlay(alignment: .bottom) { footer }
    }

    private func deviceList(_ peers: [Peer]) -> some View {
        GeometryReader { viewport in
            let topFade = listHeaderHeight + 12
            let bottomFade = footerHeight + 16
            let bottomStart = viewport.size.height - bottomFade
            let fadeColors: [Color] = [.black, .black.opacity(0.35), .clear, .clear]
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(peers) { peer in
                        PeerRow(peer: peer, copied: copiedIP == peer.ipv4) { copy(peer.ipv4) }
                            .visualEffect { row, geometry in
                                let y = geometry.frame(in: .scrollView).midY
                                let depth = max(topFade - y, y - bottomStart)
                                let progress = min(1, max(0, depth / 44))
                                return row.blur(radius: 6 * progress)
                            }
                    }
                }
                .padding(.horizontal, 10)
                // Keep both end rows clear of the fixed controls when scrolling stops.
                .padding(.top, listHeaderHeight)
                .padding(.bottom, footerHeight + 4)
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: fadeColors, startPoint: .bottom, endPoint: .top)
                        .frame(height: topFade)
                    Color.black
                    LinearGradient(colors: fadeColors, startPoint: .top, endPoint: .bottom)
                        .frame(height: bottomFade)
                }
            }
        }
    }

    private func copy(_ ip: String) {
        store.copy(ip)
        copiedIP = ip
    }
}

private struct PeerRow: View {
    let peer: Peer
    let copied: Bool
    let copy: () -> Void
    @State private var hovered = false

    var body: some View {
        let detail = peer.connecting ? "连接中" : "\(peer.isDirect ? "直连" : "中继") · \(peer.latencyLabel)"
        Button(action: copy) {
            HStack(spacing: 8) {
                Image(systemName: peer.isDirect ? "circle.fill" : "circle")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(peer.connecting ? .orange : .green)
                Text(peer.name).truncationMode(.middle)
                Spacer(minLength: 0)
                // Inherit the same adaptive foreground as the device name on translucent backgrounds.
                Group {
                    if copied {
                        Label("已复制", systemImage: "checkmark")
                    } else {
                        Text(peer.addressLabel)
                    }
                }
                .font(.callout.monospacedDigit())
                .fixedSize()
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(.primary.opacity(hovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .disabled(!peer.hasIP)
        .onHover { hovered = $0 }
        .help("\(peer.name) · \(detail)" + (peer.hasIP ? " · 点击复制 IP" : ""))
        .accessibilityValue(detail)
        .accessibilityHint(peer.hasIP ? "复制 IP 地址" : "暂无 IP 地址")
    }
}

private extension Peer {
    var hasIP: Bool { !ipv4.isEmpty && ipv4 != "-" }

    var connecting: Bool {
        guard let value = Double(latMS), value.isFinite, value > 0 else { return true }
        return !isDirect && value >= 500 && value.truncatingRemainder(dividingBy: 500) == 0
    }

    func preferred(over other: Peer) -> Bool {
        if isDirect != other.isDirect { return isDirect }
        if connecting != other.connecting { return !connecting }
        return (Double(latMS) ?? .infinity) < (Double(other.latMS) ?? .infinity)
    }
}

extension AppStore {
    // Keep the CLI's order, but show the local address only in the network header.
    var remotePeers: [Peer] {
        let localIP = localPeer?.ipv4
        var result: [Peer] = []
        var indices: [String: Int] = [:]
        for peer in peers where !peer.isLocal {
            if peer.hasIP && peer.ipv4 == localIP { continue }
            let key = peer.hasIP ? "ip:\(peer.ipv4)" : "id:\(peer.id)"
            if let index = indices[key] {
                if peer.preferred(over: result[index]) { result[index] = peer }
            } else {
                indices[key] = result.count
                result.append(peer)
            }
        }
        return result
    }
}

extension View {
    @ViewBuilder
    fileprivate func networkSurface(active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if #available(macOS 26.0, *) {
            glassEffect(.regular.tint(active ? .mint.opacity(0.14) : nil).interactive(), in: shape)
        } else {
            background(.primary.opacity(0.055), in: shape)
        }
    }

    @ViewBuilder
    func panelButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            self
        }
    }
}
