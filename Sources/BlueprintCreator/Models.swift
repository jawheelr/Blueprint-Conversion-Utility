import Foundation

struct AppSettings: Codable, Equatable {
    var platformURL = "https://us.api.jamfcloud.com"
    var platformClientID = ""
    var environmentID = ""
    var integrationExpirationDate: Date?
    var expiryWarningDays = 30
    /// Address of the Jamf Pro web interface (not the Platform API), used to open a profile page.
    var jamfProURL = ""

    enum CodingKeys: String, CodingKey {
        case platformURL, platformClientID, environmentID
        case integrationExpirationDate, expiryWarningDays, jamfProURL
    }

    init() { }

    /// True when the configured host looks like a Jamf-operated endpoint.
    var hostIsKnownJamf: Bool {
        guard let host = URLComponents(string: platformURL)?.host?.lowercased() else { return false }
        return ["jamfcloud.com", "jamf.com"].contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        platformURL = try values.decodeIfPresent(String.self, forKey: .platformURL)
            ?? "https://us.api.jamfcloud.com"
        platformClientID = try values.decodeIfPresent(String.self, forKey: .platformClientID) ?? ""
        environmentID = try values.decodeIfPresent(String.self, forKey: .environmentID) ?? ""
        integrationExpirationDate = try values.decodeIfPresent(
            Date.self,
            forKey: .integrationExpirationDate
        )
        expiryWarningDays = try values.decodeIfPresent(
            Int.self,
            forKey: .expiryWarningDays
        ) ?? 30
        jamfProURL = try values.decodeIfPresent(String.self, forKey: .jamfProURL) ?? ""
    }
}

/// One saved Jamf Platform environment. The client secret is not stored here; it lives
/// in the Keychain under this connection's id (see `KeychainStore`).
struct PlatformConnection: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var platformURL = "https://us.api.jamfcloud.com"
    var platformClientID = ""
    var environmentID = ""
    var integrationExpirationDate: Date?
    var expiryWarningDays = 30
    var jamfProURL: String?

    init() { }

    init(id: UUID = UUID(), name: String, settings: AppSettings) {
        self.id = id
        self.name = name
        platformURL = settings.platformURL
        platformClientID = settings.platformClientID
        environmentID = settings.environmentID
        integrationExpirationDate = settings.integrationExpirationDate
        expiryWarningDays = settings.expiryWarningDays
        jamfProURL = settings.jamfProURL.isEmpty ? nil : settings.jamfProURL
    }

    /// The working settings for this connection.
    func applied() -> AppSettings {
        var settings = AppSettings()
        settings.platformURL = platformURL
        settings.platformClientID = platformClientID
        settings.environmentID = environmentID
        settings.integrationExpirationDate = integrationExpirationDate
        settings.expiryWarningDays = expiryWarningDays
        settings.jamfProURL = jamfProURL ?? ""
        return settings
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Unnamed connection" : trimmed
    }

    /// Host and a short environment ID, so similarly named connections stay distinguishable.
    var menuDetail: String {
        let host = URLComponents(string: platformURL)?.host ?? platformURL
        let env = environmentID.trimmingCharacters(in: .whitespaces)
        return env.isEmpty ? host : "\(host) · env \(env.prefix(8))"
    }
}

enum PlatformCredentialHealth: Equatable {
    case notConfigured
    case valid(daysRemaining: Int, expirationDate: Date)
    case expiringSoon(daysRemaining: Int, expirationDate: Date)
    case expired(daysExpired: Int, expirationDate: Date)
    case authenticationFailed
}

enum PlatformCredentialEvaluator {
    static func evaluate(
        expirationDate: Date?,
        warningDays: Int,
        authenticationPassed: Bool,
        authenticationFailed: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> PlatformCredentialHealth {
        if authenticationFailed { return .authenticationFailed }
        guard let expirationDate else { return .notConfigured }
        let today = calendar.startOfDay(for: now)
        let expiration = calendar.startOfDay(for: expirationDate)
        guard let days = calendar.dateComponents([.day], from: today, to: expiration).day else {
            return .notConfigured
        }
        if days < 0 {
            return .expired(daysExpired: abs(days), expirationDate: expiration)
        }
        if days <= max(1, warningDays) {
            return .expiringSoon(daysRemaining: days, expirationDate: expiration)
        }
        if authenticationPassed {
            return .valid(daysRemaining: days, expirationDate: expiration)
        }
        return .notConfigured
    }
}

struct ProfileScope: Hashable {
    var allDevices = false
    var groupNames: [String] = []
    var individualDeviceCount = 0
    var limitationCount = 0
    var exclusionCount = 0
    /// Buildings, departments, users, user groups and network segments.
    var otherTargetCount = 0

    var summary: String {
        var parts: [String] = []
        if allDevices { parts.append("all devices") }
        if !groupNames.isEmpty { parts.append("\(groupNames.count) group(s)") }
        if individualDeviceCount > 0 { parts.append("\(individualDeviceCount) individual device(s)") }
        if otherTargetCount > 0 { parts.append("\(otherTargetCount) building/department/user target(s)") }
        if limitationCount > 0 { parts.append("\(limitationCount) limitation(s)") }
        if exclusionCount > 0 { parts.append("\(exclusionCount) exclusion(s)") }
        return parts.isEmpty ? "Unscoped" : parts.joined(separator: ", ")
    }
}

struct JamfProfile: Identifiable, Hashable {
    let id: String
    let name: String
    var description = ""
    var payloads: [[String: Any]] = []
    var scope = ProfileScope()

    static func == (lhs: JamfProfile, rhs: JamfProfile) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum DeviceGroupFamily: String, Hashable { case computer, mobile, unknown }
struct DeviceGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let family: DeviceGroupFamily
}

enum DeploymentChoice: String, Identifiable {
    case createOnly
    case createAndDistribute
    case createDistributeAndUnscope
    var id: String { rawValue }
}

struct OperationResult: Identifiable {
    let id = UUID()
    let title: String
    let details: String
}

enum AppFailure: LocalizedError {
    case message(String)
    case platform(PlatformIssue)
    var errorDescription: String? {
        switch self {
        case .message(let value): return value
        case .platform(let issue): return issue.message
        }
    }
}
