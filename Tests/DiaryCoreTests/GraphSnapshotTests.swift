import XCTest
@testable import DiaryCore

final class GraphSnapshotTests: XCTestCase {
    func testSnapshotLinksNoteAndEntity() {
        let note = Note(space: .knowledge, kind: .note, body: "Trip to Mexico with Ana")
        let mexico = DiaryEntity(name: "Mexico", kind: .place)
        let ana = DiaryEntity(name: "Ana", kind: .person)
        let graph = DiaryGraph(
            entities: [mexico, ana],
            mentions: [
                Mention(entityID: mexico.id, noteID: note.id, paragraph: 0),
                Mention(entityID: ana.id, noteID: note.id, paragraph: 0)
            ]
        )
        let snapshot = GraphSnapshot.build(graph: graph, notes: [note])
        XCTAssertEqual(snapshot.nodes.count, 3)
        XCTAssertEqual(snapshot.edges.count, 2)
        XCTAssertEqual(snapshot.nodes.first { $0.id == note.id }?.degree, 2)
        XCTAssertEqual(snapshot.nodes.first { $0.id == mexico.id }?.degree, 1)
        XCTAssertEqual(snapshot.nodes.first { $0.id == mexico.id }?.label, "Mexico")
    }

    func testDuplicateMentionsGiveOneEdge() {
        let note = Note(space: .knowledge, kind: .note, body: "Mexico. Mexico again.")
        let mexico = DiaryEntity(name: "Mexico", kind: .place)
        let graph = DiaryGraph(
            entities: [mexico],
            mentions: [
                Mention(entityID: mexico.id, noteID: note.id, paragraph: 0),
                Mention(entityID: mexico.id, noteID: note.id, paragraph: 1)
            ]
        )
        let snapshot = GraphSnapshot.build(graph: graph, notes: [note])
        XCTAssertEqual(snapshot.edges.count, 1)
        XCTAssertEqual(snapshot.nodes.first { $0.id == note.id }?.degree, 1)
    }

    func testNoteLabelUsesDayOrFirstLineCappedAt40() {
        let day = Note(space: .personal, kind: .day, day: "2026-12-06", body: "text")
        let long = Note(
            space: .knowledge, kind: .note,
            body: "\n  " + String(repeating: "a", count: 60) + "\nsecond"
        )
        let snapshot = GraphSnapshot.build(graph: DiaryGraph(), notes: [day, long])
        XCTAssertEqual(snapshot.nodes.first { $0.id == day.id }?.label, "2026-12-06")
        XCTAssertEqual(snapshot.nodes.first { $0.id == long.id }?.label.count, 40)
    }

    func testMentionsOfUnknownNodesAreDropped() {
        let note = Note(space: .knowledge, kind: .note, body: "x")
        let graph = DiaryGraph(mentions: [Mention(entityID: UUID(), noteID: note.id, paragraph: 0)])
        let snapshot = GraphSnapshot.build(graph: graph, notes: [note])
        XCTAssertTrue(snapshot.edges.isEmpty)
        XCTAssertEqual(snapshot.nodes.count, 1)
    }

    func testDuplicateIDsGiveOneNode() {
        let note = Note(space: .knowledge, kind: .note, body: "x")
        let entity = DiaryEntity(name: "A", kind: .topic)
        let graph = DiaryGraph(entities: [entity, entity])
        let snapshot = GraphSnapshot.build(graph: graph, notes: [note, note])
        XCTAssertEqual(snapshot.nodes.count, 2)
    }
}
