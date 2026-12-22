import SwiftUI

struct BlueprintExplorerView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: ExplorerSelection = .details
    @State private var pendingOpenID: String?
    @State private var confirmClose = false
    @State private var showProblems = false
    @State private var pendingRemoval: RemovalTarget?
    @State private var devicesFor: ExplorerBlueprintSummary?
    @State private var confirmReload = false
    // Column widths are a user preference. The defaults are what the app always used.
    static let defaultListWidth = 270.0, defaultOutlineWidth = 250.0
    @AppStorage("explorerListWidth") private var listWidth = BlueprintExplorerView.defaultListWidth
    @AppStorage("explorerOutlineWidth") private var outlineWidth = BlueprintExplorerView.defaultOutlineWidth

    private var filtered: [ExplorerBlueprintSummary] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return model.explorerBlueprints }
        return model.explorerBlueprints.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.description.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let message = model.explorerMessage {
                Label(message, systemImage: "info.circle.fill").font(.callout).padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading).background(Color.accentColor.opacity(0.12)).textSelection(.enabled)
            }
            HStack(spacing: 0) {
                list.frame(width: listWidth).clipped()
                ColumnResizer(width: $listWidth, range: 180...520, defaultWidth: Self.defaultListWidth)
                if model.explorerDraft != nil {
                    outline.frame(width: outlineWidth).clipped()
                    ColumnResizer(width: $outlineWidth, range: 180...520, defaultWidth: Self.defaultOutlineWidth)
                    editor.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up").font(.system(size: 40)).foregroundStyle(.secondary)
                        Text(model.explorerWorking ? "Opening…" : "Select a blueprint to inspect and edit it.").foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            if model.explorerDraft != nil && !model.explorerIssues.isEmpty { Divider(); problemsPanel }
            Divider()
            footer
        }
        .frame(minWidth: 1180, minHeight: 720)
        .task { model.loadExplorerSchemaIfNeeded(); model.loadJamfCatalogIfNeeded(); if model.explorerBlueprints.isEmpty { await model.loadExplorerList() }; await model.loadAvailableComponents() }
        .sheet(item: $devicesFor) { DeviceResultsView(blueprint: $0).environmentObject(model) }
        .sheet(isPresented: $model.showDeploymentStatus) {
            DeploymentStatusView().environmentObject(model)
        }
        .confirmationDialog(model.explorerPendingAction?.title ?? "", isPresented: Binding(
            get: { model.explorerPendingAction != nil }, set: { if !$0 { model.explorerPendingAction = nil } }), titleVisibility: .visible) {
            Button(model.explorerPendingAction?.title ?? "Continue", role: model.explorerPendingAction == .undeploy ? .destructive : nil) {
                if let action = model.explorerPendingAction { Task { await model.confirmExplorerAction(action) } }
            }
            Button("Cancel", role: .cancel) { model.explorerPendingAction = nil }
        } message: {
            Text(confirmMessage)
        }
        .confirmationDialog("Reload from Jamf?", isPresented: $confirmReload, titleVisibility: .visible) {
            Button("Reload and Discard My Changes", role: .destructive) { reload() }
            Button("Keep Editing", role: .cancel) {}
        } message: { Text("Your unsaved changes to this blueprint will be replaced with what Jamf holds now.") }
        .confirmationDialog("Discard unsaved changes?", isPresented: Binding(get: { pendingOpenID != nil }, set: { if !$0 { pendingOpenID = nil } }), titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) {
                if let id = pendingOpenID { Task { await open(id, force: true) } }
                pendingOpenID = nil
            }
            Button("Keep Editing", role: .cancel) { pendingOpenID = nil }
        }
        .confirmationDialog("Close with unsaved changes?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Discard and Close", role: .destructive) { model.discardExplorerChanges(); dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private var confirmMessage: String {
        guard let action = model.explorerPendingAction else { return "" }
        var text = action.detail
        if action == .save || action == .saveAndDeploy {
            let changes = model.explorerChanges
            text += "\n\nChanged: " + changes.prefix(8).joined(separator: ", ") + (changes.count > 8 ? " and \(changes.count - 8) more" : "")
            if model.explorerSelectedState == "DEPLOYED" && action == .save { text += "\n\nIt is currently deployed and will need redeploying." }
            let warnings = model.explorerIssues.filter { $0.severity == .warning }
            if !warnings.isEmpty {
                text += "\n\nWarnings (you can still save): " + warnings.prefix(4).map(\.message).joined(separator: " ") + (warnings.count > 4 ? " And \(warnings.count - 4) more." : "")
            }
        }
        return text
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Blueprints Explorer").font(.largeTitle.bold())
                Text("Inspect and edit existing blueprints on \(model.activeConnectionName). Changes are saved to Jamf only when you choose Save.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button { Task { await model.loadExplorerList() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .disabled(model.explorerLoading || model.explorerWorking)
            Button("Close") { if model.explorerDirty { confirmClose = true } else { dismiss() } }.keyboardShortcut(.cancelAction)
        }.padding(18)
    }

    private var list: some View {
        VStack(spacing: 0) {
            TextField("Search blueprints", text: $search).textFieldStyle(.roundedBorder).padding(10)
            if model.explorerLoading { ProgressView().padding() }
            List(filtered) { item in
                Button { Task { await open(item.id) } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.name).font(.headline).lineLimit(1)
                            Spacer()
                            stateBadge(item.id == model.explorerSelectedID ? model.explorerSelectedState : item.state)
                        }
                        if let report = model.explorerReports[item.id] {
                            HStack(spacing: 8) {
                                Label("\(report.succeeded)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                if report.pending > 0 { Label("\(report.pending)", systemImage: "clock.fill").foregroundStyle(.orange) }
                                if report.failed > 0 { Label("\(report.failed) failed", systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
                            }.font(.caption2.bold()).labelStyle(.titleAndIcon)
                        }
                        if !item.description.isEmpty { Text(item.description).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }.padding(.vertical, 3).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(item.id == model.explorerSelectedID ? Color.accentColor.opacity(0.18) : Color.clear)
            }
            if !model.explorerLoading && model.explorerBlueprints.isEmpty {
                Text("No blueprints found.").foregroundStyle(.secondary).padding()
            }
            Text("\(model.explorerBlueprints.count) blueprint(s)").font(.caption).foregroundStyle(.secondary).padding(8)
        }
    }

    private func stateBadge(_ state: String) -> some View {
        let (title, color): (String, Color) = {
            switch state.uppercased() {
            case "DEPLOYED": return ("Deployed", .green)
            case "NOT_DEPLOYED": return ("Not deployed", .secondary)
            case "OUT_OF_DATE": return ("Out of date", .orange)
            default: return ("Unknown", .secondary)
            }
        }()
        return Text(title).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.18))).foregroundStyle(color)
    }

    private func reload() {
        Task {
            await model.reloadExplorerBlueprint()
            // The blueprint may have gained or lost steps in Jamf, so do not stay on one that is gone.
            switch selection {
            case .step(let s) where s >= steps.count: selection = .details
            case .component(let s, let c) where s >= steps.count || c >= ((steps[s]["components"] as? [Any])?.count ?? 0): selection = .details
            default: break
            }
        }
    }

    private func open(_ id: String, force: Bool = false) async {
        if id == model.explorerSelectedID && !force { return }
        if !force && model.explorerDirty { pendingOpenID = id; return }
        selection = .details
        await model.openExplorerBlueprint(id)
    }

    private var steps: [[String: Any]] { model.explorerDraft?["steps"] as? [[String: Any]] ?? [] }

    private func badge(_ issues: [BlueprintIssue]) -> some View {
        let errors = issues.filter { $0.severity == .error }.count
        let warnings = issues.count - errors
        return Group {
            if errors > 0 { Label("\(errors)", systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
            else if warnings > 0 { Label("\(warnings)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        }.font(.caption2.bold()).labelStyle(.titleAndIcon)
    }

    private var outline: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                outlineRow("Details", "doc.text", .details, issues: model.explorerIssues(at: [.key("name")]) + model.explorerIssues(at: [.key("description")]))
                outlineRow("Scope", "person.3", .scope, issues: model.explorerIssues(at: [.key("scope")], includingChildren: true))
                ForEach(steps.indices, id: \.self) { s in
                    let stepPath: [JSONPathStep] = [.key("steps"), .index(s)]
                    HStack(spacing: 2) {
                        outlineRow((steps[s]["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Step \(s + 1)", "list.number", .step(s), issues: model.explorerIssues.filter { $0.step == s && $0.component == nil })
                        Menu {
                            Button("Move Up") { if let n = model.explorerMove(in: [.key("steps")], from: s, by: -1) { selection = .step(n) } }.disabled(s == 0)
                            Button("Move Down") { if let n = model.explorerMove(in: [.key("steps")], from: s, by: 1) { selection = .step(n) } }.disabled(s == steps.count - 1)
                            Divider()
                            Button("Remove Step…", role: .destructive) { pendingRemoval = RemovalTarget(step: s, component: nil) }
                        } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("Step actions")
                    }
                    let components = steps[s]["components"] as? [[String: Any]] ?? []
                    ForEach(components.indices, id: \.self) { c in
                        HStack(spacing: 2) {
                            outlineRow(Self.friendly(components[c]["identifier"] as? String), "puzzlepiece.extension", .component(s, c), issues: model.explorerIssues.filter { $0.step == s && $0.component == c })
                            Menu {
                                Button("Move Up") { if let n = model.explorerMove(in: stepPath + [.key("components")], from: c, by: -1) { selection = .component(s, n) } }.disabled(c == 0)
                                Button("Move Down") { if let n = model.explorerMove(in: stepPath + [.key("components")], from: c, by: 1) { selection = .component(s, n) } }.disabled(c == components.count - 1)
                                Divider()
                                Button("Remove Component…", role: .destructive) { pendingRemoval = RemovalTarget(step: s, component: c) }
                            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("Component actions")
                        }.padding(.leading, 18)
                    }
                    AddComponentMenu(title: "Add component") { component in
                        if let index = model.explorerAddComponent(component, toStep: s) { selection = .component(s, index) }
                    }.padding(.leading, 26).font(.caption)
                }
                Divider().padding(.vertical, 4)
                if steps.count < model.explorerStepLimit {
                    AddComponentMenu(title: "Add step with…") { component in
                        if let index = model.explorerAddStep(component: component) { selection = .step(index) }
                    }.padding(.leading, 8)
                } else {
                    Text("A blueprint can have at most \(model.explorerStepLimit) steps.").font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
                }
            }.padding(10)
        }
        .confirmationDialog(removalTitle, isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let target = pendingRemoval {
                    if let component = target.component { model.explorerRemoveComponent(step: target.step, component: component) }
                    else { model.explorerRemoveStep(target.step) }
                    selection = .details
                }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("This only changes the draft. Nothing is saved to Jamf until you choose Save, and Revert brings it back.")
        }
    }

    private var removalTitle: String {
        guard let target = pendingRemoval else { return "" }
        return target.component == nil ? "Remove Step \(target.step + 1) and its components?" : "Remove this component from Step \(target.step + 1)?"
    }

    private struct RemovalTarget: Identifiable { let step: Int; let component: Int?; var id: String { "\(step)-\(component ?? -1)" } }

    private var problemsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showProblems.toggle()
            } label: {
                HStack {
                    Image(systemName: showProblems ? "chevron.down" : "chevron.right").font(.caption)
                    if model.explorerErrorCount > 0 { Label("\(model.explorerErrorCount) error\(model.explorerErrorCount == 1 ? "" : "s")", systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
                    if model.explorerWarningCount > 0 { Label("\(model.explorerWarningCount) warning\(model.explorerWarningCount == 1 ? "" : "s")", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    Text(model.explorerErrorCount > 0 ? "Errors must be fixed before saving." : "Warnings do not stop you saving.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if showProblems {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.explorerIssues) { issue in
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").foregroundStyle(issue.severity == .error ? .red : .orange)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(issue.plainMessage).font(.callout).textSelection(.enabled)
                                    Text((issue.location.isEmpty ? "" : issue.location + " · ") + "Source: " + issue.source).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let fix = issue.fix { Button(fix.label) { model.explorerApply(fix) }.controlSize(.small) }
                                Button("Show") { jump(to: issue) }.controlSize(.small)
                            }
                        }
                    }.padding(.horizontal, 14).padding(.bottom, 10)
                }.frame(maxHeight: 180)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func jump(to issue: BlueprintIssue) {
        if let s = issue.step, let c = issue.component { selection = .component(s, c) }
        else if let s = issue.step { selection = .step(s) }
        else if case .key("scope")? = issue.path.first { selection = .scope }
        else { selection = .details }
    }

    static func friendly(_ identifier: String?) -> String {
        guard let identifier, !identifier.isEmpty else { return "Component" }
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        return last.replacingOccurrences(of: "-", with: " ").capitalized
    }

    private func outlineRow(_ title: String, _ icon: String, _ target: ExplorerSelection, issues: [BlueprintIssue] = []) -> some View {
        Button { selection = target } label: {
            HStack(spacing: 4) {
                Label(title, systemImage: icon).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                badge(issues)
            }
                .padding(.vertical, 5).padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 6).fill(selection == target ? Color.accentColor.opacity(0.2) : Color.clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var editor: some View {
        if case .component(let s, let c) = selection {
            // The component editor scrolls its own settings, so its title and Settings / Raw JSON switch stay in view.
            ComponentSettingsEditor(step: s, component: c)
                .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selection {
                    case .details: detailsEditor
                    case .scope: ScopeEditor()
                    case .step(let s): StepEditor(step: s)
                    case .component: EmptyView()
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var detailsEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Details").font(.title3.bold())
            TextField("Name", text: stringBinding(["name"])).textFieldStyle(.roundedBorder)
            TextField("Description", text: stringBinding(["description"]), axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder)
            LabeledContent("Blueprint ID", value: model.explorerSelectedID ?? "")
            LabeledContent("Updated", value: (model.explorerDraft?["updated"] as? String) ?? "")
            LabeledContent("State") { stateBadge(model.explorerSelectedState) }
        }
    }

    private func stringBinding(_ keys: [String]) -> Binding<String> {
        let path = keys.map { JSONPathStep.key($0) }
        return Binding(get: { (model.explorerValue(at: path) as? String) ?? "" }, set: { model.explorerSet($0, at: path) })
    }

    private var statusTitle: String {
        let failed = model.explorerSelectedID.flatMap { model.explorerReports[$0]?.failed } ?? 0
        return failed > 0 ? "Deployment Status (\(failed) failed)" : "Deployment Status"
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.explorerWorking { ProgressView().controlSize(.small) }
            Text(model.explorerDirty ? "\(model.explorerChanges.count) unsaved change(s)" : "No unsaved changes").font(.callout).foregroundStyle(.secondary)
            Button { model.showDeploymentStatus = true } label: { Label(statusTitle, systemImage: "chart.bar.doc.horizontal") }
                .disabled(model.explorerSelectedID == nil || model.explorerSelectedState == "NOT_DEPLOYED")
                .help("See how many devices succeeded, are pending or failed for this blueprint")
            Button { devicesFor = model.explorerBlueprints.first { $0.id == model.explorerSelectedID } } label: { Label("Devices", systemImage: "desktopcomputer") }
                .disabled(model.explorerSelectedID == nil || model.explorerSelectedState == "NOT_DEPLOYED")
                .help("Name the devices that succeeded, are pending or failed for this blueprint")
            Spacer()
            Button("Reload") { if model.explorerDirty { confirmReload = true } else { reload() } }
                .disabled(model.explorerSelectedID == nil || model.explorerWorking)
                .help("Read this blueprint again from Jamf, for example after someone changed it there")
            Button("Revert") { model.discardExplorerChanges() }.disabled(!model.explorerDirty || model.explorerWorking)
            Button("Undeploy") { model.requestExplorerAction(.undeploy) }
                .disabled(model.explorerDraft == nil || model.explorerWorking || model.explorerSelectedState == "NOT_DEPLOYED")
            Button(model.explorerSelectedState == "DEPLOYED" ? "Redeploy" : "Deploy") { model.requestExplorerAction(.deploy) }
                .disabled(model.explorerDraft == nil || model.explorerWorking || model.explorerDirty)
            Button("Save and Deploy") { model.requestExplorerAction(.saveAndDeploy) }
                .disabled(!model.explorerDirty || model.explorerWorking || model.explorerErrorCount > 0)
                .help(model.explorerErrorCount > 0 ? "Fix the errors listed under Problems first." : "")
            Button("Save Changes") { model.requestExplorerAction(.save) }
                .buttonStyle(.borderedProminent).disabled(!model.explorerDirty || model.explorerWorking || model.explorerErrorCount > 0)
                .help(model.explorerErrorCount > 0 ? "Fix the errors listed under Problems first." : "")
        }.padding(14)
    }
}

private struct ScopeEditor: View {
    @EnvironmentObject private var model: AppModel
    private let path: [JSONPathStep] = [.key("scope"), .key("deviceGroups")]

    private var ids: [String] { (model.explorerValue(at: path) as? [Any])?.compactMap { $0 as? String } ?? [] }
    private func name(_ id: String) -> String { model.allGroups.first { $0.id == id }?.name ?? "Unknown group (\(id))" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scope").font(.title3.bold())
            Text("The blueprint applies to devices in these groups. At least one group is required.").font(.callout).foregroundStyle(.secondary)
            ForEach(ids, id: \.self) { id in
                HStack {
                    Image(systemName: "person.3.fill").foregroundStyle(.secondary)
                    VStack(alignment: .leading) { Text(name(id)); Text(id).font(.caption2.monospaced()).foregroundStyle(.secondary) }
                    Spacer()
                    Button { model.explorerSet(ids.filter { $0 != id }, at: path) } label: { Label("Remove group", systemImage: "trash") }.buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary).help("Take this group out of the blueprint's scope")
                }
                .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            }
            let available = model.allGroups.filter { !ids.contains($0.id) }
            Menu("Add group") {
                ForEach(available) { group in Button("\(group.name)") { model.explorerSet(ids + [group.id], at: path) } }
            }.disabled(available.isEmpty).fixedSize()
            if model.allGroups.isEmpty { Text("Device groups have not loaded yet. Refresh the workspace to choose from them.").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct StepEditor: View {
    @EnvironmentObject private var model: AppModel
    let step: Int
    @State private var rows: [ActivationConditionRow] = []
    @State private var match: ActivationMatch = .all
    @State private var textMode = false
    @State private var text = ""

    private var namePath: [JSONPathStep] { [.key("steps"), .index(step), .key("name")] }
    private var predicatePath: [JSONPathStep] { [.key("steps"), .index(step), .key("activationPredicate")] }
    private var predicate: String { (model.explorerValue(at: predicatePath) as? String) ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Step \(step + 1)").font(.title3.bold())
            TextField("Step name", text: Binding(get: { (model.explorerValue(at: namePath) as? String) ?? "" }, set: { model.explorerSet($0, at: namePath) }))
                .textFieldStyle(.roundedBorder)
            Divider()
            HStack {
                Text("Activation conditions").font(.headline)
                Spacer()
                Picker("", selection: Binding(get: { textMode }, set: { switchMode($0) })) { Text("Visual").tag(false); Text("Text").tag(true) }
                    .pickerStyle(.segmented).frame(width: 150).labelsHidden()
            }
            if textMode {
                TextEditor(text: $text).font(.system(.caption, design: .monospaced)).frame(height: 110).border(Color.secondary.opacity(0.3))
                    .onChange(of: text) { write($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                if text.count > ActivationPredicate.maxLength { Label("Longer than \(ActivationPredicate.maxLength) characters.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.caption) }
            } else {
                visual
            }
            if !predicate.isEmpty { Text(predicate).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) }
            else { Text("No activation condition: the step is always active.").font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear { load() }
        .onChange(of: step) { _ in load() }
    }

    private var visual: some View {
        VStack(alignment: .leading, spacing: 8) {
            if rows.count > 1 {
                Picker("Match", selection: Binding(get: { match }, set: { match = $0; push() })) { Text("all").tag(ActivationMatch.all); Text("any").tag(ActivationMatch.any) }
                    .pickerStyle(.segmented).frame(width: 220)
            }
            ForEach($rows) { $row in
                HStack {
                    Picker("", selection: Binding(get: { row.attribute }, set: { row.attribute = $0; row.op = $0.operators.first ?? .equals; row.value = $0.choices.first ?? ""; push() })) {
                        ForEach(ActivationAttribute.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 190)
                    Picker("", selection: Binding(get: { row.op }, set: { row.op = $0; push() })) {
                        ForEach(row.attribute.operators) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 150)
                    if row.attribute.choices.isEmpty {
                        TextField(row.attribute == .group ? "Group ID" : "Value", text: Binding(get: { row.value }, set: { row.value = $0; push() })).textFieldStyle(.roundedBorder)
                    } else {
                        Picker("", selection: Binding(get: { row.value }, set: { row.value = $0; push() })) { ForEach(row.attribute.choices, id: \.self) { Text($0).tag($0) } }.labelsHidden()
                    }
                    Button { rows.removeAll { $0.id == row.id }; push() } label: { Label("Remove condition", systemImage: "trash") }.buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
                }
            }
            Button("Add Condition") { rows.append(ActivationConditionRow()); push() }.buttonStyle(.borderless)
        }
    }

    private func load() {
        if let parsed = ActivationPredicate.parse(predicate) {
            rows = parsed.rows; match = parsed.match; textMode = false
        } else {
            rows = []; textMode = true
        }
        text = predicate
    }

    private func switchMode(_ toText: Bool) {
        if toText { text = predicate; textMode = true }
        else if let parsed = ActivationPredicate.parse(text) { rows = parsed.rows; match = parsed.match; textMode = false }
    }

    /// Writes the visual rows. Rows still missing a value are left out until they are filled in.
    private func push() { write(ActivationPredicate.build(rows: rows, match: match)) }

    private func write(_ value: String) {
        if value.isEmpty { model.explorerRemove(at: predicatePath) } else { model.explorerSet(value, at: predicatePath) }
    }
}
