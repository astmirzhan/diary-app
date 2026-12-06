import XCTest
@testable import DiaryCore

final class TrackerSeriesTests: XCTestCase {
    func testWeekHasSevenPointsEndingOnDay() {
        let notes = [
            Note(space: .personal, kind: .day, day: "2026-12-06", weight: 80.5, mood: 7),
            Note(space: .personal, kind: .day, day: "2026-12-03", weight: 81, mood: 5)
        ]
        let points = TrackerSeries.points(from: notes, range: .week, endingOn: "2026-12-06")
        XCTAssertEqual(points.count, 7)
        XCTAssertEqual(points.last?.day, "2026-12-06")
        XCTAssertEqual(points.first?.day, "2026-11-30")
        XCTAssertEqual(points.last?.weight, 80.5)
        XCTAssertNil(points[0].weight)
        XCTAssertNil(points[0].mood)
    }

    func testIgnoresKnowledgeNotes() {
        let notes = [Note(space: .knowledge, kind: .note, day: "2026-12-06", weight: 70, mood: 3)]
        let points = TrackerSeries.points(from: notes, range: .week, endingOn: "2026-12-06")
        XCTAssertTrue(points.allSatisfy { $0.weight == nil && $0.mood == nil })
    }
}
