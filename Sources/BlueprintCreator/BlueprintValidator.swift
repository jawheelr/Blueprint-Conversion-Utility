import Foundation

enum IssueSeverity: Int, Comparable {
    case warning, error
    static func < (a: IssueSeverity, b: IssueSeverity) -> Bool { a.rawValue < b.rawValue }
}

/// A one-click correction offered with an issue. A nil value removes the setting.
struct IssueFix {
    let label: String
    let path: [JSONPathStep]
    let value: Any?
}

struct BlueprintIssue: Identifiable {
    let id = UUID()
    let severity: IssueSeverity
    let path: [JSONPathStep]
    let message: String
    /// Where the rule comes from, so a person can check it.
    let source: String
    let fix: IssueFix?

    /// "Step 1, component 2" when the message starts with where it is; empty otherwise.
    var location: String {
        guard message.hasPrefix("Step "), let r = message.range(of: ": ") else { return "" }
        return String(message[..<r.lowerBound])
    }
    /// The message without the location, for showing right next to the setting it is about.
    var plainMessage: String {
        guard !location.isEmpty, let r = message.range(of: ": ") else { return message }
        return String(message[r.upperBound...])
    }

    /// The part of the blueprint the issue belongs to, for jumping to it.
    var step: Int? { for (i, s) in path.enumerated() { if case .key("steps") = s, path.indices.contains(i + 1), case .index(let n) = path[i + 1] { return n } }; return nil }
    var component: Int? { for (i, s) in path.enumerated() { if case .key("components") = s, path.indices.contains(i + 1), case .index(let n) = path[i + 1] { return n } }; return nil }
}

/// Checks a blueprint draft against what Jamf's API documentation and Apple's schemas say.
/// Errors are things Jamf's documentation says will be refused. Everything less certain is a warning.
struct BlueprintValidator {
    static let jamf = "Jamf Blueprints API"
    static let apple = "Apple device-management schema"
    private static let payloadMeta: Set<String> = [
        "payloadType", "PayloadType", "payloadIdentifier", "payloadUUID", "payloadVersion", "payloadDisplayName",
        "payloadOrganization", "payloadDescription", "PayloadIdentifier", "PayloadUUID", "PayloadVersion",
        "PayloadDisplayName", "PayloadOrganization", "PayloadDescription"
    ]

    let catalog: JamfComponentCatalog
    let apple: AppleSchemaCatalog?
    /// Identifiers the tenant offers, when known.
    let availableIdentifiers: Set<String>?

    func validate(_ draft: [String: Any]) -> [BlueprintIssue] {
        var out: [BlueprintIssue] = []
        let limits = catalog.limits
        func add(_ severity: IssueSeverity, _ path: [JSONPathStep], _ message: String, _ source: String = BlueprintValidator.jamf, fix: IssueFix? = nil) {
            out.append(BlueprintIssue(severity: severity, path: path, message: message, source: source, fix: fix))
        }

        let name = (draft["name"] as? String) ?? ""
        if name.trimmingCharacters(in: .whitespaces).count < limits.nameMin { add(.error, [.key("name")], "The name cannot be empty.") }
        if name.count > limits.nameMax { add(.error, [.key("name")], "The name is longer than \(limits.nameMax) characters.") }
        if let description = draft["description"] as? String, description.count > limits.descriptionMax {
            add(.error, [.key("description")], "The description is longer than \(limits.descriptionMax) characters.")
        }
        let groups = ((draft["scope"] as? [String: Any])?["deviceGroups"] as? [Any]) ?? []
        if groups.isEmpty { add(.error, [.key("scope"), .key("deviceGroups")], "Scope needs at least one device group.") }

        let steps = draft["steps"] as? [[String: Any]] ?? []
        if steps.isEmpty { add(.error, [.key("steps")], "A blueprint needs at least one step.") }
        if steps.count > limits.stepsMax { add(.error, [.key("steps")], "A blueprint can have at most \(limits.stepsMax) steps.") }

        var nativeCount: [String: Int] = [:]
        for (s, step) in steps.enumerated() {
            let stepPath: [JSONPathStep] = [.key("steps"), .index(s)]
            let label = "Step \(s + 1)"
            if let stepName = step["name"] as? String, stepName.count > limits.stepNameMax {
                add(.error, stepPath + [.key("name")], "\(label)'s name is longer than \(limits.stepNameMax) characters.")
            }
            if let predicate = step["activationPredicate"] as? String, predicate.count > limits.predicateMax {
                add(.error, stepPath + [.key("activationPredicate")], "\(label)'s activation condition is longer than \(limits.predicateMax) characters.")
            }
            let components = step["components"] as? [Any] ?? []
            if components.count < limits.componentsMin || components.count > limits.componentsMax {
                add(.error, stepPath + [.key("components")], "\(label) needs between \(limits.componentsMin) and \(limits.componentsMax) components.")
            }
            for (c, raw) in components.enumerated() {
                let path = stepPath + [.key("components"), .index(c)]
                let where_ = "\(label), component \(c + 1)"
                guard let component = raw as? [String: Any] else { add(.error, path, "\(where_) is not an object."); continue }
                let identifier = (component["identifier"] as? String) ?? ""
                if identifier.isEmpty { add(.error, path + [.key("identifier")], "\(where_) has no identifier."); continue }
                nativeCount[identifier, default: 0] += 1
                let known = catalog.components[identifier]
                if let available = availableIdentifiers, !available.contains(identifier) {
                    add(.error, path + [.key("identifier")], "\(where_): your Jamf tenant does not offer the component \(identifier), so Save would fail.")
                } else if known == nil {
                    add(.warning, path + [.key("identifier")], "\(where_): this app has no setting list for \(identifier), so its settings cannot be checked.")
                }
                guard let configuration = component["configuration"] as? [String: Any] else {
                    add(.error, path + [.key("configuration")], "\(where_) needs a configuration object."); continue
                }
                if let known {
                    validateNode(configuration, known.configuration, path + [.key("configuration")], where_, &out)
                    switch known.freeform {
                    case "profile": validateProfile(configuration, path + [.key("configuration")], where_, &out)
                    case "declarations": validateDeclarations(configuration, path + [.key("configuration")], where_, &out)
                    default: break
                    }
                }
            }
        }
        for (identifier, count) in nativeCount where count > 1 && catalog.components[identifier]?.freeform == nil {
            add(.warning, [.key("steps")], "This blueprint has \(count) \(identifier) components. Where they conflict, the later one can override the earlier one.", "Jamf documentation")
        }
        return out.sorted { $0.severity > $1.severity }
    }

    // MARK: Jamf component schema

    private func isInteger(_ value: Any) -> Bool {
        guard JSONTree.isNumber(value), let n = value as? NSNumber else { return false }
        return n.doubleValue == n.doubleValue.rounded()
    }

    func validateNode(_ value: Any, _ node: JamfNode, _ path: [JSONPathStep], _ where_: String, _ out: inout [BlueprintIssue]) {
        func err(_ message: String, fix: IssueFix? = nil) { out.append(BlueprintIssue(severity: .error, path: path, message: "\(where_): \(message)", source: Self.jamf, fix: fix)) }
        func warn(_ message: String) { out.append(BlueprintIssue(severity: .warning, path: path, message: "\(where_): \(message)", source: Self.jamf, fix: nil)) }
        let name = node.key == "configuration" ? "the configuration" : "\"\(node.key)\""
        var value = value
        var path = path
        if node.wrapped, let wrapper = value as? [String: Any] {
            guard let inner = wrapper["Value"] else { err("\(name) has no value set."); return }
            value = inner; path += [.key("Value")]
        }
        if value is NSNull { if !node.nullable { err("\(name) cannot be left empty.") }; return }
        switch node.type {
        case "boolean":
            if !JSONTree.isBool(value) { err("\(name) must be true or false.") }
        case "integer", "number":
            if let text = value as? String, let number = JSONTree.number(from: text) {
                out.append(BlueprintIssue(severity: .warning, path: path, message: "\(where_): \(name) is saved as text (\"\(text)\") but Jamf expects a number.", source: Self.jamf,
                                          fix: IssueFix(label: "Save as a number", path: path, value: number)))
                return
            }
            guard JSONTree.isNumber(value), let n = (value as? NSNumber)?.doubleValue else { err("\(name) must be a number."); return }
            if node.type == "integer", n != n.rounded() { err("\(name) must be a whole number."); return }
            if let min = node.minimum, n < min { err("\(name) must be at least \(Self.text(min)).", fix: IssueFix(label: "Set to \(Self.text(min))", path: path, value: Self.number(min, whole: node.type == "integer"))) }
            if let max = node.maximum, n > max { err("\(name) must be at most \(Self.text(max)).", fix: IssueFix(label: "Set to \(Self.text(max))", path: path, value: Self.number(max, whole: node.type == "integer"))) }
            if let allowed = node.enumValues, !allowed.isEmpty, !allowed.contains(where: { $0.stringValue == Self.text(n) }) {
                err("\(name) must be one of \(allowed.compactMap(\.stringValue).joined(separator: ", ")).")
            }
        case "string":
            guard let text = value as? String else { err("\(name) must be text."); return }
            if let min = node.minLength, text.count < min { err("\(name) cannot be shorter than \(min) character\(min == 1 ? "" : "s").") }
            if let max = node.maxLength, text.count > max { err("\(name) cannot be longer than \(max) characters.") }
            if !node.enumStrings.isEmpty, !node.enumStrings.contains(text) {
                err("\(name) must be one of \(node.enumStrings.joined(separator: ", ")).", fix: node.enumStrings.first.map { IssueFix(label: "Set to \($0)", path: path, value: $0) })
            }
            if let pattern = node.pattern, let regex = try? NSRegularExpression(pattern: pattern),
               regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil {
                err("\(name) does not match the required format.")
            }
        case "array":
            guard let array = value as? [Any] else { err("\(name) must be a list."); return }
            if let min = node.minItems, array.count < min { err("\(name) needs at least \(min) item\(min == 1 ? "" : "s").") }
            if let max = node.maxItems, array.count > max { err("\(name) can have at most \(max) items.") }
            if let item = node.items { for (i, element) in array.enumerated() { validateNode(element, item, path + [.index(i)], where_, &out) } }
        case "oneOf":
            guard let object = value as? [String: Any], let key = node.discriminator else { err("\(name) must be an object."); return }
            guard let kind = object[key] as? String, let variant = node.variants[kind] else {
                err("\(name) needs \(key) set to one of \(node.variants.keys.sorted().joined(separator: ", ")).", fix: node.variants.keys.sorted().first.map { IssueFix(label: "Set \(key) to \($0)", path: path + [.key(key)], value: $0) })
                return
            }
            validateNode(object, variant, path, where_, &out)
        default:
            guard let object = value as? [String: Any] else { err("\(name) must be an object."); return }
            for child in node.properties {
                if let childValue = object[child.key] {
                    validateNode(childValue, child, path + [.key(child.key)], where_, &out)
                } else if child.required {
                    let starter = JamfScaffold.value(for: child)
                    err("\"\(child.key)\" is required here but has not been added.", fix: IssueFix(label: "Add \(child.key)", path: path + [.key(child.key)], value: starter))
                }
            }
            if let extra = node.additionalProperties {
                for key in object.keys.sorted() where node.property(key) == nil { validateNode(object[key]!, extra, path + [.key(key)], where_, &out) }
            } else if !node.properties.isEmpty {
                // Keys inside a payload or declaration belong to Apple's schema, which is checked separately.
                let appleDefined = path.contains { if case .key(let k) = $0 { return k == "payloadContent" || k == "declarations" }; return false }
                let section = node.key == "configuration" ? "this component" : node.key == "item" ? "this list item" : "the \"\(node.key)\" section"
                for key in object.keys.sorted() where node.property(key) == nil && key != "Included" && !appleDefined {
                    out.append(BlueprintIssue(severity: .warning, path: path + [.key(key)], message: "\(where_): \"\(key)\" is not a setting Jamf recognizes in \(section). It may be ignored or make Save fail.", source: Self.jamf, fix: IssueFix(label: "Remove \(key)", path: path + [.key(key)], value: nil)))
                }
            }
        }
    }

    private static func text(_ number: Double) -> String { number == number.rounded() ? String(Int(number)) : String(number) }
    private static func number(_ value: Double, whole: Bool) -> NSNumber { whole ? NSNumber(value: Int(value)) : NSNumber(value: value) }

    // MARK: Home Screen Layout

    /// Icons that cannot work: an app with no bundle ID, a web clip with no usable address, or the same app placed twice.
    private func validateHomeScreen(_ payload: [String: Any], _ path: [JSONPathStep], _ label: String, _ out: inout [BlueprintIssue]) {
        var seen = Set<String>()
        func visit(_ value: Any, _ path: [JSONPathStep]) {
            if let array = value as? [Any] { for (i, item) in array.enumerated() { visit(item, path + [.index(i)]) }; return }
            guard let item = value as? [String: Any] else { return }
            func warn(_ key: String, _ text: String) {
                out.append(BlueprintIssue(severity: .warning, path: path + [.key(key)], message: "\(label): \(text)", source: Self.apple, fix: nil))
            }
            let name = (item["DisplayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (item["BundleID"] as? String) ?? "An icon"
            switch item["Type"] as? String {
            case "Application":
                if let id = item["BundleID"] as? String, !id.isEmpty {
                    if !seen.insert(id.lowercased()).inserted { warn("BundleID", "\(name) (\(id)) is on the Home Screen more than once. Devices show it only once.") }
                } else { warn("BundleID", "\(name) is an app with no bundle ID, so devices cannot find it.") }
            case "WebClip":
                if HomeScreenLayout.webClipProblem(label: "x", url: (item["URL"] as? String) ?? "") != nil { warn("URL", "\(name) is a web clip without a usable web address (it needs https:// or http://).") }
            default: break
            }
            if let pages = item["Pages"] { visit(pages, path + [.key("Pages")]) }
        }
        for key in ["Dock", "Pages"] { if let list = payload[key] { visit(list, path + [.key(key)]) } }
    }

    // MARK: Configuration profile payloads (Apple)

    private func validateProfile(_ configuration: [String: Any], _ path: [JSONPathStep], _ where_: String, _ out: inout [BlueprintIssue]) {
        let payloads = configuration["payloadContent"] as? [Any] ?? []
        for (i, raw) in payloads.enumerated() {
            let ppath = path + [.key("payloadContent"), .index(i)]
            let label = "\(where_), payload \(i + 1)"
            guard let payload = raw as? [String: Any] else { continue }
            guard let type = payload["payloadType"] as? String, !type.isEmpty else {
                out.append(BlueprintIssue(severity: .error, path: ppath + [.key("payloadType")], message: "\(label) has no payload type, so Jamf cannot tell what it is.", source: "Jamf documentation", fix: nil))
                continue
            }
            if catalog.unsupportedPayloadTypes.contains(type) {
                out.append(BlueprintIssue(severity: .error, path: ppath + [.key("payloadType")], message: "\(label): Jamf does not allow \(type) payloads in blueprints.", source: "Jamf documentation", fix: IssueFix(label: "Remove this payload", path: ppath, value: nil)))
                continue
            }
            if type == HomeScreenLayout.payloadType { validateHomeScreen(payload, ppath, label, &out) }
            guard let apple else { continue }
            guard let object = apple.objects.first(where: { $0.family == "mdm-profile" && $0.identifier == type }) else {
                out.append(BlueprintIssue(severity: .warning, path: ppath + [.key("payloadType")], message: "\(label): Apple does not list a payload type called \(type), so devices may ignore it.", source: Self.apple, fix: nil))
                continue
            }
            checkApple(payload, object.keys, ppath, label, skipping: Self.payloadMeta, &out)
        }
    }

    // MARK: Custom declarations (Apple + cross references)

    private func validateDeclarations(_ configuration: [String: Any], _ path: [JSONPathStep], _ where_: String, _ out: inout [BlueprintIssue]) {
        let declarations = configuration["declarations"] as? [Any] ?? []
        var keys: [String: Int] = [:]
        var assets = Set<String>()
        for case let item as [String: Any] in declarations {
            if let key = item["payloadKey"] { keys[String(describing: key), default: 0] += 1; if (item["kind"] as? String) == "ASSET" { assets.insert(String(describing: key)) } }
        }
        for (i, raw) in declarations.enumerated() {
            guard let declaration = raw as? [String: Any] else { continue }
            let dpath = path + [.key("declarations"), .index(i)]
            let label = "\(where_), declaration \(i + 1)"
            if let key = declaration["payloadKey"], keys[String(describing: key)] ?? 0 > 1 {
                out.append(BlueprintIssue(severity: .error, path: dpath + [.key("payloadKey")], message: "\(label): the payloadKey \(key) is used by more than one declaration. Each needs its own.", source: Self.jamf, fix: nil))
            }
            let payload = declaration["payload"] as? [String: Any] ?? [:]
            for (key, value) in payload {
                guard let text = value as? String, text.hasPrefix("$PAYLOAD_") else { continue }
                let target = String(text.dropFirst("$PAYLOAD_".count))
                if !assets.contains(target) {
                    out.append(BlueprintIssue(severity: .error, path: dpath + [.key("payload"), .key(key)], message: "\(label): \(text) points at payloadKey \(target), but no asset declaration has that key.", source: Self.jamf, fix: nil))
                }
            }
            guard let apple, let type = declaration["type"] as? String else { continue }
            let families: Set<String> = ["declarative-configuration", "declarative-asset"]
            guard let object = apple.objects.first(where: { families.contains($0.family) && $0.identifier == type }) else {
                out.append(BlueprintIssue(severity: .warning, path: dpath + [.key("type")], message: "\(label): Apple does not list a declaration type called \(type), so devices may ignore it.", source: Self.apple, fix: nil))
                continue
            }
            checkApple(payload, object.keys, dpath + [.key("payload")], label, skipping: [], &out)
        }
    }

    private func checkApple(_ values: [String: Any], _ keys: [AppleSchemaKey], _ path: [JSONPathStep], _ label: String, skipping: Set<String>, _ out: inout [BlueprintIssue]) {
        let hasWildcard = keys.contains { $0.wildcard }
        for key in values.keys.sorted() where !skipping.contains(key) {
            let kpath = path + [.key(key)]
            guard let schemaKey = keys.first(where: { $0.key == key && !$0.wildcard }) else {
                if !hasWildcard { out.append(BlueprintIssue(severity: .warning, path: kpath, message: "\(label): Apple does not list \"\(key)\" as a setting here, so devices will probably ignore it.", source: Self.apple, fix: IssueFix(label: "Remove \(key)", path: kpath, value: nil))) }
                continue
            }
            switch schemaKey.lifecycle {
            case .removed: out.append(BlueprintIssue(severity: .warning, path: kpath, message: "\(label): Apple has removed \"\(key)\", so devices no longer use it.", source: Self.apple, fix: nil))
            case .deprecated: out.append(BlueprintIssue(severity: .warning, path: kpath, message: "\(label): Apple has deprecated \"\(key)\". It works for now but may stop working.", source: Self.apple, fix: nil))
            case .current: break
            }
            if let range = schemaKey.range?.objectValue, let n = (values[key] as? NSNumber)?.doubleValue, JSONTree.isNumber(values[key]!) {
                if let min = range["min"]?.stringValue.flatMap(Double.init), n < min { out.append(BlueprintIssue(severity: .warning, path: kpath, message: "\(label): \"\(key)\" is too low. The lowest value Apple allows is \(Self.text(min)).", source: Self.apple, fix: IssueFix(label: "Set to \(Self.text(min))", path: kpath, value: NSNumber(value: min)))) }
                if let max = range["max"]?.stringValue.flatMap(Double.init), n > max { out.append(BlueprintIssue(severity: .warning, path: kpath, message: "\(label): \"\(key)\" is too high. The highest value Apple allows is \(Self.text(max)).", source: Self.apple, fix: IssueFix(label: "Set to \(Self.text(max))", path: kpath, value: NSNumber(value: max)))) }
            }
            let choices = schemaKey.enumChoices
            if !choices.isEmpty, let text = values[key] as? String, !choices.contains(text) {
                out.append(BlueprintIssue(severity: .warning, path: kpath, message: "\(label): \"\(key)\" is not one of the values Apple lists (\(choices.joined(separator: ", "))).", source: Self.apple, fix: IssueFix(label: "Set to \(choices[0])", path: kpath, value: choices[0])))
            }
            if let child = values[key] as? [String: Any], !schemaKey.children.isEmpty { checkApple(child, schemaKey.children, kpath, label, skipping: [], &out) }
        }
        for key in keys where !key.wildcard && values[key.key] == nil {
            if key.presence?.stringValue?.lowercased() == "required" {
                out.append(BlueprintIssue(severity: .warning, path: path, message: "\(label): Apple lists \"\(key.key)\" as required, so devices may reject this without it.", source: Self.apple, fix: IssueFix(label: "Add \(key.key)", path: path + [.key(key.key)], value: key.starterValue)))
            }
        }
    }
}
