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

    func testWeightOutOfRangeIsRejected() {
        XCTAssertNil(WeightInput.parse("0"))
        XCTAssertNil(WeightInput.parse("19.9"))
        XCTAssertNil(WeightInput.parse("401"))
        XCTAssertEqual(WeightInput.parse("20"), 20)
        XCTAssertEqual(WeightInput.parse("400"), 400)
    }

    func testInvalidTextKeepsStoredWeight() {
        XCTAssertEqual(WeightInput.apply("81.5kg", current: 80), 80)
        XCTAssertEqual(WeightInput.apply("0", current: 80), 80)
        XCTAssertEqual(WeightInput.apply("81,5", current: 80), 81.5)
        XCTAssertNil(WeightInput.apply("  ", current: 80))
    }

    func testChangeTrackerRetriesUntilMarkedSaved() {
        var tracker = ChangeTracker(saved: "a")
        XCTAssertFalse(tracker.isChanged("a"))
        XCTAssertTrue(tracker.isChanged("b"))
        XCTAssertTrue(tracker.isChanged("b"))
        tracker.markSaved("b")
        XCTAssertFalse(tracker.isChanged("b"))
        XCTAssertEqual(tracker.savedValue, "b")
    }
}
