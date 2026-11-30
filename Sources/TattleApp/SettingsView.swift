import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmDelete = false
    @State private var showAbout = false

    var body: some View {
        Form {
            Section("Capture access") {
                LabeledContent("Access", value: "Asked each time (prototype)")
                Button("Revoke access") {}.disabled(true)
            }
            Section("Retention") {
                Picker("Keep sessions for", selection: $model.retentionDays) {
                    ForEach(AppModel.retentionChoices, id: \.self) { days in
                        Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                // the import reads retention when it starts, and expire would wait on its write lock
                .disabled(model.importModel.isRunning)
                Button("Delete all data...", role: .destructive) { confirmDelete = true }
                    .disabled(model.deleteAllUnavailableReason != nil)
                if let reason = model.deleteAllUnavailableReason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Imported reports") {
                Text(ImportText.retention(days: model.retentionDays)).font(.caption).foregroundStyle(.secondary)
                ImportListView(model: model.importModel)
            }
            Section("Diagnostic capture") {
                Toggle("Also save the raw packet stream", isOn: $model.diagnosticCapture)
                    .disabled(model.isBusy)
                Text("Raw packets, including any unencrypted web traffic, are saved on this Mac until you delete them: after 24 hours or with Delete all.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Map") {
                Toggle("Show map of company head offices", isOn: $model.showMap)
                Text("Draws a line from your location to the head office of each company your phone contacts, on Live, on the Summary and on its own Map screen. Head offices are where companies are based, not where their servers are.")
                    .font(.caption).foregroundStyle(.secondary)
                if model.showMap {
                    Text(model.mapLocationState.settingsText).font(.caption)
                    if model.mapLocationState == .refused {
                        Button("Open Location Services settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                        }
                    }
                }
            }
            Section("About") {
                Button("Data sources and licences...") { showAbout = true }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showAbout) { AboutView() }
        .confirmationDialog("Delete all data?", isPresented: $confirmDelete) {
            Button("Delete all", role: .destructive) { model.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all capture sessions and every imported App Privacy Report, and any saved raw packet files. It cannot be undone.")
        }
    }
}
