import XCTest
@testable import DiaryCore

final class RateLimiterTests: XCTestCase {
    func testAllowsOncePerInterval() {
        var limiter = RateLimiter(interval: 10)
        let start = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(limiter.allow(now: start))
        XCTAssertFalse(limiter.allow(now: start.addingTimeInterval(9.9)))
        XCTAssertTrue(limiter.allow(now: start.addingTimeInterval(10)))
        XCTAssertFalse(limiter.allow(now: start.addingTimeInterval(15)))
    }
}
