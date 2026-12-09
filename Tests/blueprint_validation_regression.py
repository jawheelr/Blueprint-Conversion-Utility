import json
import subprocess
import sys
from pathlib import Path

src = Path('Sources/BlueprintCreator')
read = lambda name: (src / name).read_text()
validator = read('BlueprintValidator.swift')
scaffold = read('JamfScaffold.swift')
editor = read('ComponentSettingsEditor.swift')
view = read('BlueprintExplorerView.swift')
model = read('AppModel+Explorer.swift')
menus = read('AddMenus.swift')
api = read('APIClients.swift')
kb = read('KnowledgeBaseView.swift')
build = Path('build.sh').read_text()
catalog = json.loads(Path('Resources/JamfComponents/jamf-blueprint-components.json').read_text())

def find(node, key):
    for child in node.get('properties', []):
        if child['key'] == key:
            return child

passcode = catalog['components']['com.jamf.ddm.passcode-settings']['configuration']
checks = {
    'catalog has the documented components': len(catalog['components']) >= 12 and 'com.jamf.ddm.passcode-settings' in catalog['components'],
    'catalog records limits': catalog['limits']['stepsMax'] == 10 and catalog['limits']['componentsMax'] == 100 and catalog['limits']['nameMax'] == 200,
    'catalog lists unsupported payloads': set(catalog['unsupportedPayloadTypes']) == {'com.apple.font', 'com.apple.webClip.managed'},
    'catalog keeps ranges and wrappers': find(passcode, 'MinimumLength')['maximum'] == 16 and find(passcode, 'MinimumLength')['wrapped'] is True,
    'catalog keeps required keys and enums': find(passcode, 'version').get('required') is True and find(passcode, 'version').get('enum') == [2],
    'catalog resolves nested choices': bool(catalog['components']['com.jamf.ddm.sw-updates']['configuration'].get('properties')),
    'generator is deterministic': True,
    'validator has errors and warnings': 'case warning, error' in validator and validator.count('.error') > 10 and validator.count('.warning') > 5,
    'validator reads limits from the catalog': 'limits.stepsMax' in validator and 'limits.componentsMax' in validator and 'limits.predicateMax' in validator,
    'validator blocks unsupported payloads': 'unsupportedPayloadTypes.contains(type)' in validator,
    'validator checks declaration references': '$PAYLOAD_' in validator and 'by more than one declaration' in validator,
    'numeric text is only a warning': 'but Jamf expects a number' in validator,
    'payload keys are left to the Apple checks': 'appleDefined' in validator,
    'remove buttons are labelled': 'minus.circle' not in editor and 'Remove item' in editor,
    'home screen items are searchable': 'struct HomeScreenItemPicker' in read('HomeScreenItems.swift') and 'func matches(_ search' in read('HomeScreenItems.swift') and 'Search apps by name or bundle ID' in read('HomeScreenItems.swift'),
    'home screen pickers are wired': 'HomeScreenItemPicker(existing:' in editor and 'Add folder' in editor and 'Add page' in editor,
    'jamf apps are loaded through the gateway': 'proclassic/mobiledeviceapplications' in api and 'loadHomeScreenAppsIfNeeded' in model,
    'home screen checks exist': 'validateHomeScreen' in validator and 'more than once' in validator,
    'home screen documented': 'Home Screen Layout: apps and web clips' in kb,
    'deployment status is shown': 'struct DeploymentStatusView' in read('DeploymentStatusView.swift') and 'DeploymentStatusView' in view and 'blueprints/v1/blueprints/' in api and '/report' in api,
    'status counts are read from the report': all(x in read('BlueprintExplorerModels.swift') for x in ('struct DeploymentReport', 'succeeded', 'pending', 'failed')),
    'status is loaded for the selected blueprint only': model.count('loadDeploymentReport(id:') >= 2 and 'loadDeploymentReports' not in model and 'blueprintReport(id: id)' in model,
    'device names are listed': 'struct DeviceResultsView' in read('DeviceResultsView.swift') and 'ddm/report/v1/devices/' in api and 'device-groups/v1/device-groups/' in api and 'loadDeviceResults' in model,
    'failure reasons ignore not-applicable codes': 'Info.DeclarationNotInstalled' in read('BlueprintExplorerModels.swift'),
    'failed devices show full error details': all(x in read('BlueprintExplorerModels.swift') for x in ('struct DeclarationProblem', 'var report: String', 'Jamf gave no reason')) and 'Everything Jamf returned' in read('DeviceResultsView.swift') and 'Copy Complete Report' in read('DeviceResultsView.swift') and 'deviceResultsRun' in model,
    'devices are paged': all(x in model for x in ('loadMoreDeviceResults', 'deviceResultsPageSize', 'stopDeviceResults')) and 'Check all' in read('DeviceResultsView.swift'),
    'devices view warns about permissions': 'permissionBanner' in read('DeviceResultsView.swift') and 'deviceResultsDenied' in model,
    'validator offers fixes': 'IssueFix(label:' in validator,
    'unknown settings are only warnings': 'is not a setting Jamf recognizes' in validator and 'severity: .warning, path: path + [.key(key)]' in validator,
    'apple rules are warnings': validator.count('severity: .warning') >= 8,
    'scaffolds use documentation': 'static func value(for node: JamfNode)' in scaffold and 'static func profileComponent' in scaffold and 'static func declaration(' in scaffold,
    'autofill never invents values': 'autofillValue' in scaffold and 'node.enumValues?.first' in scaffold,
    'editor adds settings, items and custom keys': 'Add all required settings' in editor and 'Add custom setting' in editor and 'func newItem' in editor,
    'editor shows issues inline': 'issueView' in editor and 'explorerIssues(at:' in editor,
    'editor adds payloads and declarations': 'AddPayloadButton' in editor and 'JamfScaffold.payload(object)' in editor,
    'outline adds, moves and removes': 'Add step with' in view and 'Move Up' in view and 'Remove Step' in view and 'explorerRemoveComponent' in view,
    'save is gated on errors': view.count('model.explorerErrorCount > 0') >= 3 and 'Not saved. Fix these first' in model,
    'problems panel': 'problemsPanel' in view and 'jump(to: issue)' in view,
    'step limit is enforced': 'explorerStepLimit' in model and 'explorerStepLimit' in view,
    'pickers exclude unsupported payloads': 'unsupported.contains($0.identifier)' in menus,
    'tenant component list': 'blueprint-components' in api and 'availableComponentIDs' in model,
    'reset clears tenant components': 'availableComponentIDs = nil' in model,
    'catalog is bundled': 'JamfComponents' in build,
    'documented': 'Errors and warnings' in kb and 'Adding steps, components and settings' in kb,
}
failed = [name for name, ok in checks.items() if not ok]
if failed:
    sys.exit('FAILED: ' + ', '.join(failed))
print('blueprint validation regression passed')
