import XCTest
@testable import EasyTierKit

final class RefreshPolicyTests: XCTestCase {
    func testForegroundRetainsConfiguredDeviceRefresh() {
        for interval in [3, 5, 10, 30] {
            let policy = RefreshPolicy(deviceListVisible: true, appActive: true,
                                       networkEnabled: true, lowPower: false, refreshSeconds: interval)
            XCTAssertTrue(policy.fetchPeers)
            XCTAssertEqual(policy.interval, interval)
        }
    }

    func testHiddenCompactAndInactiveWindowsDoNotLaunchPeerCLI() {
        for (visible, active) in [(false, true), (true, false), (false, false)] {
            let policy = RefreshPolicy(deviceListVisible: visible, appActive: active,
                                       networkEnabled: true, lowPower: false, refreshSeconds: 3)
            XCTAssertFalse(policy.fetchPeers)
            XCTAssertEqual(policy.interval, 30)
        }
    }

    func testIdleAndLowPowerReduceWakeups() {
        let idle = RefreshPolicy(deviceListVisible: true, appActive: true,
                                 networkEnabled: false, lowPower: false, refreshSeconds: 5)
        XCTAssertEqual(idle.interval, 60)
        let foreground = RefreshPolicy(deviceListVisible: true, appActive: true,
                                       networkEnabled: true, lowPower: true, refreshSeconds: 5)
        XCTAssertEqual(foreground.interval, 15)
        let background = RefreshPolicy(deviceListVisible: false, appActive: false,
                                       networkEnabled: true, lowPower: true, refreshSeconds: 5)
        XCTAssertEqual(background.interval, 60)
        XCTAssertFalse(background.fetchPeers)
    }
}
