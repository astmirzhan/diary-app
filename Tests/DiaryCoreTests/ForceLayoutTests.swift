import XCTest
import CoreGraphics
@testable import DiaryCore

final class ForceLayoutTests: XCTestCase {
    private func randomSnapshot(nodes n: Int, edges m: Int, seed: UInt64) -> GraphSnapshot {
        var rng = SplitMix64(seed: seed)
        let ids = (0..<n).map { _ in UUID() }
        var pairs = Set<[Int]>()
        while pairs.count < m {
            let a = Int(rng.next() % UInt64(n)), b = Int(rng.next() % UInt64(n))
            if a != b { pairs.insert([min(a, b), max(a, b)]) }
        }
        var degree = [Int](repeating: 0, count: n)
        for p in pairs { degree[p[0]] += 1; degree[p[1]] += 1 }
        let nodes = (0..<n).map {
            GraphNode(id: ids[$0], label: "n\($0)", kind: .entity(.topic), degree: degree[$0])
        }
        let edges = pairs.sorted { $0.lexicographicallyPrecedes($1) }
            .map { GraphEdge(from: ids[$0[0]], to: ids[$0[1]]) }
        return GraphSnapshot(nodes: nodes, edges: edges)
    }

    func testLayoutIsDeterministicForSeed() {
        let snapshot = randomSnapshot(nodes: 60, edges: 90, seed: 1)
        let a = ForceLayout(snapshot: snapshot, seed: 42)
        let b = ForceLayout(snapshot: snapshot, seed: 42)
        let c = ForceLayout(snapshot: snapshot, seed: 43)
        a.step(count: 50); b.step(count: 50); c.step(count: 50)
        XCTAssertEqual(a.positions, b.positions)
        XCTAssertNotEqual(a.positions, c.positions)
    }

    func testConnectedNodesEndCloserThanUnconnected() {
        let ids = (0..<20).map { _ in UUID() }
        let nodes = ids.map { GraphNode(id: $0, label: "", kind: .note, degree: 1) }
        let edges = stride(from: 0, to: 20, by: 2).map { GraphEdge(from: ids[$0], to: ids[$0 + 1]) }
        let layout = ForceLayout(snapshot: GraphSnapshot(nodes: nodes, edges: edges), seed: 7)
        layout.step(count: 300)
        func dist(_ i: Int, _ j: Int) -> Double {
            let p = layout.positions[ids[i]]!, q = layout.positions[ids[j]]!
            return Double(hypot(p.x - q.x, p.y - q.y))
        }
        var linked = [Double](), other = [Double]()
        for i in 0..<20 { for j in (i + 1)..<20 {
            if i % 2 == 0 && j == i + 1 { linked.append(dist(i, j)) } else { other.append(dist(i, j)) }
        } }
        let l = linked.reduce(0, +) / Double(linked.count)
        let o = other.reduce(0, +) / Double(other.count)
        XCTAssertLessThan(l, o)
    }

    func testPinnedNodeStaysAtPoint() {
        let snapshot = randomSnapshot(nodes: 30, edges: 40, seed: 3)
        let layout = ForceLayout(snapshot: snapshot, seed: 1)
        let id = snapshot.nodes[0].id
        layout.pin(id, at: CGPoint(x: 500, y: -500))
        layout.step(count: 20)
        XCTAssertEqual(layout.positions[id], CGPoint(x: 500, y: -500))
        layout.pin(id, at: nil)
        layout.step(count: 20)
        XCTAssertNotEqual(layout.positions[id], CGPoint(x: 500, y: -500))
    }

    func testUpdateKeepsExistingPositions() {
        let snapshot = randomSnapshot(nodes: 30, edges: 40, seed: 5)
        let layout = ForceLayout(snapshot: snapshot, seed: 2)
        layout.step(count: 100)
        let before = layout.positions
        let removed = snapshot.nodes[0].id
        let anchor = snapshot.nodes[1].id
        let added = GraphNode(id: UUID(), label: "new", kind: .note, degree: 1)
        let lonely = GraphNode(id: UUID(), label: "lonely", kind: .note, degree: 0)
        let next = GraphSnapshot(
            nodes: Array(snapshot.nodes.dropFirst()) + [added, lonely],
            edges: snapshot.edges.filter { $0.from != removed && $0.to != removed }
                + [GraphEdge(from: added.id, to: anchor)]
        )
        layout.update(snapshot: next)
        XCTAssertNil(layout.positions[removed])
        for node in snapshot.nodes.dropFirst() {
            XCTAssertEqual(layout.positions[node.id], before[node.id])
        }
        let p = layout.positions[added.id]!, q = before[anchor]!
        XCTAssertLessThan(hypot(p.x - q.x, p.y - q.y), 40)
        XCTAssertNotNil(layout.positions[lonely.id])
        XCTAssertFalse(layout.isSettled)
        layout.step(count: 5) // keeps running on the new node set
        XCTAssertEqual(layout.positions.count, 31)
    }

    func testBarnesHutCloseToBruteForce() {
        let layout = ForceLayout(snapshot: randomSnapshot(nodes: 200, edges: 300, seed: 11), seed: 4)
        layout.step(count: 20)
        let approx = layout.barnesHutRepulsion(), exact = layout.bruteForceRepulsion()
        var errSq = 0.0, refSq = 0.0
        for i in 0..<exact.count {
            let ex = Double(approx[i].x - exact[i].x), ey = Double(approx[i].y - exact[i].y)
            errSq += ex * ex + ey * ey
            refSq += Double(exact[i].x * exact[i].x + exact[i].y * exact[i].y)
        }
        let relative = (errSq / refSq).squareRoot()
        XCTAssertLessThan(relative, 0.10, "relative RMS force error \(relative)")
    }

    func testNonFinitePinIsIgnoredAndCoincidentNodesStayFinite() {
        let ids = (0..<5).map { _ in UUID() }
        let nodes = ids.map { GraphNode(id: $0, label: "", kind: .note, degree: 0) }
        let layout = ForceLayout(snapshot: GraphSnapshot(nodes: nodes, edges: []), seed: 1)
        layout.pin(ids[0], at: CGPoint(x: CGFloat.nan, y: 0))
        layout.pin(ids[1], at: CGPoint(x: 10, y: 10))
        for id in ids.dropFirst(2) { layout.pin(id, at: CGPoint(x: 10, y: 10)) }
        layout.pin(ids[1], at: nil)
        layout.step(count: 50)
        for p in layout.positions.values {
            XCTAssertTrue(p.x.isFinite && p.y.isFinite)
        }
    }

    func testEmptyAndSingleNodeSnapshotsDoNotCrash() {
        ForceLayout(snapshot: GraphSnapshot(nodes: [], edges: []), seed: 1).step(count: 5)
        let node = GraphNode(id: UUID(), label: "a", kind: .note, degree: 0)
        let layout = ForceLayout(snapshot: GraphSnapshot(nodes: [node], edges: []), seed: 1)
        layout.step(count: 5)
        XCTAssertNotNil(layout.positions[node.id])
    }

    func testThreeThousandNodesStepUnder30ms() throws {
        #if DEBUG
        throw XCTSkip("Performance budget is only asserted in release builds")
        #else
        let layout = ForceLayout(snapshot: randomSnapshot(nodes: 3000, edges: 6000, seed: 9), seed: 1)
        layout.step(count: 3) // warm up
        var worst = 0.0, total = 0.0
        let runs = 10
        for _ in 0..<runs {
            let t0 = DispatchTime.now().uptimeNanoseconds
            layout.step(count: 1)
            let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9
            worst = max(worst, dt); total += dt
        }
        print("ForceLayout 3000n/6000e step: avg \(total / Double(runs) * 1000) ms, worst \(worst * 1000) ms")
        XCTAssertLessThan(total / Double(runs), 0.03)
        #endif
    }
}
