import SwiftUI

extension JSONDocumentValue {
    var arrayValue: [JSONDocumentValue]? { if case .array(let value) = self { return value }; return nil }
}

extension AppleSchemaKey {
    /// Apple's type tag without the angle brackets, for example "boolean" or "dictionary".
    var typeName: String {
        (type?.stringValue ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "<>")).lowercased()
    }

    var enumChoices: [String] {
        (values?.arrayValue ?? []).compactMap { item in
            if let object = item.objectValue { return object["value"]?.stringValue }
            return item.stringValue
        }
    }

    var rangeText: String? {
        guard let range = range?.objectValue else { return nil }
        let low = range["min"]?.stringValue, high = range["max"]?.stringValue
        switch (low, high) {
        case let (low?, high?): return "Range \(low) to \(high)"
        case let (low?, nil): return "Minimum \(low)"
        case let (nil, high?): return "Maximum \(high)"
        default: return nil
        }
    }

    /// A starting value for a key being added. Prefers the documented default, enum or range.
    var starterValue: Any {
        if jamfNode != nil || presence != nil || defaultValue != nil || !enumChoices.isEmpty || range != nil { return autofillValue }
        switch typeName {
        case "boolean": return (defaultValue.flatMap { if case .bool(let v) = $0 { return v }; return nil }) ?? false
        case "integer": return NSNumber(value: 0)
        case "real": return NSNumber(value: 0.0)
        case "array": return [Any]()
        case "dictionary": return [String: Any]()
        default: return enumChoices.first ?? ""
        }
    }
}

/// Finds the Apple schema keys that describe a Jamf blueprint component.
enum ExplorerSchemaResolver {
    private static let metaKeys: Set<String> = ["version", "Included"]

    static func rootSchema(identifier: String, configuration: [String: Any], catalog: AppleSchemaCatalog?) -> [AppleSchemaKey]? {
        guard let catalog, identifier != "com.jamf.ddm-configuration-profile", identifier != "com.jamf.ddm.custom-declarations" else { return nil }
        let names = Set(configuration.keys).subtracting(metaKeys)
        guard !names.isEmpty else { return nil }
        var best: (score: Int, object: AppleSchemaObject)?
        for object in catalog.objects where object.family == "declarative-configuration" {
            let keys = Set(object.keys.map(\.key))
            let score = names.intersection(keys).count
            if score > (best?.score ?? 0) { best = (score, object) }
        }
        guard let best, Double(best.score) / Double(names.count) >= 0.5 else { return nil }
        return best.object.keys
    }

    /// Schema for an object nested inside a component, where the right definition depends on a sibling value.
    static func override(identifier: String, path: [JSONPathStep], configuration: Any, catalog: AppleSchemaCatalog?) -> [AppleSchemaKey]? {
        guard let catalog else { return nil }
        if identifier == "com.jamf.ddm-configuration-profile", path.count == 2,
           case .key("payloadContent") = path[0], case .index = path[1],
           let payload = JSONTree.value(in: configuration, at: path) as? [String: Any],
           let type = payload["payloadType"] as? String {
            return catalog.objects.first { $0.family == "mdm-profile" && $0.identifier == type }?.keys
        }
        if identifier == "com.jamf.ddm.custom-declarations", path.count == 3,
           case .key("declarations") = path[0], case .index = path[1], case .key("payload") = path[2],
           let declaration = JSONTree.value(in: configuration, at: Array(path.dropLast())) as? [String: Any],
           let type = declaration["type"] as? String {
            return catalog.objects.first { $0.family == "declarative-configuration" && $0.identifier == type }?.keys
        }
        return nil
    }
}

/// Edits one component's configuration: typed controls where Apple's schema is known, plus raw JSON.
struct ComponentSettingsEditor: View {
    @EnvironmentObject private var model: AppModel
    let step: Int
    let component: Int
    @State private var tab = 0
    @State private var rawText = ""
    @State private var rawError: String?

    private var basePath: [JSONPathStep] { [.key("steps"), .index(step), .key("components"), .index(component)] }
    private var configPath: [JSONPathStep] { basePath + [.key("configuration")] }
    private var identifier: String { (model.explorerValue(at: basePath + [.key("identifier")]) as? String) ?? "" }
    private var configuration: [String: Any] { (model.explorerValue(at: configPath) as? [String: Any]) ?? [:] }
    private var schema: [AppleSchemaKey]? {
        if let spec = model.jamfCatalog?.components[identifier], spec.freeform == nil { return spec.schemaKeys }
        return ExplorerSchemaResolver.rootSchema(identifier: identifier, configuration: configuration, catalog: model.explorerSchema)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(identifier.isEmpty ? "Component" : identifier).font(.title3.bold()).textSelection(.enabled)
                Spacer()
                Picker("", selection: $tab) { Text("Settings").tag(0); Text("Raw JSON").tag(1) }
                    .pickerStyle(.segmented).frame(width: 190).labelsHidden()
            }
            if tab == 0 {
                if schema == nil && identifier.hasPrefix("com.jamf.ddm.") && identifier != "com.jamf.ddm.custom-declarations" {
                    Label("No Apple schema matched this component, so values are shown without descriptions or choices.", systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                if identifier == "com.jamf.ddm-configuration-profile" || identifier == "com.jamf.ddm.custom-declarations" {
                    AddPayloadButton(identifier: identifier, configPath: configPath)
                }
                ScrollView {
                    ConfigNodeView(identifier: identifier, path: configPath, relative: [], schema: schema, itemSchema: [], depth: 0)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                TextEditor(text: $rawText).font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 200, maxHeight: .infinity).border(Color.secondary.opacity(0.3))
                    .onChange(of: rawText) { text in
                        if let value = JSONTree.parse(text) as? [String: Any] { rawError = nil; _ = value } else { rawError = "Not a valid JSON object." }
                    }
                HStack {
                    if let rawError { Label(rawError, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.caption) }
                    Spacer()
                    Button("Reset") { rawText = JSONTree.prettyString(configuration) }
                    Button("Apply JSON") {
                        if let value = JSONTree.parse(rawText) as? [String: Any] { model.explorerSet(value, at: configPath) }
                    }.disabled(rawError != nil)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { rawText = JSONTree.prettyString(configuration) }
        .onChange(of: step) { _ in rawText = JSONTree.prettyString(configuration) }
        .onChange(of: component) { _ in rawText = JSONTree.prettyString(configuration) }
        .onChange(of: tab) { _ in rawText = JSONTree.prettyString(configuration) }
    }
}

/// One value in a configuration tree. Dictionaries and arrays recurse.
private struct ConfigNodeView: View {
    @EnvironmentObject private var model: AppModel
    let identifier: String
    let path: [JSONPathStep]
    let relative: [JSONPathStep]
    let schema: [AppleSchemaKey]?
    var itemSchema: [AppleSchemaKey] = []
    let depth: Int
    @State private var customName = ""
    @State private var customType = "text"
    @State private var addingCustom = false

    private var value: Any? { model.explorerValue(at: path) }

    private var effectiveSchema: [AppleSchemaKey]? {
        guard let root = model.explorerDraft else { return schema }
        let componentRoot = Array(path.prefix(4 + 1))   // up to .configuration
        let configuration = JSONTree.value(in: root, at: componentRoot) ?? [:]
        return ExplorerSchemaResolver.override(identifier: identifier, path: relative, configuration: configuration, catalog: model.explorerSchema) ?? schema
    }

    var body: some View {
        if let dictionary = value as? [String: Any] {
            dictionaryView(dictionary)
        } else if let array = value as? [Any] {
            arrayView(array)
        }
    }

    private func dictionaryView(_ dictionary: [String: Any]) -> some View {
        let keys = effectiveSchema
        let missing = (keys ?? []).filter { !$0.wildcard && dictionary[$0.key] == nil }
        let required = missing.filter { $0.presence?.stringValue?.lowercased() == "required" }
        let optional = missing.filter { $0.presence?.stringValue?.lowercased() != "required" }
        let allowsCustom = keys == nil || (keys ?? []).contains { $0.wildcard }
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(dictionary.keys.sorted(), id: \.self) { key in
                row(key: key, schemaKey: keys?.first { $0.key == key }, child: dictionary[key])
            }
            HStack(spacing: 14) {
                if !missing.isEmpty {
                    Menu("Add setting") {
                        if !required.isEmpty {
                            Section("Required") { ForEach(required) { key in Button(key.displayName) { model.explorerSet(key.starterValue, at: path + [.key(key.key)]) } } }
                        }
                        if !optional.isEmpty {
                            Section("Optional") { ForEach(optional) { key in Button(key.displayName) { model.explorerSet(key.starterValue, at: path + [.key(key.key)]) } } }
                        }
                        if required.count + optional.count > 1 {
                            Divider()
                            Button("Add all required settings") { for key in required { model.explorerSet(key.starterValue, at: path + [.key(key.key)]) } }.disabled(required.isEmpty)
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                if allowsCustom {
                    Button("Add custom setting…") { addingCustom.toggle() }.buttonStyle(.borderless)
                }
            }
            if addingCustom { customKeyRow(dictionary) }
            if !missing.isEmpty && (keys?.count ?? 0) > 0 && required.isEmpty == false {
                Text("\(required.count) required setting\(required.count == 1 ? " is" : "s are") missing.").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.leading, depth == 0 ? 0 : 14)
    }

    private func customKeyRow(_ dictionary: [String: Any]) -> some View {
        HStack {
            TextField("Setting name", text: $customName).textFieldStyle(.roundedBorder).frame(width: 220)
            Picker("", selection: $customType) { ForEach(["text", "number", "true/false", "list", "group"], id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize()
            Button("Add") {
                let name = customName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, dictionary[name] == nil else { return }
                let value: Any = { switch customType { case "number": return NSNumber(value: 0); case "true/false": return false; case "list": return [Any](); case "group": return [String: Any](); default: return "" } }()
                model.explorerSet(value, at: path + [.key(name)])
                customName = ""; addingCustom = false
            }.disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty || dictionary[customName.trimmingCharacters(in: .whitespaces)] != nil)
            Text("Not checked against any documentation.").font(.caption).foregroundStyle(.orange)
        }
    }

    @State private var showHomeScreenPicker = false
    @State private var dropTarget: Int?
    @State private var showAppPicker = false

    private var homeScreenRoot: Any? {
        guard let root = model.explorerDraft else { return nil }
        return JSONTree.value(in: root, at: Array(path.prefix(5)))
    }
    private var homeScreenKind: HomeScreenLayout.ListKind? {
        HomeScreenLayout.listKind(identifier: identifier, relative: relative, configuration: homeScreenRoot)
    }

    private var itemKey: AppleSchemaKey? {
        if let item = itemSchema.first { return item }
        if let schema, !schema.isEmpty { return AppleSchemaKey.container("item", children: schema) }
        return nil
    }

    private func arrayView(_ array: [Any]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(array.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Text("\(homeScreenKind == .pages ? "Page" : "Item") \(index + 1) of \(array.count)").font(.caption.bold()).foregroundStyle(.secondary)
                        Spacer()
                        Button { model.explorerRemove(at: path + [.index(index)]) } label: { Label(homeScreenKind == .pages ? "Remove page \(index + 1)" : "Remove item \(index + 1)", systemImage: "trash") }
                            .buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
                            .help("Remove item \(index + 1) and everything inside it")
                    }
                    .contentShape(Rectangle())
                    .draggable(ItemDrag(path: path + [.index(index)])) {
                        Text("\(homeScreenKind == .pages ? "Page" : "Item") \(index + 1)").padding(8).background(RoundedRectangle(cornerRadius: 6).fill(.regularMaterial))
                    }
                    .help("Drag this bar to move the block to another position or list")
                    child(at: .index(index), value: array[index], schemaKey: itemKey)
                    ForEach(model.explorerIssues(at: path + [.index(index)])) { issueView($0) }
                }
                .padding(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(dropTarget == index ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: dropTarget == index ? 2 : 1))
                .dropDestination(for: ItemDrag.self) { drops, _ in
                    guard let drop = drops.first else { return false }
                    return model.explorerMoveItem(from: drop.path, toList: path, at: index)
                } isTargeted: { dropTarget = $0 ? index : (dropTarget == index ? nil : dropTarget) }
            }
            // Dropping here puts the item at the end of the list, which is also the way into an empty list.
            RoundedRectangle(cornerRadius: 3).fill(dropTarget == array.count ? Color.accentColor : Color.clear).frame(height: 4).padding(.vertical, 2)
                .contentShape(Rectangle().inset(by: -6))
                .dropDestination(for: ItemDrag.self) { drops, _ in
                    guard let drop = drops.first else { return false }
                    return model.explorerMoveItem(from: drop.path, toList: path, at: array.count)
                } isTargeted: { dropTarget = $0 ? array.count : (dropTarget == array.count ? nil : dropTarget) }
            switch homeScreenKind {
            case .icons?:
                HStack(spacing: 14) {
                    Button { showHomeScreenPicker = true } label: { Label("Add app or web clip…", systemImage: "plus") }.buttonStyle(.borderless)
                    Button { model.explorerSet(array + [HomeScreenLayout.folder(name: "New Folder")], at: path) } label: { Label("Add folder", systemImage: "folder.badge.plus") }.buttonStyle(.borderless)
                }
                .sheet(isPresented: $showHomeScreenPicker) {
                    HomeScreenItemPicker(existing: HomeScreenLayout.bundleIDs(in: homeScreenRoot)) { added in
                        model.explorerSet(array + added, at: path)
                    }.environmentObject(model)
                }
            case .pages?:
                Button { model.explorerSet(array + [[Any]()], at: path) } label: { Label("Add page", systemImage: "plus") }.buttonStyle(.borderless)
            case nil:
                HStack(spacing: 14) {
                    if isBundleIDList, array.allSatisfy({ $0 is String }) {
                        Button { showAppPicker = true } label: { Label("Add apps…", systemImage: "magnifyingglass") }.buttonStyle(.borderless)
                            .help("Search apps by name or bundle ID")
                    }
                    Button { model.explorerSet(array + [newItem(like: array.first)], at: path) } label: { Label("Add item", systemImage: "plus") }
                        .buttonStyle(.borderless)
                }
                .sheet(isPresented: $showAppPicker) {
                    HomeScreenItemPicker(existing: array.compactMap { $0 as? String }, mode: .bundleIDs) { added in
                        let have = Set(array.compactMap { ($0 as? String)?.lowercased() })
                        let ids = added.compactMap { $0["BundleID"] as? String }.filter { !have.contains($0.lowercased()) }
                        model.explorerSet(array + ids, at: path)
                    }.environmentObject(model)
                }
            }
        }
        .padding(.leading, depth == 0 ? 0 : 14)
    }

    /// A new list item built from the documentation when there is any, else shaped like the existing items.
    private func newItem(like sample: Any?) -> Any {
        if let node = itemSchema.first?.jamfNode { return JamfScaffold.value(for: node) }
        // Existing items are plain values (text, numbers, true/false), so a new one is too.
        if let sample, !(sample is [String: Any]), !(sample is [Any]) { return Self.blank(like: sample) }
        // Apple describes a list of plain values with one named child of a plain type. Without this,
        // an empty list would get an object holding that name, which Jamf rejects on save.
        if itemSchema.isEmpty, let element = schema?.first, schema?.count == 1, element.children.isEmpty,
           ["string", "integer", "real", "boolean"].contains(element.typeName) {
            return element.starterValue
        }
        if let item = itemKey, !item.children.isEmpty {
            var object: [String: Any] = [:]
            for key in item.children where key.presence?.stringValue?.lowercased() == "required" { object[key.key] = key.autofillValue }
            return object
        }
        return Self.blank(like: sample)
    }

    @ViewBuilder private func issueView(_ issue: BlueprintIssue) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill").foregroundStyle(issue.severity == .error ? .red : .orange)
            Text(issue.plainMessage).font(.caption).foregroundStyle(issue.severity == .error ? .red : .orange).fixedSize(horizontal: false, vertical: true)
            if let fix = issue.fix { Button(fix.label) { model.explorerApply(fix) }.buttonStyle(.link).font(.caption) }
        }.help("Rule from: \(issue.source)")
    }

    private func row(key: String, schemaKey: AppleSchemaKey?, child value: Any?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(schemaKey?.displayName ?? key).font(.subheadline.bold())
                if schemaKey != nil, schemaKey?.displayName != key { Text(key).font(.caption2.monospaced()).foregroundStyle(.secondary) }
                if schemaKey?.presence?.stringValue?.lowercased() == "required" { Text("Required").font(.caption2.bold()).foregroundStyle(.secondary).padding(.horizontal, 5).background(Capsule().fill(Color.secondary.opacity(0.15))) }
                Spacer()
                Button { model.explorerRemove(at: path + [.key(key)]) } label: { Label("Remove", systemImage: "trash") }
                    .buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
                    .help("Remove the setting \"\(schemaKey?.displayName ?? key)\" from this component")
            }
            if let value { child(at: .key(key), value: value, schemaKey: schemaKey) }
            if let description = schemaKey?.description, !description.isEmpty {
                Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            if let range = schemaKey?.rangeText { Text(range).font(.caption2).foregroundStyle(.secondary) }
            ForEach(model.explorerIssues(at: path + [.key(key)])) { issueView($0) }
            if let wrapped = value as? [String: Any], schemaKey?.jamfNode?.wrapped == true, wrapped["Value"] != nil {
                ForEach(model.explorerIssues(at: path + [.key(key), .key("Value")])) { issueView($0) }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }

    @ViewBuilder private func child(at step: JSONPathStep, value: Any, schemaKey: AppleSchemaKey?) -> some View {
        let childPath = path + [step]
        if value is [String: Any] || value is [Any] {
            ConfigNodeView(identifier: identifier, path: childPath, relative: relative + [step], schema: schemaKey?.children, itemSchema: schemaKey?.itemSchema ?? [], depth: depth + 1)
        } else if JSONTree.isBool(value) {
            Toggle("", isOn: Binding(get: { (model.explorerValue(at: childPath) as? Bool) ?? false },
                                      set: { model.explorerSet($0, at: childPath) })).labelsHidden()
        } else if JSONTree.isNumber(value) {
            NumberField(path: childPath)
        } else if let text = value as? String {
            let choices = schemaKey?.enumChoices ?? []
            if !choices.isEmpty {
                let numeric = ["integer", "real"].contains(schemaKey?.typeName ?? "")
                Picker("", selection: Binding(get: { (model.explorerValue(at: childPath) as? String) ?? text },
                                              set: { model.explorerSet(numeric ? (JSONTree.number(from: $0) ?? $0) : $0, at: childPath) })) {
                    ForEach(choices.contains(text) ? choices : [text] + choices, id: \.self) { Text($0).tag($0) }
                }.labelsHidden().fixedSize()
                // A number saved as text (for example "2") is converted to a real number as soon as it is shown.
                .onAppear { if numeric, let number = JSONTree.number(from: text) { model.explorerSet(number, at: childPath) } }
            } else if Self.isBundleIDName(step: step, schemaKey: schemaKey, listKey: path.last) {
                BundleIDField(path: childPath, text: text)
            } else {
                TextField("", text: Binding(get: { (model.explorerValue(at: childPath) as? String) ?? text },
                                            set: { model.explorerSet($0, at: childPath) })).textFieldStyle(.roundedBorder)
            }
        } else {
            Text("null").foregroundStyle(.secondary)
        }
    }

    /// True for settings that hold an app's bundle ID, such as appAllowlistedBundleID or the items of whitelistedAppBundleIDs.
    private static func isBundleIDName(step: JSONPathStep, schemaKey: AppleSchemaKey?, listKey: JSONPathStep?) -> Bool {
        var names = [schemaKey?.key ?? ""] + (schemaKey?.children.map(\.key) ?? [])
        if case .key(let key) = step { names.append(key) }
        if case .index = step, case .key(let key)? = listKey { names.append(key) }
        return names.contains { $0.lowercased().contains("bundleid") }
    }

    private var isBundleIDList: Bool {
        guard case .key(let key)? = path.last else { return false }
        return key.lowercased().contains("bundleid") || (schema?.first?.key.lowercased().contains("bundleid") ?? false)
    }

    private static func blank(like sample: Any?) -> Any {
        switch sample {
        case is [String: Any]: return [String: Any]()
        case is [Any]: return [Any]()
        case let value? where JSONTree.isBool(value): return false
        case let value? where JSONTree.isNumber(value): return NSNumber(value: 0)
        default: return ""
        }
    }
}

/// Numeric text field that keeps whole numbers as integers and ignores text that is not a number.
private struct NumberField: View {
    @EnvironmentObject private var model: AppModel
    let path: [JSONPathStep]
    @State private var text = ""
    @State private var invalid = false

    var body: some View {
        TextField("", text: $text).textFieldStyle(.roundedBorder).frame(width: 140)
            .foregroundStyle(invalid ? .red : .primary)
            .onAppear { text = (model.explorerValue(at: path) as? NSNumber)?.stringValue ?? "" }
            .onChange(of: text) { newValue in
                if let number = JSONTree.number(from: newValue) { invalid = false; model.explorerSet(number, at: path) }
                else { invalid = true }
            }
    }
}


/// Adds a payload to a configuration profile component, or a declaration to a custom declarations component.
private struct AddPayloadButton: View {
    @EnvironmentObject private var model: AppModel
    let identifier: String
    let configPath: [JSONPathStep]
    @State private var showing = false

    private var isProfile: Bool { identifier == "com.jamf.ddm-configuration-profile" }
    private var listPath: [JSONPathStep] { configPath + [.key(isProfile ? "payloadContent" : "declarations")] }

    var body: some View {
        HStack {
            Button(isProfile ? "Add Payload…" : "Add Declaration…") { showing = true }
                .disabled(model.explorerSchema == nil)
            if model.explorerSchema == nil { Text("Apple's definitions are still loading.").font(.caption).foregroundStyle(.secondary) }
        }
        .sheet(isPresented: $showing) {
            let objects = model.explorerSchema?.objects.filter { isProfile ? $0.family == "mdm-profile" : ($0.family == "declarative-configuration" || $0.family == "declarative-asset") } ?? []
            AppleObjectPicker(title: isProfile ? "Choose a configuration profile payload" : "Choose a declaration", objects: objects,
                              unsupported: isProfile ? Set(model.jamfCatalog?.unsupportedPayloadTypes ?? []) : []) { object in
                let existing = (model.explorerValue(at: listPath) as? [Any]) ?? []
                let added: Any = isProfile ? JamfScaffold.payload(object) : JamfScaffold.declaration(object, existing: existing)
                if model.explorerValue(at: configPath + [.key("payloadDisplayName")]) == nil && isProfile {
                    model.explorerSet(object.title, at: configPath + [.key("payloadDisplayName")])
                }
                model.explorerSet(existing + [added], at: listPath)
            }
        }
    }
}
