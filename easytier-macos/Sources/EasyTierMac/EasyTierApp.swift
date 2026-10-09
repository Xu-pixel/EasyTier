import SwiftUI
import AppKit

@main
struct EasyTierApp: App {
    @StateObject private var store = AppStore()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("EasyTier", id: "main") {
            ContentView().environmentObject(store)
                .disabled(store.quitting)
                .frame(minWidth: 960, minHeight: 620)
                .task {
                    delegate.store = store
                    store.startPolling()
                }
        }
        .defaultSize(width: 1120, height: 740)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                MainWindowAction(store: store, settings: false)
            }
            CommandGroup(replacing: .appSettings) {
                MainWindowAction(store: store, settings: true)
            }
            CommandMenu("网络") {
                Button("刷新设备") { Task { await store.refresh() } }.keyboardShortcut("r")
                    .disabled(store.demo || store.refreshing)
                Button("开启网络") { store.toggleNetwork(true) }.disabled(store.connected || store.ownedCore || store.working || store.editingDirty)
                Button("停止网络") { store.stopOwnedCore() }.disabled(!store.ownedCore || store.working)
                Divider()
                Button("导出配置…") { store.exportConfig() }
                Button("查看核心日志") { store.openCoreLog() }
            }
        }
        Window("EasyTier", id: "compact") {
            CompactView().environmentObject(store)
                .disabled(store.quitting)
                .task {
                    delegate.store = store
                    store.startPolling()
                }
        }
        .defaultSize(width: 380, height: 255)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unified)
        MenuBarExtra {
            MenuContent().environmentObject(store).disabled(store.quitting)
        } label: {
            Image(nsImage: store.connected && !store.demo && !store.stopping ? AppIcon.menuBarConnected : AppIcon.menuBarDisconnected)
                .renderingMode(.template)
                .accessibilityLabel("EasyTier")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: AppStore?
    private var terminationPending = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = AppIcon.application
        NSApp.activate(ignoringOtherApps: true)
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
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    var body: some View {
        Text("EasyTier · \(store.status)")
        if let local = store.localPeer {
            Button("复制本机 IP · \(local.ipv4)") { store.copy(local.ipv4) }
        }
        Divider()
        Button("打开 EasyTier") { openWindow(id: "main"); dismissWindow(id: "compact"); NSApp.activate(ignoringOtherApps: true) }
        Button("刷新设备") { Task { await store.refresh() } }.disabled(store.demo || store.refreshing)
        Button("开启网络") { store.toggleNetwork(true) }.disabled(store.connected || store.ownedCore || store.working || store.editingDirty)
        if store.ownedCore { Button("停止网络") { store.stopOwnedCore() }.disabled(store.working) }
        Divider()
        Button("设置…") { openWindow(id: "main"); dismissWindow(id: "compact"); store.navigate(to: .settings); NSApp.activate(ignoringOtherApps: true) }
        Button("退出 EasyTier") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

private struct MainWindowAction: View {
    @ObservedObject var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    let settings: Bool
    var body: some View {
        Button(settings ? "设置…" : "新建网络…") {
            openWindow(id: "main")
            dismissWindow(id: "compact")
            if settings { store.navigate(to: .settings) } else { store.addNetwork() }
        }.keyboardShortcut(settings ? "," : "n")
    }
}
