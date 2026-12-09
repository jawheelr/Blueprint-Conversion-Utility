import Foundation
import AppKit

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var platformSecret: String
    @Published private(set) var connections: [PlatformConnection] = []
    @Published private(set) var activeConnectionID: UUID?
    @Published var platformTested = false
    /// True only while the Platform connection is being tested or its workspace loaded.
    @Published private(set) var checkingConnection = false
    @Published var platformAuthenticationFailed = false
    @Published var platformCredentialHealth: PlatformCredentialHealth = .notConfigured
    @Published var profiles: [JamfProfile] = []
    @Published var groups: [DeviceGroup] = []
    @Published private(set) var allGroups: [DeviceGroup] = []
    @Published var groupsLoading = false
    @Published var groupsLoadError: String?
    @Published private(set) var groupsLoadingMore = false
    @Published private(set) var hasMoreGroups = false
    private var nextGroupPage = 0
    private let groupPageSize = 100
    @Published var conversionPlanSummary = "No conversion plan generated."
    @Published var conversionReady = false
    @Published var showUnscopeConfirmation = false
    @Published var operationResult: OperationResult?
    @Published var showTakeoverUnscopeConfirmation = false
    @Published var takeoverUnscopeAcknowledged = false
    @Published var lastTakeoverDeploymentValidated = false
    @Published var lastTakeoverBlueprintID: String?
    @Published var selectedProfile: JamfProfile?
    @Published var selectedProfileID: String?
    @Published var loadingProfileID: String?
    @Published var selectedGroup: DeviceGroup?
    @Published var originalMatchedGroup: DeviceGroup?
    @Published var mobile = false
    @Published var json = "Configure and test the Platform API to begin."
    @Published var status = "Platform API connection is required."
    @Published var scopeNotice = ""
    @Published var busy = false
    @Published var runStage: BlueprintRunStage = .idle
    @Published var runDetail = "Ready to begin."
    @Published var completedRunStages: Set<BlueprintRunStage> = []
    @Published var alert: String?
    @Published var showConnections = false
    @Published var showAbout = false
    @Published var showKB = false
    @Published var showAppleSchema = false
    @Published var showExplorer = false
    @Published var permissionReport: [PermissionCheck] = []
    @Published var explorerBlueprints: [ExplorerBlueprintSummary] = []
    @Published var explorerSelectedID: String?
    @Published var explorerDraft: [String: Any]? { didSet { explorerRevalidate() } }
    @Published var explorerIssues: [BlueprintIssue] = []
    @Published var jamfCatalog: JamfComponentCatalog? { didSet { explorerRevalidate() } }
    /// Component identifiers the tenant offers, once loaded. Nil means not known yet.
    @Published var availableComponentIDs: Set<String>? { didSet { explorerRevalidate() } }
    @Published var deviceResults: [DeviceDeployment] = []
    @Published var deviceResultsBlueprintID: String?
    @Published var deviceResultsLoading = false
    @Published var deviceResultsProgress: String?
    @Published var deviceResultsNote: String?
    @Published var deviceResultsTotal = 0
    @Published var deviceResultsDenied: Set<PlatformCapability> = []
    var deviceResultsQueue: [String] = []
    var deviceResultsStop = false
    /// Identifies the latest device check, so one that was superseded by another blueprint never writes its results.
    var deviceResultsRun = UUID()
    @Published var showDeploymentStatus = false
    @Published var explorerReports: [String: DeploymentReport] = [:]
    @Published var explorerReportErrors: [String: String] = [:]
    @Published var explorerReportsLoading = false
    @Published var explorerReportsUpdated: Date?
    @Published var homeScreenApps: [HomeScreenApp] = []
    @Published var homeScreenAppsLoading = false
    @Published var homeScreenAppsNote: String?
    var homeScreenAppsLoaded = false
    @Published var explorerSchemaVersion = 0
    @Published var explorerOriginal: [String: Any]?
    @Published var explorerLoading = false
    @Published var explorerWorking = false
    @Published var explorerMessage: String?
    @Published var explorerSchema: AppleSchemaCatalog? { didSet { explorerRevalidate() } }
    @Published var explorerPendingAction: ExplorerAction?
    var explorerGeneration = 0
    @Published var showProfileInspector = false
    @Published var showAdvisor = false
    @Published var advice: AdvisorAdvice?
    @Published var adviceRefreshing = false
    private var adviceTask: Task<Void, Never>?
    @Published var profileInspection: ProfileInspectorDocument?
    @Published var profileInspectionError: String?
    @Published var profileInspectionLoading = false
    @Published var profileSettingOverrides: [String: ProfileSettingOverride] = [:]
    @Published var showLogs = false
    @Published var failureReport: FailureReport?
    @Published var showDeploymentReview = false
    @Published var showUpdateAvailable = false
    @Published var editorMode: BlueprintEditorMode = .gui
    @Published var workflowMode: ProfileWorkflowMode = .takeover
    @Published var importMode: ProfileImportMode = .preserveInstalled
    @Published var importScopeMode: ImportScopeMode = .preserveSource
    @Published var takeoverCapabilities = TakeoverCapabilities()
    @Published var takeoverVerdict: TakeoverVerdict = .notEvaluated
    @Published var takeoverMessages: [String] = []
    @Published var takeoverRawOutput = ""
    @Published var takeoverStripDefaults = false
    @Published var takeoverSkipExclusions = false
    @Published var takeoverSkipLimitations = false
    @Published var takeoverIncludeUnsupported = false
    @Published var takeoverEvaluationState: TakeoverEvaluationState = .notEvaluated
    @Published var blueprintName = ""
    @Published var blueprintDescription = ""
    @Published var blueprintStepName = ""
    @Published var blueprintActivationCondition = ""
    @Published var blueprintComponents: [BlueprintComponentOption] = []
    @Published var blueprintEditableFields: [BlueprintEditableField] = []
    @Published var blueprintEditorSearch = ""
    @Published var showAdvancedImportOptions = false
    @Published var showTakeoverDetails = false
    @Published var dryRunEnabled = true
    @Published var deploymentIntent: DeploymentIntent = .createOnly
    @Published var showDeployAndUnscopeConfirmation = false
    @Published var deployAndUnscopeAcknowledged = false
    @Published var deploymentEligibility: DeploymentEligibility = .blocked(["Run Dry Run first."])
    @Published var recommendedApproach: RecommendedProfileApproach = .analyzing
    @Published var selectedApproach: RecommendedProfileApproach = .analyzing
    @Published private(set) var hasUserSelectedApproach = false
    @Published var recommendationReasons: [String] = ["Select a configuration profile."]
    @Published var recommendationIsAutomatic = true
    @Published var takeoverRecommendationTitle = "Select a profile"
    @Published var takeoverRecommendationDetail = "BCU will evaluate the profile and recommend the safest available workflow."
    @Published var jsonValidationMessage = "JSON is valid."
    private var takeoverEvaluationTask: Task<Void, Never>?
    @Published var availableUpdate: AppUpdate?
    @Published var updateDownloadInProgress = false
    @Published var updateDownloadStatus = ""
    @Published var unscopingAcknowledged = false
    @Published var conversionWarnings: [String] = []
    private let profileConvertService = ProfileConvertService()
    private let appUpdateService = AppUpdateService()
    private var profileLoadGeneration = 0
    private var conversionGeneration = 0
    /// Profile the current `json` was generated from; nil when `json` is not a
    /// generated blueprint (loading, failure, or a different selection).
    private var jsonProfileID: String?

    var complete: Bool {
        !settings.platformURL.isEmpty &&
        !settings.platformClientID.isEmpty &&
        !platformSecret.isEmpty &&
        !settings.environmentID.isEmpty
    }
    var ready: Bool { complete && platformTested }


    private let takeoverService = TakeoverImportService()

    init() {
        LegacyIdentityMigration.runIfNeeded()
        let stored = ConnectionStore.loadOrMigrate()
        let active = stored.connections.first { $0.id == stored.activeID } ?? stored.connections[0]
        connections = stored.connections
        activeConnectionID = active.id
        settings = active.applied()
        platformSecret = KeychainStore.readSecret(for: active.id) ?? ""
        refreshPlatformCredentialHealth()
    }

    // MARK: - Platform connections

    var activeConnectionName: String {
        connections.first { $0.id == activeConnectionID }?.displayName ?? "Platform"
    }

    var activeConnectionDraftName: String {
        connections.first { $0.id == activeConnectionID }?.name ?? ""
    }

    func setActiveConnectionName(_ name: String) {
        guard let index = connections.firstIndex(where: { $0.id == activeConnectionID }) else { return }
        connections[index].name = name
    }

    /// Writes the edited settings into the active connection and mirrors it for `bcu`.
    private func persistActiveConnection() throws {
        guard let id = activeConnectionID, let index = connections.firstIndex(where: { $0.id == id }) else { return }
        let name = connections[index].name
        connections[index] = PlatformConnection(id: id, name: name, settings: settings)
        if !platformSecret.isEmpty { try KeychainStore.saveSecret(platformSecret, for: id) }
        try ConnectionStore.save(StoredConnections(connections: connections, activeID: id))
        try mirrorActiveConnection()
    }

    private func mirrorActiveConnection() throws {
        try ConnectionStore.mirrorActive(settings)
        if platformSecret.isEmpty { KeychainStore.deleteMirroredSecret() }
        else { try KeychainStore.saveSecret(platformSecret) }
    }

    private func applyConnection(_ connection: PlatformConnection) {
        activeConnectionID = connection.id
        settings = connection.applied()
        platformSecret = KeychainStore.readSecret(for: connection.id) ?? ""
        try? ConnectionStore.save(StoredConnections(connections: connections, activeID: connection.id))
        try? mirrorActiveConnection()
        refreshPlatformCredentialHealth()
    }

    /// Clears everything loaded from the previous environment so no profile, group or
    /// result from another tenant can remain on screen.
    private func resetWorkspaceForConnectionChange() {
        takeoverEvaluationTask?.cancel()
        adviceTask?.cancel()
        profileLoadGeneration += 1
        conversionGeneration += 1
        jsonProfileID = nil
        selectedProfileID = nil
        loadingProfileID = nil
        selectedProfile = nil
        selectedGroup = nil
        originalMatchedGroup = nil
        profiles = []
        allGroups = []
        groups = []
        hasMoreGroups = false
        nextGroupPage = 0
        scopeNotice = ""
        json = "Configure and test the Platform API to begin."
        takeoverVerdict = .notEvaluated
        takeoverMessages = []
        takeoverRawOutput = ""
        takeoverEvaluationState = .notEvaluated
        conversionWarnings = []
        conversionReady = false
        advice = nil
        adviceRefreshing = false
        profileInspection = nil
        recommendedApproach = .analyzing
        selectedApproach = .analyzing
        hasUserSelectedApproach = false
        recommendationReasons = ["Select a configuration profile."]
        lastTakeoverBlueprintID = nil
        lastTakeoverDeploymentValidated = false
        deploymentEligibility = .blocked(["Run Dry Run first."])
        platformTested = false
        platformAuthenticationFailed = false
        alert = nil
        permissionReport = []
        resetExplorer()
    }

    /// Switches the active environment. From the header (`validate: true`) the new
    /// connection is tested and its workspace loaded; from the Connections window the
    /// connection is only selected for editing and tested with the Test button.
    func selectConnection(_ id: UUID, validate: Bool = true) async {
        guard id != activeConnectionID, !busy,
              let target = connections.first(where: { $0.id == id }) else { return }
        try? persistActiveConnection()
        resetWorkspaceForConnectionChange()
        applyConnection(target)
        AppLogger.connections.info("Switched Platform connection")
        if validate && complete {
            status = "Switching to \(target.displayName)..."
            await launch()
        } else {
            status = complete ? "Test the Platform API for \(target.displayName)." : "Enter the Platform API details for \(target.displayName)."
        }
    }

    func addConnection() {
        guard !busy else { return }
        try? persistActiveConnection()
        resetWorkspaceForConnectionChange()
        var connection = PlatformConnection()
        connection.name = "New connection"
        connections.append(connection)
        applyConnection(connection)
        status = "Enter the Platform API details for the new connection."
    }

    func deleteActiveConnection() async {
        guard !busy, connections.count > 1, let id = activeConnectionID else { return }
        connections.removeAll { $0.id == id }
        KeychainStore.deleteSecret(for: id)
        resetWorkspaceForConnectionChange()
        applyConnection(connections[0])
        AppLogger.connections.info("Removed a Platform connection")
        if complete { status = "Switching to \(activeConnectionName)..."; await launch() }
        else { status = "Enter the Platform API details for \(activeConnectionName)." }
    }


    func launch() async {
        let info = Bundle.main.infoDictionary
        ActivityLog.log(.info, "App", "Blueprint Conversion Utility \(info?["CFBundleShortVersionString"] as? String ?? "?") on macOS \(ProcessInfo.processInfo.operatingSystemVersionString); connection \(activeConnectionName) (\(URLComponents(string: settings.platformURL)?.host ?? settings.platformURL))")
        await detectTakeoverCapabilities()
        status = "Validating saved Platform API connection..."
        guard complete else {
            status = "Platform API configuration is incomplete."
            showConnections = true
            return
        }

        busy = true
        checkingConnection = true
        alert = nil
        platformTested = false
        defer { busy = false; checkingConnection = false }
        let usable = await runAccessChecks()
        if usable {
            platformTested = true
            platformAuthenticationFailed = false
            refreshPlatformCredentialHealth()
            if permissionReport.contains(where: { $0.capability == .groupsRead && !$0.isOK }) {
                status = "Connected, but device groups cannot be read."
                alert = connectionProblem
                showConnections = true
                return
            }
            showConnections = false
            status = "Platform API ready. Loading workspace..."
            await load()
        } else {
            status = "Platform API connection test failed."
            platformAuthenticationFailed = true
            refreshPlatformCredentialHealth()
            alert = connectionProblem ?? "The Platform API connection test failed."
            showConnections = true
        }
    }

    func save() throws {
        guard complete else {
            throw AppFailure.message(
                "Complete the Platform API URL, Client ID, Client Secret, and Platform Environment ID."
            )
        }
        try persistActiveConnection()
        status = ready ? "Platform API connection passed." : "Saved. Test the Platform API."
        AppLogger.connections.info("Platform API connection settings saved")
    }

    func testPlatform() async {
        busy = true
        checkingConnection = true
        status = "Testing Platform API and Platform profile gateway..."
        alert = nil
        defer { busy = false; checkingConnection = false }
        let usable = await runAccessChecks()
        if usable {
            platformTested = true
            platformAuthenticationFailed = false
            refreshPlatformCredentialHealth()
            if let problem = limitedAccessProblem {
                status = "Connected with limited access: \(problem)"
            } else {
                status = "Platform API connection and configuration-profile access passed."
            }
            AppLogger.connections.info("Platform API test passed; limitedAccess=\(self.limitedAccessProblem != nil)")
            ActivityLog.log(limitedAccessProblem == nil ? .info : .warning, "Connections", "Platform API test passed for \(activeConnectionName)", detail: permissionReportText)
        } else {
            platformTested = false
            platformAuthenticationFailed = true
            refreshPlatformCredentialHealth()
            alert = connectionProblem ?? "The Platform API connection test failed."
            status = "Platform API connection test failed."
            AppLogger.connections.error("Platform API test failed: \(self.connectionProblem ?? "unknown", privacy: .private)")
            ActivityLog.log(.error, "Connections", "Platform API test failed for \(activeConnectionName): \(connectionProblem ?? "unknown")", detail: permissionReportText)
        }
    }

    /// Read-only checks of the token, profiles, device groups and Blueprints. Changes nothing in Jamf.
    /// Returns true when the token and configuration-profile access work, the minimum BCU needs.
    private func runAccessChecks() async -> Bool {
        let platform: PlatformClient
        let profiles: PlatformProfileClient
        do {
            platform = try makePlatform()
            profiles = try makeSourceProfiles()
        } catch {
            permissionReport = [PermissionCheck(capability: .token, state: .failed(error.localizedDescription))]
            return false
        }
        var checks = await platform.probeReadAccess()
        let tokenOK = checks.first { $0.capability == .token }?.isOK == true
        if tokenOK {
            checks.append(await profiles.probeProfileAccess())
        } else {
            checks.append(PermissionCheck(capability: .profilesRead, state: .notChecked("Needs a working access token first.")))
        }
        for capability in PlatformCapability.allCases where capability.checkedWhenUsed {
            checks.append(PermissionCheck(capability: capability, state: .notChecked("Checked when used. If Jamf refuses it, BCU tells you to grant \(capability.grant).")))
        }
        let order = PlatformCapability.allCases
        permissionReport = checks.sorted { (order.firstIndex(of: $0.capability) ?? 0) < (order.firstIndex(of: $1.capability) ?? 0) }
        let profilesOK = permissionReport.first { $0.capability == .profilesRead }?.isOK == true
        return tokenOK && profilesOK
    }

    /// First problem found by the last test, in plain language.
    var connectionProblem: String? {
        permissionReport.compactMap { $0.problem }.first
    }

    /// A read capability that is missing even though the connection works.
    var limitedAccessProblem: String? {
        guard platformTested else { return nil }
        return permissionReport.first { !$0.isOK && !$0.capability.checkedWhenUsed && $0.problem != nil }?.problem
    }

    var permissionReportText: String {
        permissionReport.map { check in
            let state: String
            switch check.state {
            case .ok: state = "OK"
            case .denied(let issue): state = "Denied: \(issue.details)"
            case .failed(let text): state = "Failed: \(text)"
            case .notChecked(let text): state = "Not checked: \(text)"
            }
            return "\(check.capability.title): \(state)"
        }.joined(separator: "\n")
    }

    func load() async {
        guard ready else { showConnections = true; return }

        // Groups must be ready before a selected profile's source scope is
        // evaluated so the Deployment picker can auto-select its target.
        await run("Loading Platform device groups...") {
            let firstPage = try await self.makePlatform().groups(page: 0, pageSize: self.groupPageSize)
            self.allGroups = firstPage.groups
            self.nextGroupPage = 1
            self.hasMoreGroups = firstPage.hasMore
            self.applyGroupFilter()
            let familyName = self.mobile ? "mobile" : "computer"
            AppLogger.groups.info(
                "Loaded \(self.allGroups.count) Platform groups; family=\(familyName, privacy: .public); compatible=\(self.groups.count)"
            )
        }
        guard alert == nil else { return }
        await refreshSelectedProfileType()
        if alert == nil {
            status = "Loaded \(profiles.count) profiles and \(groups.count) compatible groups."
        }
    }

    func refreshSelectedProfileType() async {
        guard ready else { showConnections = true; return }
        profileLoadGeneration += 1
        applyGroupFilter()
        selectedProfileID = nil
        loadingProfileID = nil
        selectedProfile = nil
        selectedGroup = nil
        originalMatchedGroup = nil
        profiles.removeAll()
        scopeNotice = ""
        json = "Loading configuration profiles..."
        await run(mobile ? "Loading mobile device profiles..." : "Loading computer profiles...") {
            self.profiles = try await self.makeSourceProfiles().profiles(mobile: self.mobile)
            AppLogger.profiles.info(
                "Profile list backend: Platform API /proclassic gateway"
            )
            AppLogger.profiles.info("Loaded \(self.profiles.count) profiles; mobile=\(self.mobile)")
        }
        if alert == nil {
            status = "Loaded \(profiles.count) \(mobile ? "mobile device" : "computer") profiles."
            json = "Select a configuration profile to generate a blueprint."
        }
    }

    func saveProfileSettingOverride(_ value: ProfileSettingOverride) {
        profileSettingOverrides[value.nodeID] = value
    }

    func removeProfileSettingOverride(nodeID: String) {
        profileSettingOverrides.removeValue(forKey: nodeID)
    }

    var unresolvedInspectorRecommendations: Int {
        guard let document = profileInspection else { return 0 }
        return document.payloads.reduce(0) { total, payload in
            total + countUnresolved(payload.nodes, payload: payload)
        }
    }

    private func countUnresolved(_ nodes: [ProfileInspectorNode], payload: ProfileInspectorPayload) -> Int {
        nodes.reduce(0) { total, node in
            let evaluation = SettingEvaluationService.evaluate(node, payload: payload)
            let requiresAction = evaluation.recommendation.priority >= SettingRecommendation.review.priority
            let resolved = profileSettingOverrides[node.id] != nil
            return total + (requiresAction && !resolved ? 1 : 0) + countUnresolved(node.children, payload: payload)
        }
    }

    private func buildProfileInspection(for profile: JamfProfile, generation: Int) {
        guard generation == profileLoadGeneration, selectedProfileID == profile.id else { return }
        do {
            let (catalog, _) = try AppleSchemaService.load()
            let document = ProfileParser(catalog: catalog).parse(profile)
            guard generation == profileLoadGeneration, selectedProfileID == profile.id else { return }
            profileInspection = document
            profileInspectionError = nil
            profileInspectionLoading = false
            AppLogger.profiles.info("Parsed profile inspector document; profile=\(profile.id, privacy: .public); payloads=\(document.payloadCount); settings=\(document.settingCount); unknown=\(document.unknownSettingCount)")
        } catch {
            profileInspection = nil
            profileInspectionError = error.localizedDescription
            profileInspectionLoading = false
            AppLogger.profiles.error("Profile inspector parse failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    func reloadCompatibleGroups() async {
        guard ready else { return }
        groupsLoading = true
        groupsLoadError = nil
        defer { groupsLoading = false }
        do {
            let firstPage = try await makePlatform().groups(page: 0, pageSize: groupPageSize)
            allGroups = firstPage.groups
            nextGroupPage = 1
            hasMoreGroups = firstPage.hasMore
            applyGroupFilter()
            status = "Loaded \(groups.count) compatible \(mobile ? "mobile-device" : "computer") groups."
        } catch {
            groupsLoadError = error.localizedDescription
            status = "Unable to load compatible groups."
        }
    }

    func loadMoreGroupsIfNeeded(currentGroup: DeviceGroup) async {
        guard hasMoreGroups,
              !groupsLoading,
              !groupsLoadingMore,
              let index = groups.firstIndex(where: { $0.id == currentGroup.id }),
              index >= max(0, groups.count - 10) else { return }

        groupsLoadingMore = true
        defer { groupsLoadingMore = false }
        do {
            let page = try await makePlatform().groups(page: nextGroupPage, pageSize: groupPageSize)
            let existingIDs = Set(allGroups.map(\.id))
            let additions = page.groups.filter { !existingIDs.contains($0.id) }
            allGroups.append(contentsOf: additions)
            nextGroupPage += 1
            hasMoreGroups = page.hasMore && !additions.isEmpty
            applyGroupFilter()
            status = hasMoreGroups
                ? "Loaded \(groups.count) compatible groups. Scroll for more."
                : "Loaded all \(groups.count) compatible groups."
        } catch {
            groupsLoadError = error.localizedDescription
            status = "Unable to load additional groups."
        }
    }

    func select(_ profile: JamfProfile) async {
        profileLoadGeneration += 1
        let generation = profileLoadGeneration
        let selectedID = profile.id

        // Retain the lightweight list object immediately so the row remains
        // highlighted while full profile details and conversion data load.
        takeoverEvaluationTask?.cancel()
        jsonProfileID = nil
        conversionGeneration += 1
        profileInspection = nil
        profileInspectionError = nil
        profileInspectionLoading = true
        profileSettingOverrides = [:]
        lastTakeoverDeploymentValidated = false
        lastTakeoverBlueprintID = nil
        takeoverUnscopeAcknowledged = false
        showTakeoverUnscopeConfirmation = false
        dryRunEnabled = true
        deploymentIntent = .createOnly
        deployAndUnscopeAcknowledged = false
        showDeployAndUnscopeConfirmation = false
        recommendedApproach = .analyzing
        selectedApproach = .analyzing
        hasUserSelectedApproach = false
        recommendationReasons = ["BCU is asking jamf-cli to discover the safest supported approach."]
        recommendationIsAutomatic = true
        takeoverVerdict = .notEvaluated
        takeoverMessages = []
        adviceTask?.cancel(); advice = nil; adviceRefreshing = false
        takeoverRawOutput = ""
        takeoverEvaluationState = .waiting
        runStage = .idle
        runDetail = "Analyzing Configuration Profile…\nProfile: \(profile.name)\nProfile ID: \(profile.id)"
        completedRunStages = []
        selectedGroup = nil
        selectedProfileID = selectedID
        selectedProfile = profile
        loadingProfileID = selectedID
        recommendedApproach = .analyzing
        selectedApproach = .analyzing
        hasUserSelectedApproach = false
        recommendationReasons = ["BCU is asking jamf-cli to discover the safest supported approach."]
        recommendationIsAutomatic = true
        conversionReady = false
        conversionPlanSummary = "Loading profile and conversion data..."
        json = "Loading and converting \(profile.name)..."
        status = "Loading \(profile.name)..."
        alert = nil

        do {
            let detail = try await makeSourceProfiles().profileDetail(
                profile,
                mobile: mobile
            )
            guard generation == profileLoadGeneration,
                  selectedProfileID == selectedID else { return }

            selectedProfile = detail
            applyScope(detail)
            await generateHybrid()
            buildProfileInspection(for: detail, generation: generation)
            workflowMode = takeoverCapabilities.commandAvailable ? .takeover : .standard
            if takeoverCapabilities.commandAvailable {
                scheduleAutomaticTakeoverEvaluation()
            } else {
                recommendedApproach = conversionReady ? .convert : .unavailable
                recommendationReasons = conversionReady
                    ? ["The bundled jamf-cli does not expose profile takeover; standard conversion is available."]
                    : ["No supported takeover or conversion path is currently available."]
            }
        } catch {
            guard generation == profileLoadGeneration,
                  selectedProfileID == selectedID else { return }
            profileInspectionLoading = false
            profileInspectionError = error.localizedDescription
            conversionReady = false
            conversionPlanSummary = "Unable to load profile."
            json = "Profile loading failed.\n\n\(error.localizedDescription)"
            status = "Unable to load \(profile.name)."
            alert = error.localizedDescription
            ActivityLog.log(.error, "Profiles", "Unable to load profile \(profile.id) (\(profile.name)): \(error.localizedDescription)")
            AppLogger.errors.error("\(error.localizedDescription, privacy: .private)")
        }

        if generation == profileLoadGeneration,
           selectedProfileID == selectedID {
            loadingProfileID = nil
        }
    }

    private func applyGroupFilter() {
        let expected: DeviceGroupFamily = mobile ? .mobile : .computer
        groups = allGroups.filter { $0.family == expected }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let selectedGroup, !groups.contains(where: { $0.id == selectedGroup.id }) {
            self.selectedGroup = nil
        }
    }

    private func applyScope(_ profile: JamfProfile) {
        AppLogger.profiles.info("Selected profile ID=\(profile.id, privacy: .public) name=\(profile.name, privacy: .private)")
        AppLogger.scope.info("Scope groups=\(profile.scope.groupNames.count) devices=\(profile.scope.individualDeviceCount) limitations=\(profile.scope.limitationCount) exclusions=\(profile.scope.exclusionCount)")

        let sourceGroups = profile.scope.groupNames
        let expectedFamily: DeviceGroupFamily = mobile ? .mobile : .computer
        let compatibleGroups = groups.filter { $0.family == expectedFamily }

        let exactMatch = compatibleGroups.first { candidate in
            sourceGroups.contains {
                $0.compare(candidate.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
        }
        let normalizedMatch = compatibleGroups.first { candidate in
            let candidateName = normalize(candidate.name)
            return sourceGroups.contains { normalize($0) == candidateName }
        }
        let match = exactMatch ?? normalizedMatch
        originalMatchedGroup = match
        selectedGroup = match

        if let match {
            let method = exactMatch != nil ? "exact name" : "normalized name"
            let sourceGroupSummary = sourceGroups.joined(separator: ", ")
            AppLogger.scope.info(
                "Matched source group to Platform group: source=\(sourceGroupSummary, privacy: .private), target=\(match.name, privacy: .private), family=\(expectedFamily.rawValue, privacy: .public), method=\(method, privacy: .public)"
            )
        }

        var messages: [String] = [
            "\(profile.name) (Profile ID \(profile.id)) — Scoped to: \(profile.scope.summary)"
        ]
        if !profile.scope.allDevices && profile.scope.groupNames.isEmpty && profile.scope.individualDeviceCount == 0 && profile.scope.otherTargetCount == 0 {
            messages.append("ⓘ Source profile has 0 associated devices and groups. Conversion is allowed; choose a Platform device group before submission.")
        }
        if let selectedGroup {
            messages.append("✓ Auto-selected matching group: \(selectedGroup.name)")
            AppLogger.scope.info("Auto-selected Platform group ID=\(selectedGroup.id, privacy: .public) name=\(selectedGroup.name, privacy: .private)")
        } else if !profile.scope.groupNames.isEmpty {
            messages.append("⚠ No Platform group matched the profile scope.")
            AppLogger.scope.warning("No Platform group matched profile ID=\(profile.id, privacy: .public)")
        }
        if profile.scope.individualDeviceCount == 1 {
            let deviceType = mobile ? "mobile device" : "computer"
            messages.append("⚠ Profile is scoped directly to 1 \(deviceType); direct device scope cannot be mapped to a Platform group.")
            AppLogger.scope.warning("Profile ID=\(profile.id, privacy: .public) is scoped directly to one \(deviceType, privacy: .public)")
        }
        scopeNotice = messages.joined(separator: "\n")
    }

    private func normalize(_ value: String) -> String {
        let folded = value.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        )
        let scalars = folded.unicodeScalars.map { scalar in
            CharacterSet.alphanumerics.contains(scalar) ? String(scalar) : " "
        }
        return scalars.joined()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    // MARK: - Failure follow-ups

    func jamfProProfileURL(id: String, mobile: Bool) -> URL? {
        JamfProLinks.profileURL(base: settings.jamfProURL, id: id, mobile: mobile)
    }

    /// Finds the profile's page. Uses the address saved on the connection if there is one, then
    /// asks Jamf for it through the Platform API and remembers the answer on the connection.
    /// `reason` explains why no link could be built, so the caller can fall back to asking.
    func resolveJamfProProfileURL(id: String, mobile: Bool) async -> (url: URL?, reason: String?) {
        if let url = jamfProProfileURL(id: id, mobile: mobile) { return (url, nil) }
        do {
            let found = try await makePlatform().jamfProServerURL()
            if let problem = JamfProLinks.validationProblem(found) {
                ActivityLog.log(.warning, "Connection", "Jamf returned a Jamf Pro address that cannot be used: \(problem)")
                return (nil, problem)
            }
            setJamfProURL(found)
            ActivityLog.log(.info, "Connection", "Found the Jamf Pro address from the Platform API (\(URL(string: found)?.host ?? "unknown host")) and saved it with the connection")
            return (jamfProProfileURL(id: id, mobile: mobile), nil)
        } catch {
            ActivityLog.log(.warning, "Connection", "Could not look up the Jamf Pro address: \(error.localizedDescription)")
            return (nil, error.localizedDescription)
        }
    }

    func setJamfProURL(_ raw: String) {
        settings.jamfProURL = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        try? persistActiveConnection()
    }

    /// Take over was refused, so create the Blueprint as a conversion instead, keeping the same
    /// deploy intent. The switch counts as the administrator's own choice, so the automatic
    /// recommendation does not undo it.
    func convertInsteadAndRetry(_ intent: DeploymentIntent) async {
        guard !busy, let profile = selectedProfile else { return }
        hasUserSelectedApproach = true
        applySelectedApproach(.convert, automatic: false)
        ActivityLog.log(.info, "Takeover", "Take over was not possible for profile \(profile.id); switching to Convert (\(intent.title))")
        if intent.requestsUnscope {
            requestCreateDeployAndUnscope()
            return
        }
        if intent.requestsDeployment {
            let safeguards = evaluateDeploymentSafeguards()
            guard safeguards.canDeploy else {
                alert = "Deployment is held for review:\n" + safeguards.reasons.joined(separator: "\n")
                return
            }
        }
        await runTakeoverImport(dryRun: false, deploymentIntent: intent)
    }

    /// The on-screen result when the Blueprint is in place but the Classic profile could not be unscoped.
    private func unscopeFailureReport(title: String, profile: JamfProfile, error: Error, context: String) -> FailureReport {
        let reason = error.localizedDescription
        let first = reason.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? reason
        var lines = [
            "Configuration Profile: \(profile.name)",
            "Profile ID: \(profile.id) (\(mobile ? "mobile" : "computer"))",
            "Connection: \(activeConnectionName)",
            "Time: \(Date().formatted(date: .abbreviated, time: .standard))"
        ]
        if !context.isEmpty { lines += ["", context] }
        lines += ["", "--- Error ---", reason]
        ActivityLog.log(.error, "Deployment", "Unscope of profile \(profile.id) failed: \(first)")
        return FailureReport(
            title: title,
            summary: ActivityLog.shared.redact(first),
            nextStep: "The Classic profile is still scoped. Open it in Jamf Pro and remove its scope by hand. The original scope was saved before the attempt in ~/Library/Application Support/Blueprint Conversion Utility/Scope Backups.",
            details: ActivityLog.shared.redact(lines.joined(separator: "\n")),
            actions: [.openProfile(id: profile.id, mobile: mobile)]
        )
    }

    // MARK: - Create and deploy buttons

    /// True when the app (automatically) or the administrator chose to take over the installed profile.
    var takeoverSelected: Bool { workflowMode == .takeover && importMode == .preserveInstalled }

    /// Title for the create buttons. Choosing take over is part of the button itself, so what
    /// it will do is stated on it.
    func createButtonTitle(deploying: Bool) -> String {
        if dryRunEnabled { return "Turn Off Dry Run to Create" }
        let action = takeoverSelected ? "Take Over" : (importMode == .convert ? "Create Converted Blueprint" : "Import Profile Blueprint")
        return deploying ? action + " and Deploy Now" : action + " (Scope Only, Don't Deploy)"
    }

    /// One line under the buttons saying what they will do for the chosen approach.
    var createButtonNote: String {
        if takeoverSelected {
            return takeoverVerdict == .supported
                ? "Take over: the Blueprint adopts the profile already installed on devices, so deploying does not install a second copy."
                : "Take over: the Blueprint is created only if jamf-cli confirms it can adopt the installed profile. Otherwise nothing is created and the reasons are shown."
        }
        if importMode == .convert {
            return "Convert: the Blueprint installs beside the Classic profile and both stay active. Deploying can produce conflicting settings."
        }
        return ""
    }

    func evaluateDeploymentSafeguards() -> DeploymentEligibility {
        guard ready else { return .blocked(["API configuration is incomplete."]) }
        guard let profile = selectedProfile else { return .blocked(["Select a configuration profile."]) }
        if importScopeMode == .overrideSelected {
            guard let group = selectedGroup else { return .blocked(["Select a compatible Platform group."]) }
            let expected: DeviceGroupFamily = mobile ? .mobile : .computer
            guard group.family == expected else { return .blocked(["The selected group does not match the configuration profile family."]) }
        }
        // Dry Run establishes the takeover verdict. Requiring a Supported verdict
        // before Dry Run creates a circular gate and prevents evaluation entirely.
        // Only a real preserve-installed operation requires the prior Supported verdict.
        if !dryRunEnabled && workflowMode == .takeover && importMode == .preserveInstalled && takeoverVerdict != .supported {
            return .reevaluationRequired(["Run Dry-Run Preview and receive a current Takeover Supported verdict before creating or deploying."])
        }
        var review: [String] = []
        if profile.scope.individualDeviceCount > 0 { review.append("Direct-device assignments cannot be mapped automatically.") }
        if profile.scope.limitationCount > 0 { review.append("Profile limitations cannot be represented safely for automatic deployment.") }
        if profile.scope.exclusionCount > 0 && takeoverSkipExclusions { review.append("Exclusions were skipped and require review.") }
        if !profile.scope.allDevices && profile.scope.groupNames.isEmpty && profile.scope.individualDeviceCount == 0 && profile.scope.otherTargetCount == 0 && importScopeMode == .preserveSource { review.append("The source profile is unscoped.") }
        guard jsonValidationMessage.localizedCaseInsensitiveContains("invalid") == false else { return .blocked([jsonValidationMessage]) }
        return review.isEmpty ? .allowed : .createOnly(review)
    }

    func requestCreateDeployAndUnscope() {
        deploymentIntent = .createDeployAndUnscope
        deployAndUnscopeAcknowledged = false
        showDeployAndUnscopeConfirmation = true
    }

    func confirmCreateDeployAndUnscope() {
        guard deployAndUnscopeAcknowledged else {
            alert = "Acknowledge the deployment and unscoping safeguards before continuing."
            return
        }
        showDeployAndUnscopeConfirmation = false
        Task { await performGuidedFinalAction(deploymentIntent: .createDeployAndUnscope) }
    }

    func performGuidedFinalAction(deploymentIntent requestedIntent: DeploymentIntent? = nil) async {
        guard !busy else { return }
        guard ready else {
            alert = "Configure and test the required APIs before continuing."
            runStage = .failed; runDetail = "API configuration is incomplete."
            return
        }
        guard selectedProfile != nil else {
            alert = "Select a configuration profile first."
            runStage = .failed; runDetail = "No configuration profile is selected."
            return
        }

        deploymentIntent = requestedIntent ?? deploymentIntent
        deploymentEligibility = evaluateDeploymentSafeguards()
        guard deploymentEligibility.canCreate else {
            runStage = .failed
            runDetail = deploymentEligibility.reasons.joined(separator: "\n")
            alert = runDetail
            return
        }
        if deploymentIntent.requestsDeployment && !deploymentEligibility.canDeploy {
            runStage = .failed
            runDetail = "Automatic deployment is held for scope review. Create Only remains available.\n" + deploymentEligibility.reasons.joined(separator: "\n")
            alert = runDetail
            return
        }

        completedRunStages = []
        runStage = .validatingAPI
        runDetail = "Checking API configuration and credentials."
        completedRunStages.insert(.validatingAPI)

        if workflowMode == .takeover && takeoverCapabilities.commandAvailable {
            if importMode == .preserveInstalled && !dryRunEnabled && !takeoverCapabilities.supportsTakeoverOnly {
                runStage = .failed; runDetail = "The bundled jamf-cli does not expose --takeover-only."; alert = runDetail; return
            }
            if deploymentIntent.requestsDeployment && !takeoverCapabilities.supportsDeploy {
                runStage = .failed; runDetail = "The bundled jamf-cli does not expose --deploy."; alert = runDetail; return
            }
            runStage = .preparing
            runDetail = "Preparing the public jamf-cli import-profile operation."
            completedRunStages.insert(.preparing)
            runStage = .downloadingProfile
            runDetail = "jamf-cli is downloading and evaluating the selected configuration profile."
            await runTakeoverImport(dryRun: dryRunEnabled, automatic: false, deploymentIntent: deploymentIntent)

            if takeoverVerdict == .failed {
                runStage = .failed
                runDetail = takeoverMessages.first ?? "jamf-cli did not return a usable takeover result."
                return
            }
            if dryRunEnabled {
                completedRunStages.formUnion([.downloadingProfile, .resolvingScope, .processingPayloads, .evaluatingTakeover])
                runStage = .validatingJSON
                runDetail = "Validating the Blueprint result."
                if jsonValidationMessage.localizedCaseInsensitiveContains("invalid") {
                    runStage = .failed; runDetail = jsonValidationMessage; return
                }
                completedRunStages.insert(.validatingJSON)
                runStage = .completed
                runDetail = "Dry-run preview completed. No Blueprint was created."
            }
            // Real operations set their own completed/partial/failed result and must not be overwritten here.
            return
        }

        // Standard conversion uses BCU's conversion preflight, then opens the existing
        // deployment review for an explicit real creation choice.
        runStage = .downloadingProfile
        runDetail = "Loading and converting the selected configuration profile."
        busy = true
        await generateHybrid()
        busy = false
        guard conversionReady else {
            runStage = .failed
            runDetail = conversionPlanSummary
            return
        }
        completedRunStages.formUnion([.downloadingProfile, .resolvingScope, .processingPayloads, .generatingBlueprint])
        runStage = .validatingJSON
        runDetail = "Validating generated Blueprint JSON."
        guard !jsonValidationMessage.localizedCaseInsensitiveContains("invalid") else {
            runStage = .failed; runDetail = jsonValidationMessage; return
        }
        completedRunStages.insert(.validatingJSON)
        if dryRunEnabled {
            runStage = .completed
            runDetail = "Dry-run preview completed. No Blueprint was created."
        } else {
            runStage = .awaitingDeployment
            runDetail = "Choose how to create and distribute the Blueprint."
            requestCreate()
        }
    }

    func generate() { Task { await generateHybrid() } }

    private func generateHybrid() async {
        guard let profile = selectedProfile else { return }
        // Only the most recent conversion for the current selection may write
        // `json`; a slower, older one must never overwrite it.
        conversionGeneration += 1
        let token = conversionGeneration
        let profileID = profile.id
        func isCurrent() -> Bool { token == conversionGeneration && selectedProfile?.id == profileID }
        do {
            let result = try await profileConvertService.convert(profile)
            guard isCurrent() else { return }
            let components = (result.components ?? []).map(\.dictionary)
            guard !components.isEmpty else { throw AppFailure.message("profileconvert produced no components.") }

            var warnings = result.warnings ?? []
            let redacted = BlueprintPayloadSanitizer.redactedCredentialFields(in: profile.payloads)
            if !redacted.isEmpty {
                warnings.append("Redacted credential value(s) in the source profile would be submitted as placeholder text: \(redacted.joined(separator: ", ")). Re-enter these in the Blueprint before deploying.")
            }
            conversionWarnings = warnings
            var summary = (result.conversions ?? []).isEmpty
                ? "jamf-cli profileconvert: legacy component ready"
                : (result.conversions ?? []).map { "jamf-cli profileconvert: \($0)" }.joined(separator: "\n")
            if !warnings.isEmpty { summary += "\n\n" + warnings.map { "⚠ \($0)" }.joined(separator: "\n") }
            conversionPlanSummary = summary
            refreshAdvice()

            let name = result.displayName?.isEmpty == false ? result.displayName! : profile.name
            let object: [String: Any] = [
                "name": "\(name) (from Configuration Profile #\(profile.id))",
                "description": profile.description.isEmpty ? "Converted from configuration profile ID \(profile.id)." : profile.description,
                "scope": ["deviceGroups": selectedGroup.map { [$0.id] } ?? []],
                "steps": [["name": name, "components": components]]
            ]
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            json = String(data: data, encoding: .utf8) ?? ""
            jsonProfileID = profileID
            conversionReady = true
            loadBlueprintGUIFromJSON()
            status = "Hybrid jamf-cli conversion preflight passed."
        } catch {
            guard isCurrent() else { return }
            conversionReady = false
            jsonProfileID = nil
            conversionPlanSummary = "jamf-cli profileconvert failed: \(error.localizedDescription)"
            json = "Conversion failed before Platform submission.\n\n\(error.localizedDescription)"
            status = "Conversion failed."
        }
    }

    func requestTakeoverUnscopeReview() {
        guard lastTakeoverDeploymentValidated else {
            alert = "Unscoping is unavailable until Create and Deploy has been validated as DEPLOYED."
            return
        }
        takeoverUnscopeAcknowledged = false
        showTakeoverUnscopeConfirmation = true
    }

    func confirmTakeoverUnscope() {
        guard lastTakeoverDeploymentValidated else {
            alert = "Deployment validation is no longer current. Verify the Blueprint deployment before unscoping."
            showTakeoverUnscopeConfirmation = false
            return
        }
        guard takeoverUnscopeAcknowledged else {
            alert = "Confirm that takeover was verified on representative devices before unscoping the Classic Configuration Profile."
            return
        }
        guard let profile = selectedProfile else {
            alert = "Select the source Configuration Profile."
            showTakeoverUnscopeConfirmation = false
            return
        }
        showTakeoverUnscopeConfirmation = false
        Task { @MainActor in
            busy = true
            defer { busy = false }
            do {
                let backup = try await makeSourceProfiles().unscopeProfile(id: profile.id, mobile: mobile)
                operationResult = OperationResult(
                    title: "Classic Configuration Profile Unscoped",
                    details: "The Blueprint deployment was previously validated as DEPLOYED.\n\nConfiguration Profile: \(profile.name)\nProfile ID: \(profile.id)\nBlueprint ID: \(lastTakeoverBlueprintID ?? "Unknown")\n\nThe Classic Configuration Profile scope was removed only after explicit administrator confirmation.\n\nOriginal scope saved to:\n\(backup.path)"
                )
                status = "Classic Configuration Profile unscoped after explicit takeover confirmation."
                lastTakeoverDeploymentValidated = false
            } catch {
                failureReport = unscopeFailureReport(
                    title: "Configuration Profile Unscope Failed",
                    profile: profile, error: error,
                    context: "The Blueprint was not changed.\nBlueprint ID: \(lastTakeoverBlueprintID ?? "Unknown")"
                )
            }
        }
    }

    func requestCreate() {
        guard ready, selectedProfile != nil else {
            alert = "Select a configuration profile first."
            return
        }
        guard conversionReady else {
            alert = "This profile contains payloads without a verified conversion strategy. Review the Conversion Plan."
            return
        }
        showDeploymentReview = true
    }

    func requestCreateDistributeAndUnscope() {
        showDeploymentReview = false
        showUnscopeConfirmation = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            self.showUnscopeConfirmation = true
        }
    }

    func confirmUnscope() {
        showUnscopeConfirmation = false
        showDeploymentReview = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            await self.performDeployment(.createDistributeAndUnscope, unscopeConfirmed: true)
        }
    }

    /// Polls the Platform until the blueprint reports a terminal deployment state.
    private func waitForDeployedState(blueprintID: String, profileID: String) async throws -> String? {
        var state: String?
        for delay: UInt64 in [2, 3, 5, 8, 12, 15] {
            try await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard selectedProfileID == profileID else {
                throw AppFailure.message("The selected Configuration Profile changed during deployment validation.")
            }
            if let value = try? await makePlatform().blueprintDeploymentState(id: blueprintID) {
                state = value.uppercased()
                if state == "DEPLOYED" || ["DEPLOYMENT_FAILED", "FAILED", "ERROR"].contains(state ?? "") { break }
            }
        }
        return state
    }

    func performDeployment(_ choice: DeploymentChoice, unscopeConfirmed: Bool = false) async {
        guard !busy else { return }
        guard conversionReady else { alert = "Conversion is not ready."; return }
        guard let profile = selectedProfile, let group = selectedGroup else {
            alert = "Select a Platform device group."
            return
        }
        guard choice != .createDistributeAndUnscope || unscopeConfirmed else {
            showUnscopeConfirmation = true
            return
        }
        guard jsonProfileID == profile.id else {
            alert = "The generated blueprint does not belong to the selected profile. Use Regenerate and review it before continuing."
            return
        }

        showUnscopeConfirmation = false
        showDeploymentReview = false
        busy = true
        alert = nil
        defer { busy = false }

        var blueprintID: String?
        var created = false
        var distributed = false
        var sourceModified = false
        var backupPath: String?
        var finalState: String?
        var phase = "Blueprint validation"
        do {
            let data = Data(json.utf8)
            try BlueprintPayloadSanitizer.validateSubmission(
                data, expectedProfileID: profile.id, expectedGroupID: group.id
            )
            let platform = try makePlatform()

            phase = "Blueprint creation"
            let newID = try await platform.createBlueprint(data)
            blueprintID = newID
            created = true

            if choice != .createOnly {
                phase = "Blueprint distribution"
                try await platform.deployBlueprint(id: newID)
                distributed = true
            }
            if choice == .createDistributeAndUnscope {
                phase = "Deployment verification"
                finalState = try await waitForDeployedState(blueprintID: newID, profileID: profile.id)
                guard finalState == "DEPLOYED" else {
                    throw AppFailure.message("Deployment state is \(finalState ?? "unknown"), not DEPLOYED. The source profile was not unscoped. Check the blueprint in Jamf.")
                }
                phase = "Configuration profile update"
                let backup = try await makeSourceProfiles().unscopeProfile(id: profile.id, mobile: mobile)
                backupPath = backup.path
                sourceModified = true
            }
            operationResult = OperationResult(
                title: "Blueprint Operation Completed",
                details: "Blueprint created: Yes\nBlueprint ID: \(newID)\nBlueprint distribution requested: \(distributed ? "Yes" : "No")" +
                    (finalState.map { "\nDeployment state: \($0)" } ?? "") +
                    "\nConfiguration profile modified: \(sourceModified ? "Yes" : "No")" +
                    (backupPath.map { "\nOriginal scope saved to:\n\($0)" } ?? "") +
                    (distributed && finalState == nil ? "\n\nDeployment state was not verified by this action. Confirm it in Jamf." : "")
            )
        } catch {
            let snippet = String(error.localizedDescription.prefix(1800))
            ActivityLog.log(.error, "Deployment", "Blueprint operation failed during \(phase)\(blueprintID.map { " (blueprint \($0) was created)" } ?? ""): \(error.localizedDescription)")
            AppLogger.errors.error("Deployment failed during \(phase, privacy: .public): \(error.localizedDescription, privacy: .private)")
            if phase == "Configuration profile update", let profile = selectedProfile {
                failureReport = unscopeFailureReport(
                    title: "Blueprint Deployed - Profile Unscope Failed",
                    profile: profile, error: error,
                    context: "Blueprint ID: \(blueprintID ?? "Unknown")\nThe Blueprint was created and distributed. The Classic profile was not changed."
                )
                return
            }
            operationResult = OperationResult(
                title: created ? "Blueprint Operation Partially Completed" : "Blueprint Operation Failed",
                details: "Failed phase: \(phase)\nBlueprint created: \(created ? "Yes" : "No")\nBlueprint ID: \(blueprintID ?? "Not created")\nBlueprint distribution requested: \(distributed ? "Yes" : "No")\nConfiguration profile modified: \(sourceModified ? "Yes" : "No")" +
                    (created ? "\n\nA blueprint exists in Jamf. Review it before retrying so a duplicate is not created." : "") +
                    "\n\nDetails:\n\(snippet)"
            )
        }
    }

    private var bundledTakeoverCLI: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/jamf-cli")
    }

    func detectTakeoverCapabilities() async {
        do {
            takeoverCapabilities = try await takeoverService.detect(executable: bundledTakeoverCLI)
            workflowMode = takeoverCapabilities.commandAvailable ? .takeover : .standard
            AppLogger.connections.notice("Profile takeover capability=\(self.takeoverCapabilities.commandAvailable)")
        } catch {
            takeoverCapabilities = TakeoverCapabilities()
            workflowMode = .standard
            AppLogger.connections.error("Profile takeover capability check failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    var takeoverCommandPreview: String {
        guard let profile = selectedProfile else {
            return "Select a configuration profile to preview the command."
        }
        var parts = [
            "jamf-cli", "pro", "blueprints", "import-profile", profile.id,
            "--type", mobile ? "mobile" : "computer",
            "--blueprint-name", shellQuoted(profile.name)
        ]
        if takeoverStripDefaults { parts.append("--strip-defaults") }
        if takeoverSkipExclusions { parts.append("--skip-exclusions") }
        if takeoverSkipLimitations { parts.append("--skip-limitations") }
        if takeoverIncludeUnsupported { parts.append("--include-unsupported") }
        if importScopeMode == .overrideSelected, let selectedGroup {
            parts.append(mobile ? "--mobile-device-group" : "--computer-group")
            parts.append(shellQuoted(selectedGroup.name))
        }
        parts.append(contentsOf: ["--environment-id", settings.environmentID, "--url", shellQuoted(settings.platformURL), "--no-input", "--no-update-check", "--no-color"])
        return parts.joined(separator: " ")
    }

    /// Rebuilds the read-only "Explain & Recommend" advice for the selected profile.
    /// Only structured findings are used; stale results are dropped.
    func refreshAdvice() {
        guard let profile = selectedProfile else { advice = nil; adviceRefreshing = false; return }
        let profileID = profile.id
        let generation = profileLoadGeneration
        let findings = AdvisorRules.findings(
            from: takeoverMessages + conversionWarnings,
            scope: profile.scope,
            redactedFieldCount: BlueprintPayloadSanitizer.redactedCredentialFields(in: profile.payloads).count
        )
        adviceTask?.cancel()
        adviceRefreshing = true
        adviceTask = Task { @MainActor in
            let result = await AdvisorService.advise(findings: findings)
            guard !Task.isCancelled, self.selectedProfileID == profileID, self.profileLoadGeneration == generation else { return }
            self.advice = result
            self.adviceRefreshing = false
        }
    }

    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func applyAutomaticRecommendation(for verdict: TakeoverVerdict, messages: [String]) {
        var reasons = messages
        let recommendation: RecommendedProfileApproach
        switch verdict {
        case .supported:
            recommendation = .takeover
            if let profile = selectedProfile, profile.scope.groupNames.isEmpty && selectedGroup == nil { reasons.insert("Takeover is supported. Choose a compatible target group before deployment.", at: 0) } else { reasons.insert("jamf-cli reports that the installed profile can be adopted without reinstalling it.", at: 0) }
        case .unsupported:
            recommendation = conversionReady ? .convert : .createForReview
            reasons.insert(conversionReady ? "jamf-cli determined that the installed profile cannot be taken over. Conversion is the safest available path." : "Takeover is not supported and conversion requires administrator review.", at: 0)
        case .previewGenerated where importMode == .convert:
            recommendation = .convert
            reasons.insert("Conversion preview completed. The converted blueprint installs beside the Classic profile and cannot take over the installed copy.", at: 0)
        case .previewGenerated, .unknown:
            recommendation = .evaluationIncomplete
            reasons.insert("jamf-cli processed the profile but did not return a recognizable final takeover verdict.", at: 0)
        case .failed:
            let concreteFailure = messages.contains { m in let v=m.lowercased(); return v.contains("http") || v.contains("authentication") || v.contains("failed") || v.contains("invalid") || v.contains("not found") || v.contains("error") }
            recommendation = concreteFailure ? .unavailable : .evaluationIncomplete
            if !concreteFailure { reasons.insert("Profile discovery completed without a final supported/unsupported verdict.", at: 0) }
        case .notEvaluated: recommendation = .analyzing; reasons = ["Waiting for jamf-cli discovery."]
        }
        if recommendation == .evaluationIncomplete, let profile = selectedProfile, profile.scope.groupNames.isEmpty, selectedGroup == nil {
            reasons.insert("No groups are associated with this profile and no target group is selected, so jamf-cli has no scope to evaluate against. Choose a compatible Platform group, then re-run the preview.", at: 0)
        }
        recommendedApproach = recommendation
        recommendationReasons = reasons.isEmpty ? [recommendation.title] : Array(reasons.prefix(6))
        if !hasUserSelectedApproach { applySelectedApproach(recommendation, automatic: true) }
    }
    private func applySelectedApproach(_ approach: RecommendedProfileApproach, automatic: Bool) {
        selectedApproach = approach; recommendationIsAutomatic = automatic
        switch approach {
        case .takeover: workflowMode = .takeover; importMode = .preserveInstalled
        case .convert: workflowMode = takeoverCapabilities.commandAvailable ? .takeover : .standard; importMode = .convert
        case .createForReview: workflowMode = .standard
        default: break
        }
    }
    func useManualApproach(_ approach: RecommendedProfileApproach) {
        hasUserSelectedApproach = true
        applySelectedApproach(approach, automatic: false)
        scheduleAutomaticTakeoverEvaluation()
    }

    func scheduleAutomaticTakeoverEvaluation() {
        takeoverEvaluationTask?.cancel()
        takeoverVerdict = .notEvaluated
        takeoverMessages = []
        takeoverRawOutput = ""
        guard workflowMode == .takeover,
              takeoverCapabilities.commandAvailable,
              selectedProfile != nil else {
            takeoverEvaluationState = .notEvaluated
            return
        }
        if let profile = selectedProfile {
            if profile.scope.groupNames.isEmpty && selectedGroup == nil {
                importScopeMode = .overrideSelected
                takeoverRecommendationTitle = "Analyzing profile; target group required for deployment"
                takeoverRecommendationDetail = "Compatibility discovery will continue. Choose a compatible Platform group before Create and Deploy."
            }
            takeoverRecommendationTitle = importMode == .preserveInstalled ? "Recommended: Attempt takeover" : "Converted import selected"
            takeoverRecommendationDetail = importMode == .preserveInstalled
                ? "jamf-cli will first preserve the profile as installed and automatically fall back only when takeover is not possible."
                : "The profile will be converted to native DDM components where possible and cannot take over the installed profile."
        }
        guard dryRunEnabled else {
            takeoverEvaluationState = .notEvaluated
            status = "Dry Run is off. Review the recommendation, then run the create action explicitly."
            return
        }
        recommendedApproach = .analyzing
        recommendationReasons = ["Discovering payload compatibility, scope, and takeover support with jamf-cli."]
        takeoverEvaluationState = .waiting
        let scheduledProfileID = selectedProfileID
        let scheduledGeneration = profileLoadGeneration
        if let profile = selectedProfile { runDetail = "Analyzing Configuration Profile…\nProfile: \(profile.name)\nProfile ID: \(profile.id)" }
        takeoverEvaluationTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled, self.selectedProfileID == scheduledProfileID, self.profileLoadGeneration == scheduledGeneration else { return }
            await self.runTakeoverImport(dryRun: true, automatic: true)
        }
    }

    private func balancedJSONObjects(in text: String) -> [[String: Any]] {
        let characters = Array(text)
        var results: [[String: Any]] = []
        var start: Int?
        var depth = 0
        var inString = false
        var escaped = false
        for index in characters.indices {
            let c = characters[index]
            if inString {
                if escaped { escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false }
                continue
            }
            if c == "\"" { inString = true; continue }
            if c == "{" {
                if depth == 0 { start = index }
                depth += 1
            } else if c == "}", depth > 0 {
                depth -= 1
                if depth == 0, let objectStart = start {
                    let candidate = String(characters[objectStart...index])
                    if let data = candidate.data(using: .utf8),
                       let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        results.append(object)
                    }
                    start = nil
                }
            }
        }
        return results
    }

    private func validatedTakeoverCompletion(
        result: TakeoverImportResult,
        profile: JamfProfile,
        deploymentIntent: DeploymentIntent
    ) async throws -> OperationResult {
        let combined = [result.stdout, result.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        var blueprintID: String?
        var deploymentState: String?
        var created = false

        // Extract complete balanced JSON objects even when logs precede or follow JSON.
        for object in balancedJSONObjects(in: combined) {
            let candidateID = object["id"] as? String ?? object["blueprintId"] as? String
            guard candidateID != nil else { continue }
            blueprintID = candidateID
            if let state = object["deploymentState"] as? [String: Any] {
                deploymentState = state["state"] as? String
            }
            created = true
            break
        }

        // Fall back to explicit success output when the CLI does not emit a parseable object.
        if !created {
            let lower = combined.lowercased()
            created = result.exitCode == 0 && (lower.contains("blueprint created") || lower.contains("created blueprint") || lower.contains("takeover supported"))
        }

        guard result.exitCode == 0, created else {
            throw AppFailure.message("jamf-cli exited without a verifiable Blueprint creation result.")
        }

        let requestedDeployment = deploymentIntent.requestsDeployment
        var finalDeploymentState = deploymentState?.uppercased()
        var validationSource = "jamf-cli response"

        if requestedDeployment, finalDeploymentState != "DEPLOYED", let blueprintID {
            runStage = .awaitingDeployment
            runDetail = "Blueprint created. Waiting for Jamf Platform to report DEPLOYED."
            status = "Blueprint created. Deployment validation is in progress."
            let delays: [UInt64] = [2, 3, 5, 8, 12, 15]
            for delay in delays {
                try await Task.sleep(nanoseconds: delay * 1_000_000_000)
                guard selectedProfileID == profile.id else {
                    throw AppFailure.message("The selected Configuration Profile changed during deployment validation.")
                }
                do {
                    if let state = try await makePlatform().blueprintDeploymentState(id: blueprintID) {
                        finalDeploymentState = state.uppercased()
                        validationSource = "Jamf Platform API read-back"
                        runDetail = "Deployment validation: \(finalDeploymentState ?? "UNKNOWN")"
                        if finalDeploymentState == "DEPLOYED" { break }
                        if ["DEPLOYMENT_FAILED", "FAILED", "ERROR"].contains(finalDeploymentState ?? "") { break }
                    }
                } catch {
                    validationSource = "Jamf Platform API read-back unavailable: \(error.localizedDescription)"
                }
            }
        }

        let dropped = result.droppedKeys.isEmpty ? "None reported" : result.droppedKeys.joined(separator: "\n• ")
        let deploymentValidated = !requestedDeployment || finalDeploymentState == "DEPLOYED"
        let validationSummary: String
        if !requestedDeployment {
            validationSummary = "Validated: Blueprint created. Deployment was not requested."
        } else if deploymentValidated {
            validationSummary = "Validated: Blueprint created and Jamf Platform reports DEPLOYED."
        } else if ["DEPLOYMENT_FAILED", "FAILED", "ERROR"].contains(finalDeploymentState ?? "") {
            validationSummary = "Partial completion: Blueprint created, but Jamf reported deployment failure."
        } else {
            validationSummary = "Partial completion: Blueprint created; deployment verification is incomplete."
        }
        let details = """
        \(validationSummary)

        Configuration Profile: \(profile.name)
        Profile ID: \(profile.id)
        Blueprint ID: \(blueprintID ?? "Not returned by jamf-cli")
        Deployment requested: \(requestedDeployment ? "Yes" : "No")
        Deployment state: \(finalDeploymentState ?? (requestedDeployment ? "VALIDATION_INCOMPLETE" : "Not requested"))
        Validation source: \(validationSource)
        Takeover verdict: \(result.verdict.title)
        Classic Configuration Profile: Remains scoped
        Dropped keys: \(dropped)
        """
        ActivityLog.log(
            requestedDeployment && !deploymentValidated ? .warning : .info, "Takeover",
            "Blueprint \(blueprintID ?? "(no ID returned)") created for profile \(profile.id). \(validationSummary)",
            detail: details
        )
        return OperationResult(
            title: requestedDeployment
                ? (deploymentValidated ? "Blueprint Created and Deployed" : "Blueprint Created - Deployment Verification Incomplete")
                : "Blueprint Created",
            details: details
        )
    }

    func runTakeoverImport(dryRun: Bool, automatic: Bool = false, deploymentIntent: DeploymentIntent = .createOnly) async {
        guard takeoverCapabilities.commandAvailable else { if !automatic { alert = "The public jamf-cli does not support pro blueprints import-profile." }; return }
        guard let profile = selectedProfile else { if !automatic { alert = "Select a configuration profile." }; return }
        let evaluatedProfileID = profile.id
        let evaluatedGeneration = profileLoadGeneration
        if !dryRun && importMode == .preserveInstalled && !takeoverCapabilities.supportsTakeoverOnly {
            if !automatic { alert = "The bundled jamf-cli does not offer --takeover-only, so a take over cannot be created." }
            return
        }
        if !dryRun && importScopeMode == .overrideSelected && selectedGroup == nil { if !automatic { alert = "Select a Platform device group before creating or deploying." }; return }
        takeoverEvaluationState = .evaluating
        if !dryRun {
            runStage = .creatingBlueprint
            runDetail = deploymentIntent.requestsDeployment
                ? "Creating and deploying the takeover Blueprint."
                : "Creating the takeover Blueprint."
        }
        busy = true; if !automatic { alert = nil }; status = dryRun ? "Evaluating profile takeover..." : "Creating imported profile Blueprint..."
        defer { busy = false }
        ActivityLog.shared.addSecret(platformSecret)
        ActivityLog.log(.info, "Takeover", "\(dryRun ? "Evaluating" : (deploymentIntent.requestsDeployment ? "Creating and deploying" : "Creating")) profile \(profile.id) (\(profile.name)) for \(activeConnectionName)\(automatic ? " [automatic]" : "")")
        var lastResult: TakeoverImportResult?
        do {
            let result = try await takeoverService.execute(
                executable: bundledTakeoverCLI, profile: profile, mobile: mobile,
                blueprintName: blueprintName.isEmpty ? profile.name : blueprintName, importMode: importMode,
                scopeMode: importScopeMode, group: selectedGroup,
                stripDefaults: takeoverStripDefaults, skipExclusions: takeoverSkipExclusions,
                skipLimitations: takeoverSkipLimitations, includeUnsupported: takeoverIncludeUnsupported,
                dryRun: dryRun, deploymentIntent: deploymentIntent, settings: settings, secret: platformSecret
            )
            lastResult = result
            guard !Task.isCancelled, selectedProfileID == evaluatedProfileID, profileLoadGeneration == evaluatedGeneration else { return }
            takeoverVerdict = result.verdict
            takeoverMessages = Array(Set(result.messages + result.droppedKeys)).sorted()
            takeoverRawOutput = [result.stdout, result.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            applyAutomaticRecommendation(for: result.verdict, messages: takeoverMessages)
            refreshAdvice()
            switch result.verdict {
            case .supported:
                takeoverEvaluationState = .supported
                takeoverRecommendationTitle = "Recommended: Create takeover Blueprint"
                takeoverRecommendationDetail = "jamf-cli reports that the existing installed profile can be adopted without reinstalling it."
            case .unsupported:
                takeoverEvaluationState = .unsupported
                takeoverRecommendationTitle = "Recommended: Review before importing"
                takeoverRecommendationDetail = "Takeover is not supported. Importing can install alongside the Classic profile, so review the reported reasons before continuing."
            case .failed: takeoverEvaluationState = .failed(result.stderr.isEmpty ? result.stdout : result.stderr)
            default: takeoverEvaluationState = dryRun ? .unsupported : .notEvaluated
            }
            let targetGroupValue: Any = selectedGroup?.name ?? NSNull()
            let plan: [String: Any] = [
                "operation": "pro blueprints import-profile", "profileId": profile.id,
                "profileName": profile.name, "profileType": mobile ? "mobile" : "computer",
                "blueprintName": blueprintName.isEmpty ? profile.name : blueprintName,
                "mode": importMode.rawValue, "scopeMode": importScopeMode.rawValue,
                "targetGroup": targetGroupValue, "sourceProfileAction": "remain-scoped",
                "stripDefaults": takeoverStripDefaults, "skipExclusions": takeoverSkipExclusions,
                "skipLimitations": takeoverSkipLimitations, "includeUnsupported": takeoverIncludeUnsupported,
                "dryRun": dryRun, "takeoverVerdict": result.verdict.title,
                "messages": result.messages, "droppedKeys": result.droppedKeys, "rawOutput": takeoverRawOutput
            ]
            if let data = try? JSONSerialization.data(withJSONObject: plan, options: [.prettyPrinted, .sortedKeys]) { json = String(data: data, encoding: .utf8) ?? takeoverRawOutput }
            if dryRun {
                let hasUsableVerdict = result.verdict == .supported || result.verdict == .unsupported
                if result.exitCode != 0 && !hasUsableVerdict { throw AppFailure.message(result.stderr.isEmpty ? result.stdout : result.stderr) }
            } else if result.exitCode != 0 {
                throw AppFailure.message(result.stderr.isEmpty ? result.stdout : result.stderr)
            }
            if !dryRun {
                let completion = try await validatedTakeoverCompletion(
                    result: result,
                    profile: profile,
                    deploymentIntent: deploymentIntent
                )
                operationResult = completion
                if deploymentIntent.requestsDeployment {
                    lastTakeoverDeploymentValidated = completion.title == "Blueprint Created and Deployed"
                    // Extracted ID is included in completion details; keep a compact reference when available.
                    let combinedOutput = [result.stdout, result.stderr].joined(separator: "\n")
                    if let match = combinedOutput.range(of: #""id"\s*:\s*"([^"]+)""#, options: .regularExpression) {
                        let fragment = String(combinedOutput[match])
                        lastTakeoverBlueprintID = fragment.split(separator: "\"").dropFirst().dropFirst().first.map(String.init)
                    }
                } else {
                    lastTakeoverDeploymentValidated = false
                    lastTakeoverBlueprintID = nil
                }
                if deploymentIntent.requestsUnscope {
                    guard lastTakeoverDeploymentValidated else {
                        operationResult = OperationResult(
                            title: "Blueprint Created - Unscope Not Performed",
                            details: completion.details + "\n\nThe Classic Configuration Profile remains scoped because deployment was not validated as DEPLOYED."
                        )
                        runStage = .completed
                        runDetail = "Blueprint created; unscoping was not performed."
                        return
                    }
                    do {
                        let backup = try await makeSourceProfiles().unscopeProfile(id: profile.id, mobile: mobile)
                        operationResult = OperationResult(
                            title: "Blueprint Created, Deployed, and Profile Unscoped",
                            details: completion.details + "\n\nClassic Configuration Profile scope: Removed after explicit administrator confirmation.\nOriginal scope saved to:\n\(backup.path)"
                        )
                        lastTakeoverDeploymentValidated = false
                    } catch {
                        failureReport = unscopeFailureReport(
                            title: "Blueprint Deployed - Profile Unscope Failed",
                            profile: profile, error: error,
                            context: "The Blueprint remains deployed and validated.\n\n" + completion.details
                        )
                    }
                }
                completedRunStages.insert(.creatingBlueprint)
                if deploymentIntent.requestsDeployment { completedRunStages.insert(.awaitingDeployment) }
                runStage = .completed
                runDetail = completion.title
            }
            status = dryRun ? "Takeover evaluation completed." : (operationResult?.title ?? "Profile Blueprint operation completed.")
        } catch {
            let detail = error.localizedDescription
            ActivityLog.log(.error, "Takeover", "\(dryRun ? "Evaluation" : "Creation") failed for profile \(profile.id): \(detail)")
            if !dryRun || !automatic {
                failureReport = takeoverFailureReport(
                    title: dryRun ? "Takeover Evaluation Failed" : (deploymentIntent.requestsDeployment ? "Create and Deploy Failed" : "Blueprint Creation Failed"),
                    profile: profile, deploymentIntent: deploymentIntent, dryRun: dryRun, error: error, result: lastResult
                )
            }
            takeoverVerdict = .failed
            takeoverMessages = [detail]
            takeoverEvaluationState = .failed(detail)
            applyAutomaticRecommendation(for: .failed, messages: [detail])
            if !automatic && recommendedApproach == .unavailable && failureReport == nil { alert = detail }
            status = recommendedApproach == .evaluationIncomplete
                ? "Profile analysis was incomplete. Review jamf-cli Activity or retry."
                : "Takeover operation failed. Classic profile was not modified."
        }
    }

    /// Builds the on-screen failure for a jamf-cli run, including the command, exit code and output.
    private func takeoverFailureReport(
        title: String, profile: JamfProfile, deploymentIntent: DeploymentIntent, dryRun: Bool,
        error: Error, result: TakeoverImportResult?
    ) -> FailureReport {
        let summary = result.flatMap { JamfCLIOutput.summary(stdout: $0.stdout, stderr: $0.stderr) } ?? error.localizedDescription
        var lines = [
            "Profile: \(profile.name) (ID \(profile.id), \(mobile ? "mobile" : "computer"))",
            "Connection: \(activeConnectionName)",
            "Action: \(dryRun ? "Evaluate (dry run)" : (deploymentIntent.requestsDeployment ? "Create and deploy" : "Create only"))",
            "Time: \(Date().formatted(date: .abbreviated, time: .standard))"
        ]
        if let result {
            lines.append("Command: \(result.commandLine)")
            lines.append("Exit code: \(result.exitCode) after \(String(format: "%.1f", result.duration)) seconds")
            lines.append("")
            lines.append("--- jamf-cli standard error ---")
            lines.append(result.stderr.isEmpty ? "(empty)" : result.stderr)
            lines.append("")
            lines.append("--- jamf-cli standard output ---")
            lines.append(result.stdout.isEmpty ? "(empty)" : result.stdout)
        } else {
            lines.append("")
            lines.append("Error: \(error.localizedDescription)")
        }
        var next: String? = "Open View Logs for the complete record of this run."
        if importMode == .preserveInstalled && !dryRun && (summary.lowercased().contains("take over") || summary.lowercased().contains("takeover") || summary.lowercased().contains("adopt")) {
            next = "This profile cannot be taken over, so nothing was created. Choose Convert in Change Approach to create a Blueprint that installs beside the Classic profile, or fix the reasons listed."
        }
        let lower = summary.lowercased()
        if lower.contains("403") || lower.contains("forbidden") || lower.contains("not allowed") {
            next = "The API client may be missing a permission. Run Test Platform API in Connections to see which one."
        } else if lower.contains("blueprint") && result?.exitCode == 0 {
            next = "The Blueprint may already exist in Jamf. Check before retrying so a duplicate is not created."
        }
        let redacted = ActivityLog.shared.redact(lines.joined(separator: "\n"))
        var actions: [FailureAction] = []
        if !dryRun && importMode == .preserveInstalled {
            let text = (summary + " " + (result?.stderr ?? "") + " " + (result?.stdout ?? "")).lowercased()
            let refused = ["cannot take over", "can not take over", "rejected the profile as installed", "takeover-only", "not imported"].contains { text.contains($0) }
            if refused { actions.append(.convertInstead(deploymentIntent)) }
        }
        return FailureReport(title: title, summary: ActivityLog.shared.redact(summary), nextStep: next, details: redacted, actions: actions)
    }

    func loadBlueprintGUIFromJSON() {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            jsonValidationMessage = "JSON is invalid. GUI retains the last valid values."
            return
        }
        blueprintName = object["name"] as? String ?? blueprintName
        blueprintDescription = object["description"] as? String ?? blueprintDescription
        if let step = (object["steps"] as? [[String: Any]])?.first {
            blueprintStepName = step["name"] as? String ?? blueprintStepName
            // activationPredicate is the Platform API field; activationCondition was written by older BCU builds.
            blueprintActivationCondition = step["activationPredicate"] as? String ?? step["activationCondition"] as? String ?? ""
            blueprintComponents = (step["components"] as? [[String: Any]] ?? []).enumerated().map { index, value in
                BlueprintComponentOption(index: index, identifier: value["identifier"] as? String ?? "Component \(index + 1)", included: true)
            }
        }
        blueprintEditableFields = flattenEditableFields(object)
        jsonValidationMessage = "JSON is valid."
    }

    private func flattenEditableFields(_ value: Any, path: String = "") -> [BlueprintEditableField] {
        var result: [BlueprintEditableField] = []
        if let dictionary = value as? [String: Any] {
            for key in dictionary.keys.sorted() {
                let childPath = path.isEmpty ? key : "\(path).\(key)"
                if ["name", "description", "steps"].contains(key) && path.isEmpty { continue }
                result += flattenEditableFields(dictionary[key] as Any, path: childPath)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                result += flattenEditableFields(child, path: "\(path)[\(index)]")
            }
        } else if let boolean = value as? Bool {
            result.append(BlueprintEditableField(path: path, label: path.components(separatedBy: ".").last ?? path, kind: .boolean, value: boolean ? "true" : "false"))
        } else if value is NSNull {
            result.append(BlueprintEditableField(path: path, label: path.components(separatedBy: ".").last ?? path, kind: .null, value: "null"))
        } else if let number = value as? NSNumber {
            result.append(BlueprintEditableField(path: path, label: path.components(separatedBy: ".").last ?? path, kind: .number, value: number.stringValue))
        } else if let text = value as? String {
            result.append(BlueprintEditableField(path: path, label: path.components(separatedBy: ".").last ?? path, kind: .text, value: text))
        }
        return result
    }

    func updateEditableField(_ field: BlueprintEditableField) {
        guard let data = json.data(using: .utf8),
              var object = try? JSONSerialization.jsonObject(with: data) else {
            jsonValidationMessage = "Fix the JSON before applying field changes."
            return
        }
        let converted: Any
        switch field.kind {
        case .boolean: converted = field.value == "true"
        case .number: converted = Double(field.value) ?? 0
        case .null: converted = NSNull()
        case .text: converted = field.value
        }
        setJSONValue(&object, path: field.path, value: converted)
        guard let updated = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        json = String(data: updated, encoding: .utf8) ?? json
        loadBlueprintGUIFromJSON()
    }

    private func setJSONValue(_ root: inout Any, path: String, value: Any) {
        let tokens = path.replacingOccurrences(of: "]", with: "").split(whereSeparator: { $0 == "." || $0 == "[" }).map(String.init)
        setJSONValueRecursive(&root, tokens: tokens[...], value: value)
    }

    private func setJSONValueRecursive(_ node: inout Any, tokens: ArraySlice<String>, value: Any) {
        guard let first = tokens.first else { node = value; return }
        let rest = tokens.dropFirst()
        if var dictionary = node as? [String: Any] {
            var child = dictionary[first] ?? NSNull()
            setJSONValueRecursive(&child, tokens: rest, value: value)
            dictionary[first] = child
            node = dictionary
        } else if var array = node as? [Any], let index = Int(first), array.indices.contains(index) {
            var child = array[index]
            setJSONValueRecursive(&child, tokens: rest, value: value)
            array[index] = child
            node = array
        }
    }

    func applyBlueprintGUIToJSON() {
        guard let data = json.data(using: .utf8),
              var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            jsonValidationMessage = "Fix the JSON before applying GUI changes."
            return
        }
        object["name"] = blueprintName
        object["description"] = blueprintDescription
        if var steps = object["steps"] as? [[String: Any]], !steps.isEmpty {
            steps[0]["name"] = blueprintStepName
            steps[0].removeValue(forKey: "activationCondition")
            if blueprintActivationCondition.isEmpty { steps[0].removeValue(forKey: "activationPredicate") }
            else { steps[0]["activationPredicate"] = blueprintActivationCondition }
            if let components = steps[0]["components"] as? [[String: Any]] {
                let included = Set(blueprintComponents.filter { $0.included }.map { $0.index })
                steps[0]["components"] = components.enumerated().filter { included.contains($0.offset) }.map { $0.element }
            }
            object["steps"] = steps
        }
        guard let updated = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        json = String(data: updated, encoding: .utf8) ?? json
        jsonValidationMessage = "GUI changes applied to JSON."
    }

    private func makeSourceProfiles() throws -> PlatformProfileClient {
        ActivityLog.shared.addSecret(platformSecret)
        return try PlatformProfileClient(
            url: settings.platformURL,
            clientID: settings.platformClientID,
            clientSecret: platformSecret,
            environmentID: settings.environmentID
        )
    }


    func makePlatform() throws -> PlatformClient {
        ActivityLog.shared.addSecret(platformSecret)
        return try PlatformClient(
            url: settings.platformURL,
            clientID: settings.platformClientID,
            clientSecret: platformSecret,
            environmentID: settings.environmentID
        )
    }

    func refreshPlatformCredentialHealth(now: Date = Date()) {
        platformCredentialHealth = PlatformCredentialEvaluator.evaluate(
            expirationDate: settings.integrationExpirationDate,
            warningDays: settings.expiryWarningDays,
            authenticationPassed: platformTested,
            authenticationFailed: platformAuthenticationFailed,
            now: now
        )
    }

    var credentialHealthText: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        switch platformCredentialHealth {
        case .notConfigured:
            return settings.integrationExpirationDate == nil
                ? "Credential expiration date not configured"
                : "Credential expiration configured; test Platform API"
        case let .valid(days, date):
            return "Platform credentials expire \(formatter.string(from: date)) · \(days) days remaining"
        case let .expiringSoon(days, date):
            return "Platform credentials expire soon · \(formatter.string(from: date)) · \(days) days remaining"
        case let .expired(_, date):
            return "Platform credentials expired · \(formatter.string(from: date))"
        case .authenticationFailed:
            return "Platform credentials invalid · Authentication failed"
        }
    }

    func checkForAppUpdatesIfDue() async {
        let defaults = UserDefaults.standard
        let now = Date()
        let lastSuccess = defaults.object(
            forKey: "BlueprintCreator.LastSuccessfulAppUpdateCheck"
        ) as? Date
        let lastAttempt = defaults.object(
            forKey: "BlueprintCreator.LastAppUpdateCheckAttempt"
        ) as? Date
        let successInterval: TimeInterval = 7 * 24 * 60 * 60
        let failureInterval: TimeInterval = 24 * 60 * 60

        if let lastSuccess,
           now.timeIntervalSince(lastSuccess) < successInterval {
            return
        }
        if let lastAttempt,
           now.timeIntervalSince(lastAttempt) < failureInterval {
            return
        }
        await checkForAppUpdates(manual: false)
    }

    func checkForAppUpdates(manual: Bool) async {
        let defaults = UserDefaults.standard
        let attemptKey = "BlueprintCreator.LastAppUpdateCheckAttempt"
        let successKey = "BlueprintCreator.LastSuccessfulAppUpdateCheck"
        defaults.set(Date(), forKey: attemptKey)

        let current = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0.0.0"
        do {
            let update = try await appUpdateService.check(currentVersion: current)
            defaults.set(Date(), forKey: successKey)
            if let update {
                availableUpdate = update
                showUpdateAvailable = true
                AppLogger.connections.notice(
                    "Application update available: current=\(current, privacy: .public), latest=\(update.latestVersion, privacy: .public)"
                )
            } else if manual {
                alert = "Blueprint Conversion Utility \(current) is up to date."
            }
        } catch {
            AppLogger.connections.error(
                "Application update check failed: \(error.localizedDescription, privacy: .private)"
            )
            if manual {
                alert = "Unable to check for updates right now.\n\nThe GitHub Releases page or network connection may be unavailable. Please try again later."
            }
        }
    }

    func downloadAndInstallAvailableUpdate() async {
        guard let update = availableUpdate else { return }
        updateDownloadInProgress = true
        updateDownloadStatus = "Downloading \(update.packageURL.lastPathComponent)..."
        defer { updateDownloadInProgress = false }

        do {
            let packageURL = try await appUpdateService.downloadPackage(for: update)
            updateDownloadStatus = "Opening macOS Installer..."
            let opened = NSWorkspace.shared.open(packageURL)
            guard opened else {
                throw AppFailure.message(
                    "The package was downloaded, but macOS Installer could not be opened. Package: \(packageURL.path)"
                )
            }
            try launchUpdateRelaunchMonitor(
                applicationURL: Bundle.main.bundleURL,
                installedVersion: update.currentVersion
            )
            AppLogger.connections.notice(
                "Downloaded update package to \(packageURL.path, privacy: .public), opened macOS Installer, and started the relaunch monitor"
            )
            showUpdateAvailable = false
            updateDownloadStatus = "Installer opened. The app will close and relaunch after the update is applied."

            // Give SwiftUI enough time to commit the final status and start the
            // detached monitor before terminating the current application.
            try? await Task.sleep(nanoseconds: 400_000_000)
            NSApplication.shared.terminate(nil)
        } catch {
            updateDownloadStatus = "Update download failed."
            alert = error.localizedDescription
            AppLogger.connections.error(
                "Application update download failed: \(error.localizedDescription, privacy: .private)"
            )
        }
    }

    private func launchUpdateRelaunchMonitor(
        applicationURL: URL,
        installedVersion: String
    ) throws {
        let script = #"""
        app="$1"
        old_version="$2"
        deadline=$(( $(date +%s) + 1800 ))

        while [ "$(date +%s)" -lt "$deadline" ]; do
            if [ -d "$app" ]; then
                new_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
                if [ -n "$new_version" ] && [ "$new_version" != "$old_version" ]; then
                    /usr/bin/open "$app"
                    exit 0
                fi
            fi
            /bin/sleep 2
        done
        exit 1
        """#

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", script, "update-relaunch-monitor",
            applicationURL.path, installedVersion
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    private func run(_ message: String,
                     operation: @escaping @MainActor () async throws -> Void) async {
        busy = true
        status = message
        alert = nil
        defer { busy = false }
        do { try await operation() }
        catch {
            alert = error.localizedDescription
            status = "Operation failed."
            ActivityLog.log(.error, "Errors", "\(message) failed: \(error.localizedDescription)")
            AppLogger.errors.error("\(error.localizedDescription, privacy: .private)")
        }
    }
}
