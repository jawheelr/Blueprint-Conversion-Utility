from pathlib import Path

src = Path('Sources/BlueprintCreator')
app = (src / 'AppModel.swift').read_text()
pane = (src / 'WorkspaceRightPane.swift').read_text()
review = (src / 'DeploymentReviewView.swift').read_text()
svc = (src / 'TakeoverImportService.swift').read_text()
kb = (src / 'KnowledgeBaseView.swift').read_text()
checks = {
    'takeover selection': 'var takeoverSelected: Bool { workflowMode == .takeover && importMode == .preserveInstalled }' in app,
    'shared button title': 'func createButtonTitle(deploying: Bool)' in app,
    'takeover wording': '"Take Over"' in app and 'action + " and Deploy Now"' in app,
    'convert wording kept': '"Create Converted Blueprint"' in app,
    'right pane uses it': pane.count('model.createButtonTitle(deploying:') == 2 and 'primaryTitle' not in pane,
    'review sheet uses it': review.count('model.createButtonTitle(deploying:') == 2 and 'primaryTitle' not in review,
    'no misleading alongside label': 'Import Alongside Existing Profile' not in review,
    'note shown': 'createButtonNote' in pane and 'createButtonNote' in review,
    'takeover-only enforced for real runs': 'if importMode == .preserveInstalled { args.append(dryRun ? "--takeover" : "--takeover-only") }' in svc,
    'capability guard': 'does not offer --takeover-only' in app,
    'refusal explained': 'cannot be taken over, so nothing was created' in app,
    'deploy held reason shown': 'Label(deployHelp' in pane,
}
bad = [k for k, v in checks.items() if not v]
assert not bad, bad
print('PASS: takeover button regression')
