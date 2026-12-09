import SwiftUI
import AppKit

/// Names the devices that succeeded, are pending or failed for one blueprint, with Jamf's reasons for failures.
struct DeviceResultsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let blueprint: ExplorerBlueprintSummary
    @State private var filter: Filter = .all
    @State private var search = ""

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", failed = "Failed", pending = "Pending", succeeded = "Succeeded"
        var id: String { rawValue }
    }

    private func count(_ status: DeviceDeployment.Status) -> Int { model.deviceResults.filter { $0.status == status }.count }

    private var rows: [DeviceDeployment] {
        (model.deviceResultsBlueprintID == blueprint.id ? model.deviceResults : []).filter { device in
            switch filter {
            case .all: break
            case .failed: if device.status != .failed { return false }
            case .pending: if device.status != .pending && device.status != .noReport { return false }
            case .succeeded: if device.status != .succeeded { return false }
            }
            return search.isEmpty || device.name.localizedCaseInsensitiveContains(search)
        }
        .sorted { a, b in
            let order: [DeviceDeployment.Status] = [.failed, .pending, .noReport, .succeeded]
            let x = order.firstIndex(of: a.status) ?? 0, y = order.firstIndex(of: b.status) ?? 0
            return x != y ? x < y : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Devices: \(blueprint.name)").font(.title2.bold()).lineLimit(1)
                Spacer()
                if model.deviceResultsLoading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await model.loadDeviceResults(blueprintID: blueprint.id) } }.disabled(model.deviceResultsLoading)
            }
            HStack(spacing: 18) {
                summary("Failed", count(.failed), .red, "xmark.octagon.fill")
                summary("Pending", count(.pending) + count(.noReport), .orange, "clock.fill")
                summary("Succeeded", count(.succeeded), .green, "checkmark.circle.fill")
                Spacer()
            }
            HStack {
                Picker("", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                TextField("Search by device name", text: $search).textFieldStyle(.roundedBorder)
            }
            permissionBanner
            if let progress = model.deviceResultsProgress { Label(progress, systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary) }
            if let note = model.deviceResultsNote { Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if rows.isEmpty {
                Text(model.deviceResultsLoading ? "Loading..." : "No devices match.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(rows) { device in row(device) }
            }
            pagingBar
            HStack {
                Button("Copy Complete Report") { copy(completeReport()) }
                    .disabled(model.deviceResults.isEmpty)
                    .help("Copy every checked device with its counts, every failing setting, Jamf's reasons and the raw record")
                Button("Copy Failed Report") { copy(model.deviceResults.filter { $0.status == .failed }.map(\.report).joined(separator: "\n\n")) }
                    .disabled(!model.deviceResults.contains { $0.status == .failed })
                    .help("Copy every failed device with Jamf's full error details")
                Button("Copy Names") { copy(rows.map(\.name).joined(separator: "\n")) }.disabled(rows.isEmpty)
                    .help("Copy the device names currently listed")
                Button("Copy as CSV") { copy(csv(rows)) }.disabled(rows.isEmpty)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 760, height: 660, alignment: .top)
        .task { if model.deviceResultsBlueprintID != blueprint.id { await model.loadDeviceResults(blueprintID: blueprint.id) } }
    }

    private func summary(_ title: String, _ value: Int, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            Text("\(value)").font(.title3.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ device: DeviceDeployment) -> some View {
        let color: Color = device.status == .failed ? .red : device.status == .succeeded ? .green : .orange
        let symbol = device.status == .failed ? "xmark.octagon.fill" : device.status == .succeeded ? "checkmark.circle.fill" : "clock.fill"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: symbol).foregroundStyle(color)
                Text(device.name).font(.headline).textSelection(.enabled)
                if !device.nameKnown { Text("name unavailable").font(.caption2).foregroundStyle(.orange) }
                Spacer()
                Text(device.status.rawValue).font(.caption.bold()).foregroundStyle(color)
            }
            if device.status == .failed || device.status == .pending {
                Text(device.countsLine).font(.caption).foregroundStyle(.secondary)
            }
            if !device.problems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(device.problems) { problem in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(problem.location).font(.caption.bold())
                            Text(problem.headline).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                            ForEach(problem.details, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                            ForEach(problem.alsoReported, id: \.self) { Text("Also reported: \($0)").font(.caption).foregroundStyle(.secondary) }
                            Text("\(problem.type.isEmpty ? "declaration" : problem.type) · \(problem.channel.isEmpty ? "unknown" : problem.channel) channel · \(problem.status)" + (problem.validity.isEmpty ? "" : " · \(problem.validity)") + (problem.updated.map { " · updated \($0)" } ?? "") + (problem.lastReport.map { " · device reported \($0)" } ?? ""))
                                .font(.caption2).foregroundStyle(.secondary)
                            Text(problem.identifier).font(.caption2.monospaced()).foregroundStyle(.secondary)
                            if !problem.raw.isEmpty {
                                DisclosureGroup("Everything Jamf returned") {
                                    Text(problem.raw).font(.caption2.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
                                }.font(.caption2)
                            }
                        }.textSelection(.enabled)
                    }
                    Button("Copy Error Report") { copy(device.report) }.controlSize(.small)
                }.padding(.top, 2)
            }
            if device.status == .noReport { Text("This device has not reported anything for this blueprint yet.").font(.caption).foregroundStyle(.secondary) }
        }.padding(.vertical, 3)
    }

    /// Warns up front that this view needs more than the basic Blueprint permissions, and names what is missing.
    @ViewBuilder private var permissionBanner: some View {
        let needed: [PlatformCapability] = [.groupsRead, .devicesRead, .declarationsRead]
        let denied = needed.filter { cap in
            model.deviceResultsDenied.contains(cap) || model.permissionReport.contains { $0.capability == cap && $0.problem != nil }
        }
        let untested = !model.permissionReport.contains { $0.capability == .devicesRead || $0.capability == .declarationsRead }
        if !denied.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Label("This API client is missing permissions this view needs.", systemImage: "exclamationmark.triangle.fill").font(.caption.bold()).foregroundStyle(.orange)
                ForEach(denied) { Text("• \($0.title): grant \($0.grant)").font(.caption).foregroundStyle(.secondary) }
                Text("Edit the API client in Jamf, add them, then run Test Platform API again.").font(.caption).foregroundStyle(.secondary)
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        } else if untested {
            Label("Needs extra permissions beyond Blueprints: Devices (read, devices:read) and Declarations (read, declarations:read). Run Test Platform API to check them.", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var pagingBar: some View {
        let checked = model.deviceResultsTotal - model.deviceResultsQueue.count
        return HStack(spacing: 10) {
            if model.deviceResultsTotal > 0 {
                Text("Checked \(checked) of \(model.deviceResultsTotal) devices").font(.caption).foregroundStyle(.secondary)
            }
            if model.deviceResultsLoading {
                Button("Stop") { model.stopDeviceResults() }.controlSize(.small)
            } else if !model.deviceResultsQueue.isEmpty {
                Button("Check next \(min(AppModel.deviceResultsPageSize, model.deviceResultsQueue.count))") { Task { await model.loadMoreDeviceResults(all: false) } }.controlSize(.small)
                Button("Check all \(model.deviceResultsQueue.count) remaining") { Task { await model.loadMoreDeviceResults(all: true) } }.controlSize(.small)
                    .help("Checks every remaining device. Large groups can take several minutes; Stop ends it early.")
            }
            if !model.deviceResultsQueue.isEmpty { Text("Filters and search apply to checked devices only.").font(.caption2).foregroundStyle(.secondary) }
            Spacer()
        }
    }

    private func completeReport() -> String {
        let devices = model.deviceResults
        func n(_ s: DeviceDeployment.Status) -> Int { devices.filter { $0.status == s }.count }
        var lines = ["Blueprint: \(blueprint.name) (\(blueprint.id))",
                     "Checked \(devices.count) device(s): \(n(.failed)) failed, \(n(.pending) + n(.noReport)) pending, \(n(.succeeded)) succeeded", ""]
        let order: [DeviceDeployment.Status] = [.failed, .pending, .noReport, .succeeded]
        for device in devices.sorted(by: { (order.firstIndex(of: $0.status) ?? 0, $0.name) < (order.firstIndex(of: $1.status) ?? 0, $1.name) }) {
            lines.append(device.report); lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func csv(_ devices: [DeviceDeployment]) -> String {
        func cell(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return (["Device,Status,Reasons,Last updated"] + devices.map { [cell($0.name), cell($0.status.rawValue), cell($0.problems.map { "\($0.location): \($0.headline)" }.joined(separator: "; ")), cell($0.updated ?? "")].joined(separator: ",") }).joined(separator: "\n")
    }
}
