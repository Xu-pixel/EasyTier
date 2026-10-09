import SwiftUI
import AppKit
import EasyTierKit

enum Palette {
    static let navy = Color(red: 0.07, green: 0.17, blue: 0.33)
    static let blue = Color(red: 0.12, green: 0.36, blue: 0.88)
}

enum AppPage: String, CaseIterable, Identifiable {
    case connection = "连接", settings = "设置"
    var id: Self { self }
}

struct EasyTierMark: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().stroke(AngularGradient(colors: [.cyan, Palette.blue, .blue, .cyan], center: .center), lineWidth: side * 0.085)
                    .frame(width: side * 0.68, height: side * 0.68)
                ForEach(0..<3) { index in
                    Circle().fill(index == 0 ? Color.blue : index == 1 ? Color.cyan : Palette.blue)
                        .frame(width: side * 0.28, height: side * 0.28)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: side * 0.035))
                        .offset(x: index == 0 ? 0 : index == 1 ? -side * 0.31 : side * 0.31,
                                y: index == 0 ? -side * 0.34 : side * 0.21)
                }
            }.frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

struct ContentView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var confirmRemoval = false
    @State private var showError = false
    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("Network").font(.title3.weight(.semibold))
                    Spacer()
                    Button { store.addNetwork() } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless).help("添加网络（⌘N）").accessibilityLabel("添加网络")
                        .disabled(store.ownedCore || store.working || store.editingDirty)
                }.padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 12)
                List(selection: Binding<UUID?>(get: { store.selectedNetworkID }, set: {
                    if let id = $0 { store.selectNetwork(id) }
                })) {
                    ForEach(store.library.networks) { network in
                        Label {
                            Text(network.profile.name).fontWeight(.medium).lineLimit(1)
                        } icon: {
                            Image(systemName: "network").foregroundStyle(Palette.blue)
                        }
                        .padding(.vertical, 8).tag(network.id)
                        .contextMenu {
                            if network.id == store.selectedNetworkID {
                                Button("设置…") { store.navigate(to: .settings) }
                                Button("导出配置…") { store.exportConfig() }.disabled(store.editingDirty)
                                if store.library.networks.count > 1 {
                                    Button("删除网络…", role: .destructive) { confirmRemoval = true }
                                        .disabled(store.ownedCore || store.working)
                                }
                            }
                        }
                    }
                }.listStyle(.sidebar)
                .disabled(store.ownedCore || store.working)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    EasyTierMark().frame(width: 30, height: 30)
                    Text("Easytier").font(.system(size: 20, weight: .medium))
                    Spacer()
                }.padding(20)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 245, max: 300)
        } content: {
            DeviceListView()
                .navigationSplitViewColumnWidth(min: 280, ideal: 355, max: 460)
        } detail: {
            if let peer = store.activePeer {
                DeviceDetailView(peer: peer)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: store.networkEnabled ? "desktopcomputer" : "power")
                        .font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
                    Text(store.networkEnabled ? "选择设备" : "未连接").font(.title3).foregroundStyle(.secondary)
                    if !store.networkEnabled {
                        Button("连接") { store.toggleNetwork(true) }.buttonStyle(.borderedProminent)
                            .disabled(store.editingDirty)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .controlBackgroundColor))
            }
        }
        .navigationSplitViewStyle(.balanced)
        .tint(Palette.blue)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 14) {
                    Toggle("连接", isOn: Binding(get: { store.networkEnabled }, set: { store.toggleNetwork($0) }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.large)
                        .disabled(store.working || store.editingDirty || (!store.demo && store.connected && !store.ownedCore))
                        .accessibilityLabel("开启网络")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.profile.name).font(.headline).lineLimit(1)
                        Text(store.connectionLabel).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 8).padding(.leading, 6)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    openWindow(id: "compact")
                    dismissWindow(id: "main")
                } label: { Image(systemName: "pip.enter") }
                    .help("切换为迷你窗口").accessibilityLabel("迷你窗口")
                if store.working { ProgressView().controlSize(.small) }
                if store.error != nil {
                    Button { showError = true } label: { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange) }
                        .help("查看错误").accessibilityLabel("查看错误")
                }
                Button { store.navigate(to: .settings) } label: { Image(systemName: "slider.horizontal.3") }
                    .help("网络设置（⌘,）").accessibilityLabel("网络设置")
                Menu {
                    Button("刷新设备") { Task { await store.refresh() } }.disabled(store.demo || store.refreshing)
                    Button("导出配置…") { store.exportConfig() }.disabled(store.editingDirty)
                    Button("查看核心日志") { store.openCoreLog() }
                    if store.library.networks.count > 1 {
                        Divider()
                        Button("删除网络…", role: .destructive) { confirmRemoval = true }
                            .disabled(store.ownedCore || store.working || store.editingDirty)
                    }
                } label: { Image(systemName: "ellipsis.circle") }.help("更多").accessibilityLabel("更多操作")
            }
        }
        .sheet(isPresented: Binding(get: { store.page == .settings }, set: {
            if !$0 { store.navigate(to: .connection) }
        })) {
            VStack(spacing: 0) {
                HStack {
                    Text("网络设置").font(.title2.weight(.semibold))
                    Spacer()
                    Button("完成") { store.navigate(to: .connection) }
                        .keyboardShortcut(.cancelAction).disabled(store.editingDirty)
                }.padding(24)
                Divider()
                SettingsView().id(store.selectedNetworkID)
            }.frame(width: 680, height: 700)
                .interactiveDismissDisabled(store.editingDirty)
        }
        .alert("无法完成操作", isPresented: $showError) {
            Button("查看日志") { store.openCoreLog() }
            Button("好", role: .cancel) {}
        } message: { Text(store.error ?? "") }
        .confirmationDialog("删除网络“\(store.profile.name)”？", isPresented: $confirmRemoval) {
            Button("删除网络", role: .destructive) { store.removeNetwork() }
        }
    }
}

struct DeviceListView: View {
    @EnvironmentObject var store: AppStore
    @State private var search = ""
    private var visiblePeers: [Peer] {
        store.peers.filter { search.isEmpty || "\($0.name) \($0.ipv4)".localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("设备").font(.system(size: 25, weight: .semibold))
                Spacer()
                Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).disabled(store.demo || store.refreshing)
                    .help("刷新（⌘R）").accessibilityLabel("刷新设备")
            }.padding(.top, 26).padding(.horizontal, 18)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    .frame(width: 16, alignment: .leading)
                TextField("搜索", text: $search).textFieldStyle(.plain).accessibilityLabel("搜索设备")
            }.padding(.vertical, 4).padding(.trailing, 8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 18)
            List(visiblePeers, selection: $store.selectedPeer) { peer in
                HStack(alignment: .top, spacing: 8) {
                    PeerConnectionIndicator(peer: peer)
                        .frame(width: 16, alignment: .leading).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text(peer.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            if peer.isLocal { Image(systemName: "laptopcomputer").font(.system(size: 12)) }
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 8) {
                            Text(peer.addressLabel)
                                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(peer.latencyLabel)
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                                .lineLimit(1).frame(width: 70, alignment: .trailing)
                                .help(peer.isLocal ? "本机" : "延迟")
                                .accessibilityLabel(peer.isLocal ? "本机" : "延迟 \(peer.latencyLabel)")
                        }.monospacedDigit().frame(height: 16)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.tag(peer.id)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowSeparator(.hidden)
                    .contextMenu { Button("复制 IP") { store.copy(peer.ipv4) }.disabled(peer.ipv4.isEmpty) }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            // Native sidebar layout adds 10 pt outside the selection and 6 pt
            // inside the cell. Align the visible content to the common 18 pt line.
            .padding(.horizontal, 2)
            .overlay {
                if visiblePeers.isEmpty {
                    Text(search.isEmpty ? store.ownedCore ? "正在连接…" : "暂无设备" : "无匹配设备")
                        .foregroundStyle(.secondary)
                }
            }
        }.background(Color(nsColor: .controlBackgroundColor))
    }
}

struct DeviceDetailView: View {
    @EnvironmentObject var store: AppStore
    let peer: Peer
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(peer.name).font(.system(size: 25, weight: .semibold)).textSelection(.enabled)
                    HStack(spacing: 8) {
                        PeerConnectionIndicator(peer: peer)
                        Text(peer.isLocal ? "本机" : peer.isDirect ? "直连" : "中继").foregroundStyle(.secondary)
                        if store.demo { Text("演示").foregroundStyle(.secondary) }
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("地址").font(.headline).foregroundStyle(.secondary)
                    VStack(spacing: 0) {
                        addressRow("IPv4", value: peer.ipv4)
                        if !peer.cidr.isEmpty && peer.cidr != peer.ipv4 {
                            Divider().padding(.horizontal, 16)
                            addressRow("CIDR", value: peer.cidr)
                        }
                    }.background(.background, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.45)))
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("详情").font(.headline).foregroundStyle(.secondary)
                    VStack(spacing: 0) {
                        detailRow("版本", peer.version)
                        detailRow("协议", peer.tunnelProto)
                        detailRow("延迟", peer.latencyLabel)
                        detailRow("丢包", peer.lossRate)
                        detailRow("NAT", peer.natType)
                        detailRow("接收", peer.rxBytes)
                        detailRow("发送", peer.txBytes)
                    }.background(.background, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.45)))
                }
            }.padding(28)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .controlBackgroundColor))
    }

    private func addressRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 13)).monospacedDigit().textSelection(.enabled)
            Spacer()
            Button { store.copy(value) } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless).help("复制 \(label)").accessibilityLabel("复制 \(label)")
                .disabled(value.isEmpty)
        }.padding(16)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value.isEmpty ? "—" : value).foregroundStyle(.secondary).textSelection(.enabled)
        }.padding(.horizontal, 16).padding(.vertical, 12)
    }
}

private struct PeerConnectionIndicator: View {
    let peer: Peer
    private var isRelay: Bool { !peer.isLocal && !peer.isDirect }
    private var label: String { peer.isLocal ? "本机" : isRelay ? "中继" : "直连" }
    var body: some View {
        ZStack {
            if isRelay { Circle().strokeBorder(Color.green, lineWidth: 1.5) }
            else { Circle().fill(Color.green) }
        }.frame(width: 8, height: 8)
            .accessibilityLabel(label).help(label)
    }
}
