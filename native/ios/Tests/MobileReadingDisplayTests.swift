import UIKit
import XCTest
@testable import SeaReader

@MainActor
final class MobileReadingDisplayTests: XCTestCase {
    func testLastReaderReleasesTheNativeIdleTimer() {
        let display = MobileReadingDisplay()
        let first = UUID()
        let second = UUID()
        defer {
            display.release(first)
            display.release(second)
        }

        display.renew(first)
        display.renew(second)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        display.release(first)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        display.release(second)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testExpirationReleasesTheNativeIdleTimer() async throws {
        let display = MobileReadingDisplay(duration: .milliseconds(30))
        let reader = UUID()
        defer { display.release(reader) }
        display.renew(reader)
        display.renew(reader)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while UIApplication.shared.isIdleTimerDisabled && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }
}
