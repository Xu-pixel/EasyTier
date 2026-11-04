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
    private final class Fixture {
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
            store = AppStore(defaults: defaults, requestStatus: { [unowned self] in
                self.statusCalls += 1
                return state
            }, requestPeers: { [unowned self] _ in
                self.peerCalls += 1
                return Peer.samples
            })
        }

        func cleanUp() {
            store.setSystemSleeping(true)
            defaults.removePersistentDomain(forName: suite)
        }
    }
}
