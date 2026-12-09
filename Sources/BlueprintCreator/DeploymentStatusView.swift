import SwiftUI

/// How many devices succeeded, are pending or failed for the selected blueprint. Only this blueprint is requested.
struct DeploymentStatusView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var devicesFor: ExplorerBlueprintSummary?

    private var blueprint: ExplorerBlueprintSummary? { model.explorerBlueprints.first { $0.id == model.explorerSelectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Deployment Status").font(.title2.bold())
                    if let blueprint { Text(blueprint.name).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                if model.explorerReportsLoading { ProgressView().controlSize(.small) }
                Button("Refresh") { refresh() }.disabled(model.explorerReportsLoading || blueprint == nil)
            }
            if let blueprint {
                let report = model.explorerReports[blueprint.id]
                if let report {
                    HStack(spacing: 24) {
                        tile("Succeeded", report.succeeded, .green, "checkmark.circle.fill")
                        tile("Pending", report.pending, .orange, "clock.fill")
                        tile("Failed", report.failed, .red, "xmark.octagon.fill")
                        Spacer()
                    }
                    if report.failed > 0 {
                        Label("\(report.failed) device(s) failed. Open Devices to see which ones and Jamf's reason for each.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red).font(.callout)
                    } else if report.pending > 0 {
                        Label("\(report.pending) device(s) are still pending.", systemImage: "clock").foregroundStyle(.orange).font(.callout)
                    }
                } else if let problem = model.explorerReportErrors[blueprint.id] {
                    Text("Could not read status: \(problem)").foregroundStyle(.red).font(.callout).textSelection(.enabled)
                } else {
                    Text(model.explorerReportsLoading ? "Loading status..." : "No status yet. Use Refresh.").foregroundStyle(.secondary)
                }
                Button { devicesFor = blueprint } label: { Label("Devices", systemImage: "desktopcomputer") }
                    .help("Name the devices that succeeded, are pending or failed")
            } else {
                Text("Select a deployed blueprint first.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text("The counts come from Jamf's blueprint report for this blueprint only. Devices names the devices behind them and Jamf's reasons for failures; it checks each scoped device, so large groups take a moment.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if let updated = model.explorerReportsUpdated { Text("Updated \(updated.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 520, height: 300)
        .task { if let id = model.explorerSelectedID { await model.loadDeploymentReport(id: id) } }
        .sheet(item: $devicesFor) { DeviceResultsView(blueprint: $0).environmentObject(model) }
    }

    private func refresh() {
        guard let id = blueprint?.id else { return }
        Task { await model.loadDeploymentReport(id: id) }
    }

    private func tile(_ title: String, _ value: Int, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).font(.title2)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(value)").font(.title3.bold())
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
