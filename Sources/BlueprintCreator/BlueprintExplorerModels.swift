import Foundation

/// One row in the Blueprints Explorer list (the list endpoint has no steps or scope).
struct ExplorerBlueprintSummary: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let description: String
    let updated: String
    let state: String

    init?(json: [String: Any]) {
        guard let rawID = json["id"], Validators.isSafeIdentifier(String(describing: rawID)) else { return nil }
        id = String(describing: rawID)
        name = (json["name"] as? String) ?? "Untitled"
        description = (json["description"] as? String) ?? ""
        updated = (json["updated"] as? String) ?? ""
        state = Self.deploymentState(in: json)
    }

    static func deploymentState(in json: [String: Any]) -> String {
        if let object = json["deploymentState"] as? [String: Any], let state = object["state"] as? String { return state }
        if let state = json["deploymentState"] as? String { return state }
        return "UNKNOWN"
    }

    var stateTitle: String {
        switch state.uppercased() {
        case "DEPLOYED": return "Deployed"
        case "NOT_DEPLOYED": return "Not deployed"
        case "OUT_OF_DATE": return "Out of date"
        default: return "Unknown"
        }
    }
}

/// Devices by outcome for one deployed blueprint, from Jamf's status report.
struct DeploymentReport: Equatable, Sendable {
    let succeeded: Int
    let pending: Int
    let failed: Int
    var total: Int { succeeded + pending + failed }

    init(succeeded: Int, pending: Int, failed: Int) { self.succeeded = succeeded; self.pending = pending; self.failed = failed }

    init?(json: [String: Any]) {
        func count(_ key: String) -> Int? { (json[key] as? NSNumber)?.intValue ?? (json[key] as? String).flatMap(Int.init) }
        guard json["succeeded"] != nil || json["pending"] != nil || json["failed"] != nil else { return nil }
        self.init(succeeded: count("succeeded") ?? 0, pending: count("pending") ?? 0, failed: count("failed") ?? 0)
    }
}

/// One thing Jamf reported as wrong for a device: which setting, and Jamf's own error.
struct DeclarationProblem: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// "Step 1, component 2" worked out from the declaration identifier, or the identifier itself.
    let location: String
    let identifier: String
    let type: String
    let channel: String
    let status: String
    let code: String
    let description: String
    /// Extra detail lines from Jamf, as "key: value".
    let details: [String]
    let updated: String?
    /// Whether the device marked the declaration valid, and when it last reported.
    var validity = ""
    var lastReport: String?
    /// Other reasons Jamf attached that are normally harmless, kept so nothing is hidden.
    var alsoReported: [String] = []
    /// Everything Jamf returned for this declaration, as indented JSON.
    var raw = ""

    /// "Error.ConfigurationAlreadyPresent: Configuration cannot be applied as another is already present"
    var headline: String {
        let text = [code, description].filter { !$0.isEmpty }.joined(separator: ": ")
        return text.isEmpty ? "Jamf gave no reason" : text
    }

    /// Turns Blueprint_<uuid>_s1_c2_sys_cfg1 into "Step 1, component 2".
    static func location(of identifier: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)^blueprint_[0-9a-f-]{36}_s(\d+)_c(\d+)"#),
              let match = regex.firstMatch(in: identifier, range: NSRange(identifier.startIndex..., in: identifier)),
              let step = Range(match.range(at: 1), in: identifier), let component = Range(match.range(at: 2), in: identifier) else { return identifier }
        return "Step \(identifier[step]), component \(identifier[component])"
    }

    var text: String {
        var lines = ["\(location) (\(type.isEmpty ? "declaration" : type), \(channel.isEmpty ? "unknown channel" : channel) channel): \(headline)"]
        lines += details.map { "    " + $0 }
        lines += alsoReported.map { "    Also reported: " + $0 }
        lines.append("    Status: \(status)" + (validity.isEmpty ? "" : ", validity \(validity)") + (lastReport.map { ", device last reported \($0)" } ?? ""))
        lines.append("    Declaration: \(identifier)" + (updated.map { ", updated \($0)" } ?? ""))
        if !raw.isEmpty { lines.append("    Jamf's record:"); lines += raw.split(separator: "\n", omittingEmptySubsequences: false).map { "      " + $0 } }
        return lines.joined(separator: "\n")
    }
}

/// How one device is doing with one blueprint.
struct DeviceDeployment: Identifiable, Equatable, Sendable {
    enum Status: String, Sendable { case failed = "Failed", pending = "Pending", succeeded = "Succeeded", noReport = "No report yet" }
    let id: String
    let name: String
    let status: Status
    /// Every error Jamf reported for this device. Empty unless something failed or is waiting.
    let problems: [DeclarationProblem]
    let updated: String?
    let declarations: Int
    let failedDeclarations: Int
    var pendingDeclarations = 0
    /// False when the device name could not be read, so the ID is shown instead.
    var nameKnown = true

    /// Reason codes that only say a declaration does not apply to this device; they are not failures.
    static let ignorableReasonCodes: Set<String> = ["Info.DeclarationNotInstalled"]

    /// "2 failed, 1 pending, 3 succeeded (of 6 settings)".
    var countsLine: String {
        let done = max(0, declarations - failedDeclarations - pendingDeclarations)
        return "\(failedDeclarations) failed, \(pendingDeclarations) pending, \(done) succeeded (of \(declarations) settings)"
    }

    /// Short reasons, one per distinct error.
    var reasons: [String] { var seen: [String] = []; for p in problems where !seen.contains(p.headline) { seen.append(p.headline) }; return seen }

    /// Everything about this device's failure, ready to paste into a ticket.
    var report: String {
        var lines = ["\(name) (\(id)): \(status.rawValue)" + (updated.map { ", last update \($0)" } ?? "")]
        if status != .succeeded { lines.append(countsLine) }
        lines += problems.map { $0.text }
        return lines.joined(separator: "\n")
    }

    static func pretty(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Combines a device's declarations for one blueprint into a single outcome.
    static func summarize(id: String, name: String, declarations: [[String: Any]]) -> DeviceDeployment {
        guard !declarations.isEmpty else { return DeviceDeployment(id: id, name: name, status: .noReport, problems: [], updated: nil, declarations: 0, failedDeclarations: 0) }
        var failed = 0, pending = 0
        var problems: [DeclarationProblem] = []
        var updated: String?
        for declaration in declarations {
            let status = (declaration["status"] as? String ?? "UNKNOWN").uppercased()
            switch status {
            case "SUCCESSFUL": break
            case "UNSUCCESSFUL": failed += 1
            default: pending += 1
            }
            if let date = declaration["dateUpdated"] as? String, date > (updated ?? "") { updated = date }
            guard status != "SUCCESSFUL" else { continue }
            let identifier = declaration["declarationIdentifier"] as? String ?? ""
            func make(code: String, description: String, details: [String]) -> DeclarationProblem {
                DeclarationProblem(location: DeclarationProblem.location(of: identifier), identifier: identifier, type: declaration["type"] as? String ?? "",
                                   channel: declaration["channel"] as? String ?? "", status: status, code: code, description: description,
                                   details: details, updated: declaration["dateUpdated"] as? String,
                                   validity: declaration["validityState"] as? String ?? "", lastReport: declaration["lastReportTime"] as? String,
                                   raw: Self.pretty(declaration))
            }
            var added = 0
            var ignored: [String] = []
            for reason in declaration["reasons"] as? [[String: Any]] ?? [] {
                let code = reason["code"] as? String ?? ""
                guard !ignorableReasonCodes.contains(code) else {
                    ignored.append([code, reason["description"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: ": ")); continue
                }
                let details = (reason["details"] as? [[String: Any]] ?? []).compactMap { item -> String? in
                    guard let key = item["key"] as? String else { return nil }
                    return "\(key): \(item["description"] as? String ?? "")"
                }
                problems.append(make(code: code, description: reason["description"] as? String ?? "", details: details)); added += 1
            }
            if added == 0, status == "UNSUCCESSFUL" || (declaration["validityState"] as? String)?.uppercased() == "INVALID" {
                let invalid = (declaration["validityState"] as? String)?.uppercased() == "INVALID" ? "The device reported this setting as invalid." : ""
                problems.append(make(code: "", description: invalid, details: []))
            }
            if added == 0, !problems.isEmpty, problems[problems.count - 1].identifier == identifier { problems[problems.count - 1].alsoReported = ignored }
        }
        let status: Status = failed > 0 ? .failed : pending > 0 ? .pending : .succeeded
        return DeviceDeployment(id: id, name: name, status: status, problems: status == .succeeded ? [] : problems, updated: updated, declarations: declarations.count, failedDeclarations: failed, pendingDeclarations: pending)
    }
}

/// Which part of a blueprint the Explorer's editor pane shows.
enum ExplorerSelection: Hashable {
    case details
    case scope
    case step(Int)
    case component(Int, Int)
}

/// A step in a JSON path: a dictionary key or an array index.
enum JSONPathStep: Hashable {
    case key(String)
    case index(Int)
}

/// Value-in, value-out editing of parsed JSON (`JSONSerialization` output). Integers,
/// booleans and doubles keep their type, and every edit returns a new tree.
enum JSONTree {
    static func isBool(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    static func isNumber(_ value: Any) -> Bool { value is NSNumber && !isBool(value) }

    static func value(in root: Any, at path: [JSONPathStep]) -> Any? {
        var current: Any = root
        for step in path {
            switch step {
            case .key(let key):
                guard let dictionary = current as? [String: Any], let next = dictionary[key] else { return nil }
                current = next
            case .index(let index):
                guard let array = current as? [Any], array.indices.contains(index) else { return nil }
                current = array[index]
            }
        }
        return current
    }

    /// Sets (or inserts, for a dictionary key) a value. Returns nil when the path does not exist.
    static func setting(_ value: Any, in root: Any, at path: [JSONPathStep]) -> Any? {
        guard let first = path.first else { return value }
        let rest = Array(path.dropFirst())
        switch first {
        case .key(let key):
            guard var dictionary = root as? [String: Any] else { return nil }
            if rest.isEmpty { dictionary[key] = value; return dictionary }
            guard let child = dictionary[key], let updated = setting(value, in: child, at: rest) else { return nil }
            dictionary[key] = updated
            return dictionary
        case .index(let index):
            guard var array = root as? [Any], array.indices.contains(index) else { return nil }
            if rest.isEmpty { array[index] = value; return array }
            guard let updated = setting(value, in: array[index], at: rest) else { return nil }
            array[index] = updated
            return array
        }
    }

    static func removing(in root: Any, at path: [JSONPathStep]) -> Any? {
        guard let first = path.first else { return nil }
        let rest = Array(path.dropFirst())
        switch first {
        case .key(let key):
            guard var dictionary = root as? [String: Any] else { return nil }
            if rest.isEmpty { dictionary.removeValue(forKey: key); return dictionary }
            guard let child = dictionary[key], let updated = removing(in: child, at: rest) else { return nil }
            dictionary[key] = updated
            return dictionary
        case .index(let index):
            guard var array = root as? [Any], array.indices.contains(index) else { return nil }
            if rest.isEmpty { array.remove(at: index); return array }
            guard let updated = removing(in: array[index], at: rest) else { return nil }
            array[index] = updated
            return array
        }
    }

    /// Moves the list item at `source` into the list at `list`, so that it ends up at `index` there.
    /// Works within one list or between lists. Returns nil when the move is not possible, for example
    /// when the item would be moved into itself.
    static func moving(in root: Any, from source: [JSONPathStep], toList list: [JSONPathStep], at index: Int) -> Any? {
        guard case .index(let from)? = source.last else { return nil }
        if list.count >= source.count, Array(list.prefix(source.count)) == source { return nil }
        guard let item = value(in: root, at: source), let removed = removing(in: root, at: source) else { return nil }
        let parent = Array(source.dropLast())
        var list = list
        // Taking the item out shifts later siblings up one place, including any that lead to the target list.
        if list.count > parent.count, Array(list.prefix(parent.count)) == parent,
           case .index(let sibling) = list[parent.count], sibling > from {
            list[parent.count] = .index(sibling - 1)
        }
        guard var array = value(in: removed, at: list) as? [Any] else { return nil }
        array.insert(item, at: min(max(index, 0), array.count))
        return setting(array, in: removed, at: list)
    }

    /// Parses numeric text, keeping whole numbers as integers.
    static func number(from text: String) -> NSNumber? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let integer = Int64(trimmed) { return NSNumber(value: integer) }
        if let double = Double(trimmed), double.isFinite { return NSNumber(value: double) }
        return nil
    }

    static func data(_ value: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    }

    static func prettyString(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    static func parse(_ text: String) -> Any? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Human-readable list of paths whose values differ between two trees.
    static func changedPaths(from old: Any, to new: Any, prefix: String = "") -> [String] {
        if let a = old as? [String: Any], let b = new as? [String: Any] {
            var paths: [String] = []
            for key in Set(a.keys).union(b.keys).sorted() {
                let child = prefix.isEmpty ? key : "\(prefix).\(key)"
                switch (a[key], b[key]) {
                case (nil, .some): paths.append("\(child) (added)")
                case (.some, nil): paths.append("\(child) (removed)")
                case (.some(let x), .some(let y)): paths += changedPaths(from: x, to: y, prefix: child)
                default: break
                }
            }
            return paths
        }
        if let a = old as? [Any], let b = new as? [Any] {
            if a.count != b.count { return ["\(prefix) (\(a.count) to \(b.count) items)"] }
            return zip(a, b).enumerated().flatMap { changedPaths(from: $1.0, to: $1.1, prefix: "\(prefix)[\($0)]") }
        }
        return equal(old, new) ? [] : [prefix]
    }

    static func equal(_ a: Any, _ b: Any) -> Bool {
        if let x = a as? NSObject, let y = b as? NSObject { return x.isEqual(y) }
        return false
    }
}
