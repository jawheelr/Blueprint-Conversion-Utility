import Foundation

private struct OAuthToken: Decodable {
    let accessToken: String
    let expiresIn: Int?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
    }
}

enum HTTPClient {
    static func formBody(_ values: [String: String]) -> Data {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")

        let body = values
            .sorted { $0.key < $1.key }
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
            .joined(separator: "&")

        return Data(body.utf8)
    }

    static func validate(_ response: URLResponse, data: Data, operation: String,
                         path: String = "", method: String = "GET", isTokenRequest: Bool = false) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AppFailure.message("\(operation) returned no HTTP response.")
        }
        guard (200...299).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? "No response details"
            let issue = PlatformIssue.classify(status: http.statusCode, body: detail, path: path, method: method, isTokenRequest: isTokenRequest)
            let traceHeaders = http.allHeaderFields.compactMap { key, value -> String? in
                let name = String(describing: key)
                let lower = name.lowercased()
                return (lower.contains("trace") || lower.contains("request-id") || lower.contains("correlation") || lower == "date" || lower == "server")
                    ? "\(name): \(value)" : nil
            }.sorted()
            ActivityLog.log(
                .error, "Platform",
                "\(method) \(path.isEmpty ? "(request)" : path) failed with HTTP \(http.statusCode): \(issue.title)",
                detail: "Operation: \(operation)\nWhat to do: \(issue.fix)\n\(traceHeaders.joined(separator: "\n"))\n\nJamf response:\n\(String(detail.prefix(4000)))"
            )
            AppLogger.errors.error("\(operation, privacy: .public) failed with HTTP \(http.statusCode, privacy: .public); capability=\(issue.capability?.rawValue ?? "none", privacy: .public)")
            throw AppFailure.platform(issue)
        }
    }
}

actor PlatformProfileClient {
    private let baseURL: URL
    private let clientID: String
    private let clientSecret: String
    private let environmentID: String
    private var accessToken = ""
    private var tokenExpiry = Date.distantPast

    init(
        url: String,
        clientID: String,
        clientSecret: String,
        environmentID: String
    ) throws {
        let value = try Validators.platformBaseURL(url)
        guard !environmentID.isEmpty else {
            throw AppFailure.message("Platform API requires a Platform Environment ID.")
        }
        baseURL = value
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.environmentID = environmentID
    }

    func test() async throws {
        _ = try await authenticate()
        _ = try await get("proclassic/mobiledeviceconfigurationprofiles")
        _ = try await get("proclassic/osxconfigurationprofiles")
    }

    /// Read-only check of configuration-profile access.
    func probeProfileAccess() async -> PermissionCheck {
        do {
            _ = try await get("proclassic/osxconfigurationprofiles")
            _ = try await get("proclassic/mobiledeviceconfigurationprofiles")
            return PermissionCheck(capability: .profilesRead, state: .ok)
        } catch {
            return PermissionCheck.result(.profilesRead, error: error)
        }
    }

    func profiles(mobile: Bool) async throws -> [JamfProfile] {
        let path = mobile
            ? "proclassic/mobiledeviceconfigurationprofiles"
            : "proclassic/osxconfigurationprofiles"
        return try ProfileListParser().parse(try await get(path))
    }

    func profileDetail(_ profile: JamfProfile, mobile: Bool) async throws -> JamfProfile {
        let type = mobile
            ? "mobiledeviceconfigurationprofiles"
            : "osxconfigurationprofiles"
        let profileID = try Validators.requireSafeIdentifier(profile.id, label: "Profile ID")
        let data = try await get("proclassic/\(type)/id/\(profileID)")
        return try ProfileDetailParser().parse(data, base: profile)
    }

    /// Removes every target from the source profile's scope. The original
    /// `<scope>` element is saved first so the removal can be reversed.
    /// Returns the backup file location.
    @discardableResult
    func unscopeProfile(id rawID: String, mobile: Bool) async throws -> URL {
        let id = try Validators.requireSafeIdentifier(rawID, label: "Profile ID")
        let resource = mobile
            ? "mobiledeviceconfigurationprofiles"
            : "osxconfigurationprofiles"
        let path = "proclassic/\(resource)/id/\(id)"
        let originalData = try await get(path)

        guard let originalXML = String(data: originalData, encoding: .utf8) else {
            throw AppFailure.message("Jamf Pro returned profile XML that was not UTF-8.")
        }
        guard let rootName = firstCapture(
            in: originalXML,
            pattern: #"(?s)^\s*(?:<\?xml[^>]*>\s*)?<([A-Za-z_][A-Za-z0-9_.:-]*)\b[^>]*>"#
        ) else {
            throw AppFailure.message("Unable to identify the profile XML root element.")
        }
        guard let scopeRange = firstRange(
            in: originalXML,
            pattern: #"(?s)<scope\b[^>]*>.*?</scope>"#
        ) else {
            throw AppFailure.message("The source profile response contains no <scope> element.")
        }

        let existingScope = String(originalXML[scopeRange])
        let modifiedScope = clearScope(existingScope, mobile: mobile)
        guard modifiedScope != existingScope else {
            throw AppFailure.message(
                "The source profile is already unscoped or has no recognized targets to remove."
            )
        }

        // Back up only the scope element; the full profile may hold secrets.
        let name = firstCapture(in: originalXML, pattern: #"(?s)<general>.*?<name>([^<]*)</name>"#) ?? "Unknown"
        let backup = try Self.writeScopeBackup(
            scopeXML: existingScope, rootName: rootName, id: id, name: name, mobile: mobile
        )
        AppLogger.deployment.notice(
            "Saved scope backup for source profile ID=\(id, privacy: .public)"
        )

        let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
        let minimalScope = clearScope(existingScope, mobile: mobile, clearLimitations: false)
        var fullDocument = originalXML
        fullDocument.replaceSubrange(scopeRange, with: minimalScope)
        // Escalate only when Jamf Pro answers with a conflict or server error. Each attempt is
        // logged; the first one that is accepted is then checked by read-back.
        var attempts: [(label: String, xml: String, pause: UInt64)] = [
            ("scope-only update", header + "<\(rootName)>\(modifiedScope)</\(rootName)>", 0),
            ("scope-only update, repeated", header + "<\(rootName)>\(modifiedScope)</\(rootName)>", 2),
        ]
        if minimalScope != modifiedScope {
            attempts.append(("targets cleared, limitations and exclusions left as they are", header + "<\(rootName)>\(minimalScope)</\(rootName)>", 0))
        }
        attempts.append(("full profile with the scope replaced", fullDocument, 0))

        var history: [String] = []
        var accepted = false
        var last: (success: Bool, status: Int, body: String) = (false, 0, "")
        for (index, attempt) in attempts.enumerated() {
            if attempt.pause > 0 { try await Task.sleep(nanoseconds: attempt.pause * 1_000_000_000) }
            let result = try await putXML(path: path, xml: attempt.xml)
            last = result
            if result.success {
                accepted = true
                history.append("Attempt \(index + 1) (\(attempt.label)): accepted")
                ActivityLog.log(.info, "Platform", "Unscope attempt \(index + 1) (\(attempt.label)) for profile \(id) was accepted")
                break
            }
            history.append("Attempt \(index + 1) (\(attempt.label)): HTTP \(result.status)")
            ActivityLog.log(
                .error, "Platform",
                "Jamf Pro refused unscope attempt \(index + 1) (\(attempt.label)) for profile \(id) with HTTP \(result.status)",
                detail: "PUT \(path)\n\nRequest body:\n\(attempt.xml)\n\nResponse:\n\(result.body)"
            )
            guard [409, 500, 502, 503, 504].contains(result.status) else { break }
        }
        guard accepted else {
            let issue = PlatformIssue.classify(status: last.status, body: last.body, path: path, method: "PUT", isTokenRequest: false)
            let reason = [401, 403].contains(last.status) ? issue.message : "HTTP \(last.status): \(HTMLText.plain(last.body))"
            throw AppFailure.message(
                "Jamf could not unscope profile \(id): \(reason)\n\n" +
                history.joined(separator: "\n") + "\n\n" +
                "The source profile remains scoped. The blueprint is unchanged."
            )
        }
        try await verifyUnscoped(path: path, mobile: mobile, id: id)
        AppLogger.deployment.notice(
            "Source profile ID=\(id, privacy: .public) unscoped and verified with scope-only XML"
        )
        ActivityLog.log(.info, "Deployment", "Source profile \(id) unscoped and verified; original scope saved to \(backup.path)")
        return backup
    }

    private static func writeScopeBackup(
        scopeXML: String, rootName: String, id: String, name: String, mobile: Bool
    ) throws -> URL {
        let fm = FileManager.default
        let directory = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Blueprint Conversion Utility/Scope Backups", isDirectory: true)
        try fm.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let file = directory.appendingPathComponent("profile-\(id)-\(stamp).xml")
        let safeName = name.replacingOccurrences(of: "--", with: "- -")
        let document = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
            "<!-- Scope backup. Profile: \(safeName) (ID \(id), \(mobile ? "mobile" : "computer")). " +
            "Restore with a Classic API PUT of this document to \(rootName). -->\n" +
            "<\(rootName)>\(scopeXML)</\(rootName)>\n"
        try document.write(to: file, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return file
    }

    private func verifyUnscoped(path: String, mobile: Bool, id: String) async throws {
        let data = try await get(path)
        guard let xml = String(data: data, encoding: .utf8),
              let range = firstRange(in: xml, pattern: #"(?s)<scope\b[^>]*>.*?</scope>"#) else {
            throw AppFailure.message("Platform profile update succeeded, but scope verification could not read the updated profile.")
        }
        let scope = String(xml[range])
        let active = inspectScope(scope, mobile: mobile)
        guard active.isEmpty else {
            let compact = scope.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            throw AppFailure.message("Read-back found active scope on profile \(id).\nActive scope indicators: \(active.joined(separator: ", "))\nScope XML: \(String(compact.prefix(1400)))")
        }
        AppLogger.deployment.notice("Platform profile read-back verified semantically empty scope for ID=\(id, privacy: .public)")
    }

    private func inspectScope(_ fullScopeXML: String, mobile: Bool) -> [String] {
        // Limitations and exclusions only narrow a scope. With every target gone they select nothing.
        var scopeXML = fullScopeXML
        for tag in ["limitations", "exclusions"] {
            scopeXML = scopeXML.replacingOccurrences(of: "(?is)<\\s*\(tag)\\b[^>]*>.*?</\\s*\(tag)\\s*>", with: "", options: .regularExpression)
        }
        var findings: [String] = []
        let allTags = mobile ? ["all_mobile_devices", "all_jss_users"] : ["all_computers", "all_jss_users"]
        for tag in allTags {
            let escaped = NSRegularExpression.escapedPattern(for: tag)
            let pattern = "(?is)<\\s*\(escaped)\\b[^>]*>\\s*true\\s*</\\s*\(escaped)\\s*>"
            if scopeXML.range(of: pattern, options: .regularExpression) != nil { findings.append("\(tag)=true") }
        }
        let assignmentPatterns = [(#"(?is)<id\b[^>]*>\s*[^<\s][^<]*</id>"#, "assigned object ID"), (#"(?is)<name\b[^>]*>\s*[^<\s][^<]*</name>"#, "assigned object name")]
        for (pattern, label) in assignmentPatterns where scopeXML.range(of: pattern, options: .regularExpression) != nil { findings.append(label) }
        return findings
    }

    private func clearScope(_ scopeXML: String, mobile: Bool, clearLimitations: Bool = true) -> String {
        var result = scopeXML
        // When limitations and exclusions are to be left alone, set them aside so that targets
        // nested inside them are not cleared either, then put them back unchanged.
        var keptBlocks: [(placeholder: String, original: String)] = []
        if !clearLimitations {
            for tag in ["limitations", "exclusions"] {
                let pattern = "(?is)<\\s*\(tag)\\b[^>]*>.*?</\\s*\(tag)\\s*>"
                if let range = result.range(of: pattern, options: .regularExpression) {
                    let placeholder = "<!--kept-\(tag)-->"
                    keptBlocks.append((placeholder, String(result[range])))
                    result.replaceSubrange(range, with: placeholder)
                }
            }
        }
        let allTag = mobile ? "all_mobile_devices" : "all_computers"
        result = replaceElement(in: result, tag: allTag, body: "false")
        result = replaceElement(in: result, tag: "all_jss_users", body: "false")

        let targetContainers = mobile
            ? ["mobile_devices", "mobile_device_groups", "buildings", "departments", "jss_users", "jss_user_groups"]
            : ["computers", "computer_groups", "buildings", "departments", "jss_users", "jss_user_groups"]
        for tag in targetContainers {
            result = replaceElement(in: result, tag: tag, body: "")
        }

        // Clear limitation and exclusion targets as part of a true unscoping,
        // but only when those nodes already exist in the returned document.
        if clearLimitations {
            for tag in ["limitations", "exclusions"] {
                result = replaceElement(in: result, tag: tag, body: "")
            }
        }
        for block in keptBlocks { result = result.replacingOccurrences(of: block.placeholder, with: block.original) }
        return result
    }

    private func replaceElement(in xml: String, tag: String, body: String) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: tag)
        let paired = "(?s)<\\s*\(escaped)\\b[^>]*>.*?</\\s*\(escaped)\\s*>"
        guard let regex = try? NSRegularExpression(pattern: paired) else { return xml }
        let range = NSRange(xml.startIndex..., in: xml)
        guard regex.firstMatch(in: xml, range: range) != nil else { return xml }
        return regex.stringByReplacingMatches(
            in: xml,
            range: range,
            withTemplate: "<\(tag)>\(body)</\(tag)>"
        )
    }

    private func firstRange(in text: String, pattern: String) -> Range<String.Index>? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(
                in: text,
                range: NSRange(text.startIndex..., in: text)
              ) else { return nil }
        return Range(match.range, in: text)
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(
                in: text,
                range: NSRange(text.startIndex..., in: text)
              ),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private func putXML(
        path: String,
        xml: String
    ) async throws -> (success: Bool, status: Int, body: String) {
        let token = try await authenticate()
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "PUT"
        request.httpBody = Data(xml.utf8)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        applyScopeHeader(to: &request)
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data, encoding: .utf8) ?? "No response details"
        return ((200...299).contains(status), status, String(body.prefix(700)))
    }

    private func authenticate() async throws -> String {
        if !accessToken.isEmpty && Date() < tokenExpiry { return accessToken }

        var request = URLRequest(url: baseURL.appendingPathComponent("auth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = HTTPClient.formBody([
            "grant_type": "client_credentials",
            "client_id": clientID,
            "client_secret": clientSecret
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        try HTTPClient.validate(response, data: data, operation: "Platform API authentication", path: "auth/token", method: "POST", isTokenRequest: true)
        let token = try JSONDecoder().decode(OAuthToken.self, from: data)
        accessToken = token.accessToken
        tokenExpiry = Date().addingTimeInterval(TimeInterval((token.expiresIn ?? 900) - 30))
        return accessToken
    }

    private func applyScopeHeader(to request: inout URLRequest) {
        request.setValue(environmentID, forHTTPHeaderField: "X-Environment-Id")
    }

    private func get(_ path: String) async throws -> Data {
        let token = try await authenticate()
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        applyScopeHeader(to: &request)
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        try HTTPClient.validate(response, data: data, operation: "Platform profile request", path: path, method: "GET")
        return data
    }
}

actor PlatformClient {
    private let baseURL: URL
    private let clientID: String
    private let clientSecret: String
    private let environmentID: String
    private var accessToken = ""
    private var tokenExpiry = Date.distantPast

    init(url: String, clientID: String, clientSecret: String, environmentID: String) throws {
        let value = try Validators.platformBaseURL(url)
        guard !environmentID.isEmpty else {
            throw AppFailure.message("Platform API requires a Platform Environment ID.")
        }
        baseURL = value
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.environmentID = environmentID
    }

    func test() async throws {
        _ = try await authenticate()
    }

    /// Read-only checks: token, device groups, Blueprints. Nothing is changed in Jamf.
    func probeReadAccess() async -> [PermissionCheck] {
        var checks: [PermissionCheck] = []
        do {
            _ = try await authenticate()
            checks.append(PermissionCheck(capability: .token, state: .ok))
        } catch {
            checks.append(PermissionCheck.result(.token, error: error))
            for capability in [PlatformCapability.groupsRead, .blueprintsRead, .devicesRead, .declarationsRead] {
                checks.append(PermissionCheck(capability: capability, state: .notChecked("Needs a working access token first.")))
            }
            return checks
        }
        let one = [URLQueryItem(name: "page", value: "0"), URLQueryItem(name: "page-size", value: "1")]
        do {
            _ = try await request(path: "device-groups/v1/device-groups", method: "GET", body: nil, queryItems: one)
            checks.append(PermissionCheck(capability: .groupsRead, state: .ok))
        } catch { checks.append(PermissionCheck.result(.groupsRead, error: error)) }
        do {
            _ = try await request(path: "blueprints/v1/blueprints", method: "GET", body: nil, queryItems: one)
            checks.append(PermissionCheck(capability: .blueprintsRead, state: .ok))
        } catch { checks.append(PermissionCheck.result(.blueprintsRead, error: error)) }
        do {
            _ = try await request(path: "devices/v1/devices", method: "GET", body: nil, queryItems: one)
            checks.append(PermissionCheck(capability: .devicesRead, state: .ok))
        } catch { checks.append(PermissionCheck.result(.devicesRead, error: error)) }
        // A device that does not exist gives 404 when allowed and 403 when not, so this reads nothing real.
        do {
            _ = try await request(path: "ddm/report/v1/devices/00000000-0000-0000-0000-000000000000/declarations", method: "GET", body: nil,
                                  queryItems: [URLQueryItem(name: "size", value: "1")])
            checks.append(PermissionCheck(capability: .declarationsRead, state: .ok))
        } catch {
            if case AppFailure.platform(let issue) = error, issue.status != 401, issue.status != 403 {
                checks.append(PermissionCheck(capability: .declarationsRead, state: .ok))
            } else { checks.append(PermissionCheck.result(.declarationsRead, error: error)) }
        }
        return checks
    }

    struct DeviceGroupPage: Sendable {
        let groups: [DeviceGroup]
        let page: Int
        let pageSize: Int
        let totalCount: Int?
        let hasMore: Bool
    }

    func groups(page: Int = 0, pageSize: Int = 100) async throws -> DeviceGroupPage {
        let data = try await request(
            path: "device-groups/v1/device-groups",
            method: "GET",
            body: nil,
            queryItems: [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "page-size", value: String(pageSize))
            ]
        )
        let object = try JSONSerialization.jsonObject(with: data)
        let dictionary = object as? [String: Any]
        let records: [[String: Any]]
        if let dictionary {
            records = dictionary["results"] as? [[String: Any]]
                ?? dictionary["items"] as? [[String: Any]]
                ?? dictionary["data"] as? [[String: Any]]
                ?? []
        } else {
            records = object as? [[String: Any]] ?? []
        }

        let groups = records.compactMap(Self.deviceGroup(from:))
        let totalCount = Self.integerValue(
            dictionary?["totalCount"] ?? dictionary?["total"] ??
            (dictionary?["pagination"] as? [String: Any])?["totalCount"] ??
            (dictionary?["page"] as? [String: Any])?["totalElements"]
        )
        let loadedThrough = (page * pageSize) + records.count
        let hasMore = totalCount.map { loadedThrough < $0 } ?? (records.count == pageSize)
        return DeviceGroupPage(
            groups: groups,
            page: page,
            pageSize: pageSize,
            totalCount: totalCount,
            hasMore: hasMore
        )
    }

    private static func deviceGroup(from row: [String: Any]) -> DeviceGroup? {
        guard let rawID = row["id"] else { return nil }
        let id = String(describing: rawID)
        let name = row["name"] as? String ?? id
        let keys = [
            "deviceType", "deviceFamily", "platform", "type", "osType",
            "groupType", "memberType", "deviceGroupType", "objectType",
            "deviceCollectionType", "targetType"
        ]
        let metadata = keys.compactMap {
            row[$0].map { String(describing: $0).lowercased() }
        }.joined(separator: " ")
        let family: DeviceGroupFamily
        if metadata.contains("mobile") || metadata.contains("ios") ||
            metadata.contains("ipados") || metadata.contains("ipad") ||
            metadata.contains("iphone") || metadata.contains("tvos") {
            family = .mobile
        } else if metadata.contains("computer") ||
                    metadata.contains("macos") || metadata.contains("mac") {
            family = .computer
        } else {
            family = .unknown
        }
        return DeviceGroup(id: id, name: name, family: family)
    }

    private static func integerValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }

    func createBlueprint(_ data: Data) async throws -> String {
        let response = try await request(
            path: "blueprints/v1/blueprints",
            method: "POST",
            body: data
        )
        let object = try JSONSerialization.jsonObject(with: response) as? [String: Any]
        guard let rawID = object?["id"] ?? object?["blueprintId"],
              Validators.isSafeIdentifier(String(describing: rawID)) else {
            throw AppFailure.message(
                "The Platform created a blueprint but did not return a usable ID. " +
                "Check Jamf for the new blueprint before retrying."
            )
        }
        return String(describing: rawID)
    }

    func deployBlueprint(id: String) async throws {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        _ = try await request(
            path: "blueprints/v1/blueprints/\(safeID)/deploy",
            method: "POST",
            body: nil
        )
    }

    /// Lists every blueprint. Stops on an empty page because the server can clamp the page size.
    func listBlueprints() async throws -> [ExplorerBlueprintSummary] {
        var all: [ExplorerBlueprintSummary] = []
        var page = 0
        while page < 200 {
            let data = try await request(
                path: "blueprints/v1/blueprints", method: "GET", body: nil,
                queryItems: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page-size", value: "100")]
            )
            let object = try JSONSerialization.jsonObject(with: data)
            let dictionary = object as? [String: Any]
            let records = dictionary?["results"] as? [[String: Any]]
                ?? dictionary?["items"] as? [[String: Any]]
                ?? dictionary?["data"] as? [[String: Any]]
                ?? (object as? [[String: Any]]) ?? []
            if records.isEmpty { break }
            all += records.compactMap(ExplorerBlueprintSummary.init(json:))
            page += 1
        }
        return all
    }

    /// Full blueprint (scope and steps) as raw JSON.
    func blueprintJSON(id: String) async throws -> Data {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        return try await request(path: "blueprints/v1/blueprints/\(safeID)", method: "GET", body: nil)
    }

    /// Merge-patch update. Arrays are replaced, so callers send the complete steps and scope.
    func updateBlueprint(id: String, body: Data) async throws {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        _ = try await request(
            path: "blueprints/v1/blueprints/\(safeID)", method: "PATCH", body: body,
            contentType: "application/merge-patch+json"
        )
    }

    /// The address of the Jamf Pro web app for this environment (the same lookup jamf-cli uses
    /// to open Jamf Pro pages). Needs the Jamf Pro "Read JSS URL" privilege.
    func jamfProServerURL() async throws -> String {
        let data = try await request(path: "pro/v1/jamf-pro-server-url", method: "GET", body: nil)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let url = (object["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !url.isEmpty else {
            throw AppFailure.message("Jamf Pro did not return its web address.")
        }
        return url
    }

    /// The component identifiers this tenant offers (GET blueprint-components).
    func listComponentIdentifiers() async throws -> Set<String> {
        var all = Set<String>()
        var page = 0
        while page < 20 {
            let data = try await request(
                path: "blueprints/v1/blueprint-components", method: "GET", body: nil,
                queryItems: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page-size", value: "100")]
            )
            let object = try JSONSerialization.jsonObject(with: data)
            let dictionary = object as? [String: Any]
            let records = dictionary?["results"] as? [[String: Any]]
                ?? dictionary?["items"] as? [[String: Any]]
                ?? (object as? [[String: Any]]) ?? []
            if records.isEmpty { break }
            for record in records { if let id = record["identifier"] as? String { all.insert(id) } }
            page += 1
        }
        return all
    }

    /// Apps Jamf Pro knows about for mobile devices, through the Classic API on the Platform gateway.
    func listMobileApps() async throws -> [HomeScreenApp] {
        let data = try await request(path: "proclassic/mobiledeviceapplications", method: "GET", body: nil)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let rows = object?["mobile_device_applications"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let bundle = (row["bundle_id"] as? String) ?? (row["bundleId"] as? String), !bundle.isEmpty else { return nil }
            let name = ((row["display_name"] as? String) ?? (row["name"] as? String) ?? bundle)
            return HomeScreenApp(name: name, bundleID: bundle, source: .jamf)
        }
    }

    /// How many devices succeeded, are pending or failed for a blueprint (needs blueprints:read).
    func blueprintReport(id: String) async throws -> DeploymentReport {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        let data = try await request(path: "blueprints/v1/blueprints/\(safeID)/report", method: "GET", body: nil)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let report = DeploymentReport(json: object) else {
            throw AppFailure.message("Jamf returned a status report in an unexpected format.")
        }
        return report
    }

    /// Every device ID in a device group.
    func deviceGroupMemberIDs(groupID: String, limit: Int, progress: (@Sendable (Int) -> Void)? = nil) async throws -> [String] {
        let safeID = try Validators.requireSafeIdentifier(groupID, label: "Device group ID")
        var ids: [String] = []
        var page = 0
        while ids.count < limit {
            let data = try await request(path: "device-groups/v1/device-groups/\(safeID)/members", method: "GET", body: nil,
                                         queryItems: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page-size", value: "100")])
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let results = object?["results"] as? [Any] ?? []
            for item in results {
                if let id = item as? String { ids.append(id) } else if let id = (item as? [String: Any])?["id"] as? String { ids.append(id) }
            }
            progress?(ids.count)
            if results.count < 100 { break }
            page += 1
        }
        return ids
    }

    func deviceName(id: String) async throws -> String? {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Device ID")
        let data = try await request(path: "devices/v1/devices/\(safeID)", method: "GET", body: nil)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["name"] as? String
    }

    /// The declarations a device reports for one blueprint, with their status and failure reasons (needs declarations:read).
    func blueprintDeclarations(deviceID: String, blueprintID: String) async throws -> [[String: Any]] {
        let safeDevice = try Validators.requireSafeIdentifier(deviceID, label: "Device ID")
        let safeBlueprint = try Validators.requireSafeIdentifier(blueprintID, label: "Blueprint ID")
        let prefix = "blueprint_\(safeBlueprint.lowercased())_"
        var found: [[String: Any]] = []
        var page = 0
        while page < 10 {
            let data = try await request(path: "ddm/report/v1/devices/\(safeDevice)/declarations", method: "GET", body: nil,
                                         queryItems: [URLQueryItem(name: "filter", value: "declarationIdentifier==Blueprint_\(safeBlueprint)_*"),
                                                      URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "size", value: "200")])
            let results = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] ?? []
            found += results.filter { (($0["declarationIdentifier"] as? String) ?? "").lowercased().hasPrefix(prefix) }
            if results.count < 200 { break }
            page += 1
        }
        return found
    }

    func undeployBlueprint(id: String) async throws {
        let safeID = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        _ = try await request(path: "blueprints/v1/blueprints/\(safeID)/undeploy", method: "POST", body: nil)
    }

    func blueprintDeploymentState(id: String) async throws -> String? {
        _ = try Validators.requireSafeIdentifier(id, label: "Blueprint ID")
        let response = try await request(
            path: "blueprints/v1/blueprints/\(id)",
            method: "GET",
            body: nil
        )
        let object = try JSONSerialization.jsonObject(with: response)
        return deploymentState(in: object)
    }

    private func deploymentState(in value: Any) -> String? {
        if let object = value as? [String: Any] {
            if let deployment = object["deploymentState"] as? [String: Any],
               let state = deployment["state"] as? String { return state }
            if let state = object["deploymentState"] as? String { return state }
            if let state = object["state"] as? String,
               ["DEPLOYED", "NOT_DEPLOYED", "DEPLOYMENT_PENDING", "DEPLOYMENT_FAILED", "FAILED", "ERROR"].contains(state.uppercased()) { return state }
            for child in object.values { if let state = deploymentState(in: child) { return state } }
        } else if let array = value as? [Any] {
            for child in array { if let state = deploymentState(in: child) { return state } }
        }
        return nil
    }

    private func authenticate() async throws -> String {
        if !accessToken.isEmpty && Date() < tokenExpiry { return accessToken }

        var request = URLRequest(url: baseURL.appendingPathComponent("auth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = HTTPClient.formBody([
            "grant_type": "client_credentials",
            "client_id": clientID,
            "client_secret": clientSecret
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        try HTTPClient.validate(response, data: data, operation: "Platform API authentication", path: "auth/token", method: "POST", isTokenRequest: true)
        let token = try JSONDecoder().decode(OAuthToken.self, from: data)
        accessToken = token.accessToken
        tokenExpiry = Date().addingTimeInterval(TimeInterval((token.expiresIn ?? 900) - 30))
        return accessToken
    }

    private func request(
        path: String,
        method: String,
        body: Data?,
        queryItems: [URLQueryItem] = [],
        contentType: String = "application/json"
    ) async throws -> Data {
        let token = try await authenticate()
        let endpoint = baseURL.appendingPathComponent(path)
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components?.url else {
            throw AppFailure.message("Unable to construct Platform API request URL.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        request.setValue(environmentID, forHTTPHeaderField: "X-Environment-Id")

        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }

        let started = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        try HTTPClient.validate(response, data: data, operation: "Platform API request", path: path, method: method)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        ActivityLog.log(.debug, "Platform", "\(method) \(path) -> HTTP \(code) (\(Int(Date().timeIntervalSince(started) * 1000)) ms, \(data.count) bytes)")
        return data
    }
}
