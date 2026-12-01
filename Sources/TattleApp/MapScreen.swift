import SwiftUI
import WorldMap

/// the live map: observes the feed, so the Live screen's tables do not redraw with every spark
struct LiveMap: View {
    @ObservedObject var feed: MapFeed
    let start: MapStart
    var mode: MapPanel.Mode = .live

    var body: some View {
        MapPanel(mode: mode, lines: feed.live, start: start, firstSeen: feed.firstSeen, events: feed.events,
                 notDrawnText: MapText.notDrawn(feed.live.notDrawn), controlsText: mode == .live ? MapText.liveControls : nil)
    }
}

/// the Map screen: follows the capture while one runs, otherwise shows the Summary; the user can turn and zoom it
/// (owner, 2026-11-25: interaction only here)
struct MapScreen: View {
    @EnvironmentObject private var model: AppModel
    /// Detailed (Apple Maps: streets and buildings; tiles load from Apple) or Globe (offline, drawn by Tattle). opens on
    /// Detailed (owner, 2026-11-30: the switch was easy to miss and the globe cannot zoom to the street). demo runs open
    /// on the globe unless TATTLE_DEMO_DETAILED=1, so screenshots load nothing from Apple by accident
    @State private var detailed = AppModel.isDemoRun ? ProcessInfo.processInfo.environment["TATTLE_DEMO_DETAILED"] == "1" : true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.isCapturing ? "Map · this capture" : "Map · everything in the Summary").font(.headline).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $detailed) {
                    Text("Detailed").tag(true)
                    Text("Globe").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            if detailed {
                let lines = model.isCapturing ? model.mapFeed.live.lines : model.summaryMap.lines.lines
                DetailedLiveMap(feed: model.mapFeed, live: model.isCapturing, summaryLines: lines, start: model.mapStart)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("Detailed map from Apple Maps: its tiles load from Apple, which sees the areas you view. Nothing else is sent. Click a dot for its companies.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                if model.isCapturing {
                    LiveMap(feed: model.mapFeed, start: model.mapStart, mode: .interactive)
                } else {
                    let map = model.summaryMap
                    MapPanel(mode: .interactive, lines: map.lines, start: model.mapStart,
                             notDrawnText: MapText.notDrawnApps(map.notDrawn), unit: ("app", "apps"))
                }
                Text("Drag to turn the globe, pinch or use the buttons to zoom, point at a head office to see its companies. Detailed zooms down to the street.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .onAppear { if !model.isCapturing { model.refreshSummary() } }
    }
}

/// the detailed map, following the live feed while a capture runs
struct DetailedLiveMap: View {
    @ObservedObject var feed: MapFeed
    let live: Bool
    let summaryLines: [MapLine]
    let start: MapStart

    var body: some View {
        DetailedMapView(lines: live ? feed.live.lines : summaryLines, start: start,
                        unit: live ? ("connection", "connections") : ("app", "apps"))
    }
}
