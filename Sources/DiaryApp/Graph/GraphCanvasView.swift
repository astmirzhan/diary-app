import SwiftUI
import AppKit
import DiaryCore

/// Obsidian-like graph: grey dots, thin lines, labels under dots, pan / zoom / drag / click.
struct GraphCanvasView: View {
    let snapshot: GraphSnapshot
    let onOpen: (GraphNode) -> Void

    @StateObject private var model: Model
    @State private var tick = 0
    @State private var scale: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var hoveredID: UUID?
    @State private var hoverPoint: CGPoint?
    @State private var dragState: DragState?
    @State private var pinchBase: CGFloat?
    @State private var scrollMonitor: Any?

    private var layout: ForceLayout { model.layout }
    private var nodesByID: [UUID: GraphNode] { model.lookup.nodes }
    private var neighbours: [UUID: Set<UUID>] { model.lookup.neighbours }

    /// Built once, lazily, by `StateObject`; never republishes (the canvas redraws on `tick`).
    private final class Model: ObservableObject {
        let layout: ForceLayout
        var lookup: Lookup
        /// Resolved label text per node, filled on first draw and dropped with the snapshot.
        var labels: [UUID: GraphicsContext.ResolvedText] = [:]

        init(snapshot: GraphSnapshot) {
            layout = ForceLayout(snapshot: snapshot, seed: 1)
            lookup = Lookup(snapshot)
        }
    }

    private struct Lookup {
        var nodes: [UUID: GraphNode]
        var neighbours: [UUID: Set<UUID>]

        init(_ snapshot: GraphSnapshot) {
            nodes = Dictionary(snapshot.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            neighbours = [:]
            for edge in snapshot.edges {
                neighbours[edge.from, default: []].insert(edge.to)
                neighbours[edge.to, default: []].insert(edge.from)
            }
        }
    }

    private enum DragState {
        case pan(start: CGSize)
        case node(id: UUID)
    }

    private static let labelMinScale: CGFloat = 0.6
    private static let zoomRange: ClosedRange<CGFloat> = 0.15...6

    init(snapshot: GraphSnapshot, onOpen: @escaping (GraphNode) -> Void) {
        self.snapshot = snapshot
        self.onOpen = onOpen
        _model = StateObject(wrappedValue: Model(snapshot: snapshot))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Canvas { context, canvasSize in
                _ = tick // redraw whenever the layout moves
                draw(&context, size: canvasSize)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(size: size))
            .simultaneousGesture(magnifyGesture)
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    hoverPoint = point
                    if dragState == nil { hoveredID = node(at: point, size: size) }
                case .ended:
                    hoverPoint = nil
                    hoveredID = nil
                }
            }
            .onAppear { installScrollMonitor(size: size) }
            .onChange(of: size) { _, newSize in installScrollMonitor(size: newSize) }
            .onDisappear {
                removeScrollMonitor()
                if case .node(let id) = dragState { layout.pin(id, at: nil) }
                dragState = nil
            }
            .onChange(of: snapshot) { _, new in
                model.lookup = Lookup(new)
                model.labels.removeAll()
                layout.update(snapshot: new)
                if let id = hoveredID, model.lookup.nodes[id] == nil { hoveredID = nil }
                tick &+= 1
            }
            .task { await runLayout() }
        }
        .accessibilityLabel("Graph")
    }

    // MARK: - Layout loop

    @MainActor
    private func runLayout() async {
        while !Task.isCancelled {
            if layout.isSettled && dragState == nil {
                try? await Task.sleep(nanoseconds: 100_000_000)
                continue
            }
            layout.step(count: 1)
            tick &+= 1
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
    }

    // MARK: - Coordinates

    private func toScreen(_ p: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: p.x * scale + size.width / 2 + pan.width,
            y: p.y * scale + size.height / 2 + pan.height
        )
    }

    private func toWorld(_ p: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (p.x - size.width / 2 - pan.width) / scale,
            y: (p.y - size.height / 2 - pan.height) / scale
        )
    }

    private func radius(_ node: GraphNode) -> CGFloat {
        (3 + 2 * CGFloat(node.degree).squareRoot()) * min(max(scale, 0.5), 2)
    }

    private func node(at point: CGPoint, size: CGSize) -> UUID? {
        var best: (UUID, CGFloat)?
        for node in snapshot.nodes {
            guard let p = layout.positions[node.id] else { continue }
            let s = toScreen(p, size: size)
            let d = hypot(s.x - point.x, s.y - point.y)
            if d <= max(radius(node), 6), d < (best?.1 ?? .infinity) { best = (node.id, d) }
        }
        return best?.0
    }

    // MARK: - Drawing

    private func isLit(_ id: UUID) -> Bool {
        guard let hovered = hoveredID else { return true }
        return id == hovered || neighbours[hovered]?.contains(id) == true
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let positions = layout.positions
        let hovered = hoveredID
        let visible = CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40)

        var plain = Path(), lit = Path()
        for edge in snapshot.edges {
            guard let a = positions[edge.from], let b = positions[edge.to] else { continue }
            let pa = toScreen(a, size: size), pb = toScreen(b, size: size)
            if !visible.contains(pa) && !visible.contains(pb) { continue }
            let isIncident = hovered != nil && (edge.from == hovered || edge.to == hovered)
            if isIncident {
                lit.move(to: pa); lit.addLine(to: pb)
            } else {
                plain.move(to: pa); plain.addLine(to: pb)
            }
        }
        let faded = hovered != nil
        context.stroke(plain, with: .color(Theme.muted.opacity(faded ? 0.08 : 0.28)), lineWidth: 0.7)
        context.stroke(lit, with: .color(Theme.accent.opacity(0.7)), lineWidth: 1)

        let showLabels = scale >= Self.labelMinScale
        for node in snapshot.nodes {
            guard let p = positions[node.id] else { continue }
            let s = toScreen(p, size: size)
            guard visible.contains(s) else { continue }
            let r = radius(node)
            let on = isLit(node.id)
            let dot = CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2)
            let emphasis = node.id == hovered
            context.fill(
                Path(ellipseIn: dot),
                with: .color(nodeColor(node, emphasis: emphasis, lit: on))
            )
            if showLabels {
                var text: GraphicsContext.ResolvedText
                if let cached = model.labels[node.id] {
                    text = cached
                } else {
                    text = context.resolve(Text(node.label).font(.system(size: 10)))
                    model.labels[node.id] = text
                }
                text.shading = .color(Theme.ink.opacity(on ? 0.75 : 0.2))
                context.draw(text, at: CGPoint(x: s.x, y: s.y + r + 7), anchor: .center)
            }
        }
    }

    /// Entities in clay, notes in soft ink; the hovered node is drawn at full strength.
    private func nodeColor(_ node: GraphNode, emphasis: Bool, lit: Bool) -> Color {
        let base = node.kind == .note ? Theme.muted : Theme.accent
        if emphasis { return base }
        return base.opacity(lit ? 0.85 : 0.18)
    }

    // MARK: - Gestures

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragState == nil {
                    if let id = node(at: value.startLocation, size: size) {
                        dragState = .node(id: id)
                    } else {
                        dragState = .pan(start: pan)
                    }
                }
                switch dragState {
                case .pan(let start):
                    pan = CGSize(
                        width: start.width + value.translation.width,
                        height: start.height + value.translation.height
                    )
                case .node(let id):
                    layout.pin(id, at: toWorld(value.location, size: size))
                    hoveredID = id
                    tick &+= 1
                case nil:
                    break
                }
            }
            .onEnded { value in
                defer { dragState = nil }
                guard case .node(let id) = dragState else { return }
                layout.pin(id, at: nil)
                let moved = hypot(value.translation.width, value.translation.height)
                if moved < 3, let node = nodesByID[id] { onOpen(node) }
            }
    }

    private var magnifyGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let base = pinchBase ?? scale
                pinchBase = base
                scale = (base * value).clamped(to: Self.zoomRange)
            }
            .onEnded { _ in pinchBase = nil }
    }

    // MARK: - Scroll wheel zoom

    private func installScrollMonitor(size: CGSize) {
        removeScrollMonitor()
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard let anchor = hoverPoint else { return event }
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 6
            let factor = exp(delta * 0.01)
            zoom(by: factor, around: anchor, size: size)
            return nil
        }
    }

    private func removeScrollMonitor() {
        if let monitor = scrollMonitor { NSEvent.removeMonitor(monitor) }
        scrollMonitor = nil
    }

    /// Zooms while keeping the world point under `anchor` fixed.
    private func zoom(by factor: CGFloat, around anchor: CGPoint, size: CGSize) {
        let world = toWorld(anchor, size: size)
        scale = (scale * factor).clamped(to: Self.zoomRange)
        pan = CGSize(
            width: anchor.x - size.width / 2 - world.x * scale,
            height: anchor.y - size.height / 2 - world.y * scale
        )
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

#Preview("Random 500-node graph") {
    let ids = (0..<500).map { _ in UUID() }
    var rng = SystemRandomNumberGenerator()
    var edges: [GraphEdge] = []
    var degree = [Int](repeating: 0, count: ids.count)
    for i in 1..<ids.count {
        let j = Int.random(in: 0..<i, using: &rng)
        edges.append(GraphEdge(from: ids[i], to: ids[j]))
        degree[i] += 1; degree[j] += 1
    }
    let nodes = ids.enumerated().map { i, id in
        GraphNode(
            id: id, label: "Node \(i)",
            kind: i % 3 == 0 ? .note : .entity(.topic), degree: degree[i]
        )
    }
    return GraphCanvasView(snapshot: GraphSnapshot(nodes: nodes, edges: edges)) { _ in }
        .frame(width: 800, height: 600)
}
