import AppKit
import MapKit
import SwiftUI
import WorldMap

/// the Map screen's detailed view (owner, 2026-11-30): Apple Maps, down to streets and buildings, for zooming into places
/// like the Bay Area where many head offices are close together. map tiles load from Apple, so this view is only on the
/// Map screen and only when the user picks "Detailed"; the globe on Live and the Summary stays offline
struct DetailedMapView: NSViewRepresentable {
    let lines: [MapLine]
    let start: MapStart
    /// what a line's count counts: connections or apps
    var unit = (one: "connection", many: "connections")

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView()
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
        // redraw only when something changed: the lines, their counts, or the start
        let signature = lines.map { "\($0.id):\($0.count)" }.joined(separator: ",") + "|\(start.point.latitude),\(start.point.longitude)"
        guard signature != c.signature else { return }
        c.signature = signature
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
        c.lines = [:]
        let from = CLLocationCoordinate2D(latitude: start.point.latitude, longitude: start.point.longitude)
        var bounds = MKMapRect.null
        for line in lines {
            let to = CLLocationCoordinate2D(latitude: line.to.latitude, longitude: line.to.longitude)
            // the shortest path over the Earth, drawn curved on the flat map
            let path = MKGeodesicPolyline(coordinates: [from, to], count: 2)
            // the line rides along by id: MKGeodesicPolyline is made by a factory, so a subclass's own stored properties are
            // never set up (a subclass with `var line` crashed when freed)
            path.title = line.id
            c.lines[line.id] = line
            map.addOverlay(path)
            bounds = bounds.union(path.boundingMapRect)
            let office = OfficeAnnotation(line: line, unit: unit)
            map.addAnnotation(office)
        }
        let me = MKPointAnnotation()
        me.coordinate = from
        me.title = start.isDefault ? "Default location: Colorado Springs" : "Your area (rounded to about 10 km)"
        map.addAnnotation(me)
        // the first time, show every line; after that the view stays where the user put it
        if !c.fitted, !bounds.isNull {
            map.setVisibleMapRect(bounds, edgePadding: NSEdgeInsets(top: 40, left: 40, bottom: 40, right: 40), animated: false)
            c.fitted = true
        }
    }

    final class OfficeAnnotation: NSObject, MKAnnotation {
        let line: MapLine
        let coordinate: CLLocationCoordinate2D
        let title: String?
        let subtitle: String?

        init(line: MapLine, unit: (one: String, many: String)) {
            self.line = line
            coordinate = CLLocationCoordinate2D(latitude: line.to.latitude, longitude: line.to.longitude)
            title = line.companies.joined(separator: ", ")
            subtitle = [line.city.isEmpty ? nil : line.city, line.count == 1 ? "1 \(unit.one)" : "\(line.count) \(unit.many)"]
                .compactMap { $0 }.joined(separator: " · ")
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var signature = ""
        /// the line each drawn path stands for, by its id (the path's title)
        var lines: [String: MapLine] = [:]
        var fitted = false
        var unit = (one: "connection", many: "connections")
        private let orange = NSColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1)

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
                let size = 10 + 8 * office.line.level
                view.image = dot(size: size, color: orange)
                view.canShowCallout = true
                return view
            }
            let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
            view.image = dot(size: 14, color: NSColor(red: 0.40, green: 0.80, blue: 1.0, alpha: 1))
            view.canShowCallout = true
            return view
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
