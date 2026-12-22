import SwiftUI

/// An app that can be placed on a Home Screen layout.
struct HomeScreenApp: Identifiable, Hashable {
    enum Source: String { case jamf = "Jamf Pro", apple = "Apple built-in", typed = "Typed in" }
    let name: String
    let bundleID: String
    let source: Source
    var id: String { bundleID }

    /// Matches on any part of the name or bundle ID, ignoring case and accents.
    func matches(_ search: String) -> Bool {
        let words = search.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return true }
        let haystack = "\(name) \(bundleID)"
        return words.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Apple's own iPhone and iPad apps, so the picker is useful before Jamf Pro has been queried.
    static let appleBuiltIn: [HomeScreenApp] = [
        ("App Store", "com.apple.AppStore"), ("Books", "com.apple.iBooks"), ("Calculator", "com.apple.calculator"),
        ("Calendar", "com.apple.mobilecal"), ("Camera", "com.apple.camera"), ("Clock", "com.apple.mobiletimer"),
        ("Compass", "com.apple.compass"), ("Contacts", "com.apple.MobileAddressBook"), ("FaceTime", "com.apple.facetime"),
        ("Files", "com.apple.DocumentsApp"), ("Find My", "com.apple.findmy"), ("Freeform", "com.apple.freeform"),
        ("Health", "com.apple.Health"), ("Home", "com.apple.Home"), ("Journal", "com.apple.journal"),
        ("Mail", "com.apple.mobilemail"), ("Maps", "com.apple.Maps"), ("Measure", "com.apple.measure"),
        ("Messages", "com.apple.MobileSMS"), ("Music", "com.apple.Music"), ("News", "com.apple.news"),
        ("Notes", "com.apple.mobilenotes"), ("Phone", "com.apple.mobilephone"), ("Photos", "com.apple.mobileslideshow"),
        ("Podcasts", "com.apple.podcasts"), ("Reminders", "com.apple.reminders"), ("Safari", "com.apple.mobilesafari"),
        ("Settings", "com.apple.Preferences"), ("Shortcuts", "com.apple.shortcuts"), ("Stocks", "com.apple.stocks"),
        ("Tips", "com.apple.tips"), ("Translate", "com.apple.Translate"), ("TV", "com.apple.tv"),
        ("Voice Memos", "com.apple.VoiceMemos"), ("Wallet", "com.apple.Passbook"), ("Weather", "com.apple.weather")
    ].map { HomeScreenApp(name: $0.0, bundleID: $0.1, source: .apple) }

    /// Jamf Pro's apps first, then Apple's, with one row per bundle ID.
    static func merged(jamf: [HomeScreenApp]) -> [HomeScreenApp] {
        var seen = Set<String>()
        return (jamf + appleBuiltIn).filter { seen.insert($0.bundleID.lowercased()).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Knows which lists inside a Home Screen Layout payload hold icons, and builds the items.
enum HomeScreenLayout {
    static let payloadType = "com.apple.homescreenlayout"

    enum ListKind { case icons, pages }

    /// What an array inside a configuration profile payload holds, when that payload is a Home Screen Layout.
    /// `relative` is the path inside the component's configuration.
    static func listKind(identifier: String, relative: [JSONPathStep], configuration: Any?) -> ListKind? {
        guard identifier == "com.jamf.ddm-configuration-profile", relative.count >= 3,
              case .key("payloadContent") = relative[0], case .index = relative[1],
              let payload = JSONTree.value(in: configuration ?? [:], at: Array(relative.prefix(2))) as? [String: Any],
              payload["payloadType"] as? String == payloadType else { return nil }
        switch (relative[relative.count - 1], relative.count >= 2 ? relative[relative.count - 2] : nil) {
        case (.key("Dock"), _): return .icons
        case (.key("Pages"), _): return .pages
        case (.index, .key("Pages")?): return .icons
        default: return nil
        }
    }

    static func app(_ app: HomeScreenApp) -> [String: Any] {
        ["Type": "Application", "BundleID": app.bundleID, "DisplayName": app.name]
    }
    static func webClip(name: String, url: String) -> [String: Any] {
        ["Type": "WebClip", "URL": url, "DisplayName": name]
    }
    static func folder(name: String) -> [String: Any] {
        ["Type": "Folder", "DisplayName": name, "Pages": [[Any]()]]
    }

    /// Why a web address cannot be used as a web clip, or nil when it can.
    static func webClipProblem(label: String, url: String) -> String? {
        if label.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a name for the web clip." }
        guard let parsed = URL(string: url.trimmingCharacters(in: .whitespaces)), let scheme = parsed.scheme?.lowercased(),
              ["http", "https"].contains(scheme), parsed.host?.isEmpty == false else {
            return "Enter a full web address that starts with https:// or http://."
        }
        return nil
    }

    /// Every bundle ID already placed anywhere in the payload, including inside folders.
    static func bundleIDs(in value: Any?) -> [String] {
        switch value {
        case let object as [String: Any]:
            var found: [String] = []
            if let id = object["BundleID"] as? String { found.append(id) }
            for child in object.values { found += bundleIDs(in: child) }
            return found
        case let array as [Any]: return array.flatMap { bundleIDs(in: $0) }
        default: return []
        }
    }
}

/// A searchable list of apps, plus a form for web clips, shown when adding to a Home Screen Layout.
struct HomeScreenItemPicker: View {
    @EnvironmentObject private var model: AppModel
    /// What the picker is for. Home Screen layouts also take web clips; bundle ID lists only take apps.
    enum Mode { case homeScreen, bundleIDs, singleBundleID }
    /// Bundle IDs already on the layout.
    let existing: [String]
    var mode: Mode = .homeScreen
    let onAdd: ([[String: Any]]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var search = ""
    @State private var chosen: [HomeScreenApp] = []
    @State private var clipName = ""
    @State private var clipURL = "https://"

    private var all: [HomeScreenApp] { HomeScreenApp.merged(jamf: model.homeScreenApps) }
    private var filtered: [HomeScreenApp] { all.filter { $0.matches(search) } }
    private var typedID: String? {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard text.contains("."), !text.contains(" "), !all.contains(where: { $0.bundleID.caseInsensitiveCompare(text) == .orderedSame }) else { return nil }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(mode == .homeScreen ? "Add to Home Screen" : mode == .singleBundleID ? "Choose an app" : "Add apps").font(.title2.bold())
            if mode == .homeScreen {
                Picker("", selection: $tab) { Text("Apps").tag(0); Text("Web Clip").tag(1) }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }
            if tab == 0 || mode != .homeScreen { appsTab } else { webClipTab }
        }
        .padding(20).frame(width: 560, height: 560)
        .task { await model.loadHomeScreenAppsIfNeeded() }
    }

    private var appsTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search apps by name or bundle ID", text: $search).textFieldStyle(.roundedBorder)
            if model.homeScreenAppsLoading {
                Label("Loading apps from Jamf Pro...", systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
            } else if let note = model.homeScreenAppsNote {
                Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            List {
                if let typedID {
                    row(HomeScreenApp(name: typedID, bundleID: typedID, source: .typed), caption: "Use this bundle ID as typed")
                }
                ForEach(filtered.prefix(400)) { app in row(app, caption: nil) }
            }
            HStack {
                Text(chosen.isEmpty ? (mode == .singleBundleID ? "Click an app to choose it." : "Click apps to select them.") : "\(chosen.count) selected").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(mode == .singleBundleID ? "Use App" : chosen.count > 1 ? "Add \(chosen.count) Apps" : "Add App") { onAdd(chosen.map(HomeScreenLayout.app)); dismiss() }
                    .buttonStyle(.borderedProminent).disabled(chosen.isEmpty)
            }
        }
    }

    private func row(_ app: HomeScreenApp, caption: String?) -> some View {
        let selected = chosen.contains(app)
        let already = existing.contains { $0.caseInsensitiveCompare(app.bundleID) == .orderedSame }
        return Button {
            if mode == .singleBundleID { chosen = [app] }
            else if selected { chosen.removeAll { $0 == app } } else { chosen.append(app) }
        } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).font(.headline)
                    Text(app.bundleID).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                if already { Text(mode == .homeScreen ? "Already on a page" : "Already in the list").font(.caption2.bold()).padding(.horizontal, 6).background(Capsule().fill(Color.orange.opacity(0.25))) }
                Text(caption ?? app.source.rawValue).font(.caption).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var webClipTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("A web clip puts a link to a website on the Home Screen.").font(.callout).foregroundStyle(.secondary)
            TextField("Name shown under the icon", text: $clipName).textFieldStyle(.roundedBorder)
            TextField("https://example.com", text: $clipURL).textFieldStyle(.roundedBorder)
            if let problem = HomeScreenLayout.webClipProblem(label: clipName, url: clipURL), !clipName.isEmpty || clipURL != "https://" {
                Text(problem).font(.caption).foregroundStyle(.orange)
            }
            Spacer()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Add Web Clip") {
                    onAdd([HomeScreenLayout.webClip(name: clipName.trimmingCharacters(in: .whitespaces), url: clipURL.trimmingCharacters(in: .whitespaces))]); dismiss()
                }.buttonStyle(.borderedProminent).disabled(HomeScreenLayout.webClipProblem(label: clipName, url: clipURL) != nil)
            }
        }
    }
}

/// A bundle ID text field with a button that searches apps by name, like the Home Screen picker.
struct BundleIDField: View {
    @EnvironmentObject private var model: AppModel
    let path: [JSONPathStep]
    let text: String
    @State private var picking = false

    var body: some View {
        HStack {
            TextField("", text: Binding(get: { (model.explorerValue(at: path) as? String) ?? text },
                                        set: { model.explorerSet($0, at: path) })).textFieldStyle(.roundedBorder)
            Button { picking = true } label: { Label("Find app", systemImage: "magnifyingglass") }
                .buttonStyle(.borderless).help("Search apps by name or bundle ID")
        }
        .sheet(isPresented: $picking) {
            HomeScreenItemPicker(existing: [], mode: .singleBundleID) { added in
                if let id = added.first?["BundleID"] as? String { model.explorerSet(id, at: path) }
            }.environmentObject(model)
        }
    }
}
