import Foundation
import CoreGraphics

/// Small deterministic generator, so a seed always gives the same layout.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1).
    mutating func nextUnit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}

/// Force-directed layout: pairwise repulsion (Barnes-Hut quadtree), spring edges, weak centering.
/// Cools down like a simulated annealing: `alpha` decays from 1 and the layout settles.
public final class ForceLayout {
    public private(set) var positions: [UUID: CGPoint]

    /// True once the layout has cooled; a `pin` re-heats it.
    public var isSettled: Bool { alpha < Self.alphaMin }

    private static let alphaMin = 0.001
    private static let alphaDecay = 1 - pow(alphaMin, 1.0 / 300.0)
    private static let repulsion = 60.0
    private static let linkDistance = 40.0
    private static let linkStiffness = 0.06
    private static let gravity = 0.012
    private static let velocityDecay = 0.6
    private static let theta2 = 0.5625 // theta = 0.75, squared
    fileprivate static let minDistance2 = 1.0
    private static let maxSpeed = 60.0
    fileprivate static let maxDepth = 28

    private var ids: [UUID]
    private var edgeA: [Int]
    private var edgeB: [Int]
    private var rng: SplitMix64
    private var x: [Double]
    private var y: [Double]
    private var vx: [Double]
    private var vy: [Double]
    private var pinned: [Bool]
    private var indexByID: [UUID: Int]
    private var alpha = 1.0
    private var tree = Quadtree()

    public init(snapshot: GraphSnapshot, seed: UInt64) {
        let n = snapshot.nodes.count
        ids = snapshot.nodes.map(\.id)
        var index: [UUID: Int] = [:]
        for (i, id) in ids.enumerated() { index[id] = i }
        indexByID = index

        var a: [Int] = [], b: [Int] = []
        for edge in snapshot.edges {
            if let i = index[edge.from], let j = index[edge.to], i != j {
                a.append(i); b.append(j)
            }
        }
        edgeA = a
        edgeB = b

        var rng = SplitMix64(seed: seed)
        let radius = Self.linkDistance * (Double(n).squareRoot() + 1) * 0.6
        var xs = [Double](repeating: 0, count: n), ys = xs
        for i in 0..<n {
            let r = radius * rng.nextUnit().squareRoot()
            let theta = 2 * Double.pi * rng.nextUnit()
            xs[i] = r * cos(theta)
            ys[i] = r * sin(theta)
        }
        self.rng = rng
        x = xs; y = ys
        vx = [Double](repeating: 0, count: n)
        vy = vx
        pinned = [Bool](repeating: false, count: n)
        positions = [:]
        publish()
    }

    /// Fixes a node at `point` (dragging) or releases it when `point` is nil.
    public func pin(_ id: UUID, at point: CGPoint?) {
        guard let i = indexByID[id] else { return }
        if let point {
            guard point.x.isFinite, point.y.isFinite else { return }
            pinned[i] = true
            x[i] = Double(point.x); y[i] = Double(point.y)
            vx[i] = 0; vy[i] = 0
            alpha = max(alpha, 0.3)
            positions[id] = point
        } else {
            pinned[i] = false
        }
    }

    /// Adopts a new snapshot without a restart: surviving nodes keep position, velocity and pin;
    /// new nodes start next to a placed neighbour (else near the centre); removed nodes vanish.
    /// The layout re-heats to a moderate temperature.
    public func update(snapshot: GraphSnapshot) {
        let newIDs = snapshot.nodes.map(\.id)
        var newIndex: [UUID: Int] = [:]
        for (i, id) in newIDs.enumerated() { newIndex[id] = i }

        var a: [Int] = [], b: [Int] = []
        var adjacency = [[Int]](repeating: [], count: newIDs.count)
        for edge in snapshot.edges {
            if let i = newIndex[edge.from], let j = newIndex[edge.to], i != j {
                a.append(i); b.append(j)
                adjacency[i].append(j); adjacency[j].append(i)
            }
        }

        let n = newIDs.count
        var nx = [Double](repeating: 0, count: n), ny = nx, nvx = nx, nvy = nx
        var npinned = [Bool](repeating: false, count: n)
        var placed = [Bool](repeating: false, count: n)
        for i in 0..<n {
            if let old = indexByID[newIDs[i]] {
                nx[i] = x[old]; ny[i] = y[old]; nvx[i] = vx[old]; nvy[i] = vy[old]
                npinned[i] = pinned[old]
                placed[i] = true
            }
        }
        let spread = Self.linkDistance * 0.5
        for i in 0..<n where !placed[i] {
            let anchor = adjacency[i].first { placed[$0] }
            let theta = 2 * Double.pi * rng.nextUnit()
            let r = spread * (0.5 + 0.5 * rng.nextUnit())
            if let anchor {
                nx[i] = nx[anchor] + r * cos(theta)
                ny[i] = ny[anchor] + r * sin(theta)
            } else {
                nx[i] = r * cos(theta)
                ny[i] = r * sin(theta)
            }
            placed[i] = true
        }

        ids = newIDs; indexByID = newIndex
        edgeA = a; edgeB = b
        x = nx; y = ny; vx = nvx; vy = nvy; pinned = npinned
        alpha = max(alpha, 0.3)
        publish()
    }

    public func step(count: Int) {
        guard !ids.isEmpty, count > 0 else { return }
        for _ in 0..<count {
            guard alpha >= Self.alphaMin else { break }
            tick()
        }
        publish()
    }

    /// Repulsion on every node (before strength and alpha) from the Barnes-Hut tree. For tests.
    func barnesHutRepulsion() -> [CGPoint] {
        tree.build(x: x, y: y)
        return (0..<ids.count).map {
            let f = tree.force(on: $0, x: x[$0], y: y[$0], theta2: Self.theta2)
            return CGPoint(x: f.0, y: f.1)
        }
    }

    /// The same repulsion as an exact O(n^2) sum. For tests.
    func bruteForceRepulsion() -> [CGPoint] {
        (0..<ids.count).map { i in
            var fx = 0.0, fy = 0.0
            for j in 0..<ids.count where j != i {
                let dx = x[i] - x[j], dy = y[i] - y[j]
                let d2 = max(dx * dx + dy * dy, Self.minDistance2)
                fx += dx / d2; fy += dy / d2
            }
            return CGPoint(x: fx, y: fy)
        }
    }

    private func publish() {
        var result = [UUID: CGPoint](minimumCapacity: ids.count)
        for i in 0..<ids.count { result[ids[i]] = CGPoint(x: x[i], y: y[i]) }
        positions = result
    }

    private func tick() {
        let n = ids.count
        let a = alpha

        // Repulsion through the quadtree.
        tree.build(x: x, y: y)
        for i in 0..<n where !pinned[i] {
            let (fx, fy) = tree.force(on: i, x: x[i], y: y[i], theta2: Self.theta2)
            vx[i] += fx * Self.repulsion * a
            vy[i] += fy * Self.repulsion * a
        }

        // Springs.
        for e in 0..<edgeA.count {
            let i = edgeA[e], j = edgeB[e]
            var dx = x[j] - x[i], dy = y[j] - y[i]
            var d = (dx * dx + dy * dy).squareRoot()
            if d < 1e-6 { dx = 1e-3; dy = 0; d = 1e-3 }
            let f = (d - Self.linkDistance) / d * Self.linkStiffness * a
            let fx = dx * f, fy = dy * f
            if !pinned[i] { vx[i] += fx; vy[i] += fy }
            if !pinned[j] { vx[j] -= fx; vy[j] -= fy }
        }

        // Centering and integration.
        for i in 0..<n where !pinned[i] {
            vx[i] -= x[i] * Self.gravity * a
            vy[i] -= y[i] * Self.gravity * a
            vx[i] = min(max(vx[i] * Self.velocityDecay, -Self.maxSpeed), Self.maxSpeed)
            vy[i] = min(max(vy[i] * Self.velocityDecay, -Self.maxSpeed), Self.maxSpeed)
            x[i] += vx[i]
            y[i] += vy[i]
        }
        alpha -= alpha * Self.alphaDecay
    }
}

/// Barnes-Hut quadtree in flat arrays; rebuilt every step without reallocating.
private struct Quadtree {
    private var cx: [Double] = [], cy: [Double] = [], half: [Double] = []
    private var mass: [Double] = [], sumX: [Double] = [], sumY: [Double] = []
    private var body: [Int32] = []
    private var child: [Int32] = [] // 4 per cell, -1 when absent
    private var hasChildren: [Bool] = []
    private var stack: [Int32] = []
    private var count = 0

    mutating func build(x: [Double], y: [Double]) {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        for i in 0..<x.count {
            minX = min(minX, x[i]); maxX = max(maxX, x[i])
            minY = min(minY, y[i]); maxY = max(maxY, y[i])
        }
        count = 0
        let h = max(maxX - minX, maxY - minY) / 2 + 1
        _ = newCell(cx: (minX + maxX) / 2, cy: (minY + maxY) / 2, half: h)
        for i in 0..<x.count { insert(i, x[i], y[i], x, y) }
    }

    private mutating func newCell(cx px: Double, cy py: Double, half h: Double) -> Int {
        let c = count
        count += 1
        if c == cx.count {
            cx.append(px); cy.append(py); half.append(h)
            mass.append(0); sumX.append(0); sumY.append(0)
            body.append(-1); hasChildren.append(false)
            child.append(contentsOf: [-1, -1, -1, -1])
        } else {
            cx[c] = px; cy[c] = py; half[c] = h
            mass[c] = 0; sumX[c] = 0; sumY[c] = 0
            body[c] = -1; hasChildren[c] = false
            for k in 0..<4 { child[c * 4 + k] = -1 }
        }
        return c
    }

    private func quadrant(_ c: Int, _ px: Double, _ py: Double) -> Int {
        (px >= cx[c] ? 1 : 0) | (py >= cy[c] ? 2 : 0)
    }

    private mutating func childCell(of c: Int, quadrant q: Int) -> Int {
        let existing = Int(child[c * 4 + q])
        if existing >= 0 { return existing }
        let h = half[c] / 2
        let made = newCell(
            cx: cx[c] + ((q & 1) == 1 ? h : -h),
            cy: cy[c] + ((q & 2) == 2 ? h : -h),
            half: h
        )
        child[c * 4 + q] = Int32(made)
        return made
    }

    private mutating func insert(_ b: Int, _ px: Double, _ py: Double, _ xs: [Double], _ ys: [Double]) {
        var c = 0
        var depth = 0
        while true {
            mass[c] += 1; sumX[c] += px; sumY[c] += py
            if !hasChildren[c] {
                if body[c] < 0 { body[c] = Int32(b); return }
                if depth >= ForceLayout.maxDepth { return } // coincident points stay aggregated in one leaf
                let old = Int(body[c])
                body[c] = -1
                hasChildren[c] = true
                let oc = childCell(of: c, quadrant: quadrant(c, xs[old], ys[old]))
                body[oc] = Int32(old)
                mass[oc] = 1; sumX[oc] = xs[old]; sumY[oc] = ys[old]
            }
            c = childCell(of: c, quadrant: quadrant(c, px, py))
            depth += 1
        }
    }

    /// Sum of (p_i - p_other) / d^2 over all other bodies (unit repulsion strength).
    mutating func force(on i: Int, x px: Double, y py: Double, theta2: Double) -> (Double, Double) {
        var fx = 0.0, fy = 0.0
        stack.removeAll(keepingCapacity: true)
        stack.append(0)
        while let top = stack.popLast() {
            let c = Int(top)
            let m = mass[c]
            if m == 0 { continue }
            if !hasChildren[c] && Int(body[c]) == i && m == 1 { continue }
            let comX = sumX[c] / m, comY = sumY[c] / m
            var dx = px - comX, dy = py - comY
            var d2 = dx * dx + dy * dy
            let size = half[c] * 2
            let containsSelf = abs(px - cx[c]) <= half[c] && abs(py - cy[c]) <= half[c]
            if !hasChildren[c] || (!containsSelf && size * size < theta2 * d2) {
                if d2 < 1e-6 {
                    // Deterministic nudge for exactly coincident points.
                    dx = Double(i % 7 + 1) * 0.1; dy = Double(i % 5 + 1) * 0.1
                    d2 = dx * dx + dy * dy
                }
                let f = m / max(d2, ForceLayout.minDistance2)
                fx += dx * f; fy += dy * f
            } else {
                for k in 0..<4 {
                    let ch = child[c * 4 + k]
                    if ch >= 0 { stack.append(ch) }
                }
            }
        }
        return (fx, fy)
    }
}
