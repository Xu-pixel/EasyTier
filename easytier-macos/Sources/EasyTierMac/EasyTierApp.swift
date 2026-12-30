import SwiftUI
import AppKit
import Combine

@main
@MainActor
enum EasyTierApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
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
    private let store = AppStore()
    private let panel = NSPopover()
    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var statusObservation: AnyCancellable?
    private let statusIcon = StatusIconTransition()
    private var terminationPending = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep),
                                                          name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(powerStateChanged),
                                               name: .NSProcessInfoPowerStateDidChange, object: nil)
        installMainMenuIfNeeded()
        NSApp.setActivationPolicy(.accessory)
        NSApp.applicationIconImage = AppIcon.application
        installStatusItem()
        store.startPolling()
        if CommandLine.arguments.contains("--settings") {
            ConfigWindowController.shared.show(store: store)
        }
    }

    private func installStatusItem() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(statusClick(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button.setAccessibilityLabel("EasyTier")
        panel.behavior = .transient
        panel.animates = false
        let host = NSHostingController(rootView: MenuPanel().environmentObject(store))
        panel.contentViewController = host
        panel.contentSize = host.view.fittingSize
        updateIcon()
        statusObservation = store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.updateIcon() }
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        statusIcon.update(button, active: store.networkEnabled && !store.working)
        button.setAccessibilityValue(store.connectionLabel)
    }

    @objc private func statusClick(_ button: NSStatusBarButton) {
        guard !store.quitting else { return }
        if let event = NSApp.currentEvent, Self.isStatusToggle(event) {
            store.toggleNetwork(!store.networkEnabled)
        } else if panel.isShown {
            panel.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    static func isStatusToggle(_ event: NSEvent) -> Bool {
        event.window?.level == .statusBar &&
            (event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)))
    }

    func applicationDidBecomeActive(_ notification: Notification) { store.updateActivity(true) }
    func applicationDidResignActive(_ notification: Notification) { store.updateActivity(false) }
    @objc private func willSleep() { store.setSystemSleeping(true) }
    @objc private func didWake() { store.setSystemSleeping(false) }
    @objc private func powerStateChanged() { store.updatePolling() }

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
        guard !terminationPending else { return .terminateLater }
        terminationPending = true
        Task { [store] in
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
enum AppIcon {
    static let application: NSImage = {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(named: NSImage.applicationIconName) ?? NSImage()
        }
        return image
    }()

    static let menuBarActive = symbol(named: "EasyTier-Status")
    static let menuBarInactive = menuBarImage(activation: 0)
    static let settingsSymbol = grayTinted(symbol(named: "EasyTier-C-Thin"), opacity: 1)

    private static func symbol(named name: String) -> NSImage {
        guard let url = Bundle.module.url(forResource: name, withExtension: "svg"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(systemSymbolName: "network", accessibilityDescription: "EasyTier") ?? NSImage()
        }
        image.size = NSSize(width: 20, height: 20)
        image.isTemplate = false
        return image
    }

    static func menuBarImage(activation: CGFloat) -> NSImage {
        grayTinted(menuBarActive, opacity: 1 - activation)
    }

    private static func grayTinted(_ symbol: NSImage, opacity: CGFloat) -> NSImage {
        NSImage(size: symbol.size, flipped: false) { bounds in
            // Tint a single drawing so the fine outer stroke keeps its alpha throughout the fade.
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            symbol.draw(in: bounds)
            NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: opacity).setFill()
            bounds.fill(using: .sourceAtop)
            context.endTransparencyLayer()
            return true
        }
    }
}

/// Animate the button image itself so the system's menu bar replicas see each frame.
@MainActor
final class StatusIconTransition {
    private var target: Bool?
    private var frame = 0
    private var animation: Task<Void, Never>?

    private static let frames: [NSImage] = {
        let off = AppIcon.menuBarInactive
        let on = AppIcon.menuBarActive
        let steps = 16
        let intermediate = (1..<steps).map { index in
            let t = CGFloat(index) / CGFloat(steps)
            return AppIcon.menuBarImage(activation: t * t * (3 - 2 * t))
        }
        return [off] + intermediate + [on]
    }()

    func update(_ button: NSStatusBarButton, active: Bool) {
        guard target != active else { return }
        animation?.cancel()
        let end = active ? Self.frames.count - 1 : 0
        let initial = target == nil
        target = active
        if initial || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            frame = end
            button.image = Self.frames[end]
            return
        }

        // Reverse from the visible frame if the user toggles again mid-fade.
        animation = Task { [weak self, weak button] in
            guard let self, let button else { return }
            while !Task.isCancelled && frame != end {
                frame += frame < end ? 1 : -1
                button.image = Self.frames[frame]
                if frame != end { try? await Task.sleep(for: .milliseconds(16)) }
            }
        }
    }
}
