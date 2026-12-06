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
    /// Buttons offered with the failure.
    var actions: [FailureAction] = []
}

/// A follow-up the failure window can offer.
enum FailureAction: Equatable {
    /// Take over failed: create the Blueprint as a conversion instead, keeping the same deploy intent.
    case convertInstead(DeploymentIntent)
    /// Unscoping failed: open the Classic profile in Jamf Pro so it can be unscoped by hand.
    case openProfile(id: String, mobile: Bool)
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
    @State private var confirmConvert = false
    @State private var askJamfProURL = false
    @State private var findingURL = false
    @State private var jamfProURLText = ""
    @State private var jamfProURLProblem: String?
    @State private var pendingProfile: (id: String, mobile: Bool)?

    private var convertIntent: DeploymentIntent? {
        for action in report.actions { if case .convertInstead(let intent) = action { return intent } }
        return nil
    }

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
                .frame(minHeight: 200)
            }
            HStack {
                ForEach(Array(report.actions.enumerated()), id: \.offset) { _, action in actionButton(action) }
                Button("Copy Details") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report.title + "\n\n" + report.summary + "\n\n" + report.details, forType: .string)
                }
                Button("View Logs") { dismiss(); model.showLogs = true }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 760, height: 540)
        .confirmationDialog("Convert instead of taking over?", isPresented: $confirmConvert, titleVisibility: .visible) {
            if let intent = convertIntent {
                Button(intent.requestsUnscope ? "Convert, Deploy, and Review Unscope" : intent.requestsDeployment ? "Convert and Deploy" : "Convert (Scope Only, Don't Deploy)") {
                    dismiss()
                    Task { await model.convertInsteadAndRetry(intent) }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("A converted Blueprint installs beside the Classic profile and both stay active, so deploying it can produce conflicting settings. The Classic profile stays scoped.")
        }
        .sheet(isPresented: $askJamfProURL) { jamfProURLSheet }
    }

    @ViewBuilder private func actionButton(_ action: FailureAction) -> some View {
        switch action {
        case .convertInstead:
            Button("Convert Instead...") { confirmConvert = true }
                .buttonStyle(.borderedProminent)
                .help("Create the Blueprint as a conversion instead of taking over the installed profile")
        case .openProfile(let id, let mobile):
            Button(findingURL ? "Finding Jamf Pro..." : "Open Profile in Jamf Pro") {
                findingURL = true
                Task {
                    let result = await model.resolveJamfProProfileURL(id: id, mobile: mobile)
                    findingURL = false
                    if let url = result.url {
                        NSWorkspace.shared.open(url)
                    } else {
                        pendingProfile = (id, mobile)
                        jamfProURLText = ""
                        jamfProURLProblem = result.reason.map { "Could not find it automatically: \($0)" }
                        askJamfProURL = true
                    }
                }
            }
            .disabled(findingURL)
            .buttonStyle(.borderedProminent)
            .help("Open this Classic profile in Jamf Pro so you can remove its scope by hand")
        }
    }

    private var jamfProURLSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Jamf Pro address").font(.title2.bold())
            Text("Enter the address you use to sign in to Jamf Pro, for example https://yourorg.jamfcloud.com. It is saved with this connection and used only to open profile pages in your browser.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("https://yourorg.jamfcloud.com", text: $jamfProURLText).textFieldStyle(.roundedBorder)
            if let problem = jamfProURLProblem { Text(problem).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { askJamfProURL = false }
                Button("Save and Open") {
                    if let problem = JamfProLinks.validationProblem(jamfProURLText) { jamfProURLProblem = problem; return }
                    model.setJamfProURL(jamfProURLText)
                    if let pending = pendingProfile, let url = model.jamfProProfileURL(id: pending.id, mobile: pending.mobile) {
                        NSWorkspace.shared.open(url)
                    }
                    askJamfProURL = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(22).frame(width: 520)
    }
}
