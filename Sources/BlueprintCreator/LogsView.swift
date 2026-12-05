import SwiftUI
import AppKit

struct LogsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Blueprint Conversion Utility Logs").font(.title.bold())
                Spacer()
                Picker("", selection: $tab) {
                    Text("Activity").tag(0)
                    Text("System Log").tag(1)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            if tab == 0 { ActivityLogView() } else { SystemLogView() }
        }
        .padding(20)
        .frame(minWidth: 980, minHeight: 660)
    }
}

/// The app's own detailed record: every jamf-cli run with its full output, every failed
/// Jamf request with the response, and each step of a conversion.
struct ActivityLogView: View {
    @ObservedObject private var log = ActivityLog.shared
    @State private var minimum = ActivityLevel.info
    @State private var category = "All"
    @State private var search = ""
    @State private var expandAll = false

    private var categories: [String] { ["All"] + Array(Set(log.entries.map(\.category))).sorted() }

    private var shown: [ActivityEntry] {
        log.entries.filter { entry in
            guard entry.level >= minimum else { return false }
            if category != "All", entry.category != category { return false }
            let query = search.trimmingCharacters(in: .whitespaces)
            if query.isEmpty { return true }
            return entry.message.localizedCaseInsensitiveContains(query) || (entry.detail?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search messages and output", text: $search).textFieldStyle(.roundedBorder)
                Picker("Show", selection: $minimum) {
                    Text("Everything").tag(ActivityLevel.debug)
                    Text("Info and above").tag(ActivityLevel.info)
                    Text("Warnings and errors").tag(ActivityLevel.warning)
                    Text("Errors only").tag(ActivityLevel.error)
                }.frame(width: 220)
                Picker("Category", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }.frame(width: 170)
            }
            ScrollViewReader { proxy in
                List(shown) { entry in
                    row(entry).id(entry.id)
                }
                .onChange(of: log.entries.count) { _ in
                    if let last = shown.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            HStack {
                Text("\(shown.count) of \(log.entries.count) entries").font(.caption).foregroundStyle(.secondary)
                Toggle("Expand details", isOn: $expandAll).toggleStyle(.checkbox)
                Spacer()
                Button("Copy") { copy() }
                Button("Export...") { export() }
                Button("Show Log File") { NSWorkspace.shared.activateFileViewerSelecting([ActivityLog.fileURL]) }
                Button("Clear") { log.clear() }
            }
            Text("Client secrets and access tokens are removed before anything is recorded. The same text is saved to ~/Library/Logs/Blueprint Conversion Utility/activity.log.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func row(_ entry: ActivityEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon(entry.level)).foregroundStyle(color(entry.level))
                Text(entry.timeText).font(.caption.monospaced()).foregroundStyle(.secondary)
                Text(entry.category).font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                Text(entry.message).textSelection(.enabled).foregroundStyle(entry.level == .error ? Color.red : Color.primary)
            }
            if let detail = entry.detail, !detail.isEmpty {
                if expandAll {
                    detailText(detail)
                } else {
                    DisclosureGroup("Details") { detailText(detail) }.font(.caption)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func detailText(_ text: String) -> some View {
        Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            .background(Color(nsColor: .textBackgroundColor)).cornerRadius(6)
    }

    private func icon(_ level: ActivityLevel) -> String {
        switch level {
        case .debug: return "ant"
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private func color(_ level: ActivityLevel) -> Color {
        switch level {
        case .debug: return .secondary
        case .info: return .blue
        case .warning: return .orange
        case .error: return .red
        }
    }

    private var exportText: String { shown.map(\.plainText).joined(separator: "\n") }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(exportText, forType: .string)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "BlueprintConversionUtility-Activity.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? exportText.write(to: url, atomically: true, encoding: .utf8)
    }
}

struct SystemLogView: View {
    @State private var interval = "1h"
    @State private var category = "All"
    @State private var logText = "Loading the last hour of application logs..."
    @State private var loading = false

    private let categories = [
        "All", "Connections", "Profiles", "Scope",
        "Groups", "Blueprint", "Deployment", "Errors"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("macOS unified logging. Values the app marks private show as <private>; use Activity for full detail.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Picker("Period", selection: $interval) {
                    Text("1 hour").tag("1h")
                    Text("4 hours").tag("4h")
                    Text("24 hours").tag("24h")
                    Text("7 days").tag("7d")
                }.frame(width: 150)
                Picker("Category", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }.frame(width: 150)
            }

            Text("Predicate: \(predicate)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            TextEditor(text: $logText)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)

            HStack {
                if loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await refresh() } }
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logText, forType: .string)
                }
                Button("Export") { exportLogs() }
                Spacer()
            }
        }
        .task { await refresh() }
    }

    private var predicate: String {
        var value = "subsystem == \"\(AppLogger.subsystem)\""
        if category != "All" { value += " AND category == \"\(category)\"" }
        return value
    }

    @MainActor
    private func refresh() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await ProcessRunner.run(
                URL(fileURLWithPath: "/usr/bin/log"),
                ["show", "--style", "compact", "--last", interval, "--predicate", predicate],
                timeout: 90
            )
            var text = result.stdoutText
            if text.count > 1_000_000 {
                text = "[Showing the most recent entries only]\n" + String(text.suffix(1_000_000))
            }
            logText = text.isEmpty
                ? (result.stderrText.isEmpty ? "No matching log entries." : result.stderrText)
                : text
        } catch {
            logText = "Unable to query unified logging: \(error.localizedDescription)"
        }
    }

    private func exportLogs() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "BlueprintConversionUtility-Logs.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? logText.write(to: url, atomically: true, encoding: .utf8)
    }
}
