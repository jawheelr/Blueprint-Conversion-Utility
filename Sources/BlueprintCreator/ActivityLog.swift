import Foundation

enum ActivityLevel: Int, Comparable, CaseIterable, Identifiable, Sendable {
    case debug, info, warning, error
    var id: Int { rawValue }
    static func < (a: ActivityLevel, b: ActivityLevel) -> Bool { a.rawValue < b.rawValue }
    var title: String {
        switch self {
        case .debug: return "Debug"
        case .info: return "Info"
        case .warning: return "Warning"
        case .error: return "Error"
        }
    }
    var tag: String { title.uppercased() }
}

struct ActivityEntry: Identifiable, Sendable {
    let id = UUID()
    let date: Date
    let level: ActivityLevel
    let category: String
    let message: String
    /// Longer text such as full command output. Already redacted.
    let detail: String?

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    var timeText: String { Self.formatter.string(from: date) }

    var plainText: String {
        var text = "\(timeText) [\(level.tag)] [\(category)] \(message)"
        if let detail, !detail.isEmpty {
            text += "\n" + detail.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n")
        }
        return text
    }
}

/// A detailed, local activity record for this app: what it asked Jamf and jamf-cli to do, what
/// came back, and what failed. It is kept in memory for the Logs window and appended to a file
/// under ~/Library/Logs. Client secrets, access tokens and similar values are removed before
/// anything is stored.
final class ActivityLog: ObservableObject, @unchecked Sendable {
    static let shared = ActivityLog()

    @Published private(set) var entries: [ActivityEntry] = []

    private let lock = NSLock()
    private var secrets: Set<String> = []
    private let fileQueue = DispatchQueue(label: "activity-log-file")
    private let maxEntries = 3000
    private let maxDetail = 120_000
    private let maxFileBytes = 5_000_000

    static var fileURL: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Blueprint Conversion Utility/activity.log")
    }

    // MARK: Recording

    static func log(_ level: ActivityLevel, _ category: String, _ message: String, detail: String? = nil) {
        shared.record(level, category, message, detail: detail)
    }

    /// Register a secret so any appearance of it in later text is removed.
    func addSecret(_ value: String) {
        guard value.count >= 6 else { return }
        lock.lock(); secrets.insert(value); lock.unlock()
    }

    func record(_ level: ActivityLevel, _ category: String, _ message: String, detail: String? = nil) {
        let entry = ActivityEntry(
            date: Date(), level: level, category: category,
            message: redact(message),
            detail: detail.map { cap(redact($0)) }
        )
        DispatchQueue.main.async {
            self.entries.append(entry)
            if self.entries.count > self.maxEntries { self.entries.removeFirst(self.entries.count - self.maxEntries) }
        }
        let text = entry.plainText + "\n"
        fileQueue.async { self.append(text) }
    }

    func clear() {
        DispatchQueue.main.async { self.entries.removeAll() }
    }

    // MARK: Redaction

    private static let patterns: [(NSRegularExpression, String)] = {
        let specs: [(String, String)] = [
            (#"(?i)(bearer\s+)[A-Za-z0-9._~+/=\-]+"#, "$1[redacted]"),
            (#"(?i)("?(?:access_token|refresh_token|client_secret|clientsecret|password|authorization)"?\s*[:=]\s*"?)(?:bearer\s+)?[^"&\s,\x{7D}]+"#, "$1[redacted]"),
            (#"(?i)(JAMF_CLIENT_SECRET=)\S+"#, "$1[redacted]")
        ]
        return specs.compactMap { spec in (try? NSRegularExpression(pattern: spec.0)).map { ($0, spec.1) } }
    }()

    func redact(_ text: String) -> String {
        lock.lock(); let known = secrets; lock.unlock()
        var result = text
        for secret in known { result = result.replacingOccurrences(of: secret, with: "[redacted]") }
        for (regex, template) in Self.patterns {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: template)
        }
        return result
    }

    private func cap(_ text: String) -> String {
        guard text.count > maxDetail else { return text }
        let half = maxDetail / 2
        return String(text.prefix(half)) + "\n[... \(text.count - maxDetail) characters omitted ...]\n" + String(text.suffix(half))
    }

    // MARK: File

    private func append(_ text: String) {
        let url = Self.fileURL
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxFileBytes {
            let old = url.deletingPathExtension().appendingPathExtension("1.log")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: url, to: old)
        }
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: url), let data = text.data(using: .utf8) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}
