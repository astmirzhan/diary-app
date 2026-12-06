import XCTest
@testable import DiaryCore

final class EditingTests: XCTestCase {
    func testWeightParsesCommaAndDot() {
        XCTAssertEqual(WeightInput.parse("81,5"), 81.5)
        XCTAssertEqual(WeightInput.parse(" 81.5 "), 81.5)
    }

    func testWeightRejectsEmptyAndGarbage() {
        XCTAssertNil(WeightInput.parse(""))
        XCTAssertNil(WeightInput.parse("abc"))
        XCTAssertNil(WeightInput.parse("-3"))
    }

    func testWeightFormatKeepsPrecision() {
        XCTAssertEqual(WeightInput.format(80.55), "80.55")
        XCTAssertEqual(WeightInput.format(80), "80")
        XCTAssertEqual(WeightInput.format(nil), "")
    }

    func testChangeTrackerSavesOnlyChanges() {
        var tracker = ChangeTracker(saved: "a")
        XCTAssertFalse(tracker.shouldSave("a"))
        XCTAssertTrue(tracker.shouldSave("b"))
        XCTAssertFalse(tracker.shouldSave("b"))
    }
}
