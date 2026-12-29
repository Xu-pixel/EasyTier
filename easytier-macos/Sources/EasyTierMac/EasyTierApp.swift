import SwiftUI
import AppKit
import EasyTierKit

@main
struct EasyTierApp: App {
    @StateObject private var store = AppStore()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent().environmentObject(store).disabled(store.quitting)
        } label: {
            Image(nsImage: store.connected && !store.demo && !store.stopping ? AppIcon.menuBarConnected : AppIcon.menuBarDisconnected)
                .renderingMode(.template)
                .accessibilityLabel("EasyTier")
                .task {
                    delegate.store = store
                    if CommandLine.arguments.contains("--settings"), !delegate.didShowSettings {
                        delegate.didShowSettings = true
                        ConfigWindowController.shared.show(store: store)
                    }
                    store.updateActivity(true)
                    store.setDeviceWindowVisible(true)
                    store.startPolling()
                }
        }
    }
}

@MainActor
final class ConfigWindowController: NSObject, NSWindowDelegate {
    static let shared = ConfigWindowController()
    private var window: NSWindow?
    private weak var store: AppStore?

    func show(store: AppStore) {
        self.store = store
        store.page = .settings
        guard let app = NSApp else { return }
        app.setActivationPolicy(.regular)
        if let window {
            window.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps: true)
            return
        }
        let rootView = ConfigWindowView(onClose: { [weak self] in
            self?.close()
        }).environmentObject(store)
        let hostingController = NSHostingController(rootView: rootView)
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 680),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "EasyTier 网络配置"
        newWindow.contentViewController = hostingController
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()
        self.window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
    }

    func close() {
        if let window, window.isVisible {
            window.close()
        } else {
            store?.editingDirty = false
            store?.page = .connection
            NSApp?.setActivationPolicy(.accessory)
        }
    }

    func windowWillClose(_ notification: Notification) {
        store?.editingDirty = false
        store?.page = .connection
        NSApp?.setActivationPolicy(.accessory)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: AppStore? {
        didSet { store?.startPolling() }
    }
    var didShowSettings = false
    private var terminationPending = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep),
                                                          name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(powerStateChanged),
                                               name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidBeginTracking(_:)),
                                               name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidEndTracking(_:)),
                                               name: NSMenu.didEndTrackingNotification, object: nil)
        installMainMenuIfNeeded()
        NSApp.setActivationPolicy(.accessory)
        NSApp.applicationIconImage = AppIcon.application
        store?.updateActivity(true)
        store?.setDeviceWindowVisible(true)
        store?.startPolling()
    }

    func applicationDidBecomeActive(_ notification: Notification) { store?.updateActivity(true) }
    func applicationDidResignActive(_ notification: Notification) {}
    @objc private func willSleep() { store?.setSystemSleeping(true) }
    @objc private func didWake() { store?.setSystemSleeping(false) }
    @objc private func powerStateChanged() { store?.updatePolling() }

    @objc private func menuDidBeginTracking(_ notification: Notification) {
        guard let store, store.page == .connection else { return }
        if store.peers.isEmpty && store.ownedCore {
            Task { await store.refresh() }
        } else {
            // Freeze background peer mutations while NSHostingMenu is open so
            // AppKit never diffs ForEach NSMenuItems mid-tracking.
            store.setDeviceWindowVisible(false)
        }
    }

    @objc private func menuDidEndTracking(_ notification: Notification) {
        guard let store, store.page == .connection else { return }
        store.setDeviceWindowVisible(true)
        Task { await store.refresh() }
    }

    private func installMainMenuIfNeeded() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 EasyTier", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        guard !terminationPending else { return .terminateLater }
        terminationPending = true
        Task {
            do {
                try await store.disconnectForQuit()
                sender.reply(toApplicationShouldTerminate: true)
            } catch {
                terminationPending = false
                sender.reply(toApplicationShouldTerminate: false)
                sender.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = "未能断开网络，已取消退出"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "好")
                alert.runModal()
            }
        }
        return .terminateLater
    }
}

@MainActor
private enum AppIcon {
    static let application: NSImage = {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(named: NSImage.applicationIconName) ?? NSImage()
        }
        return image
    }()
    static let menuBarConnected = menuBar(opacity: 1)
    static let menuBarDisconnected = menuBar(opacity: 0.35)

    private static func menuBar(opacity: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let context = NSGraphicsContext.current!.cgContext
            NSColor.black.withAlphaComponent(opacity).setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: 3, y: 3, width: 12, height: 12))
            ring.lineWidth = 1.5
            ring.stroke()
            for point in [NSPoint(x: 9, y: 15), NSPoint(x: 3.5, y: 5.5), NSPoint(x: 14.5, y: 5.5)] {
                let node = NSRect(x: point.x - 2.1, y: point.y - 2.1, width: 4.2, height: 4.2)
                // Clear the ring underneath each node; the gaps stay transparent.
                context.setBlendMode(.clear)
                NSBezierPath(ovalIn: node.insetBy(dx: -0.5, dy: -0.5)).fill()
                context.setBlendMode(.normal)
                NSColor.black.withAlphaComponent(opacity).setFill()
                NSBezierPath(ovalIn: node).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct MenuContent: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        let rowWidth = peerRowTargetWidth
        Text(justifiedMenuText(left: "EasyTier · \(store.profile.name)", right: store.connectionLabel, targetWidth: rowWidth))
        if let error = store.error {
            Text("错误：\(error)")
        }
        if let local = store.localPeer, !local.ipv4.isEmpty, local.ipv4 != "-" {
            Button {
                store.copy(local.ipv4)
            } label: {
                Text(justifiedMenuText(left: "复制本机 IP", right: local.ipv4, targetWidth: rowWidth, highlightRight: true))
            }
        }
        Divider()
        if store.library.networks.count > 1 {
            Picker("当前网络", selection: Binding(
                get: { store.selectedNetworkID },
                set: { store.selectNetwork($0) }
            )) {
                ForEach(store.library.networks) { network in
                    Text(network.profile.name).tag(network.id)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .disabled(store.ownedCore || store.working || store.editingDirty)
            Divider()
        }
        if store.networkEnabled {
            Button("停止网络") { store.toggleNetwork(false) }
                .disabled(store.working)
        } else {
            Button("开启网络") { store.toggleNetwork(true) }
                .disabled(store.working || store.editingDirty)
        }
        Button("编辑配置…") {
            ConfigWindowController.shared.show(store: store)
        }
        if store.networkEnabled {
            Divider()
            Button("刷新设备") { Task { await store.refresh() } }
                .disabled(store.demo || store.refreshing)
            if visiblePeers.isEmpty {
                Text(store.ownedCore ? "正在获取在线设备…" : "暂无在线设备")
            } else {
                ForEach(visiblePeers) { peer in
                    Button {
                        store.copy(peer.ipv4)
                    } label: {
                        Text(peerMenuAttributedTitle(for: peer, targetWidth: rowWidth))
                    }
                    .disabled(peer.ipv4.isEmpty || peer.ipv4 == "-")
                }
            }
        }
        Divider()
        Button("查看核心日志") { store.openCoreLog() }
        Button("退出 EasyTier") { NSApp.terminate(nil) }
    }

    private var visiblePeers: [Peer] {
        var byKey: [String: Peer] = [:]
        var order: [String] = []
        for peer in store.peers {
            let ip = (peer.ipv4.isEmpty || peer.ipv4 == "-") ? "" : peer.ipv4
            let key = ip.isEmpty ? "id:\(peer.id)" : "ip:\(ip)"
            if let existing = byKey[key] {
                if shouldPrefer(peer, over: existing) {
                    byKey[key] = peer
                }
            } else {
                order.append(key)
                byKey[key] = peer
            }
        }
        return order.compactMap { byKey[$0] }
    }

    private func shouldPrefer(_ candidate: Peer, over existing: Peer) -> Bool {
        if candidate.isLocal != existing.isLocal { return candidate.isLocal }
        if candidate.isDirect != existing.isDirect { return candidate.isDirect }
        let candidateConnecting = isPeerConnecting(candidate)
        let existingConnecting = isPeerConnecting(existing)
        if candidateConnecting != existingConnecting { return !candidateConnecting }
        let cLat = Double(candidate.latMS) ?? .greatestFiniteMagnitude
        let eLat = Double(existing.latMS) ?? .greatestFiniteMagnitude
        return cLat < eLat
    }

    private var peerRowTargetWidth: CGFloat {
        let leftFont = NSFont.menuFont(ofSize: 0)
        var maxLeft: CGFloat = 120
        var maxRight: CGFloat = 120
        for peer in visiblePeers {
            let leftStr = peerLeftString(for: peer)
            let lw = (leftStr as NSString).size(withAttributes: [.font: leftFont]).width
            let rw = peerRightAttributedString(for: peer).size().width
            maxLeft = max(maxLeft, lw)
            maxRight = max(maxRight, rw)
        }
        return ceil(max(300, maxLeft + 28 + maxRight))
    }

    private func isPeerConnecting(_ peer: Peer) -> Bool {
        if peer.isLocal {
            return !store.profile.noTun && store.profile.dhcp && (peer.ipv4.isEmpty || peer.ipv4 == "-")
        }
        guard let value = Double(peer.latMS), value.isFinite, value > 0 else { return true }
        if !peer.isDirect && value >= 500 && value.truncatingRemainder(dividingBy: 500) == 0 {
            return true
        }
        return false
    }

    private func peerLeftString(for peer: Peer) -> String {
        let dot = (!peer.isLocal && !peer.isDirect) ? "○" : "●"
        let trimmed = peer.name.count > 24 ? String(peer.name.prefix(23)) + "…" : peer.name
        return "\(dot)  \(trimmed)"
    }

    private func peerRightAttributedString(for peer: Peer) -> NSAttributedString {
        let baseSize = NSFont.menuFont(ofSize: 0).pointSize
        let ipFont = NSFont.monospacedDigitSystemFont(ofSize: baseSize, weight: .regular)
        let tagFont = NSFont.monospacedDigitSystemFont(ofSize: baseSize - 1, weight: .regular)
        let ip = (peer.ipv4.isEmpty || peer.ipv4 == "-") ? "" : peer.ipv4
        let connecting = isPeerConnecting(peer)
        let tag: String
        if peer.isLocal {
            tag = connecting ? "正在获取 IP…" : "本机"
        } else if connecting {
            tag = "连接中…"
        } else {
            tag = "\(peer.isDirect ? "直连" : "中继") \(peer.latencyLabel)"
        }

        let right = NSMutableAttributedString()
        if !ip.isEmpty {
            right.append(NSAttributedString(string: ip + "  ", attributes: [.font: ipFont]))
        }
        right.append(NSAttributedString(string: tag, attributes: [
            .font: tagFont,
            .foregroundColor: NSColor.secondaryLabelColor
        ]))
        return right
    }

    private func peerMenuAttributedTitle(for peer: Peer, targetWidth: CGFloat) -> AttributedString {
        let leftFont = NSFont.menuFont(ofSize: 0)
        let leftStr = peerLeftString(for: peer)
        let leftAttr = NSMutableAttributedString(string: leftStr, attributes: [.font: leftFont])
        let dotRange = (leftStr as NSString).rangeOfComposedCharacterSequence(at: 0)
        let dotColor = isPeerConnecting(peer) ? NSColor.systemOrange : NSColor.systemGreen
        leftAttr.addAttribute(.foregroundColor, value: dotColor, range: dotRange)

        let rightAttr = peerRightAttributedString(for: peer)
        let full = NSMutableAttributedString(attributedString: leftAttr)
        full.append(rightAttr)
        let gap = max(16, targetWidth - full.size().width)
        let lastRange = (leftStr as NSString).rangeOfComposedCharacterSequence(at: (leftStr as NSString).length - 1)
        leftAttr.addAttribute(.kern, value: gap, range: lastRange)
        leftAttr.append(rightAttr)
        return (try? AttributedString(leftAttr, including: \.appKit)) ?? AttributedString(leftStr)
    }

    private func justifiedMenuText(left: String, right: String, targetWidth: CGFloat, highlightRight: Bool = false) -> AttributedString {
        let leftFont = NSFont.menuFont(ofSize: 0)
        let rightFont = NSFont.monospacedDigitSystemFont(ofSize: leftFont.pointSize, weight: .regular)
        let leftAttr = NSMutableAttributedString(string: left, attributes: [.font: leftFont])
        var rightAttrs: [NSAttributedString.Key: Any] = [.font: rightFont]
        if !highlightRight {
            rightAttrs[.foregroundColor] = NSColor.secondaryLabelColor
        }
        let rightAttr = NSAttributedString(string: right, attributes: rightAttrs)
        let full = NSMutableAttributedString(attributedString: leftAttr)
        full.append(rightAttr)
        let gap = max(16, targetWidth - full.size().width)
        let lastRange = (left as NSString).rangeOfComposedCharacterSequence(at: (left as NSString).length - 1)
        leftAttr.addAttribute(.kern, value: gap, range: lastRange)
        leftAttr.append(rightAttr)
        return (try? AttributedString(leftAttr, including: \.appKit)) ?? AttributedString("\(left) · \(right)")
    }
}
