import Foundation

/// Actions in the Blueprints Explorer that change Jamf and so need confirmation.
enum ExplorerAction: String, Identifiable {
    case save, saveAndDeploy, deploy, undeploy
    var id: String { rawValue }

    var title: String {
        switch self {
        case .save: return "Save Changes"
        case .saveAndDeploy: return "Save and Deploy"
        case .deploy: return "Deploy Blueprint"
        case .undeploy: return "Undeploy Blueprint"
        }
    }

    var detail: String {
        switch self {
        case .save: return "The edited name, description, scope and steps replace the saved blueprint in Jamf. A deployed blueprint shows Out of date until it is deployed again."
        case .saveAndDeploy: return "The edits are saved and the blueprint is then deployed to its scoped groups right away."
        case .deploy: return "The blueprint is deployed to its scoped groups."
        case .undeploy: return "The blueprint is removed from its scoped devices."
        }
    }
}

extension AppModel {
    var explorerDirty: Bool {
        guard let draft = explorerDraft, let original = explorerOriginal else { return false }
        return !JSONTree.changedPaths(from: original, to: draft).isEmpty
    }

    var explorerChanges: [String] {
        guard let draft = explorerDraft, let original = explorerOriginal else { return [] }
        return JSONTree.changedPaths(from: original, to: draft)
    }

    var explorerSelectedState: String {
        guard let draft = explorerDraft else { return "UNKNOWN" }
        return ExplorerBlueprintSummary.deploymentState(in: draft)
    }

    func explorerValue(at path: [JSONPathStep]) -> Any? {
        guard let draft = explorerDraft else { return nil }
        return JSONTree.value(in: draft, at: path)
    }

    func explorerSet(_ value: Any, at path: [JSONPathStep]) {
        guard let draft = explorerDraft, let updated = JSONTree.setting(value, in: draft, at: path) as? [String: Any] else { return }
        explorerDraft = updated
    }

    func explorerRemove(at path: [JSONPathStep]) {
        guard let draft = explorerDraft, let updated = JSONTree.removing(in: draft, at: path) as? [String: Any] else { return }
        explorerDraft = updated
    }

    /// Drag and drop: moves the list item at `source` so it sits at `index` in the list at `list`.
    @discardableResult
    func explorerMoveItem(from source: [JSONPathStep], toList list: [JSONPathStep], at index: Int) -> Bool {
        guard let draft = explorerDraft, let updated = JSONTree.moving(in: draft, from: source, toList: list, at: index) as? [String: Any] else { return false }
        explorerDraft = updated
        return true
    }

    func resetExplorer() {
        explorerGeneration += 1
        showExplorer = false
        explorerBlueprints = []
        explorerSelectedID = nil
        explorerDraft = nil
        explorerOriginal = nil
        explorerLoading = false
        explorerWorking = false
        explorerMessage = nil
        explorerPendingAction = nil
        availableComponentIDs = nil
        homeScreenApps = []
        explorerReports = [:]
        explorerReportErrors = [:]
        explorerReportsUpdated = nil
        explorerReportsLoading = false
        showDeploymentStatus = false
        deviceResults = []
        deviceResultsBlueprintID = nil
        deviceResultsLoading = false
        deviceResultsProgress = nil
        deviceResultsNote = nil
        deviceResultsTotal = 0
        deviceResultsQueue = []
        deviceResultsDenied = []
        deviceResultsStop = true
        homeScreenAppsLoaded = false
        homeScreenAppsNote = nil
    }

    /// Loads Jamf Pro's mobile apps once per session. Apple's apps and typing a bundle ID work without it.
    func loadHomeScreenAppsIfNeeded() async {
        guard !homeScreenAppsLoaded, !homeScreenAppsLoading else { return }
        guard ready else { homeScreenAppsNote = "Connect to Jamf to also search your Jamf Pro apps. Apple's apps are listed below."; return }
        homeScreenAppsLoading = true
        defer { homeScreenAppsLoading = false }
        do {
            let apps = try await makePlatform().listMobileApps()
            homeScreenApps = apps
            homeScreenAppsLoaded = true
            homeScreenAppsNote = apps.isEmpty ? "Jamf Pro has no mobile apps yet. Apple's apps are listed, or type a bundle ID." : nil
        } catch {
            homeScreenAppsNote = "Could not load your Jamf Pro apps (\(error.localizedDescription)). Apple's apps are listed, or type a bundle ID. Reading apps needs the Read Mobile Device Apps privilege."
        }
    }

    /// Blueprints that are, or may be, on devices. Ones never deployed have nothing to report.
    var explorerReportable: [ExplorerBlueprintSummary] { explorerBlueprints.filter { $0.state.uppercased() != "NOT_DEPLOYED" } }

    /// Fetches the status report for one blueprint. Only the blueprint being looked at is ever requested.
    func loadDeploymentReport(id: String) async {
        guard ready, !explorerReportsLoading else { return }
        let generation = explorerGeneration
        explorerReportsLoading = true
        defer { if generation == explorerGeneration { explorerReportsLoading = false } }
        guard let platform = try? makePlatform() else { return }
        do {
            let report = try await platform.blueprintReport(id: id)
            guard generation == explorerGeneration else { return }
            explorerReports[id] = report
            explorerReportErrors[id] = nil
        } catch {
            guard generation == explorerGeneration else { return }
            explorerReportErrors[id] = error.localizedDescription
        }
        explorerReportsUpdated = Date()
    }

    static let deviceResultsPageSize = 100
    static let deviceResultsMemberCap = 20_000

    /// What went wrong reading one device, kept so the window can say which privilege is missing.
    private struct DeviceCheck: Sendable {
        var device: DeviceDeployment?
        var denied: Set<PlatformCapability> = []
        var failure: String?
    }

    /// Names which devices succeeded, are pending or failed for a blueprint. It reads the blueprint's scope groups and
    /// their member devices, then checks the first page of devices. Use `loadMoreDeviceResults` for the rest.
    func loadDeviceResults(blueprintID: String) async {
        guard ready else { return }
        let generation = explorerGeneration
        let run = UUID()
        deviceResultsRun = run
        deviceResultsLoading = true
        deviceResultsStop = false
        deviceResultsBlueprintID = blueprintID
        deviceResults = []
        deviceResultsQueue = []
        deviceResultsTotal = 0
        deviceResultsDenied = []
        deviceResultsNote = nil
        deviceResultsProgress = "Reading the blueprint's scope..."
        do {
            let platform = try makePlatform()
            let blueprint = try await fetchExplorerBlueprint(blueprintID)
            guard run == deviceResultsRun else { return }
            let groups = ((blueprint["scope"] as? [String: Any])?["deviceGroups"] as? [Any])?.compactMap { $0 as? String } ?? []
            guard !groups.isEmpty else { deviceResultsNote = "This blueprint is not scoped to any device group."; deviceResultsLoading = false; deviceResultsProgress = nil; return }
            var ids: [String] = []
            var seen = Set<String>()
            for group in groups {
                let members = try await platform.deviceGroupMemberIDs(groupID: group, limit: Self.deviceResultsMemberCap)
                for id in members where seen.insert(id).inserted { ids.append(id) }
                guard run == deviceResultsRun else { return }
                deviceResultsProgress = "Found \(ids.count) devices in scope..."
            }
            guard generation == explorerGeneration, run == deviceResultsRun else { return }
            guard !ids.isEmpty else { deviceResultsNote = "The scoped groups have no devices."; deviceResultsLoading = false; deviceResultsProgress = nil; return }
            if ids.count >= Self.deviceResultsMemberCap { ids = Array(ids.prefix(Self.deviceResultsMemberCap)); deviceResultsNote = "Only the first \(Self.deviceResultsMemberCap) devices in scope can be listed." }
            deviceResultsTotal = ids.count
            deviceResultsQueue = ids
            deviceResultsLoading = false
            await loadMoreDeviceResults(all: false)
        } catch {
            guard generation == explorerGeneration, run == deviceResultsRun else { return }
            deviceResultsLoading = false
            deviceResultsProgress = nil
            if case AppFailure.platform(let issue) = error, let capability = issue.capability { deviceResultsDenied.insert(capability) }
            deviceResultsNote = "Could not read device results: \(error.localizedDescription)"
        }
    }

    /// Checks the next page of devices (or every remaining device) and adds them to the list.
    func loadMoreDeviceResults(all: Bool) async {
        guard ready, !deviceResultsLoading, !deviceResultsQueue.isEmpty, let blueprintID = deviceResultsBlueprintID, let platform = try? makePlatform() else { return }
        let generation = explorerGeneration
        let run = deviceResultsRun
        deviceResultsLoading = true
        deviceResultsStop = false
        defer { if generation == explorerGeneration, run == deviceResultsRun { deviceResultsLoading = false; deviceResultsProgress = nil } }
        var remaining = all ? deviceResultsQueue.count : min(Self.deviceResultsPageSize, deviceResultsQueue.count)
        var failures = 0
        var firstFailure: String?
        while remaining > 0, !deviceResultsStop, run == deviceResultsRun {
            let batch = Array(deviceResultsQueue.prefix(min(6, remaining)))
            let outcomes = await withTaskGroup(of: DeviceCheck.self) { group in
                for id in batch {
                    group.addTask {
                        var check = DeviceCheck()
                        let declarations: [[String: Any]]
                        do { declarations = try await platform.blueprintDeclarations(deviceID: id, blueprintID: blueprintID) } catch {
                            if case AppFailure.platform(let issue) = error, let capability = issue.capability, issue.status == 403 { check.denied.insert(capability) }
                            check.failure = error.localizedDescription
                            return check
                        }
                        var name: String?
                        do { name = try await platform.deviceName(id: id) } catch {
                            if case AppFailure.platform(let issue) = error, let capability = issue.capability, issue.status == 403 { check.denied.insert(capability) }
                        }
                        var device = DeviceDeployment.summarize(id: id, name: name ?? id, declarations: declarations)
                        device.nameKnown = name != nil
                        check.device = device
                        return check
                    }
                }
                var out: [DeviceCheck] = []
                for await result in group { out.append(result) }
                return out
            }
            guard generation == explorerGeneration, run == deviceResultsRun else { return }
            deviceResultsQueue.removeFirst(batch.count)
            remaining -= batch.count
            for outcome in outcomes {
                if let device = outcome.device { deviceResults.append(device) } else { failures += 1; firstFailure = firstFailure ?? outcome.failure }
                deviceResultsDenied.formUnion(outcome.denied)
            }
            deviceResultsProgress = "Checked \(deviceResultsTotal - deviceResultsQueue.count) of \(deviceResultsTotal) devices..."
        }
        if failures > 0, run == deviceResultsRun {
            let reason = firstFailure.map { " First error: \($0)" } ?? ""
            deviceResultsNote = "\(failures) device(s) could not be read and are not listed.\(reason)"
        }
    }

    func stopDeviceResults() { deviceResultsStop = true }

    func loadJamfCatalogIfNeeded() {
        guard jamfCatalog == nil else { return }
        Task {
            let catalog = await Task.detached { try? JamfComponentCatalog.load() }.value
            if let catalog { jamfCatalog = catalog }
        }
    }

    /// Asks the tenant which components it offers, so additions and checks match what it will accept.
    func loadAvailableComponents() async {
        guard ready, availableComponentIDs == nil else { return }
        let generation = explorerGeneration
        do {
            let ids = try await makePlatform().listComponentIdentifiers()
            guard generation == explorerGeneration, !ids.isEmpty else { return }
            availableComponentIDs = ids
            AppLogger.blueprint.notice("Tenant offers \(ids.count) blueprint component(s)")
        } catch {
            AppLogger.blueprint.notice("Could not read the tenant's component list: \(error.localizedDescription, privacy: .private)")
        }
    }

    func explorerRevalidate() {
        guard let draft = explorerDraft else { explorerIssues = []; return }
        let catalog = jamfCatalog ?? (try? JamfComponentCatalog.load())
        guard let catalog else { explorerIssues = []; return }
        explorerIssues = BlueprintValidator(catalog: catalog, apple: explorerSchema, availableIdentifiers: availableComponentIDs).validate(draft)
    }

    var explorerErrorCount: Int { explorerIssues.filter { $0.severity == .error }.count }
    var explorerWarningCount: Int { explorerIssues.filter { $0.severity == .warning }.count }

    func explorerIssues(at path: [JSONPathStep], includingChildren: Bool = false) -> [BlueprintIssue] {
        explorerIssues.filter { issue in
            includingChildren ? issue.path.starts(with: path) : issue.path == path
        }
    }

    func explorerApply(_ fix: IssueFix) {
        if let value = fix.value { explorerSet(value, at: fix.path) } else { explorerRemove(at: fix.path) }
    }

    // MARK: Adding, removing and moving

    var explorerStepLimit: Int { (jamfCatalog?.limits ?? .fallback).stepsMax }

    @discardableResult
    func explorerAddStep(component: [String: Any]) -> Int? {
        guard let draft = explorerDraft else { return nil }
        let steps = draft["steps"] as? [Any] ?? []
        guard steps.count < explorerStepLimit else { explorerMessage = "A blueprint can have at most \(explorerStepLimit) steps."; return nil }
        explorerSet(steps + [JamfScaffold.step(with: component)], at: [.key("steps")])
        return steps.count
    }

    @discardableResult
    func explorerAddComponent(_ component: [String: Any], toStep step: Int) -> Int? {
        guard let components = explorerValue(at: [.key("steps"), .index(step), .key("components")]) as? [Any] else { return nil }
        let limit = (jamfCatalog?.limits ?? .fallback).componentsMax
        guard components.count < limit else { explorerMessage = "A step can have at most \(limit) components."; return nil }
        explorerSet(components + [component], at: [.key("steps"), .index(step), .key("components")])
        return components.count
    }

    func explorerRemoveStep(_ step: Int) { explorerRemove(at: [.key("steps"), .index(step)]) }

    func explorerRemoveComponent(step: Int, component: Int) {
        explorerRemove(at: [.key("steps"), .index(step), .key("components"), .index(component)])
    }

    /// Moves an item in the list at `path` by `offset`. Returns the new index.
    @discardableResult
    func explorerMove(in path: [JSONPathStep], from index: Int, by offset: Int) -> Int? {
        guard var array = explorerValue(at: path) as? [Any] else { return nil }
        let target = index + offset
        guard array.indices.contains(index), array.indices.contains(target) else { return nil }
        array.swapAt(index, target)
        explorerSet(array, at: path)
        return target
    }

    func loadExplorerSchemaIfNeeded() {
        guard explorerSchema == nil else { return }
        Task {
            let catalog = await Task.detached { try? AppleSchemaService.load().0 }.value
            if let catalog { explorerSchema = catalog }
        }
    }

    func loadExplorerList() async {
        guard ready else { explorerMessage = "Configure and test the Platform API first."; return }
        guard !explorerLoading, !explorerWorking else { return }
        let generation = explorerGeneration
        explorerLoading = true
        explorerMessage = nil
        defer { if generation == explorerGeneration { explorerLoading = false } }
        do {
            let list = try await makePlatform().listBlueprints()
            guard generation == explorerGeneration else { return }
            explorerBlueprints = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            AppLogger.blueprint.notice("Explorer loaded \(list.count) blueprint(s)")
        } catch {
            guard generation == explorerGeneration else { return }
            explorerMessage = error.localizedDescription
            ActivityLog.log(.error, "Blueprint", "Explorer could not list Blueprints: \(error.localizedDescription)")
            AppLogger.errors.error("Explorer list failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    func openExplorerBlueprint(_ id: String) async {
        guard !explorerWorking else { return }
        let generation = explorerGeneration
        explorerWorking = true
        explorerMessage = nil
        defer { if generation == explorerGeneration { explorerWorking = false } }
        do {
            let object = try await fetchExplorerBlueprint(id)
            guard generation == explorerGeneration else { return }
            explorerSelectedID = id
            explorerDraft = object
            explorerOriginal = object
            if explorerSelectedState != "NOT_DEPLOYED" { Task { await loadDeploymentReport(id: id) } }
        } catch {
            guard generation == explorerGeneration else { return }
            explorerMessage = error.localizedDescription
            ActivityLog.log(.error, "Blueprint", "Explorer could not open Blueprint \(id): \(error.localizedDescription)")
            AppLogger.errors.error("Explorer open failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func fetchExplorerBlueprint(_ id: String) async throws -> [String: Any] {
        let data = try await makePlatform().blueprintJSON(id: id)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppFailure.message("Jamf returned a blueprint in an unexpected format.")
        }
        return object
    }

    func discardExplorerChanges() { explorerDraft = explorerOriginal }

    /// Reads the open blueprint again from Jamf, replacing the editor with what Jamf holds now.
    func reloadExplorerBlueprint() async {
        guard let id = explorerSelectedID else { return }
        await openExplorerBlueprint(id)
        guard explorerSelectedID == id, !explorerDirty, let fresh = explorerOriginal, let summary = ExplorerBlueprintSummary(json: fresh) else { return }
        if let index = explorerBlueprints.firstIndex(where: { $0.id == summary.id }) { explorerBlueprints[index] = summary }
        if explorerMessage == nil { explorerMessage = "Reloaded \(summary.name) from Jamf." }
    }

    /// Problems that would make Jamf reject the blueprint, as sentences.
    func explorerProblems() -> [String] {
        guard explorerDraft != nil else { return ["No blueprint is open."] }
        explorerRevalidate()
        return explorerIssues.filter { $0.severity == .error }.map(\.message)
    }

    func requestExplorerAction(_ action: ExplorerAction) {
        guard explorerDraft != nil else {
            explorerMessage = "Open a blueprint first."
            return
        }
        guard !explorerWorking else {
            explorerMessage = "Another action is still running. Wait for it to finish."
            ActivityLog.log(.warning, "Blueprint", "Explorer ignored \(action.rawValue): another action is running")
            return
        }
        if action == .save || action == .saveAndDeploy {
            let problems = explorerProblems()
            guard problems.isEmpty else { explorerMessage = problems.joined(separator: "\n"); return }
        }
        if (action == .deploy), explorerDirty {
            explorerMessage = "Save or discard your changes before deploying."
            return
        }
        explorerPendingAction = action
    }

    /// The action is passed in because the confirmation dialog clears `explorerPendingAction`
    /// as it closes, which can happen before this task starts.
    func confirmExplorerAction(_ action: ExplorerAction) async {
        explorerPendingAction = nil
        guard let id = explorerSelectedID, let draft = explorerDraft else {
            explorerMessage = "\(action.title) was not started because no blueprint is open."
            return
        }
        guard !explorerWorking else {
            explorerMessage = "Another action is still running. Wait for it to finish."
            ActivityLog.log(.warning, "Blueprint", "Explorer ignored \(action.rawValue): another action is running")
            return
        }
        ActivityLog.log(.info, "Blueprint", "Explorer \(action.rawValue) started for Blueprint \(id)")
        let generation = explorerGeneration
        explorerWorking = true
        explorerMessage = nil
        defer { if generation == explorerGeneration { explorerWorking = false } }
        var phase = "Preparing"
        var sentBody: [String: Any]?
        let openedStamp = explorerOriginal?["updated"] as? String
        if action == .save || action == .saveAndDeploy {
            let problems = explorerProblems()
            if !problems.isEmpty {
                explorerMessage = "Not saved. Fix these first:\n" + problems.joined(separator: "\n")
                return
            }
        }
        do {
            let platform = try makePlatform()
            if action == .save || action == .saveAndDeploy {
                phase = "Checking for changes made in Jamf"
                let latest = try await fetchExplorerBlueprint(id)
                let opened = explorerOriginal?["updated"] as? String
                if let opened, let current = latest["updated"] as? String, opened != current {
                    throw AppFailure.message("This blueprint was changed in Jamf after you opened it. Reload it, then reapply your edits.")
                }
                phase = "Saving"
                var body: [String: Any] = [:]
                body["name"] = draft["name"]
                if let description = draft["description"] { body["description"] = description }
                body["scope"] = draft["scope"]
                body["steps"] = draft["steps"]
                try await platform.updateBlueprint(id: id, body: try JSONTree.data(body))
                sentBody = body
                AppLogger.blueprint.notice("Explorer saved a blueprint with \(self.explorerChanges.count) change(s)")
                ActivityLog.log(.info, "Blueprint", "Explorer saved Blueprint \(id)", detail: "Changed: " + self.explorerChanges.joined(separator: ", "))
            }
            if action == .deploy || action == .saveAndDeploy {
                phase = "Deploying"
                try await platform.deployBlueprint(id: id)
            }
            if action == .undeploy {
                phase = "Undeploying"
                try await platform.undeployBlueprint(id: id)
            }
            phase = "Reading back the result"
            let target: String? = (action == .undeploy) ? "NOT_DEPLOYED" : (action == .save ? nil : "DEPLOYED")
            var fresh = try await fetchExplorerBlueprint(id)
            var reachedTarget = true
            if let target {
                reachedTarget = ExplorerBlueprintSummary.deploymentState(in: fresh).uppercased() == target
                for delay: UInt64 in [2, 3, 5, 8, 12] where !reachedTarget {
                    try await Task.sleep(nanoseconds: delay * 1_000_000_000)
                    guard generation == explorerGeneration else { return }
                    fresh = try await fetchExplorerBlueprint(id)
                    reachedTarget = ExplorerBlueprintSummary.deploymentState(in: fresh).uppercased() == target
                }
            }
            guard generation == explorerGeneration else { return }
            explorerDraft = fresh
            explorerOriginal = fresh
            let stateTitle = ExplorerBlueprintSummary(json: fresh)?.stateTitle ?? "Unknown"
            var saveNote = ""
            if let sent = sentBody {
                // Read back from Jamf, so the user can see that the edits really are stored there.
                let keys = ["name", "description", "scope", "steps"].filter { sent[$0] != nil }
                let differing = keys.filter { key in
                    // Wrapped in an object because name and description are plain text, which cannot be encoded alone.
                    guard let a = try? JSONTree.data(["v": sent[key] as Any]), let b = fresh[key].flatMap({ try? JSONTree.data(["v": $0]) }) else { return true }
                    return a != b
                }
                let stamp = fresh["updated"] as? String
                if differing.isEmpty {
                    saveNote = " Saved to Jamf and read back: Jamf's copy matches your edits" + (stamp != nil && stamp != openedStamp ? " (updated \(stamp!))." : ".")
                } else {
                    saveNote = " Jamf accepted the save, but its copy differs from what was sent in: \(differing.joined(separator: ", ")). Jamf may have adjusted it; check the Raw JSON."
                }
            }
            if reachedTarget {
                explorerMessage = "\(action.title) finished. State: \(stateTitle).\(saveNote)"
            } else {
                explorerMessage = "\(action.title) was accepted by Jamf, but the state is still \(stateTitle). Jamf applies this in the background; use Reload to check again shortly."
            }
            ActivityLog.log(reachedTarget ? .info : .warning, "Blueprint", "Explorer \(action.rawValue) for Blueprint \(id): \(reachedTarget ? "reached" : "did not yet reach") the expected state; Jamf reports \(stateTitle)")
            if action != .save, let report = try? await platform.blueprintReport(id: id), generation == explorerGeneration { explorerReports[id] = report }
            if action == .undeploy { explorerReports[id] = nil }
            if let summary = ExplorerBlueprintSummary(json: fresh) {
                if let index = explorerBlueprints.firstIndex(where: { $0.id == summary.id }) { explorerBlueprints[index] = summary }
            }
        } catch {
            guard generation == explorerGeneration else { return }
            explorerMessage = "\(phase) failed: \(error.localizedDescription)"
            ActivityLog.log(.error, "Blueprint", "Explorer \(action.rawValue) failed during \(phase) for Blueprint \(id): \(error.localizedDescription)")
            AppLogger.errors.error("Explorer \(action.rawValue, privacy: .public) failed during \(phase, privacy: .public): \(error.localizedDescription, privacy: .private)")
        }
    }
}
