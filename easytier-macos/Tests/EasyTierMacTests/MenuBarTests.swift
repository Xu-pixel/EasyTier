import AppKit
import SwiftUI
import EasyTierKit
import XCTest
@testable import EasyTierMac

final class MenuBarTests: XCTestCase {
    @MainActor
    func testOnlySecondaryClicksInStatusBarToggleNetwork() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 24, height: 24),
                              styleMask: .borderless, backing: .buffered, defer: false)
        func click(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags,
                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                            eventNumber: 1, clickCount: 1, pressure: 1))
        }

        XCTAssertFalse(AppDelegate.isStatusToggle(try click(.rightMouseDown)))
        XCTAssertFalse(AppDelegate.isStatusToggle(try click(.leftMouseDown, flags: .control)))
        window.level = .statusBar
        XCTAssertFalse(AppDelegate.isStatusToggle(try click(.leftMouseDown)))
        XCTAssertTrue(AppDelegate.isStatusToggle(try click(.rightMouseDown)))
        XCTAssertTrue(AppDelegate.isStatusToggle(try click(.leftMouseDown, flags: .control)))
        XCTAssertFalse(AppDelegate.isStatusToggle(try click(.rightMouseUp)))
    }

    @MainActor
    func testStatusImagesKeepOriginalColorsAndConsistentSize() {
        for image in [AppIcon.menuBarActive, AppIcon.menuBarInactive] {
            XCTAssertEqual(image.size, NSSize(width: 20, height: 20))
            XCTAssertFalse(image.isTemplate)
            XCTAssertTrue(image.isValid)
        }
    }

    @MainActor
    func testRingTintPreservesTransparentBackgroundAndCenter() throws {
        let images = [AppIcon.menuBarInactive, AppIcon.menuBarImage(activation: 0.5), AppIcon.menuBarActive]
        var blues: [CGFloat] = []
        for image in images {
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            image.draw(in: NSRect(x: 0, y: 0, width: 40, height: 40))
            NSGraphicsContext.restoreGraphicsState()
            XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, 0)
            XCTAssertEqual(bitmap.colorAt(x: 23, y: 18)?.alphaComponent, 0)
            let stroke = try XCTUnwrap(bitmap.colorAt(x: 15, y: 18)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(stroke.alphaComponent, 0.95)
            blues.append(stroke.blueComponent - stroke.redComponent)
        }
        XCTAssertEqual(blues[0], 0, accuracy: 0.02)
        XCTAssertGreaterThan(blues[1], blues[0])
        XCTAssertLessThan(blues[1], blues[2])
        XCTAssertGreaterThan(blues[2], 0.5)
    }

    @MainActor
    func testPanelSizeIsIndependentOfContent() {
        _ = NSApplication.shared
        let suite = "EasyTier.PanelTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppStore(defaults: defaults)
        store.demo = true
        store.toggleNetwork(false)
        let size = NSSize(width: 320, height: 420)
        XCTAssertEqual(NSHostingView(rootView: MenuPanel().environmentObject(store)).fittingSize, size)

        store.library.add()
        store.toggleNetwork(true)
        store.peers += (1...100).map { index in
            var peer = Peer.samples[1]
            peer.id = "remote-\(index)"
            peer.hostname = String(repeating: "长设备名", count: 30)
            peer.ipv4 = "10.0.1.\(index)"
            return peer
        }
        store.error = String(repeating: "错误信息", count: 50)
        XCTAssertEqual(NSHostingView(rootView: MenuPanel().environmentObject(store)).fittingSize, size)
    }

    @MainActor
    func testRemoteDevicesOmitLocalIPAndKeepBestRouteInPlace() {
        let suite = "EasyTier.PanelTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppStore(defaults: defaults)
        let local = Peer.samples[0], direct = Peer.samples[1], noIP = Peer.samples[4]
        var alias = direct
        alias.ipv4 = local.ipv4
        var relay = direct
        relay.cost = "relay(2)"
        relay.latMS = "1"
        store.peers = [alias, relay, noIP, local, direct]
        XCTAssertEqual(store.remotePeers, [direct, noIP])
    }
}
