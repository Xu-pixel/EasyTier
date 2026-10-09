import SwiftUI
import AppKit
import EasyTierKit

struct CompactView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var showError = false

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 16) {
                Toggle("连接", isOn: Binding(get: { store.networkEnabled }, set: { store.toggleNetwork($0) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.large)
                    .disabled(store.working || store.editingDirty)
                    .accessibilityLabel("开启网络")
                VStack(spacing: 6) {
                    Text(store.profile.name).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                    Text(store.connectionLabel).font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity)
            HStack(spacing: 12) {
                EasyTierMark().frame(width: 28, height: 28)
                Text(store.profile.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down").foregroundStyle(.secondary)
            }.padding(14)
                .background(.background, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator.opacity(0.5)))
                .overlay {
                    NetworkSelector(library: store.library,
                                    locked: store.ownedCore || store.working || store.editingDirty,
                                    onSelect: store.selectNetwork)
                }
        }
        .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 22)
        .frame(width: 380, height: 240)
        .background(Color(nsColor: .controlBackgroundColor).ignoresSafeArea())
        .toolbarBackground(.hidden, for: .windowToolbar)
        .tint(Palette.blue)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            ToolbarItemGroup(placement: .primaryAction) {
                if store.working { ProgressView().controlSize(.small) }
                if store.error != nil {
                    Button { showError = true } label: { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange) }
                        .help("查看错误").accessibilityLabel("查看错误")
                }
                Button { expand() } label: { Image(systemName: "pip.exit") }
                    .help("展开窗口").accessibilityLabel("展开窗口")
                Button { expand(); store.navigate(to: .settings) } label: { Image(systemName: "slider.horizontal.3") }
                    .help("网络设置（⌘,）").accessibilityLabel("网络设置")
            }
        }
        .alert("无法完成操作", isPresented: $showError) {
            Button("查看日志") { store.openCoreLog() }
            Button("好", role: .cancel) {}
        } message: { Text(store.error ?? "") }
    }

    private func expand() {
        openWindow(id: "main")
        dismissWindow(id: "compact")
    }
}

/// The native popup covers the whole card and opens a single flat menu.
private struct NetworkSelector: NSViewRepresentable {
    let library: NetworkLibrary
    let locked: Bool
    let onSelect: (UUID) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.isTransparent = true
        button.preferredEdge = .minY
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectNetwork(_:))
        button.setAccessibilityLabel("选择网络")
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        // Polling peer data must not rebuild a menu while it is open.
        guard coordinator.library != library || coordinator.locked != locked else { return }
        coordinator.library = library
        coordinator.locked = locked
        let menu = NSMenu()
        menu.autoenablesItems = false
        for network in library.networks {
            let item = NSMenuItem(title: network.profile.name, action: nil, keyEquivalent: "")
            item.representedObject = network.id
            item.isEnabled = !locked || network.id == library.selectedID
            menu.addItem(item)
        }
        button.menu = menu
        if let index = library.networks.firstIndex(where: { $0.id == library.selectedID }) {
            button.selectItem(at: index)
        }
        button.setAccessibilityValue(library.selected.profile.name)
    }

    final class Coordinator: NSObject {
        var library: NetworkLibrary?
        var locked: Bool?
        var onSelect: ((UUID) -> Void)?
        @objc func selectNetwork(_ sender: NSPopUpButton) {
            guard let id = sender.selectedItem?.representedObject as? UUID else { return }
            onSelect?(id)
        }
    }
}
