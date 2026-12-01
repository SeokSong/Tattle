# App

**Status:** Working prototype (2026-11-17). Connect → admin password → Live → Stop → Sessions all verified on the phone (35,577 packets / 446 flows in one run). Stop ends tcpdump with KILL after ~2 s by design (see [CAPTURE.md](CAPTURE.md)). Milestone 2 additions (categories, hostname sources, link-loss handling) are described below and in [CAPTURE.md](CAPTURE.md). In Milestone 2 an app capture that ends by itself (cable pulled) should now end as soon as tcpdump exits (the FIFO end-of-file fix in [CAPTURE.md](CAPTURE.md); tested with fake tools, not yet repeated on a phone).

Mockups (made before the app was built):

| Connect | Grant access |
|---|---|
| ![Connect](../img/01-connect.png) | ![Grant access](../img/02-grant-access.png) |
| **Live capture** | **Settings** |
| ![Live capture](../img/03-live-capture.png) | ![Settings](../img/04-settings.png) |

## Purpose

- The Mac app the user drives: connect, start, watch live, stop, review, delete
- Assumes the Mac shows the data in V1 (open question in [DESIGN.md](DESIGN.md#10-open-questions))

## Screens

| Screen | Shows | Requirements |
|---|---|---|
| Connect | USB, device link and capture access checks, Start button | F1 |
| Grant access | Allow once / Always allow / Cancel, what root is used for | N6 |
| Live capture | Red capture bar with timer and Stop, totals, traffic by process | F2, F3, F4 |
| Import | Setup text for the App Privacy Report, file picker, result of the last import, stored imports with delete | D2 |
| Settings | Revoke access, retention, delete all, diagnostic capture, stored imports with delete | N2, N6 |

## Live capture

- Capture bar always visible while capturing, with a large Stop (F3)
- Totals: packets, flows, phone traffic (bytes), share unattributed
    - "Phone traffic" is the IP bytes of flows in the categories `app`, `helper`, `system` and `unknown` (see [REPORT.md](REPORT.md)); it excludes the two set-aside categories below
- Phone traffic by process: name, PIDs, packets, IP bytes
    - Unattributed is its own row, never hidden or merged
    - System processes labelled as system
    - `mDNSResponder` rows say which apps the lookups were for
    - Names are display names (`ProcessNames.displayName`); when the kernel's raw name differs, the row shows "process name: ..." under the title
- "Not counted as phone traffic" section under the table, two lines that are always present, each with its bytes
    - `USB link to this Mac` (`deviceLink`) and `Local network only` (`localNetwork`); the text comes from `TrafficCategory.label`
    - Click a line to expand it to the process rows inside; nothing is hidden, only kept out of the phone total
- Session detail has the same two sections; each flow is classified once and its tally rows carry the flow's category
- In the top-flows tables a flow that is not phone traffic shows its category label under the app name
- Labelled "Live · this session" so it can't be mistaken for history
- Bounded memory (6.1): the live list is built from the pipeline's retained flows, at most 50,000. When older closed flows were dropped (`retainedDropped > 0`) the screen says "Older flows are in the saved session. The totals below cover the newest flows only." The saved session in the database is complete
- The top-flows table shows 10 rows. Flows left out fold into one grey line "N more flows" (`FlowRows.foldLine`); the same helper, `flowRows(_:limit:)`, defaults to 500 rows for a longer list
- The cap table is in [PIPELINE.md](PIPELINE.md)
- Link loss (6.3): no bytes for 15 s and the rvi interface gone or not `UP` ends the capture. The session is saved as `interrupted` with everything received so far, and the error area says "The iPhone link was lost (cable or phone disconnected). Everything received so far was saved. Check the cable, then start again." A quiet phone with the link up (for example locked) does not end the capture; the pause is shown as a gap. Details and thresholds in [CAPTURE.md](CAPTURE.md#stall-watchdog-and-link-health). Not yet validated on a real cable pull (6.5)

## Rules for what the UI says

- Show counts as packets or bytes, never as "data sent to company X"
- DNS-only hostnames are labelled "from DNS", not "contacted"
- Unknown is written as unknown, never left blank or guessed

## Later

- Session history list and per-session detail
- Per-flow view with server name and domain evidence
- Filter by app (default: All Apps)

## Implementation spec (prototype, free mode)

Target `TattleApp` (SwiftUI, SwiftPM executable, no app bundle yet; run with `swift run TattleApp` as the normal user). Depends on `Capture`, `Pipeline`, `Storage`, `Attribution`, `Flows`, `Domains`, `PacketDecoder`, `PCAPNG`. Tests in `TattleAppTests` for the non-UI logic.

### Getting root without running the GUI as root

- The app never runs as root. On Start it launches a privileged script through `osascript -e 'do shell script "/bin/sh <scriptPath>" with administrator privileges'`, which shows the native admin-password dialog (the "Grant access" screen's **Allow once**). This is a stand-in for the `SMAppService` helper; the protocol is the same three steps
- `PrototypeCaptureLauncher` (in the `Capture` target):
    - makes a private run directory (`0700`, under `~/Library/Application Support/Tattle/run/<uuid>/`) holding `script.sh` (`0600`), a FIFO `stream`, and the path of a `stop` marker
    - `script.sh`: run `rvictl -s <udid>`; require `[SUCCEEDED]` and parse `with interface <rviN>`; `exec tcpdump -i <rviN> -n -p -s 0 -U -P -w - > stream &`; loop `while [ ! -e stop ] && kill -0 $pid; do sleep 0.2; done`; `kill -INT $pid; wait $pid`; `rvictl -x <udid>`; exit codes 1 rvi failed, 2 tcpdump failed. Its stderr goes to `log` in the run dir
    - `start(udid:) async throws -> FileHandlePacketSource`: writes the script, runs osascript on a background task, opens the FIFO for reading (opening blocks until tcpdump opens the write end; do it on a background task with a 60 s timeout for the password dialog) and returns the source
    - `stop() async`: creates the `stop` file, waits for osascript to exit (up to 5 s), deletes the run directory including the script (it first parses tcpdump's "packets dropped by kernel" from `log` into `lastKernelDropped`; see [CAPTURE.md](CAPTURE.md#kernel-drop-summary-64)). On app launch, run directories left by a crashed app are stopped and removed ([CAPTURE.md](CAPTURE.md#stale-run-directories-64)) (the udid lives only there, briefly, and in memory)
    - osascript cancelled by the user → `CaptureError.accessDenied`; nothing started
- `FileHandlePacketSource` (in `PCAPNG`): a `PacketSource` over a `FileHandle`, 64 KB reads through `PCAPNGStreamParser`; `ProcessPacketSource` can be rebuilt on top of it, but leave it as is
- `DeviceLookup` (in `Capture`): move the devicectl lookup out of the CLI into `public struct DeviceLookup { static func wiredDevices() async throws -> [DeviceSummary] }` with `DeviceSummary { name, udid, transport, pairing, tunnel }`; the CLI's `capture --device` and the app both use it. `DeviceSummary` is never printed whole; views show `name` only

### App structure

- `@main struct TattleApp: App` with `NSApplicationDelegateAdaptor` that sets `NSApp.setActivationPolicy(.regular)` and activates the app (needed when launched from `swift run`)
- `@MainActor final class AppModel: ObservableObject` owns everything the views show:
    - `deviceStatus: DeviceStatus?` refreshed every 5 s while on the Connect screen (devicectl is slow; never block the main thread)
    - `captureState: idle | requestingAccess | starting | capturing(since: Date) | stopping | failed(message)`
    - `liveStats: PipelineStats`, `liveFlows: [Flow]`, `liveDNS: [DomainObservation]`, refreshed every 2 s from the pipeline (`stats`, `flowsSnapshot()` with `retainFlows: true`, `dnsSnapshot()`)
    - `grouping: ProcessGrouping` computed from `liveFlows`: `rows` (phone traffic) group by `Attributor.attribute(flow.tally)` → display name (or "Unattributed", "System: name"), with pid set, packets, IP bytes; sorted by bytes. `setAside` has one row per non-phone category, each with its process rows in `children`. `TallyInput.category` comes from `Classifier.classify` on the flow
    - `sessions: [SessionRow]` from `Store.sessions()` plus per-session packet/flow counts
    - settings: `retentionDays` (7 default, `@AppStorage`), `diagnosticCapture` (off)
    - `startCapture()`: device check → `requestingAccess` → launcher.start → new `Store(path:)` for the pipeline (the app keeps its own `Store` for reads; SQLite WAL allows both) → `CapturePipeline(... retainFlows: true)` → `run` on a task → `capturing`. Any failure → `failed(message)` with the launcher stopped
    - `stopCapture()`: `stopping` → `launcher.stop()` → wait for `run` to return → `pipeline.stop(reason: .captureStopped)` → `idle`, sessions refreshed
    - on launch: `store.markInterruptedSessions()`, `store.expire(olderThan: retentionDays × 86400)`, `DiagnosticFiles.purge` (24 hours)
    - `deleteAll()`: `DiagnosticFiles.purgeAll`, then `store.deleteAll()`
- Views, one file each, matching the mockup (see the mockups above):
    - `ConnectView`: three check rows (USB, Device link, Capture access = "Asked on start"), Start button enabled only when ready
    - `AccessView`: the explanation and three buttons; **Allow once** triggers the osascript prompt; **Always allow** disabled with the note "needs the signed helper (later)"; Cancel
    - `LiveView`: red capture bar (dot, "Capturing", mm:ss timer, interface, Stop), four tiles (packets, flows, phone traffic bytes, % unattributed), the phone traffic by-process table (Unattributed row always present, system rows labelled), the "Not counted as phone traffic" section, top 10 flows by bytes with hostname, its source or the reason it has none, and attribution
    - `SessionsView`: list of past sessions (start, duration, packets, flows), select one to see the same phone traffic table and set-aside section (built from `store.flows`, bytes shared out by packet count per tally row) and top flows
    - `SettingsView`: capture access (shows "Asked each time (prototype)"; Revoke disabled), retention picker 1/3/7 days, "Delete all data..." (with confirmation; deletes all capture sessions and every imported report; off while a capture or an import is running, with the reason shown), diagnostic capture toggle (writes the raw stream to `~/Library/Application Support/Tattle/diagnostics/diagnostic-<date>.pcapng` via a tee; shown in the capture bar when on; files are deleted after 24 hours at app start and by Delete all, see [CAPTURE.md](CAPTURE.md#diagnostic-capture))
    - Window: sidebar (Connect, Live, Sessions, Settings) + detail, 880×560 minimum. Live is selected automatically when a capture starts
- The UI never shows the udid or the device hash. Addresses and hostnames are shown (that is the product), nothing else leaves the process

### Hostname labels in the flow tables

- `topFlows(flows, observations:)` builds one `HostnameIndex` per refresh (live: `dnsSnapshot()`; sessions: `store.domains(session:)`), then calls `outcome(for:)` for each shown flow. Reason logic is shared with the report and the CLI; the screens only map it to text
- A name from DNS is a guess about shared server addresses (on real captures, 0.07 to 0.999 of DNS names equalled the connection's own name). It is shown in italic secondary style with a caveat, never like an observed name. The tooltip gives the full sentence and the DNS answer's age

| Case | Name cell | Second line | Tooltip |
|---|---|---|---|
| `sni` | name, normal style | Seen in connection | Seen in connection |
| `dns` | name, secondary italic | From DNS, may differ | From DNS (may be another service on the same server). The DNS answer came N.N s before the connection |
| `sameAddress` | name, secondary italic | Same server as another connection, may differ | Same server as another connection of this app (may be another service) |
| `startedBeforeCapture` | none | Connection started before capture | same |
| `echHidden` | none | Name hidden by the app (ECH) | same |
| `noHandshakeUDP`, `noDNSMatch` | none | No name found | same |

### Company column in the flow tables

- Both flow tables (Live top flows, session detail) have a Company column between Name and Address. Labels are computed when the rows are built, from each flow's resolved name, with one lookup per distinct hostname per refresh (`FlowLabels.label`, `LabelCache`). Nothing is stored and the packet path is untouched
- Row text is the company and one category word ("DoubleClick · Advertising"). The source and the list version are in the tooltip only
- **Hints show as Possible.** A name from DNS or from another connection to the same server gives "Possible: Company · Category" in secondary italic. A hint is never counted as named
- A name that no list knows shows "Not identified", never a guess. A flow with no name, or an ECH flow, has an empty Company cell and keeps its reason in the Name cell
- Settings has an About button: a sheet listing each bundled dataset from the manifest (name, version, licence, source) and the Public Suffix List notice

- The text lives in `HostnameSource.label`, `.shortLabel` and `UnnamedReason.label` (`Attribution/Hostnames.swift`)

### Import screen (`ImportView`, `ImportModel`)

- Sidebar item "Import". It shows the setup text (On your iPhone: Settings > Privacy & Security > App Privacy Report > turn on App Privacy Report; later, Save App Activity at the bottom of that screen, and send the file to this Mac), the fixed notice that Tattle cannot delete the file the user saved, and "Imported reports follow your retention setting (N days)". The iPhone path is to verify on the owner's phone (owner step)
- "Choose report file..." opens an `NSOpenPanel`; the app keeps no path. The import runs in a detached task with its own store connection, so the main thread is never held; the button is disabled and a progress line shows while it runs, and a second start is ignored
- The result shows counts and dates only: records kept, apps and domains read, the period, lines that could not be read, records of other kinds skipped, and "Access records (camera, location and similar) were not kept". A duplicate, an empty file and an older overlapping report (with the newer report's end date) each get a plain sentence; a newer format version shows a warning. Failures are plain sentences with no path, app id or domain
- Dates are shown in the user's time zone and locale ("Nov 18 – Nov 21"), not UTC
- An import may run while a capture records (owner, 2026-11-24; was off during a capture): both write one database, the import in one short transaction, and a capture save waits up to 5 seconds for the write lock and retries instead of failing; `importAndCaptureSavesRunAtTheSameTime` proves both finish. Delete all data stays off during a capture and while an import runs, so an import never stores its result after a delete.
- The Sessions screen's two panes are narrow enough (200 + 300 points minimum) to fit the 880-point window beside the sidebar; wider panes squeezed the sidebar and pushed its icons out of view (seen by the owner, 2026-11-24)
- App filter (5.1): Live and Sessions each have their own "App" picker above the connection table (a filter whose app is not in the current capture or session is cleared; a new capture starts with All apps; an empty filtered table says "No connections for this app") ("All apps" or one app: the app, the app a system process worked for, "iOS system" or "No process info"). Filtered, a caption says "Showing 1 of N apps" and the "N more flows" line counts only that app's flows. The hostname index is still built from every flow, and stored data is never changed
- Connection detail (5.1): the ⓘ button on a connection row opens a sheet with the name and where it came from, the company and its source and list version (a hint says it may belong to another service), the app, the address and protocol, packets, IP bytes, first and last seen
- A capture that ends on its own (cable pulled, link lost) keeps the user on Live, which shows why it stopped and that the capture is saved; the Sessions list marks it "ended unexpectedly" (5.3, found in the owner's cable-pull test 2026-11-24: the message was only on Connect and the list never showed the end)
- Pressing Stop opens the Summary when the capture has been saved (owner, 2026-11-24); a capture that ends on its own (cable, link lost) stays on Live so its message is seen
- `TATTLE_START_SCREEN=<summary|connect|live|sessions|import|settings>` opens the app on that screen, for screenshots without clicking
- `TATTLE_DEMO_MAP=1` turns the map on for that run only (never saved) and gives the Summary and Map screen made-up apps contacting real public companies, for screenshots: `TATTLE_DEMO_MAP=1 scripts/demo-screenshot.sh ~/Desktop/map.png 8 map`
- `TATTLE_DEMO_LIVE=<capture.pcapng>` plays a capture file through the real pipeline at its recorded pace, with the 2-second flush and Live refresh of a phone capture, map on; no phone, nothing saved. For checking the live map: `TATTLE_DEMO_LIVE=$HOME/dev/tattle-fixtures/captures/s2-two-apps.pcapng scripts/demo-screenshot.sh ~/Desktop/live.png 60 live`
- `TATTLE_DEMO_LIVE=made-up` plays about 30 s of made-up phone activity (three made-up apps contacting real public companies' well-known domains, North America first, then Europe and Asia) through the real map code and Live tables; for the demo video. Do not press Stop in it: there is nothing to save
- `TATTLE_DEMO_OPEN=<row title>` opens that Summary row at launch, in demo mode only (`TATTLE_DEMO_SUMMARY=1`); used for the README screenshots: `TATTLE_DEMO_OPEN=Quillnote scripts/demo-screenshot.sh img/m3-summary-app.png 6`
- The stored imports are listed on this screen and in Settings; each has a Delete button with a confirmation, which calls `deleteImport` and refreshes the list. Delete all and the retention setting also refresh it

### Tests (`TattleAppTests`, no UI)

- `ImportModel`: counts after an import, dates in the local time zone, duplicate, older refused, empty and newer-format cards, a rejected file shows a reason with no values or paths, delete removes the row, the import runs off the main thread, a second start while running does nothing

- `groupByProcess` from hand-built flows: an app with two pids collapses to one row; `.none`-only tally → "Unattributed" row; system process → "System:" row; sorted by bytes; `deviceLink` and `localNetwork` flows go to `setAside` and stay out of the phone total; set-aside labels equal `TrafficCategory.label`; display names replace raw names
- `topFlows`: `sni` flow says "Seen in connection", a `dns` flow carries the may-differ caveat and its age, unnamed flows show their reason; the index is built once for 100 flows
- `PrototypeCaptureLauncher.renderScript(udid:, runDirectory:)` contains the rvictl, tcpdump `-P -w -` and `rvictl -x` lines, the stop loop, and exits non-zero without `[SUCCEEDED]`
- Run directory and script are created `0700`/`0600` and removed by `stop()` even if `start` failed
- `DeviceLookup` decodes a saved devicectl JSON sample (wired and absent cases)

### Acceptance

- `swift build` and `swift test` green; `swift run TattleApp` opens the window as the normal user
- Live run on the phone (user): Start → password dialog → Live screen fills → Stop → session appears in Sessions; `rvictl -l` empty afterwards

## Open questions

- SwiftUI app target alongside the SwiftPM package, or move to an Xcode project when the helper needs signing?
- Menu bar item showing capture state?

## See also

[CAPTURE.md](CAPTURE.md) · [ATTRIBUTION.md](ATTRIBUTION.md) · [STORAGE.md](STORAGE.md)

## Company map (Milestone 4, Part 4)

- Off until the user turns on Settings > Map > "Show map of company head offices" (owner, 2026-11-25); remembered (`showMap`)
- Live: the map is the top 80% of the screen at first and scrolls away with the page (owner, 2026-11-25; it was fixed at first). Each refresh (2 s) `MapFeed` labels the new connections with the same code as the flow table, off the packet path; only confirmed names (a hint is counted as not drawn); link and local traffic and name lookups (DNS, mDNS, DHCP) never, and not counted. A connection whose name is not read yet is retried for 10 s before it counts as not drawn. Between refreshes the map also peeks every 0.5 s at connections not saved yet (`CapturePipeline.unflushedFlowsSnapshot`, read-only: what is saved and when does not change), so a new connection shows in under a second; sparks are spread over that half second so they arrive as a stream. The first line still waits for the phone to open a new connection: connections already open before Start have no readable name (in the test captures the first drawable connection came 0 to 11 s after the start)
- Summary: the map at the top replays its lines nearest first, then holds still; a line is brighter the more apps contacted that company
- Map screen (in the sidebar while the map is on): the capture while one runs, else the Summary; drag to turn, pinch or the buttons to zoom, point at a head office for its city and companies
- The Live map takes the same input (owner, 2026-11-25); after the last input it stays where the user put it for 10 s, then follows connections again. With no new connections it holds still
- Behind the (i) on every map (owner, 2026-11-25: the text under the map took too much room): "Lines go to company head offices, not to the servers the data went to.", the default-location note when it is used, how many connections or companies are not drawn, and on Live how to turn and zoom. The "Default location" label stays on the map itself
- Start point: the default (Colorado Springs city centre), labelled on the map and under it, until Part 5 adds the user's location

## Your location for the map (Milestone 4, Part 5)

- macOS gives location only to an app package: `scripts/build-app.sh` builds `~/dev/tattle-bin/Tattle.app` (Info.plist with the reason, ad-hoc signed); start it with `open ~/dev/tattle-bin/Tattle.app`. A bare `TattleApp` binary never gets the prompt and uses the default start, and Settings says so
- Asked once per launch, only while the map is on: when it is turned on, or at launch if it was left on. Demo runs never ask
- One reading, city accuracy, rounded to 0.1 degree (about 10 km) as it arrives, kept in memory only (`MapLocation`)
- Refused, Location Services off, or no fix: the default start (Colorado Springs), labelled; Settings says why and offers the Location Services settings. Never an error
- Tattle.app keeps its own preferences (bundle id `dev.tattle.mac`): its retention, data-amounts and map switches start fresh, apart from the bare binary's

## Detailed map (PR 22, owner 2026-11-30)

- The Map screen has a Globe / Detailed switch. Detailed is Apple Maps (`DetailedMapView`, an `MKMapView`): streets and buildings, zoom down to a block, for places like the Bay Area where many head offices are close together. Dark style, points of interest hidden, curved (geodesic) lines from the start to each head office, brighter and thicker with repeats; click a dot for its companies, city and count
- Map tiles load from Apple, so Apple sees the areas viewed; nothing else is sent. The screen opens on Detailed (owner, 2026-11-30: the switch was easy to miss); the Globe is one click away and loads nothing. Demo runs open on the globe unless `TATTLE_DEMO_DETAILED=1`. Live and the Summary keep the offline globe. The README's "no network requests" line names this exception
- Head offices use the building's coordinates where Wikidata has them (see COMPANIES.md)
- Demo screenshots: `TATTLE_DEMO_DETAILED=1 TATTLE_DEMO_MAP=1 scripts/demo-screenshot.sh ~/Desktop/detailed.png 12 map`

- Live and the Summary have the same Detailed / Globe switch, opening on Detailed (owner, 2026-11-30; `SwitchableMap`). Live on Apple Maps: each connection pulses its head-office dot (a ring that grows and fades), and new lines make the view glide to take them in, unless the user moved the map in the last 10 s. The Summary on Apple Maps shows every line at once; its near-to-far replay stays on the globe. The map updates in place (lines added, or redrawn when their count changes), never rebuilt
- Apple's Maps logo and Legal link (bottom left) must stay visible: the "Default location" label sits top left on Apple Maps
