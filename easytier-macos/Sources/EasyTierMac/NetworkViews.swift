import SwiftUI
import AppKit
import EasyTierKit

struct ConfigWindowView: View {
    @EnvironmentObject var store: AppStore
    @State private var confirmRemoval = false
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(nsImage: AppIcon.settingsSymbol)
                        .renderingMode(.original)
                        .accessibilityHidden(true)
                    Text("网络配置").font(.title2.weight(.semibold))
                }
                Picker("当前网络", selection: Binding(
                    get: { store.selectedNetworkID },
                    set: { store.selectNetwork($0) }
                )) {
                    ForEach(store.library.networks) { network in
                        Text(network.profile.name).tag(network.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 200)
                .disabled(store.ownedCore || store.working || store.editingDirty)
                Button {
                    store.addNetwork()
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建网络")
                .disabled(store.ownedCore || store.working || store.editingDirty)
                if store.library.networks.count > 1 {
                    Button(role: .destructive) {
                        confirmRemoval = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help("删除当前网络")
                    .disabled(store.ownedCore || store.working || store.editingDirty)
                }
                Button("导出…") { store.exportConfig() }
                    .disabled(store.editingDirty)
                Spacer()
                Button("完成") { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            .panelButtonStyle()
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            Divider()
            SettingsView().id(store.selectedNetworkID)
        }
        .frame(width: 640, height: 680)
        .confirmationDialog("删除网络“\(store.profile.name)”？", isPresented: $confirmRemoval) {
            Button("删除网络", role: .destructive) { store.removeNetwork() }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var draft = NetworkProfile()
    @State private var secret = ""
    @State private var originalSecret = ""
    @State private var loaded = false
    @State private var advanced = false
    @State private var message: String?
    private var locked: Bool { store.ownedCore || store.working || store.connected }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("网络") {
                    TextField("名称", text: $draft.name)
                    SecureField("密钥", text: $secret)
                    TextField("设备名称", text: $draft.hostname)
                }
                .disabled(locked)
                Section("地址") {
                    Toggle("自动分配 IP", isOn: $draft.dhcp)
                    if !draft.dhcp {
                        HStack {
                            TextField("IPv4", text: $draft.ipv4, prompt: Text("10.144.0.1"))
                            Text("/").foregroundStyle(.secondary)
                            TextField("前缀", value: $draft.prefixLength, format: .number.grouping(.never))
                                .labelsHidden().frame(width: 50)
                        }
                    }
                }
                .disabled(locked)
                Section("引导节点") { PeerFields(value: $draft.peers) }
                Section {
                    DisclosureGroup("高级设置", isExpanded: $advanced) {
                        Picker("运行方式", selection: $draft.noTun) {
                            Text("系统隧道").tag(false)
                            Text("无 TUN").tag(true)
                        }.help("系统隧道通过 macOS 管理员授权启动；无 TUN 不接管系统流量。")
                        Toggle("仅绑定物理网卡", isOn: $draft.options.bindDevice)
                        Toggle("延迟优先", isOn: $draft.options.latencyFirst)
                        Toggle("魔法 DNS", isOn: $draft.options.acceptDNS)
                        Toggle("IPv6", isOn: $draft.options.ipv6)
                        TextField("MTU", value: $draft.options.mtu, format: .number.grouping(.never))
                        Divider()
                        HStack {
                            TextField("核心目录", text: $draft.binaryDirectory, prompt: Text("自动查找"))
                            Button("选择…") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = false; panel.canChooseDirectories = true
                                if panel.runModal() == .OK, let url = panel.url { draft.binaryDirectory = url.path }
                            }
                        }
                        TextField("RPC 端口", value: $draft.rpcPort, format: .number.grouping(.never))
                        TextField("实例名称", text: $draft.instanceName, prompt: Text("同网络名称"))
                        Picker("刷新", selection: $draft.refreshSeconds) {
                            ForEach([3, 5, 10, 30], id: \.self) { Text("\($0) 秒").tag($0) }
                        }
                    }
                }
                .disabled(locked)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .disabled(store.working || !loaded)
            .frame(maxWidth: 740)
            HStack(spacing: 14) {
                if let message = message ?? store.error {
                    Text(message).foregroundStyle(.secondary).lineLimit(2)
                } else if locked {
                    Text("运行中仅可修改引导节点，下次启动网络时生效。").foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("还原") { load() }.disabled(!loaded || !store.editingDirty)
                Button("保存") { save() }
                    .buttonStyle(.borderedProminent).keyboardShortcut("s")
                    .disabled(store.working || !loaded || !store.editingDirty)
            }.padding(.horizontal, 28).padding(.vertical, 18).frame(maxWidth: 740)
        }
        .frame(maxWidth: .infinity)
        .onAppear { load() }
        .onDisappear { store.editingDirty = false }
        .onChange(of: draft) { _, _ in updateDirty() }
        .onChange(of: secret) { _, _ in updateDirty() }
    }

    private func load() {
        loaded = false; message = nil
        draft = store.profile
        do {
            secret = try store.readSecret(); originalSecret = secret
            loaded = true; store.editingDirty = false
        } catch { message = error.localizedDescription }
    }

    private func updateDirty() {
        guard loaded else { return }
        store.editingDirty = draft != store.profile || secret != originalSecret
        message = nil
    }

    private func save() {
        do {
            draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.hostname = draft.hostname.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.binaryDirectory = draft.binaryDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.binaryDirectory.isEmpty {
                _ = try CLIClient.binary("easytier-cli", directory: draft.binaryDirectory)
                _ = try CLIClient.binary("easytier-core", directory: draft.binaryDirectory)
            }
            try store.save(draft, secret: secret)
            originalSecret = secret
            message = locked ? "引导节点已保存，下次启动网络时生效。" : "配置已保存。"
            Task { await store.refresh() }
        } catch { message = error.localizedDescription }
    }
}

struct PeerField: Identifiable, Equatable {
    static func addresses(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    let id = UUID()
    var uri: String
}

private struct PeerFields: View {
    @EnvironmentObject private var store: AppStore
    @Binding var value: String
    @State private var fields: [PeerField] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach($fields) { $field in
                HStack(spacing: 8) {
                    TextField("节点", text: $field.uri, prompt: Text("tcp://host:11010"), axis: .vertical)
                        .labelsHidden().fontDesign(.monospaced)
                    Button { store.copy(field.uri) } label: { Image(systemName: "doc.on.doc") }
                        .disabled(field.uri.isEmpty).help("复制节点").accessibilityLabel("复制节点")
                    Button {
                        guard let text = NSPasteboard.general.string(forType: .string),
                              !PeerField.addresses(text).isEmpty else { NSSound.beep(); return }
                        field.uri = text
                    } label: { Image(systemName: "doc.on.clipboard") }
                    .help("粘贴并替换此节点，支持每行一个地址").accessibilityLabel("粘贴节点")
                    Button { fields.removeAll { $0.id == field.id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary).help("移除节点")
                }
                .buttonStyle(.borderless)
            }
            Button("添加节点", systemImage: "plus") { fields.append(PeerField(uri: "")) }.buttonStyle(.borderless)
        }
        .onAppear { reload() }
        .onChange(of: fields) { _, _ in
            // Keep the edited row's identity so keyboard focus survives a multiline paste.
            for index in fields.indices.reversed() where fields[index].uri.contains(where: \.isNewline) {
                let lines = PeerField.addresses(fields[index].uri)
                fields[index].uri = lines.first ?? ""
                fields.insert(contentsOf: lines.dropFirst().map { PeerField(uri: $0) }, at: index + 1)
            }
            let uris = fields.map(\.uri).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            value = uris.joined(separator: "\n")
        }
        .onChange(of: value) { _, _ in
            let current = fields.map(\.uri).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
            if current != value { reload() }
        }
    }
    private func reload() {
        fields = value.split(separator: "\n").map { PeerField(uri: String($0)) }
        if fields.isEmpty { fields = [PeerField(uri: "")] }
    }
}
