import Foundation

/// One setting (or the whole configuration) of a Jamf blueprint component, taken from Jamf's
/// Blueprints API specification by Tools/build_component_catalog.py.
final class JamfNode: Decodable, Hashable, @unchecked Sendable {
    static func == (a: JamfNode, b: JamfNode) -> Bool { a === b }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    let key: String
    let type: String
    let required: Bool
    let wrapped: Bool
    let nullable: Bool
    let descriptionText: String?
    let enumValues: [JSONDocumentValue]?
    let defaultValue: JSONDocumentValue?
    let example: JSONDocumentValue?
    let minimum: Double?
    let maximum: Double?
    let minLength: Int?
    let maxLength: Int?
    let pattern: String?
    let minItems: Int?
    let maxItems: Int?
    let properties: [JamfNode]
    let items: JamfNode?
    let additionalProperties: JamfNode?
    let discriminator: String?
    let variants: [String: JamfNode]

    enum CodingKeys: String, CodingKey {
        case key, type, required, wrapped, nullable, minimum, maximum, minLength, maxLength, pattern, minItems, maxItems
        case properties, items, additionalProperties, discriminator, variants, example, `enum`
        case description, defaultValue = "default"
    }

    required init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "object"
        required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
        wrapped = try c.decodeIfPresent(Bool.self, forKey: .wrapped) ?? false
        nullable = try c.decodeIfPresent(Bool.self, forKey: .nullable) ?? false
        descriptionText = try c.decodeIfPresent(String.self, forKey: .description)
        enumValues = try c.decodeIfPresent([JSONDocumentValue].self, forKey: .enum)
        defaultValue = try c.decodeIfPresent(JSONDocumentValue.self, forKey: .defaultValue)
        example = try c.decodeIfPresent(JSONDocumentValue.self, forKey: .example)
        minimum = try c.decodeIfPresent(Double.self, forKey: .minimum)
        maximum = try c.decodeIfPresent(Double.self, forKey: .maximum)
        minLength = try c.decodeIfPresent(Int.self, forKey: .minLength)
        maxLength = try c.decodeIfPresent(Int.self, forKey: .maxLength)
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern)
        minItems = try c.decodeIfPresent(Int.self, forKey: .minItems)
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems)
        properties = try c.decodeIfPresent([JamfNode].self, forKey: .properties) ?? []
        items = try c.decodeIfPresent(JamfNode.self, forKey: .items)
        additionalProperties = try c.decodeIfPresent(JamfNode.self, forKey: .additionalProperties)
        discriminator = try c.decodeIfPresent(String.self, forKey: .discriminator)
        variants = try c.decodeIfPresent([String: JamfNode].self, forKey: .variants) ?? [:]
    }

    func property(_ name: String) -> JamfNode? { properties.first { $0.key == name } }
    var enumStrings: [String] { (enumValues ?? []).compactMap { $0.stringValue } }
}

struct JamfComponentSpec {
    let identifier: String
    let configuration: JamfNode
    /// "profile" or "declarations" for the two components that wrap Apple's own definitions.
    let freeform: String?

    var displayName: String {
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        return last.replacingOccurrences(of: "-", with: " ").capitalized
    }
}

struct BlueprintLimits: Decodable {
    let nameMin: Int
    let nameMax: Int
    let descriptionMax: Int
    let stepsMax: Int
    let componentsMin: Int
    let componentsMax: Int
    let stepNameMax: Int
    let predicateMax: Int

    static let fallback = BlueprintLimits(nameMin: 1, nameMax: 200, descriptionMax: 2000, stepsMax: 10, componentsMin: 1, componentsMax: 100, stepNameMax: 200, predicateMax: 10000)
}

/// What Jamf's API documentation says a blueprint may contain.
struct JamfComponentCatalog {
    let apiVersion: String
    let limits: BlueprintLimits
    let unsupportedPayloadTypes: [String]
    let components: [String: JamfComponentSpec]

    var sortedComponents: [JamfComponentSpec] { components.values.sorted { $0.displayName < $1.displayName } }

    private struct Raw: Decodable {
        struct Entry: Decodable { let identifier: String; let configuration: JamfNode; let freeform: String? }
        let apiVersion: String?
        let limits: BlueprintLimits
        let unsupportedPayloadTypes: [String]
        let components: [String: Entry]
    }

    static func decode(_ data: Data) throws -> JamfComponentCatalog {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        return JamfComponentCatalog(
            apiVersion: raw.apiVersion ?? "unknown",
            limits: raw.limits,
            unsupportedPayloadTypes: raw.unsupportedPayloadTypes,
            components: raw.components.mapValues { JamfComponentSpec(identifier: $0.identifier, configuration: $0.configuration, freeform: $0.freeform) }
        )
    }

    static func load() throws -> JamfComponentCatalog {
        guard let url = Bundle.main.url(forResource: "jamf-blueprint-components", withExtension: "json", subdirectory: "JamfComponents") else {
            throw AppFailure.message("The bundled Jamf component catalog is missing.")
        }
        return try decode(Data(contentsOf: url))
    }
}
