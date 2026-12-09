import Foundation

/// Builds starting values for things being added, filled in from the documentation so that a new
/// item is valid as soon as it exists. Nothing here overwrites a value a person has typed.
enum JamfScaffold {
    private static func json(_ value: JSONDocumentValue?) -> Any? {
        switch value {
        case .string(let v)?: return v
        case .bool(let v)?: return v
        case .number(let v)?: return v.rounded() == v ? NSNumber(value: Int(v)) : NSNumber(value: v)
        default: return nil
        }
    }

    /// A valid starting value for a documented setting. Required parts are filled; optional parts are left out.
    static func value(for node: JamfNode) -> Any {
        let inner = rawValue(for: node)
        return node.wrapped ? ["Included": true, "Value": inner] as [String: Any] : inner
    }

    private static func rawValue(for node: JamfNode) -> Any {
        switch node.type {
        case "boolean": return json(node.defaultValue) ?? false
        case "integer", "number":
            if let first = node.enumValues?.first, let value = json(first) as? NSNumber { return value }
            if let value = json(node.defaultValue) as? NSNumber, inRange(value.doubleValue, node) { return value }
            if let value = json(node.example) as? NSNumber, inRange(value.doubleValue, node) { return value }
            let low = node.minimum ?? 0
            let clamped = Swift.min(Swift.max(low, 0), node.maximum ?? Swift.max(low, 0))
            return node.type == "integer" ? NSNumber(value: Int(clamped)) : NSNumber(value: clamped)
        case "string":
            if let first = node.enumStrings.first { return (json(node.defaultValue) as? String).flatMap { node.enumStrings.contains($0) ? $0 : nil } ?? first }
            if let text = json(node.defaultValue) as? String { return text }
            if (node.minLength ?? 0) > 0 { return (json(node.example) as? String) ?? "Value" }
            return ""
        case "array":
            guard (node.minItems ?? 0) > 0, let item = node.items else { return [Any]() }
            return (0..<(node.minItems ?? 1)).map { _ in value(for: item) }
        case "oneOf":
            guard let key = node.discriminator, let kind = node.variants.keys.sorted().first, let variant = node.variants[kind] else { return [String: Any]() }
            var object = (value(for: variant) as? [String: Any]) ?? [:]
            object[key] = kind
            return object
        default:
            var object: [String: Any] = [:]
            for child in node.properties where child.required { object[child.key] = value(for: child) }
            return object
        }
    }

    private static func inRange(_ n: Double, _ node: JamfNode) -> Bool {
        (node.minimum.map { n >= $0 } ?? true) && (node.maximum.map { n <= $0 } ?? true)
    }

    /// A new component for a documented identifier. Profile and declaration components are
    /// created by the dedicated helpers below because they need a payload or declaration type.
    static func component(_ spec: JamfComponentSpec) -> [String: Any] {
        ["identifier": spec.identifier, "configuration": rawValue(for: spec.configuration)]
    }

    static func step(named name: String? = nil, with component: [String: Any]) -> [String: Any] {
        var step: [String: Any] = ["components": [component]]
        if let name, !name.isEmpty { step["name"] = name }
        return step
    }

    // MARK: Apple payloads and declarations

    static func payload(_ object: AppleSchemaObject) -> [String: Any] {
        var payload: [String: Any] = ["payloadType": object.identifier]
        for key in object.keys where !key.wildcard && key.presence?.stringValue?.lowercased() == "required" && !metaKeys.contains(key.key) {
            payload[key.key] = key.autofillValue
        }
        return payload
    }

    private static let metaKeys: Set<String> = ["PayloadType", "PayloadVersion", "PayloadIdentifier", "PayloadUUID", "PayloadDisplayName", "PayloadOrganization", "PayloadDescription", "PayloadEnabled", "PayloadScope", "PayloadRemovalDisallowed"]

    static func profileComponent(_ spec: JamfComponentSpec, payload object: AppleSchemaObject) -> [String: Any] {
        ["identifier": spec.identifier,
         "configuration": ["payloadDisplayName": object.title, "payloadContent": [payload(object)]] as [String: Any]]
    }

    static func declaration(_ object: AppleSchemaObject, existing: [Any]) -> [String: Any] {
        let used = Set(existing.compactMap { ($0 as? [String: Any])?["payloadKey"] as? NSNumber }.map(\.intValue))
        var next = 1
        while used.contains(next) { next += 1 }
        var payload: [String: Any] = [:]
        for key in object.keys where !key.wildcard && key.presence?.stringValue?.lowercased() == "required" { payload[key.key] = key.autofillValue }
        return ["type": object.identifier, "kind": object.family == "declarative-asset" ? "ASSET" : "CONFIGURATION",
                "channelType": "SYSTEM", "payload": payload, "payloadKey": NSNumber(value: next)]
    }

    static func declarationsComponent(_ spec: JamfComponentSpec, declaration object: AppleSchemaObject) -> [String: Any] {
        ["identifier": spec.identifier, "configuration": ["declarations": [declaration(object, existing: [])]] as [String: Any]]
    }
}

extension AppleSchemaKey {
    /// A valid-looking starting value from the schema's default, enum or range, never an arbitrary guess.
    var autofillValue: Any {
        if let node = jamfNode { return JamfScaffold.value(for: node) }
        switch typeName {
        case "boolean":
            if case .bool(let v)? = defaultValue { return v }
            return false
        case "integer", "real":
            let isInt = typeName == "integer"
            if case .number(let v)? = defaultValue { return isInt ? NSNumber(value: Int(v)) : NSNumber(value: v) }
            let low = range?.objectValue?["min"]?.stringValue.flatMap(Double.init)
            let high = range?.objectValue?["max"]?.stringValue.flatMap(Double.init)
            let start = Swift.min(Swift.max(low ?? 0, 0), high ?? Swift.max(low ?? 0, 0))
            return isInt ? NSNumber(value: Int(start)) : NSNumber(value: start)
        case "array": return [Any]()
        case "dictionary": return [String: Any]()
        default:
            if case .string(let v)? = defaultValue, enumChoices.isEmpty || enumChoices.contains(v) { return v }
            return enumChoices.first ?? ""
        }
    }
}
