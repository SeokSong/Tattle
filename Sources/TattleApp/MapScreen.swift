import SwiftUI
import WorldMap

/// the live map: observes the feed, so the Live screen's tables do not redraw with every spark. opens on Apple Maps with
/// the Detailed / Globe switch (owner, 2026-11-30)
struct LiveMap: View {
    @ObservedObject var feed: MapFeed
    let start: MapStart
    var mode: MapPanel.Mode = .live

    var body: some View {
        SwitchableMap(
            detailed: { DetailedMapView(lines: feed.live.lines, start: start, events: feed.events, follow: true) },
            globe: {
                MapPanel(mode: mode, lines: feed.live, start: start, firstSeen: feed.firstSeen, events: feed.events,
                         notDrawnText: MapText.notDrawn(feed.live.notDrawn), controlsText: mode == .live ? MapText.liveControls : nil)
            },
            start: start,
            notes: [MapText.notServers, start.isDefault ? MapText.defaultStart : nil, MapText.notDrawn(feed.live.notDrawn),
                    MapText.detailedControls].compactMap { $0 })
    }
}

/// the Summary's map, with the same switch: Apple Maps shows every line at once; the globe plays its near-to-far replay
struct SummaryMap: View {
    let lines: MapLines
    let notDrawn: Int
    let start: MapStart

    var body: some View {
        SwitchableMap(
            detailed: { DetailedMapView(lines: lines.lines, start: start, unit: ("app", "apps")) },
            globe: {
                MapPanel(mode: .replay, lines: lines, start: start, notDrawnText: MapText.notDrawnApps(notDrawn), unit: ("app", "apps"))
            },
            start: start,
            notes: [MapText.notServers, start.isDefault ? MapText.defaultStart : nil, MapText.notDrawnApps(notDrawn),
                    MapText.detailedControls].compactMap { $0 })
    }
}

/// the Map screen: follows the capture while one runs, otherwise shows the Summary; the user can turn and zoom it
/// (owner, 2026-11-25). opens on Apple Maps (owner, 2026-11-30)
struct MapScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.isCapturing ? "Map · this capture" : "Map · everything in the Summary").font(.headline).foregroundStyle(.secondary)
            if model.isCapturing {
                LiveMap(feed: model.mapFeed, start: model.mapStart, mode: .interactive)
            } else {
                let map = model.summaryMap
                SwitchableMap(
                    detailed: { DetailedMapView(lines: map.lines.lines, start: model.mapStart, unit: ("app", "apps")) },
                    globe: {
                        MapPanel(mode: .interactive, lines: map.lines, start: model.mapStart,
                                 notDrawnText: MapText.notDrawnApps(map.notDrawn), unit: ("app", "apps"))
                    },
                    start: model.mapStart,
                    notes: [MapText.notServers, model.mapStart.isDefault ? MapText.defaultStart : nil,
                            MapText.notDrawnApps(map.notDrawn), MapText.detailedControls].compactMap { $0 })
            }
        }
        .padding(16)
        .onAppear { if !model.isCapturing { model.refreshSummary() } }
    }
}
