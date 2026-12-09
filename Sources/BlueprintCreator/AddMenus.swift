import SwiftUI

extension AppleSchemaObject {
    /// "macOS 13.0+, iOS 16.0+" from Apple's supportedOS data.
    var osSummary: String {
        let order = ["macOS", "iOS", "iPadOS", "tvOS", "visionOS", "watchOS"]
        let parts: [String] = order.compactMap { os in
            guard let info = supportedOS[os]?.objectValue, let introduced = info["introduced"]?.stringValue, introduced.lowercased() != "n/a" else { return nil }
            return "\(os) \(introduced)+"
        }
        return parts.joined(separator: ", ")
    }
}

/// A searchable list of Apple payload or declaration definitions.
struct AppleObjectPicker: View {
    let title: String
    let objects: [AppleSchemaObject]
    let unsupported: Set<String>
    let onPick: (AppleSchemaObject) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var filtered: [AppleSchemaObject] {
        objects.filter { !unsupported.contains($0.identifier) && $0.matches(search) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.bold())
            TextField("Search by name, identifier or setting", text: $search).textFieldStyle(.roundedBorder)
            List(filtered.prefix(300)) { object in
                Button {
                    onPick(object); dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(object.title).font(.headline)
                            if object.lifecycle != .current { Text(object.lifecycle.rawValue).font(.caption2.bold()).padding(.horizontal, 5).background(Capsule().fill(Color.orange.opacity(0.25))) }
                        }
                        Text(object.identifier).font(.caption.monospaced()).foregroundStyle(.secondary)
                        if !object.osSummary.isEmpty { Text(object.osSummary).font(.caption2).foregroundStyle(.secondary) }
                        if let text = object.description, !text.isEmpty { Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if filtered.count > 300 { Text("Showing the first 300 of \(filtered.count). Search to narrow the list.").font(.caption).foregroundStyle(.secondary) }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 640, height: 560)
    }
}

/// "Add component" menu. Documented Jamf components are one click; Apple payloads and
/// declarations open a searchable picker and are created already valid.
struct AddComponentMenu: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    let onAdd: ([String: Any]) -> Void
    @State private var picker: Kind?

    private enum Kind: Identifiable { case payload, declaration; var id: Int { hashValue } }

    private var offered: [JamfComponentSpec] {
        (model.jamfCatalog?.sortedComponents ?? []).filter { model.availableComponentIDs?.contains($0.identifier) ?? true }
    }

    var body: some View {
        Menu(title) {
            ForEach(offered.filter { $0.freeform == nil }, id: \.identifier) { spec in
                Button(spec.displayName) { onAdd(JamfScaffold.component(spec)) }
            }
            Divider()
            if offered.contains(where: { $0.freeform == "profile" }) { Button("Apple configuration profile payload…") { picker = .payload } }
            if offered.contains(where: { $0.freeform == "declarations" }) { Button("Apple declaration…") { picker = .declaration } }
        }
        .menuStyle(.borderlessButton).fixedSize()
        .disabled(model.jamfCatalog == nil)
        .sheet(item: $picker) { kind in
            let unsupported = Set(model.jamfCatalog?.unsupportedPayloadTypes ?? [])
            switch kind {
            case .payload:
                AppleObjectPicker(title: "Choose a configuration profile payload", objects: model.explorerSchema?.objects.filter { $0.family == "mdm-profile" } ?? [], unsupported: unsupported) { object in
                    if let spec = model.jamfCatalog?.components.values.first(where: { $0.freeform == "profile" }) { onAdd(JamfScaffold.profileComponent(spec, payload: object)) }
                }
            case .declaration:
                AppleObjectPicker(title: "Choose a declaration", objects: model.explorerSchema?.objects.filter { $0.family == "declarative-configuration" || $0.family == "declarative-asset" } ?? [], unsupported: []) { object in
                    if let spec = model.jamfCatalog?.components.values.first(where: { $0.freeform == "declarations" }) { onAdd(JamfScaffold.declarationsComponent(spec, declaration: object)) }
                }
            }
        }
    }
}
