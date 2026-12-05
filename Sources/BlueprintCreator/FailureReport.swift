import SwiftUI
import AppKit

/// Everything the user needs to see when an operation fails, shown on screen.
struct FailureReport: Identifiable {
    let id = UUID()
    let title: String
    /// One plain sentence saying what went wrong.
    let summary: String
    /// What to try next, when known.
    let nextStep: String?
    /// The full context: phase, command, exit code and output.
    let details: String
}

enum JamfCLIOutput {
    /// jamf-cli reports failures as JSON such as {"error":"general","message":"..."}.
    static func errorMessage(in text: String) -> String? {
        let pattern = #""message"\s*:\s*("(?:[^"\\]|\\.)*")"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
              let range = Range(match.range(at: 1), in: text),
              let data = text[range].data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? String,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    /// The most useful single line of a failed run.
    static func summary(stdout: String, stderr: String) -> String? {
        if let message = errorMessage(in: stderr) ?? errorMessage(in: stdout) { return message }
        let lines = (stderr + "\n" + stdout).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.first { $0.lowercased().hasPrefix("error") } ?? lines.last
    }
}

struct FailureReportView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let report: FailureReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(report.title, systemImage: "exclamationmark.octagon.fill")
                .font(.title.bold()).foregroundStyle(.red)
            Text(report.summary).font(.headline).textSelection(.enabled)
            if let next = report.nextStep {
                Label(next, systemImage: "lightbulb.fill").font(.callout).foregroundStyle(.secondary)
            }
            GroupBox("Details") {
                ScrollView {
                    Text(report.details)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(minHeight: 220)
            }
            HStack {
                Button("Copy Details") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report.title + "\n\n" + report.summary + "\n\n" + report.details, forType: .string)
                }
                Button("View Logs") { dismiss(); model.showLogs = true }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 720, height: 520)
    }
}
