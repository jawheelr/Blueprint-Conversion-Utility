from pathlib import Path

src = Path('Sources/BlueprintCreator')
view = (src / 'BlueprintExplorerView.swift').read_text()
model = (src / 'AppModel+Explorer.swift').read_text()
api = (src / 'APIClients.swift').read_text()
app = (src / 'AppModel.swift').read_text()
rep = (src / 'FailureReport.swift').read_text()
upd = (src / 'AppUpdateService.swift').read_text()
upview = (src / 'UpdateAvailableView.swift').read_text()
kb = (src / 'KnowledgeBaseView.swift').read_text()
wf = Path('.github/workflows/release.yml').read_text()
confirm = model.split('func confirmExplorerAction')[1][:700]
checks = {
    'dialog passes the action': 'confirmExplorerAction(action)' in view and 'if let action = model.explorerPendingAction' in view,
    'confirm takes the action': 'func confirmExplorerAction(_ action: ExplorerAction) async' in model,
    'confirm does not read the pending action first': 'guard let action = explorerPendingAction' not in model,
    'dropped actions are reported': 'Another action is still running' in model and 'Open a blueprint first.' in model,
    'deploy sends no body': 'method: "POST",\n            body: nil' in api,
    'undeploy sends no body': '/undeploy", method: "POST", body: nil)' in api,
    'no empty body posts': 'body: Data()' not in api,
    'target state is reported honestly': 'reachedTarget' in model and 'was accepted by Jamf, but the state is still' in model,
    'unscope escalates on conflict': '[409, 500, 502, 503, 504].contains(result.status)' in api and 'full profile with the scope replaced' in api,
    'unscope keeps limitations in minimal attempt': 'clearLimitations: false' in api and 'keptBlocks' in api,
    'unscope read-back ignores exclusions': 'Limitations and exclusions only narrow a scope' in api,
    'unscope failure lists attempts': 'history.joined' in api,
    'jamf pro url lookup': 'pro/v1/jamf-pro-server-url' in api and 'func resolveJamfProProfileURL' in app,
    'open profile looks up the url': 'resolveJamfProProfileURL' in rep and 'Finding Jamf Pro...' in rep,
    'read jss url documented as optional': 'Read JSS URL' in kb and 'recommended, not required' in kb and 'recommended, not required' in (Path('Sources/BlueprintCreator/ConnectionsView.swift').read_text()) and 'Recommended, not required: Read JSS URL' in Path('PlatformAPISetup.md').read_text(),
    'release notes fetched': 'releases/tags/' in upd and 'parseReleaseNotes' in upd and 'releaseNotes: await Self.releaseNotes' in upd,
    'release notes rendered': 'ReleaseNotesText.attributed(update.releaseNotes)' in upview and 'ReleaseNotesPanel()' in kb,
    'release workflow composes notes': '--notes-file' in wf and 'What changed and why' in wf and '--generate-notes' not in wf,
}
failed = [name for name, ok in checks.items() if not ok]
if failed:
    raise SystemExit('FAILED: ' + ', '.join(failed))
print('explorer actions regression passed')
