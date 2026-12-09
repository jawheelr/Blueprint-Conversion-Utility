import Foundation

/// Presents Jamf's own component documentation in the same shape as Apple's schema, so the one
/// settings editor can show descriptions, choices and ranges for both.
extension JamfNode {
    private var appleTypeTag: String {
        switch type {
        case "boolean": return "<boolean>"
        case "integer": return "<integer>"
        case "number": return "<real>"
        case "string": return "<string>"
        case "array": return "<array>"
        default: return "<dictionary>"
        }
    }

    private var rangeValue: JSONDocumentValue? {
        guard minimum != nil || maximum != nil else { return nil }
        var object: [String: JSONDocumentValue] = [:]
        if let minimum { object["min"] = .number(minimum) }
        if let maximum { object["max"] = .number(maximum) }
        return .object(object)
    }

    /// The editor's view of this setting. `unwrapped` is used for the Value inside an { Included, Value } wrapper.
    func schemaKey(parent: [String] = [], unwrapped: Bool = false) -> AppleSchemaKey {
        let path = parent + [key]
        let isWrapper = wrapped && !unwrapped
        var children: [AppleSchemaKey] = []
        var itemSchema: [AppleSchemaKey] = []
        if isWrapper {
            let included = AppleSchemaKey(key: "Included", path: path + ["Included"], pathString: (path + ["Included"]).joined(separator: "."), wildcard: false, title: "Included", description: "Turn on to send this setting to devices.", type: .string("<boolean>"), presence: nil, defaultValue: .bool(true), format: nil, values: nil, range: nil, repetition: nil, combinetype: nil, supportedOS: nil, recursiveReference: nil, children: [])
            children = [included, schemaKey(parent: path, unwrapped: true).renamed("Value")]
        } else if type == "oneOf" {
            var merged: [String: AppleSchemaKey] = [:]
            for variant in variants.values { for child in variant.properties { merged[child.key] = merged[child.key] ?? child.schemaKey(parent: path) } }
            children = merged.values.sorted { $0.key < $1.key }
        } else if type == "array", let items = self.items {
            let item = items.schemaKey(parent: path)
            itemSchema = [item]
            children = item.children
        } else {
            children = properties.map { $0.schemaKey(parent: path) }
        }
        let choices = enumValues.map { JSONDocumentValue.array($0) }
        return AppleSchemaKey(
            key: key, path: path, pathString: path.joined(separator: "."), wildcard: false, title: nil, description: descriptionText,
            type: .string(isWrapper ? "<dictionary>" : appleTypeTag),
            presence: required ? .string("required") : nil,
            defaultValue: isWrapper ? nil : defaultValue, format: nil, values: isWrapper ? nil : choices,
            range: isWrapper ? nil : rangeValue, repetition: nil, combinetype: nil, supportedOS: nil, recursiveReference: nil,
            children: children, jamfNode: self, itemSchema: itemSchema
        )
    }
}

extension AppleSchemaKey {
    func renamed(_ name: String) -> AppleSchemaKey {
        var path = self.path; if !path.isEmpty { path[path.count - 1] = name }
        return AppleSchemaKey(key: name, path: path, pathString: path.joined(separator: "."), wildcard: wildcard, title: title, description: description, type: type, presence: presence, defaultValue: defaultValue, format: format, values: values, range: range, repetition: repetition, combinetype: combinetype, supportedOS: supportedOS, recursiveReference: recursiveReference, children: children, jamfNode: jamfNode, itemSchema: itemSchema)
    }

    /// A stand-in key that only carries child keys, used for the items of a list.
    static func container(_ name: String, children: [AppleSchemaKey]) -> AppleSchemaKey {
        AppleSchemaKey(key: name, path: [name], pathString: name, wildcard: false, title: nil, description: nil, type: .string("<dictionary>"), presence: nil, defaultValue: nil, format: nil, values: nil, range: nil, repetition: nil, combinetype: nil, supportedOS: nil, recursiveReference: nil, children: children)
    }
}

extension JamfComponentSpec {
    var schemaKeys: [AppleSchemaKey] { configuration.properties.map { $0.schemaKey(parent: []) } }
}
