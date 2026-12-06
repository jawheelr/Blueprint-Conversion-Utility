import SwiftUI
import AppKit

struct UpdateAvailableView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Update Available").font(.largeTitle.bold())
                    if let update = model.availableUpdate {
                        Text("Version \(update.latestVersion) is available. You have \(update.currentVersion).")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let update = model.availableUpdate {
                GroupBox("Release Notes") {
                    ScrollView {
                        Text(ReleaseNotesText.attributed(update.releaseNotes))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(14)
                    }
                    .frame(height: 220)
                }

                Text("The app downloads the versioned PKG, validates it, and opens the native macOS Installer. After Installer opens, this application closes. When the installed version changes, the application relaunches automatically. Installer confirmation and administrator authorization may still be required.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                if !model.updateDownloadStatus.isEmpty {
                    HStack(spacing: 8) {
                        if model.updateDownloadInProgress {
                            ProgressView().controlSize(.small)
                        }
                        Text(model.updateDownloadStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }

                HStack {
                    Button("Skip for Now") { dismiss() }
                        .disabled(model.updateDownloadInProgress)
                    Button("Release Page") {
                        NSWorkspace.shared.open(update.releaseURL)
                    }
                    .disabled(model.updateDownloadInProgress)
                    Spacer()
                    Button(model.updateDownloadInProgress ? "Downloading..." : "Download and Install") {
                        Task { await model.downloadAndInstallAvailableUpdate() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.updateDownloadInProgress)
                }
            }
        }
        .padding(28)
        .frame(width: 680)
        .fixedSize(horizontal: false, vertical: true)
    }
}

enum ReleaseNotesText {
    /// Release notes are Markdown. Keep line breaks and fall back to plain text if parsing fails.
    static func attributed(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
    }
}

/// Shows the notes of the installed and the latest release in the Knowledge Base.
struct ReleaseNotesPanel: View {
    @State private var installed: String?
    @State private var loading = true
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Release notes for version \(version)").font(.title2.bold())
            if loading {
                ProgressView().controlSize(.small)
            } else if let installed {
                Text(ReleaseNotesText.attributed(installed)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("The notes for this version could not be loaded. Use the release page to read them.").foregroundStyle(.secondary)
            }
            Button("All Releases") { NSWorkspace.shared.open(AppUpdateService.repositoryURL.appendingPathComponent("releases")) }
        }
        .task {
            installed = await AppUpdateService.releaseNotes(forTag: "v" + version, currentVersion: version)
            loading = false
        }
    }
}
