import AppKit
import MapKit
import QuartzCore
import SwiftUI
import WorldMap

/// the detailed map (owner, 2026-11-30): Apple Maps, down to streets and buildings, on Live, the Summary and the Map
/// screen, each with a Detailed / Globe switch. map tiles load from Apple, so Apple sees the areas viewed; the globe is
/// Tattle's own offline drawing. updated in place, never rebuilt: live refreshes come every half second
struct DetailedMapView: NSViewRepresentable {
    let lines: [MapLine]
    let start: MapStart
    /// what a line's count counts: connections or apps
    var unit = (one: "connection", many: "connections")
    /// live only: connections as they happen, each pulses its head office dot
    var events: [(id: String, time: Date)] = []
    /// live only: glide to take in new lines, unless the user moved the map in the last `userHold` seconds
    var follow = false

    static let userHold: TimeInterval = 10

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MKMapView {
        let map = HoverMapView()
        // hover: macOS tooltips did not fire on map dots, so the pointer is tracked and the nearest dot's popover shown
        map.onHover = { [weak map, coordinator = context.coordinator] point in
            guard let map else { return }
            coordinator.hover(at: point, in: map)
        }
        map.delegate = context.coordinator
        map.appearance = NSAppearance(named: .darkAqua)
        // no shops, restaurants or landmarks: the head offices are the points of interest here
        map.pointOfInterestFilter = .excludingAll
        map.showsZoomControls = true
        map.showsCompass = true
        map.showsScale = false
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.unit = unit
        let from = CLLocationCoordinate2D(latitude: start.point.latitude, longitude: start.point.longitude)

        // the start: one dot, moved if the start changes (location arriving after the default)
        if c.startKey != "\(from.latitude),\(from.longitude)" {
            c.startKey = "\(from.latitude),\(from.longitude)"
            map.removeOverlays(map.overlays)
            c.paths = [:]
            c.drawnCounts = [:]
            if let me = c.me { map.removeAnnotation(me) }
            let me = MKPointAnnotation()
            me.coordinate = from
            map.addAnnotation(me)
            c.me = me
        }
        c.me?.title = start.isDefault ? "Default location: Colorado Springs" : "Your area (rounded to about 10 km)"

        // lines: added once, redrawn only when their count changes; removed when gone (a new capture)
        let now = Set(lines.map(\.id))
        for id in Array(c.paths.keys) where !now.contains(id) {
            if let path = c.paths.removeValue(forKey: id) { map.removeOverlay(path) }
            if let office = c.offices.removeValue(forKey: id) { map.removeAnnotation(office) }
            c.drawnCounts[id] = nil
        }
        var added = false
        for line in lines {
            c.lines[line.id] = line
            if c.drawnCounts[line.id] != line.count {
                if let old = c.paths[line.id] { map.removeOverlay(old) } else { added = true }
                // the shortest path over the Earth, drawn curved; it carries its line by id (MKGeodesicPolyline is made by a
                // factory, so a subclass's own stored properties are never set up: a subclass crashed when freed)
                let path = MKGeodesicPolyline(coordinates: [from, CLLocationCoordinate2D(latitude: line.to.latitude, longitude: line.to.longitude)], count: 2)
                path.title = line.id
                map.addOverlay(path)
                c.paths[line.id] = path
                c.drawnCounts[line.id] = line.count
            }
            if let office = c.offices[line.id] {
                office.update(line: line, unit: unit)
                if let view = map.view(for: office) { view.image = c.officeImage(level: line.level) }
            } else {
                let office = OfficeAnnotation(line: line, unit: unit)
                map.addAnnotation(office)
                c.offices[line.id] = office
            }
        }

        // the first time, show every line; live, glide to take in new ones unless the user moved the map lately
        let everything = c.paths.values.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
        let padding = NSEdgeInsets(top: 50, left: 50, bottom: 50, right: 50)
        if !c.fitted, !everything.isNull {
            // a map not laid out yet has no size and ignores the fit: try again once it has one
            if map.bounds.width > 10, map.bounds.height > 10 {
                c.programmatic = true
                map.setVisibleMapRect(everything, edgePadding: padding, animated: false)
                c.fitted = true
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak map] in
                    guard let map, !c.fitted, map.bounds.width > 10 else { return }
                    c.programmatic = true
                    map.setVisibleMapRect(everything, edgePadding: padding, animated: false)
                    c.fitted = true
                }
            }
        } else if follow, added, !everything.isNull, Date().timeIntervalSince(c.lastUserMove) > Self.userHold,
                  !map.visibleMapRect.contains(everything) {
            c.programmatic = true
            map.setVisibleMapRect(everything, edgePadding: padding, animated: true)
        }

        // demo screenshots only: open the named company's popover, to check it draws without clicking
        if AppModel.isDemoRun, let name = ProcessInfo.processInfo.environment["TATTLE_DEMO_SELECT"], !c.demoSelected,
           let office = c.offices.values.first(where: { $0.line.companies.contains(name) }) {
            c.demoSelected = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { map.selectAnnotation(office, animated: false) }
        }

        // a pulse on the head office for every connection seen since the last update
        for event in events where event.time > c.lastPulse && event.time <= Date().addingTimeInterval(0.6) {
            if let office = c.offices[event.id], let view = map.view(for: office) { c.pulse(view) }
        }
        if let newest = events.map(\.time).max(), newest > c.lastPulse { c.lastPulse = newest }
    }

    final class OfficeAnnotation: NSObject, MKAnnotation {
        private(set) var line: MapLine
        let coordinate: CLLocationCoordinate2D
        @objc dynamic var title: String?
        @objc dynamic var subtitle: String?

        init(line: MapLine, unit: (one: String, many: String)) {
            self.line = line
            coordinate = CLLocationCoordinate2D(latitude: line.to.latitude, longitude: line.to.longitude)
            super.init()
            update(line: line, unit: unit)
        }

        func update(line: MapLine, unit: (one: String, many: String)) {
            self.line = line
            let text = line.companies.joined(separator: ", ")
            if title != text { title = text }
            let sub = [line.city.isEmpty ? nil : line.city, line.count == 1 ? "1 \(unit.one)" : "\(line.count) \(unit.many)"]
                .compactMap { $0 }.joined(separator: " · ")
            if subtitle != sub { subtitle = sub }
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        /// the line each drawn path stands for, by its id (the path's title)
        var lines: [String: MapLine] = [:]
        var paths: [String: MKGeodesicPolyline] = [:]
        var offices: [String: OfficeAnnotation] = [:]
        var drawnCounts: [String: Int] = [:]
        var me: MKPointAnnotation?
        var startKey = ""
        var fitted = false
        var unit = (one: "connection", many: "connections")
        var lastPulse = Date.distantPast
        /// when the user last moved the map; a move Tattle makes itself is not counted
        var lastUserMove = Date.distantPast
        var programmatic = false
        var demoSelected = false
        private let orange = NSColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1)

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            if programmatic { programmatic = false } else if fitted { lastUserMove = Date() }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            let renderer = MKPolylineRenderer(overlay: overlay)
            let line = (overlay as? MKPolyline)?.title.flatMap { lines[$0] }
            renderer.strokeColor = orange.withAlphaComponent(line?.opacity ?? 0.6)
            renderer.lineWidth = (line?.width ?? 1) + 0.5
            renderer.lineCap = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let office = annotation as? OfficeAnnotation {
                let view = MKAnnotationView(annotation: office, reuseIdentifier: nil)
                view.image = officeImage(level: office.line.level)
                // hover or click: a small popover with the companies (owner, 2026-11-30; `hover(at:in:)` and `didSelect`).
                // MapKit's own callout did not draw on macOS and macOS tooltips did not fire on the dots, so both are off
                view.canShowCallout = false
                view.wantsLayer = true
                return view
            }
            let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
            view.image = dot(size: 14, color: NSColor(red: 0.40, green: 0.80, blue: 1.0, alpha: 1))
            view.canShowCallout = true
            view.canShowCallout = false
            return view
        }

        private var popover: NSPopover?
        /// the dot the pointer rests on; its popover closes when the pointer leaves it
        private var hovered: MKAnnotation?

        /// the pointer moved over the map (nil: it left): show the popover of a dot within 12 points, close it otherwise
        func hover(at point: NSPoint?, in map: MKMapView) {
            var nearest: (annotation: MKAnnotation, distance: CGFloat)?
            if let point {
                for annotation in map.annotations {
                    let p = map.convert(annotation.coordinate, toPointTo: map)
                    let d = hypot(p.x - point.x, p.y - point.y)
                    if d < 12, d < (nearest?.distance ?? .infinity) { nearest = (annotation, d) }
                }
            }
            if let found = nearest?.annotation {
                guard found !== hovered else { return }
                hovered = found
                if let view = map.view(for: found) { show(for: view, closesOnClickOutside: false) }
            } else if hovered != nil {
                hovered = nil
                popover?.close()
            }
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            hovered = view.annotation
            show(for: view, closesOnClickOutside: true)
            // deselect, so a second click on the same dot opens it again
            DispatchQueue.main.async { mapView.deselectAnnotation(view.annotation, animated: false) }
        }

        private func show(for view: MKAnnotationView, closesOnClickOutside: Bool) {
            popover?.close()
            let text: [String]
            if let office = view.annotation as? OfficeAnnotation {
                text = [office.title, office.subtitle].compactMap { $0 }
            } else {
                text = [view.annotation?.title ?? nil].compactMap { $0 }
            }
            guard !text.isEmpty else { return }
            let pop = NSPopover()
            // a hover popover must not take clicks away from the map; a clicked one closes on the next click elsewhere
            pop.behavior = closesOnClickOutside ? .transient : .applicationDefined
            pop.contentViewController = NSHostingController(rootView:
                VStack(alignment: .leading, spacing: 3) {
                    Text(text[0]).font(.callout.bold())
                    ForEach(text.dropFirst(), id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(10)
                .frame(maxWidth: 280, alignment: .leading))
            pop.animates = false
            pop.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)
            popover = pop
        }

        func officeImage(level: Double) -> NSImage { dot(size: 10 + 8 * level, color: orange) }

        /// a ring that grows and fades from the dot, like the sparks on the globe arriving
        func pulse(_ view: NSView) {
            view.wantsLayer = true
            guard let layer = view.layer else { return }
            let ring = CAShapeLayer()
            let size = max(view.bounds.width, 10)
            ring.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: size, height: size), transform: nil)
            ring.frame = view.bounds
            ring.fillColor = nil
            ring.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
            ring.lineWidth = 2
            layer.addSublayer(ring)
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1
            grow.toValue = 3
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            let group = CAAnimationGroup()
            group.animations = [grow, fade]
            group.duration = 0.8
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            group.isRemovedOnCompletion = true
            CATransaction.begin()
            CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
            ring.add(group, forKey: "pulse")
            ring.opacity = 0
            CATransaction.commit()
        }

        private func dot(size: Double, color: NSColor) -> NSImage {
            NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
                color.withAlphaComponent(0.35).setFill()
                NSBezierPath(ovalIn: rect).fill()
                color.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: size * 0.25, dy: size * 0.25)).fill()
                return true
            }
        }
    }
}

/// a map with the Detailed (Apple Maps) / Globe switch, opening on Detailed (owner, 2026-11-30). demo runs open on the
/// globe unless TATTLE_DEMO_DETAILED=1, so screenshots load nothing from Apple by accident
struct SwitchableMap<Globe: View>: View {
    let detailed: () -> DetailedMapView
    let globe: () -> Globe
    let start: MapStart
    let notes: [String]
    @State private var showDetailed = SwitchableMap.opensDetailed
    @State private var showNotes = false

    static var opensDetailed: Bool {
        AppModel.isDemoRun ? ProcessInfo.processInfo.environment["TATTLE_DEMO_DETAILED"] == "1" : true
    }

    var body: some View {
        Group {
            if showDetailed {
                detailed()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(alignment: .topTrailing) { info.padding(10) }
                    // top left: the bottom left holds Apple's Maps logo and Legal link, which must stay visible
                    .overlay(alignment: .topLeading) {
                        if start.isDefault {
                            Text("Default location").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(.black.opacity(0.55))).foregroundStyle(.white).padding(12)
                        }
                    }
            } else {
                globe()
            }
        }
        .overlay(alignment: .top) {
            Picker("", selection: $showDetailed) {
                Text("Detailed").tag(true)
                Text("Globe").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
            .padding(.top, 10)
        }
    }

    private var info: some View {
        Button { showNotes.toggle() } label: { Image(systemName: "info.circle").font(.title3) }
            .buttonStyle(.borderless)
            .foregroundStyle(.white.opacity(0.85))
            .help("About this map")
            .popover(isPresented: $showNotes, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(notes + [MapText.appleMaps], id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                }
                .font(.callout)
                .padding(14)
                .frame(width: 340, alignment: .leading)
            }
    }
}

/// an MKMapView that reports where the pointer is, for hover popovers
final class HoverMapView: MKMapView {
    var onHover: ((NSPoint?) -> Void)?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onHover?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(nil)
    }
}
