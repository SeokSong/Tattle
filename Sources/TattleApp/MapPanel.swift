import SwiftUI
import WorldMap

/// the company map as placed in the app (Milestone 4, Part 4): on top of Live and the Summary, and on the Map screen
struct MapPanel: View {
    enum Mode: Equatable {
        /// follows a capture: the camera rules and a spark for every connection. the user can also turn and zoom it; the
        /// camera then leaves the view alone until `userHold` seconds after the last input (owner, 2026-11-25)
        case live
        /// the Summary: one near-to-far replay, then still
        case replay
        /// the Map screen: drag to turn, pinch or the buttons to zoom, hover a head office for its companies
        case interactive
    }

    let mode: Mode
    let lines: MapLines
    let start: MapStart
    var firstSeen: [String: Date] = [:]
    var events: [(id: String, time: Date)] = []
    /// connections (live) or companies (Summary) that cannot be drawn
    var notDrawnText: String?
    /// how to turn and zoom, under a live map
    var controlsText: String?
    /// what a line's count counts: connections (live) or apps (the Summary)
    var unit = (one: "connection", many: "connections")

    /// where the user turned and zoomed the globe to. only a drag, pinch or zoom button sets it
    @State private var camera: GlobeCamera?
    /// what the frames move, kept in a reference so a frame can update it while it draws
    @State private var motion = GlobeMotion()
    @State private var replayStarted = Date()
    /// the Map screen: where the user turned the globe to, and the zoom
    @State private var dragFrom: GlobeCamera?
    @State private var hover: CGPoint?
    @State private var showNotes = false
    /// the last drag, pinch or zoom button on a live map. no scroll-to-zoom: an app-wide scroll monitor took the
    /// tables' scrolling under a live map for zooming and kept the camera from following (owner's test 2026-11-25)
    @State private var lastInput: Date?
    /// how long a live map stays where the user put it before it follows connections again (owner, 2026-11-25)
    static let userHold: TimeInterval = 10
    /// the user can turn and zoom every map but the Summary's replay
    private var takesInput: Bool { mode != .replay }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                TimelineView(.animation(paused: mode == .interactive && dragFrom == nil && hover == nil)) { context in
                    let now = context.date
                    let shown = frame(now: now)
                    GlobeView(centre: shown.camera.centre, zoom: shown.camera.zoom, lines: lines.lines, start: start.point,
                              progress: shown.progress, activity: shown.activity)
                        .overlay(alignment: .topLeading) { hoverLabel(size: geo.size, camera: shown.camera) }
                }
                .contentShape(Rectangle())
                .gesture(takesInput ? drag(size: geo.size) : nil)
                .gesture(takesInput ? pinch : nil)
                // pointing at a head office names it on every map, the Summary's replay included (owner, 2026-11-30)
                .onContinuousHover { phase in
                    if case .active(let p) = phase { hover = p } else { hover = nil }
                }
                .overlay(alignment: .bottomTrailing) {
                    if takesInput { zoomButtons.padding(10) }
                }
                .overlay(alignment: .bottomLeading) {
                    if start.isDefault {
                        Text("Default location").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(.black.opacity(0.55))).foregroundStyle(.white).padding(10)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            // the notes behind an (i) on the map (owner, 2026-11-25: the text under the map took too much room)
            .overlay(alignment: .topTrailing) {
                Button { showNotes.toggle() } label: { Image(systemName: "info.circle").font(.title3) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(10)
                    .help("About this map")
                    .popover(isPresented: $showNotes, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(notes, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                        }
                        .font(.callout)
                        .padding(14)
                        .frame(width: 340, alignment: .leading)
                    }
            }
        }
        .onChange(of: lines.lines.count) { _ in if mode == .replay { replayStarted = Date() } }
    }

    /// what the (i) on the map says
    private var notes: [String] {
        [MapText.notServers, start.isDefault ? MapText.defaultStart : nil, notDrawnText, controlsText].compactMap { $0 }
    }

    /// the camera and the line state for one frame
    private func frame(now: Date) -> (camera: GlobeCamera, progress: [String: Double], activity: [LineActivity]) {
        let dt = motion.lastFrame.map { min(0.1, now.timeIntervalSince($0)) } ?? 0
        var progress: [String: Double] = [:], activity: [LineActivity] = [], target: GlobeCamera
        // the user's own view is applied as it is, never eased
        var direct = mode == .interactive
        switch mode {
        case .live where lastInput.map { now.timeIntervalSince($0) < Self.userHold } ?? false:
            // the user is looking around: the view stays where they put it; lines and sparks go on
            progress = firstSeen.mapValues { min(1, max(0, now.timeIntervalSince($0) / 0.4)) }
            activity = events.map { LineActivity(lineID: $0.id, age: now.timeIntervalSince($0.time)) }
            target = camera ?? userBase
            direct = true
            motion.aim = target
        case .live:
            progress = firstSeen.mapValues { min(1, max(0, now.timeIntervalSince($0) / 0.4)) }
            activity = events.map { LineActivity(lineID: $0.id, age: now.timeIntervalSince($0.time)) }
            let drawn = lines.lines.filter { (progress[$0.id] ?? 1) > 0 }
            if CameraDirector.isWorldView(drawn) {
                // the world view follows the latest connections; when it is quiet it holds still (owner, 2026-11-25)
                let byID = Dictionary(uniqueKeysWithValues: lines.lines.map { ($0.id, $0.to) })
                let recentIDs = Set(events.filter { let age = now.timeIntervalSince($0.time); return age >= 0 && age < CameraDirector.followSeconds }.map(\.id))
                if let follow = CameraDirector.follow(start: start.point, recent: recentIDs.compactMap { byID[$0] }) {
                    target = follow
                } else {
                    target = motion.aim ?? CameraDirector.target(start: start.point, lines: drawn)
                }
                motion.aim = target
            } else {
                target = CameraDirector.target(start: start.point, lines: drawn)
                motion.aim = nil
            }
        case .replay:
            let replay = Replay(lines: lines, start: start.point)
            let t = now.timeIntervalSince(replayStarted)
            progress = replay.progress(at: t)
            target = CameraDirector.target(start: start.point, lines: replay.started(at: t))
        case .interactive:
            target = camera ?? CameraDirector.target(start: start.point, lines: lines.lines)
        }
        let next = direct ? target : CameraDirector.step(from: motion.shown ?? target, to: target, seconds: dt)
        motion.shown = next
        motion.lastFrame = now
        return (next, progress, activity)
    }

    /// where a drag, pinch or zoom starts from: the view on screen
    private var userBase: GlobeCamera {
        motion.shown ?? camera ?? CameraDirector.target(start: start.point, lines: lines.lines)
    }

    // MARK: turning and zooming (the Map screen, and a live map)

    private func drag(size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let base = dragFrom ?? userBase
                if dragFrom == nil { dragFrom = base }
                lastInput = Date()
                // one view-width of drag turns the globe by the angle the view spans
                let radius = min(size.width, size.height) * base.zoom
                let dLon = -value.translation.width / radius * 180 / .pi
                let dLat = value.translation.height / radius * 180 / .pi
                camera = GlobeCamera(centre: GeoPoint(latitude: max(-85, min(85, base.centre.latitude + dLat)),
                                                      longitude: wrap(base.centre.longitude + dLon)), zoom: base.zoom)
            }
            .onEnded { _ in dragFrom = nil }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                let base = dragFrom ?? userBase
                if dragFrom == nil { dragFrom = base }
                lastInput = Date()
                camera = GlobeCamera(centre: base.centre, zoom: clampZoom(base.zoom * scale))
            }
            .onEnded { _ in dragFrom = nil }
    }

    private var zoomButtons: some View {
        HStack(spacing: 6) {
            Button { zoom(by: 1 / 1.4) } label: { Image(systemName: "minus.magnifyingglass") }
            Button { zoom(by: 1.4) } label: { Image(systemName: "plus.magnifyingglass") }
            Button {
                // back to the start (Map screen), or back to following connections now (Live)
                camera = nil
                lastInput = nil
            } label: { Label(mode == .live ? "Follow" : "Reset", systemImage: mode == .live ? "scope" : "arrow.counterclockwise") }
                .help(mode == .live ? "Follow new connections again now" : "Back to the starting view")
        }
        .buttonStyle(.bordered)
    }

    private func zoom(by factor: Double) {
        let base = userBase
        lastInput = Date()
        camera = GlobeCamera(centre: base.centre, zoom: clampZoom(base.zoom * factor))
    }

    private func clampZoom(_ z: Double) -> Double { max(CameraDirector.worldZoom, min(8, z)) }

    private func wrap(_ lon: Double) -> Double {
        var l = lon.truncatingRemainder(dividingBy: 360)
        if l > 180 { l -= 360 }
        if l < -180 { l += 360 }
        return l
    }

    /// on the Map screen: the city and companies of the head office under the pointer
    @ViewBuilder
    private func hoverLabel(size: CGSize, camera: GlobeCamera) -> some View {
        if let hover {
            let globe = Orthographic(centre: camera.centre, radius: min(size.width, size.height) * camera.zoom,
                                     originX: size.width / 2, originY: size.height / 2)
            let near = lines.lines.compactMap { line -> (MapLine, Double, CGPoint)? in
                guard let p = globe.project(line.to) else { return nil }
                let d = hypot(p.x - hover.x, p.y - hover.y)
                return d < 14 ? (line, d, CGPoint(x: p.x, y: p.y)) : nil
            }.min { $0.1 < $1.1 }
            if let (line, _, p) = near {
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.city.isEmpty ? "Head office" : line.city).font(.caption.bold())
                    Text(line.companies.joined(separator: ", ")).font(.caption)
                    Text(line.count == 1 ? "1 \(unit.one)" : "\(line.count) \(unit.many)").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(.regularMaterial))
                .frame(maxWidth: 260, alignment: .leading)
                .offset(x: min(p.x + 12, size.width - 270), y: max(0, p.y - 20))
                .allowsHitTesting(false)
            }
        }
    }
}

/// the globe's moving parts. a class, so drawing a frame can update them without changing SwiftUI state mid-draw
/// (they used to be set a moment later from the frame, which could undo a drag that had just begun)
private final class GlobeMotion {
    /// the camera on screen in the last frame
    var shown: GlobeCamera?
    /// the live world view's last aim: held when nothing happens, so a quiet moment never freezes a move half done
    var aim: GlobeCamera?
    var lastFrame: Date?
}
