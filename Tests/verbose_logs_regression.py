from pathlib import Path

src = Path('Sources/BlueprintCreator')
log = (src / 'ActivityLog.swift').read_text()
logs = (src / 'LogsView.swift').read_text()
report = (src / 'FailureReport.swift').read_text()
svc = (src / 'TakeoverImportService.swift').read_text()
app = (src / 'AppModel.swift').read_text()
api = (src / 'APIClients.swift').read_text()
content = (src / 'ContentView.swift').read_text()
kb = (src / 'KnowledgeBaseView.swift').read_text()
checks = {
    'deploy passes --yes': 'args += ["--deploy", "--yes"]' in svc,
    'yes only when deploying': 'if !dryRun && deploymentIntent.requestsDeployment { args += ["--deploy", "--yes"] }' in svc,
    'command and output logged': 'jamf-cli exited with code' in svc and '--- standard error ---' in svc,
    'activity log redacts': 'func redact' in log and 'bearer' in log.lower() and 'client_secret' in log,
    'secrets registered': app.count('ActivityLog.shared.addSecret(platformSecret)') >= 3,
    'file log private': '0o600' in log and 'Logs/Blueprint Conversion Utility/activity.log' in log,
    'logs view has activity tab': 'ActivityLogView()' in logs and 'SystemLogView()' in logs,
    'logs filter and search': 'Warnings and errors' in logs and 'Search messages and output' in logs,
    'platform failures logged with body': 'Jamf response:' in api and 'traceHeaders' in api,
    'failure report on screen': 'failureReport = takeoverFailureReport' in app and 'FailureReportView(report: report)' in content,
    'failure shows command and exit code': 'Exit code:' in app and 'Command:' in app,
    'cli json error parsed': 'static func errorMessage' in report and '"message"' in report,
    'create failures not silent': 'if !dryRun || !automatic' in app,
    'kb documents logs': 'A create or deploy failed' in kb and 'Activity is the app' in kb,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: verbose logs regression')
