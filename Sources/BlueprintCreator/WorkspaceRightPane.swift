import SwiftUI

struct WorkspaceRightPane: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        if model.workflowMode == .takeover && model.takeoverCapabilities.commandAvailable {
            takeoverPane
        } else {
            standardPane
        }
    }

    private var takeoverPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Blueprint Takeover").font(.headline)
                Spacer()
                compactStatus
            }

            GroupBox("Recommendation") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.takeoverRecommendationTitle).font(.headline)
                    Text(model.takeoverRecommendationDetail).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }

            if let profile = model.selectedProfile {
                GroupBox("Ready Profile") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(profile.name).lineLimit(2)
                        Text("ID \(profile.id) • \(model.mobile ? "Mobile" : "Computer")")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(model.importScopeMode == .preserveSource
                             ? "Scope: \(profile.scope.summary)"
                             : "Scope: \(model.selectedGroup?.name ?? "Choose a group")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
            }

            if !model.takeoverMessages.isEmpty {
                DisclosureGroup("Evaluation details (\(model.takeoverMessages.count))", isExpanded: $model.showTakeoverDetails) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(model.takeoverMessages.enumerated()), id: \.offset) { _, message in
                                Text("• \(message)").font(.caption).textSelection(.enabled)
                            }
                        }
                    }
                    .frame(maxHeight: 180)
                    .padding(.top, 8)
                }
            }

            HStack {
                Button("Re-evaluate") { model.scheduleAutomaticTakeoverEvaluation() }
                    .disabled(!model.dryRunEnabled || model.selectedProfile == nil || model.busy)
                    .help("Runs another non-modifying evaluation. Enable Dry Run first.")
                Spacer()
                Label("Classic profile remains scoped", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            VStack(spacing: 8) {
                Button(model.createButtonTitle(deploying: true)) {
                    Task { await model.runTakeoverImport(dryRun: false, deploymentIntent: .createAndDeploy) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .disabled(!canCreate || !canDeploy)
                .help(deployHelp)
                Button(model.createButtonTitle(deploying: false)) {
                    Task { await model.runTakeoverImport(dryRun: false, deploymentIntent: .createOnly) }
                }
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .disabled(!canCreate)
                .help(primaryHelp)
                if !model.createButtonNote.isEmpty {
                    Text(model.createButtonNote).font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !model.dryRunEnabled && !canDeploy && !deployHelp.isEmpty {
                    Label(deployHelp, systemImage: "pause.circle").font(.caption).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 300, idealWidth: 370, maxWidth: 560)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder private var compactStatus: some View {
        switch model.takeoverEvaluationState {
        case .notEvaluated:
            Label(model.dryRunEnabled ? "Not evaluated" : "Dry Run off", systemImage: "circle")
                .foregroundStyle(.secondary)
        case .waiting:
            Label("Waiting", systemImage: "clock").foregroundStyle(.secondary)
        case .evaluating:
            HStack { ProgressView().controlSize(.small); Text("Evaluating") }
        case .supported:
            Label("Supported", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .unsupported:
            Label("Review", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .failed:
            Label("Failed", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }

    private var canCreate: Bool {
        guard model.selectedProfile != nil, !model.busy else { return false }
        if model.importScopeMode == .overrideSelected && model.selectedGroup == nil { return false }
        guard !model.dryRunEnabled else { return false }
        if model.importMode == .convert { return true }
        return model.takeoverEvaluationState == .supported || model.takeoverEvaluationState == .unsupported || model.takeoverEvaluationState == .notEvaluated
    }

    private var canDeploy: Bool {
        model.takeoverCapabilities.supportsDeploy && model.evaluateDeploymentSafeguards().canDeploy
    }

    private var deployHelp: String {
        if !model.takeoverCapabilities.supportsDeploy { return "The bundled jamf-cli does not offer --deploy." }
        let safeguards = model.evaluateDeploymentSafeguards()
        if !safeguards.canDeploy && !safeguards.reasons.isEmpty { return "Deploy is held for review:\n" + safeguards.reasons.joined(separator: "\n") }
        return "Creates the Blueprint scoped as chosen and requests deployment right away. The Classic source profile remains scoped. If the Blueprint cannot take over the installed profile it installs beside it and both stay active."
    }

    private var primaryHelp: String {
        if model.dryRunEnabled { return "Dry Run prevents creation. Turn off the switch in the editor header when ready." }
        return "Creates the Blueprint with its scope but does not deploy it. You can deploy it later from Jamf. The Classic source profile remains scoped."
    }

    private var standardPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Deployment").font(.headline)
            Picker("Device group", selection: $model.selectedGroup) {
                Text("Select a group").tag(DeviceGroup?.none)
                ForEach(model.groups) { Text($0.name).tag(Optional($0)) }
            }
            .onChange(of: model.selectedGroup) { _ in model.generate() }
            GroupBox("Conversion Plan") {
                Text(model.conversionPlanSummary).font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer()
            Button("Create Blueprint") { model.requestCreate() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!model.ready || model.selectedProfile == nil || model.busy)
        }
        .padding(18)
        .frame(minWidth: 280, idealWidth: 360, maxWidth: 560)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}
