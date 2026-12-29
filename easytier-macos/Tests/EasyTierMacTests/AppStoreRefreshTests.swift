import XCTest
import Combine
import EasyTierKit
@testable import EasyTierMac

final class AppStoreRefreshTests: XCTestCase {
    @MainActor
    func testBackgroundChecksStatusWithoutFetchingDevicesOrPublishingUnchangedState() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let store = try XCTUnwrap(fixture.store)
        store.updateActivity(false)
        await store.refresh(automatic: true)
        XCTAssertTrue(store.connected)
        XCTAssertEqual(fixture.statusCalls, 1)
        XCTAssertEqual(fixture.peerCalls, 0)
        var changes = 0
        let observation = store.objectWillChange.sink { changes += 1 }
        await store.refresh(automatic: true)
        XCTAssertEqual(fixture.statusCalls, 2)
        XCTAssertEqual(fixture.peerCalls, 0)
        XCTAssertEqual(changes, 0, "An unchanged background status must not redraw the app")
        withExtendedLifetime(observation) {}
        await store.refresh()
        XCTAssertEqual(fixture.peerCalls, 1, "Explicit refresh still fetches devices in the background")
        XCTAssertNotNil(store.localPeer)
    }

    @MainActor
    func testDeviceRefreshStopsForHiddenWindowAndSettingsAndResumesInForeground() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let store = try XCTUnwrap(fixture.store)
        store.updateActivity(true)
        store.setDeviceWindowVisible(true)
        await store.refresh(automatic: true)
        XCTAssertEqual(fixture.peerCalls, 1)
        store.setDeviceWindowVisible(false)
        await store.refresh(automatic: true)
        XCTAssertEqual(fixture.peerCalls, 1)
        store.setDeviceWindowVisible(true)
        store.page = .settings
        await store.refresh(automatic: true)
        XCTAssertEqual(fixture.peerCalls, 1)
        store.page = .connection
        await store.refresh(automatic: true)
        XCTAssertEqual(fixture.peerCalls, 2)
    }

    @MainActor
    func testSleepSuspendsQueriesWithoutDisconnectingAndWakeAllowsRefresh() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let store = try XCTUnwrap(fixture.store)
        await store.refresh(automatic: true)
        XCTAssertTrue(store.ownedCore)
        store.setSystemSleeping(true)
        await store.refresh(automatic: true)
        await store.refresh()
        XCTAssertEqual(fixture.statusCalls, 1)
        XCTAssertTrue(store.ownedCore)
        store.setSystemSleeping(false)
        await store.refresh(automatic: true)
        XCTAssertEqual(fixture.statusCalls, 2)
    }

    @MainActor
    func testConfigWindowLifecycleUpdatesPageAndClearsDirtyFlagOnClose() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let store = try XCTUnwrap(fixture.store)
        XCTAssertEqual(store.page, .connection)
        ConfigWindowController.shared.show(store: store)
        XCTAssertEqual(store.page, .settings)
        store.editingDirty = true
        ConfigWindowController.shared.close()
        XCTAssertEqual(store.page, .connection)
        XCTAssertFalse(store.editingDirty)
    }

    @MainActor
    func testSavePastedPeersWhileRunningPreservesConnection() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let store = try XCTUnwrap(fixture.store)
        await store.refresh()
        let peers = store.peers
        var draft = store.profile
        let addresses = PeerField.addresses(" tcp://[2407:c080:17ff:ffff::3104:172f]:11010 \r\n\n udp://example.org:11010\n")
        XCTAssertEqual(addresses, ["tcp://[2407:c080:17ff:ffff::3104:172f]:11010", "udp://example.org:11010"])
        draft.peers = addresses.joined(separator: "\n")
        try store.save(draft, secret: "")
        XCTAssertTrue(store.connected && store.ownedCore)
        XCTAssertEqual(store.peers.map(\.id), peers.map(\.id))
        XCTAssertEqual(store.profile.peerURLs, addresses)
        XCTAssertThrowsError(try store.save(draft, secret: "changed"))
        draft.hostname = "changed-host"
        XCTAssertThrowsError(try store.save(draft, secret: ""))
    }

    @MainActor
    private final class Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "EasyTier.RefreshTests.\(UUID().uuidString)"
        let defaults: UserDefaults
        var store: AppStore!
        var statusCalls = 0
        var peerCalls = 0

        init() throws {
            defaults = UserDefaults(suiteName: suite)!
            let library = NetworkLibrary(profile: NetworkProfile())
            defaults.set(try JSONEncoder().encode(library), forKey: "networkLibrary")
            let state = try JSONDecoder().decode(ServiceState.self, from: Data("""
                {"ok":true,"protocol":2,"rpc_port":15888,"instances":[{"id":"\(library.selectedID)","dev":"test-only","running":true}]}
                """.utf8))
            store = AppStore(defaults: defaults, supportDirectory: directory, requestStatus: { [unowned self] in
                self.statusCalls += 1
                return state
            }, requestPeers: { [unowned self] _ in
                self.peerCalls += 1
                return Peer.samples
            })
        }

        func cleanUp() {
            store.setSystemSleeping(true)
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
    }
}
