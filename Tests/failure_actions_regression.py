from pathlib import Path

src = Path('Sources/BlueprintCreator')
app = (src / 'AppModel.swift').read_text()
rep = (src / 'FailureReport.swift').read_text()
links = (src / 'JamfProLinks.swift').read_text()
models = (src / 'Models.swift').read_text()
conn = (src / 'ConnectionsView.swift').read_text()
api = (src / 'APIClients.swift').read_text()
kb = (src / 'KnowledgeBaseView.swift').read_text()
checks = {
    'actions on report': 'var actions: [FailureAction]' in rep and 'case convertInstead(DeploymentIntent)' in rep and 'case openProfile(id: String, mobile: Bool)' in rep,
    'convert button': 'Convert Instead...' in rep and 'confirmationDialog("Convert instead of taking over?"' in rep,
    'convert warns about alongside': 'installs beside the Classic profile and both stay active' in rep,
    'convert offered only for refused take over': 'if !dryRun && importMode == .preserveInstalled' in app and 'rejected the profile as installed' in app,
    'convert keeps intent': 'func convertInsteadAndRetry(_ intent: DeploymentIntent)' in app and 'runTakeoverImport(dryRun: false, deploymentIntent: intent)' in app,
    'convert is manual choice': 'hasUserSelectedApproach = true' in app.split('func convertInsteadAndRetry')[1][:300] and 'applySelectedApproach(.convert, automatic: false)' in app,
    'convert respects safeguards': 'safeguards.canDeploy' in app.split('func convertInsteadAndRetry')[1][:1200],
    'unscope intent reconfirmed': 'requestCreateDeployAndUnscope()' in app.split('func convertInsteadAndRetry')[1][:700],
    'no double popup': 'recommendedApproach == .unavailable && failureReport == nil' in app,
    'open profile button': 'Open Profile in Jamf Pro' in rep,
    'unscope failures use report': app.count('unscopeFailureReport(') >= 4,
    'profile url builder': 'iOSConfigurationProfiles.html' in links and 'OSXConfigurationProfiles.html' in links and 'isNumber' in links,
    'platform host rejected': 'looks like the Platform API address' in links,
    'jamf pro url saved per connection': 'var jamfProURL: String?' in models and 'case integrationExpirationDate, expiryWarningDays, jamfProURL' in models,
    'jamf pro url optional in old data': 'decodeIfPresent(String.self, forKey: .jamfProURL)' in models,
    'connections field': 'Jamf Pro URL (optional)' in conn,
    'html cleaned': 'HTMLText.plain(partial.body)' in api,
    'unscope refusal logged with response': 'Jamf Pro refused to unscope profile' in api and 'Request body (scope only):' in api,
    'kb': 'When take over fails: Convert Instead' in kb and 'open the profile in Jamf Pro' in kb,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: failure actions regression')
