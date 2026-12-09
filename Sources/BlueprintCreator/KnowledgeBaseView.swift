import SwiftUI
import AppKit

private enum KBTopic: String, CaseIterable, Identifiable {
    case adminStart = "Admin Start Guide"
    case overview = "Application Overview"
    case workflow = "Conversion Workflow"
    case profileInspector = "Profile Inspector"
    case takeover = "Profile Takeover Walkthrough"
    case explain = "Explain & Recommend"
    case editor = "GUI and JSON Editor Walkthrough"
    case explorer = "Blueprints Explorer"
    case platform = "Platform API"
    case cli = "jamf-cli"
    case payloads = "Payload Compatibility"
    case deployment = "Deployment and Unscoping"
    case groups = "Device Groups"
    case troubleshooting = "Troubleshooting"
    case updates = "Updates and Support"
    var id: String { rawValue }
}

struct KnowledgeBaseView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: KBTopic? = .adminStart

    var body: some View {
        NavigationSplitView {
            List(KBTopic.allCases, selection: $selection) { topic in
                Label(topic.rawValue, systemImage: icon(for: topic)).tag(topic)
            }
            .navigationTitle("Knowledge Base")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    article(selection ?? .adminStart)
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(28)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Project on GitHub") {
                    NSWorkspace.shared.open(AppUpdateService.repositoryURL)
                }
                Button("Check for Updates") { Task { await model.checkForAppUpdates(manual: true) } }
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(14)
            .background(.bar)
        }
        .frame(width: 980, height: 700)
    }

    @ViewBuilder
    private func article(_ topic: KBTopic) -> some View {
        switch topic {
        case .adminStart:
            heading("Admin Start Guide", "Prepare, analyze, review, and deploy safely")
            paragraph("Use this guide as the standard administrator workflow for production conversions.")
            subsection("Before you begin")
            bullets(["Confirm the header shows API Ready.", "Start with a controlled Platform Device Group.", "Keep a rollback plan and do not unscope the source profile until deployment and representative-device behavior are validated."])
            subsection("Administrator workflow")
            numbered(["Configure and test Connections.", "Select a Configuration Profile and wait for profile-specific jamf-cli analysis.", "Review the Recommended Approach, then explicitly choose an alternative only when intended.", "Confirm Approach, Scope, and Target Group. Target Group appears below Scope when Choose Another Group is selected.", "Run Dry Run and review Advanced jamf-cli Activity for the currently selected profile.", "Create Only first, inspect the Blueprint, deploy to a controlled group, and validate representative devices.", "Authorize source-profile unscoping separately only after successful validation."])
            subsection("Profile Inspector placement")
            paragraph("After evaluation, Profile Inspector appears in the Recommended Approach card directly between Change Approach and View Analysis. It is enabled after profile parsing completes and always opens the inspector for the currently evaluated profile.")
            subsection("Profile Inspector and recommendation decisions")
            numbered(["Open Profile Inspector after the selected profile finishes loading.", "Use Expand Configured, Expand All, or the disclosure arrows to review nested settings.", "Click anywhere on a setting row to select it and review the recommendation, timing, reason, migration behavior, confidence, and evidence.", "For Review, Edit Before Conversion, Replace, or Remove findings, choose Resolve Before Continuing.", "Select Apply to Destination, Keep Source Value, or Review Later. Applying creates a destination override and never edits the Jamf source profile.", "Clear the Action Needed filter before final review and resolve each remaining recommendation intentionally."])
            note("Destination override decisions are tied to the currently selected profile and are cleared when another profile is selected.")
            paragraph("Hover over every recommendation badge for action-specific guidance. Keep, Convert, Edit Before Conversion, Replace, Remove, Preserve as Legacy, Review, and Metadata each explain what the action means, when to use it, and whether the likely destination is a native component or a configuration-profile wrapper. In the decision sheet, each Decision option also provides its own detailed tooltip.")
            subsection("Understanding destination decisions")
            paragraph("A Profile Inspector recommendation describes the intended destination treatment, not an immediate change to the Jamf source profile. The source remains read-only. Apply to Destination records an administrator-approved destination override; Keep Source Value preserves the configured value using the best supported representation; Review Later leaves the finding unresolved for later review.")
            bullets(["Keep: Preserve a current setting without semantic change.", "Convert: Translate a structured setting into the supported destination representation.", "Edit Before Conversion: Confirm or change the intended destination value before final Blueprint generation.", "Replace: Review a deprecated setting and choose its modern destination representation when one exists.", "Remove: Do not carry an Apple-removed setting forward without a supported replacement.", "Preserve as Legacy: Keep vendor-defined or wildcard content in a configuration-profile wrapper.", "Review: BCU cannot make a safe automatic decision.", "Metadata: Preserve payload identity and descriptive fields unless references are rewritten together."])
            subsection("Native Blueprint components and profile wrappers")
            paragraph("A native Blueprint or DDM component may be editable in the Jamf Blueprint GUI when Jamf exposes that component and property. Acceptance through the API does not guarantee a complete GUI editor. If Apple or Jamf provides no native equivalent, BCU preserves the key in a configuration-profile wrapper. Wrapped content remains part of the Blueprint, but individual wrapped keys may require BCU, profile-content replacement, or API editing later.")
            note("A dry-run message such as 'kept in profile wrapper' means behavior was preserved as profile content; it does not mean the key became a native Jamf GUI control.")
            subsection("Decision fields")
            bullets(["Proposed destination value or instruction records the intended destination value or handling note.", "For Boolean settings, use true or false.", "Confidence describes the strength of the evidence, not whether Jamf offers GUI editing.", "Evidence identifies the Apple lifecycle, schema match, configured value, payload type, or BCU compatibility rule that produced the recommendation.", "Schema Match Exact means Apple defines the key at the current nested path; Wildcard means Apple allows arbitrary vendor keys there; Unknown requires administrator review."])
            warning("In this development stage, verify on Review that an Apply to Destination decision changes the generated Blueprint JSON before relying on the decision for production deployment. If the JSON does not change, treat the saved value as a recorded administrator decision rather than an applied transformation.")
            subsection("Apple Schema Browser")
            paragraph("The Apple Schema Browser is a Help-menu reference and diagnostic tool. It supports full-row selection, disclosure expansion, search-path expansion, wider wrapped details, and Expand All, Collapse All, and Expand Configured controls. Normal migrations should use Profile Inspector; use the Schema Browser to inspect Apple definitions or troubleshoot a schema match.")
            note("Analysis may refresh the recommendation, but it must not overwrite an explicit administrator-selected Approach.")
            warning("Blueprint creation or an initial deployment request is not proof that devices adopted the intended state.")
        case .overview:
            heading("Application Overview", "What Blueprint Conversion Utility does")
            paragraph("Blueprint Conversion Utility migrates computer and mobile-device configuration profiles into Jamf Platform Blueprints. All network operations use Platform OAuth against the regional api.jamfcloud.com host.")
            bullets([
                "Loads source profiles through the Platform-published /proclassic profile gateway.",
                "Uses the bundled Jamf profileconvert engine to produce native DDM and compatible legacy components.",
                "Creates and distributes Blueprints with native Platform endpoints.",
                "Optionally removes all active scope from the source profile only after Blueprint creation and distribution succeed.",
                "Reads the source profile back and verifies that no active scope remains."
            ])
            note("The /proclassic path describes the resource family exposed by Jamf Platform. The app does not use a separate Jamf Pro URL, credential, or token.")

        case .profileInspector:
            heading("Profile Inspector", "Evaluate settings, resolve recommendations, and understand destination editability")
            paragraph("Profile Inspector appears in the Recommended Approach card after evaluation, directly between Change Approach and View Analysis. The global application-header shortcut was removed so the inspector is opened only in the context of the evaluated profile.")
            subsection("Opening and navigating")
            numbered(["Select a Configuration Profile and wait for evaluation and profile parsing to finish.", "In Recommended Approach, choose Profile Inspector.", "Click anywhere in a setting row to select it.", "Use Expand Configured, Expand All, Collapse All, search, and Action Needed to focus the review.", "Hover over a recommendation badge or select its information button for the full explanation."])
            subsection("Recommendation meanings")
            bullets(["Keep: Preserve a current Apple-defined setting unless another conversion finding conflicts.", "Convert: Translate a structured setting into the supported Blueprint destination while preserving nested relationships.", "Edit Before Conversion: Confirm or change the intended destination before Blueprint creation.", "Replace: Prefer a modern representation for a deprecated setting when one exists; this does not automatically mean changing a Boolean value.", "Remove: Do not carry an Apple-removed or unsupported setting forward without a supported replacement.", "Preserve as Legacy: Keep vendor-defined or wildcard content in a configuration-profile wrapper.", "Review: BCU cannot safely choose the destination automatically.", "Metadata: Preserve identifiers, UUIDs, and descriptive values unless every related reference is rewritten together."])
            subsection("Resolve Before Continuing")
            paragraph("Action-needed settings provide Resolve Before Continuing. Each Decision is explained beside the choice and through hover help.")
            bullets(["Apply to Destination: Record an administrator-approved destination override. The Jamf source profile is never edited.", "Keep Source Value: Preserve the source value using a native destination when available or a configuration-profile wrapper otherwise.", "Review Later: Leave the recommendation unresolved. Dry Run may continue, but the finding remains visible for later review."])
            subsection("Native components and profile wrappers")
            paragraph("A native Blueprint or DDM component may be editable in the Jamf Blueprint GUI when Jamf exposes that component and property. API acceptance alone does not guarantee a GUI editor. If no native equivalent exists, BCU preserves the key in a configuration-profile wrapper. Wrapped keys may require BCU, replacement profile content, or API editing later.")
            note("A dry-run message saying a key was kept in a profile wrapper means the behavior was preserved as profile content; it did not become a native Jamf GUI control.")
            subsection("Before production deployment")
            warning("Verify on Review that every Apply to Destination decision changes the generated Blueprint JSON as intended. If the JSON does not change, treat the item as a recorded decision rather than an applied transformation.")
        case .workflow:
            heading("Conversion Workflow", "The phases executed for each profile")
            numbered([
                "Choose Computers or Mobile Devices and select a source profile.",
                "The app retrieves XML and payload content through the Platform profile gateway.",
                "blueprint-profile-convert reconstructs and converts the mobileconfig locally.",
                "Select a device group that matches the active device family.",
                "Review generated JSON, conversion mappings, and warnings.",
                "Choose create only, create and distribute, or create, distribute, and unscope.",
                "The app reports complete success, failure, or partial completion with the returned Blueprint ID and error snippet."
            ])
            note("Every destructive phase is gated. A creation failure prevents distribution. A distribution failure prevents source-profile modification.")

        case .explain:
            heading("Explain & Recommend", "Plain-language help for what a conversion changed")
            paragraph("Explain & Recommend turns jamf-cli warnings and the source profile's scope into a short list of what to change, what to review, and why. Open it from the Recommended Approach card, the Help menu, or the info icons next to takeover messages.")
            subsection("What it does and does not do")
            bullets(["It is advice only. It never creates, deploys, edits or unscopes anything.", "Built-in rules explain each message, such as skipped payload types, settings kept in the profile wrapper, removed payloads, and scope that blueprints cannot carry over.", "Excerpts from the bundled jamf-cli documentation are shown next to a tip when one matches, with the source named. They come from the jamf-cli version bundled in this app and are never downloaded.", "On a Mac with Apple Intelligence, Apple's on-device model also writes the summary at the top. Everything stays on the Mac."])
            subsection("What the model can see")
            paragraph("Only finding categories, payload type names, counts and the documentation excerpts. Profile contents, credentials, device data, tokens and raw jamf-cli output are not sent to the model.")
            note("Without Apple Intelligence, or before macOS 26, the same panel works with built-in guidance only. Treat the rule-based text as the record of what was skipped or changed; the summary only rephrases it.")
        case .takeover:
            heading("Profile Takeover Walkthrough", "Evaluate and import an existing profile safely")
            numbered([
                "Select a computer or mobile configuration profile and wait for its details to finish loading.",
                "Choose Profile Takeover in the GUI. The right pane changes to Blueprint Takeover.",
                "BCU automatically runs public jamf-cli import-profile with --dry-run. Automatic evaluation cannot create or modify a Blueprint.",
                "Review the supported, unsupported, or failed verdict and every reported reason.",
                "Choose whether to preserve the source scope or replace it with a selected Platform group.",
                "Use Re-evaluate after changing options. The Classic profile action remains Remain scoped.",
                "Create the takeover Blueprint only after the verdict and scope are correct.",
                "Verify device declaration status and settings on representative devices before changing the Classic profile."
            ])
            warning("An unsupported takeover can import alongside the Classic profile and may produce conflicting settings. The action button explicitly says Import Alongside Existing Profile in this state.")
        case .editor:
            heading("GUI and JSON Editor Walkthrough", "Edit one Blueprint through two synchronized views")
            numbered([
                "Choose GUI for guided fields or JSON for direct serialized editing.",
                "In GUI, edit the Blueprint name, description, first step name, and activation conditions. Add as many conditions as you need and choose Match all or Match any; they are saved as the step's activationPredicate in Apple predicate syntax. The Text editor accepts any predicate Jamf supports.",
                "Select or clear component checkboxes to control which standard-conversion components remain in steps[0].components.",
                "Choose Apply GUI Changes to JSON to serialize the guided changes.",
                "In JSON, edit advanced fields directly. Valid JSON refreshes the GUI model; invalid JSON keeps the last valid GUI values.",
                "Choose Reload from JSON after a manual JSON edit, or Format and Load GUI to validate and normalize the document.",
                "Review the Validation and Evaluation card before opening Deployment Review."
            ])
            note("Takeover identity and payload structure are generated by jamf-cli. The standard Blueprint editor does not rewrite identity-sensitive takeover payloads.")
        case .explorer:
            heading("Blueprints Explorer", "Inspect and edit Blueprints that already exist in Jamf")
            paragraph("The Blueprints Explorer works on the Blueprints already on the active connection, whether BCU created them or not. Use it to review what a Blueprint contains, fix a setting, change its scope, or deploy and undeploy it. It is especially useful for components that Jamf's own Blueprint page shows only as \"Access this content through the blueprints API.\"")
            subsection("Opening the Explorer")
            bullets([
                "Choose Blueprints Explorer in the application header, or Blueprint > Blueprints Explorer (Command-E).",
                "The Explorer needs a working Platform connection. It is unavailable until the header shows API Ready.",
                "It shows the Blueprints of the connection named in the Explorer header. Switching environments closes the Explorer and clears everything it loaded."
            ])
            subsection("Finding a Blueprint")
            paragraph("The left list shows every Blueprint with a state badge: Deployed, Not deployed, or Out of date. Search matches the name and description. Refresh reloads the list from Jamf. Selecting a Blueprint opens it in the outline and editor.")
            subsection("The outline")
            bullets([
                "Details: name, description, Blueprint ID, last updated, and deployment state.",
                "Scope: the device groups the Blueprint applies to.",
                "Each Step: its name and activation conditions.",
                "Each Component under a step: its settings."
            ])
            subsection("Editing scope")
            paragraph("Scope lists the groups by name and ID. Remove a group with the minus button, or choose Add group to pick from the groups loaded for this connection. A Blueprint must keep at least one group. A group BCU cannot name is shown by ID and is kept, never dropped silently.")
            subsection("Editing activation conditions")
            paragraph("Each step has the same visual condition editor used when creating a Blueprint: add conditions, choose Match all or Match any, and see the predicate below. Switch to Text for syntax the visual editor cannot show; the text is saved exactly as written. Removing every condition makes the step always active.")
            subsection("Editing component settings")
            bullets([
                "Settings tab: each key shows a control that fits its type. Toggles for true/false, number fields for numbers, pickers where Apple defines the allowed choices, and text fields for everything else.",
                "Descriptions, ranges and Apple's friendly names appear under each setting when BCU can match the component to Apple's Device Management schema.",
                "Add setting lists the schema keys the component does not have yet. The minus button removes a key from the component.",
                "Lists and nested dictionaries expand in place. Add Item appends an entry shaped like the existing ones.",
                "Raw JSON tab: edit the component's whole configuration as JSON for components or keys with no schema match. Choose Apply JSON to bring the edit into the form. Apply stays disabled while the text is not a valid JSON object.",
                "Whole numbers stay whole numbers, and true/false values stay true/false."
            ])
            note("Jamf validates component settings loosely, so a value can be accepted by the API and still not do what you expect. Check the Apple description and test on a non-production Blueprint first.")
            subsection("Adding steps, components and settings")
            bullets([
                "Add step with... and Add component to... in the outline offer every component Jamf documents and your tenant supports. A new one is created already filled in with the documented defaults and required settings.",
                "Apple configuration profile payload... and Apple declaration... open a searchable list of Apple's definitions. Jamf does not accept com.apple.font or com.apple.webClip.managed payloads, so they are left out.",
                "In a component, Add setting lists the settings that are not set yet, required ones first. Add all required settings fills in every missing required one. Add Item on a list creates an item with its required parts filled in.",
                "Add custom setting... lets you add a name and value that no documentation describes. It is flagged because nothing can check it.",
                "The ... menu beside a step or component moves it up or down, or removes it. Removing only changes the draft until you save, and Revert brings it back.",
                "A blueprint can have at most 10 steps, and a step 1 to 100 components. Autofill never overwrites a value you typed."
            ])
            subsection("Deployment status and failures")
            bullets([
                "Deployment Status in the footer shows how many devices succeeded, are pending or failed for the blueprint you have selected. Only that blueprint is requested from Jamf, so nothing is loaded for the others.",
                "The blueprint list shows the same counts under each name, and they refresh after you deploy or undeploy.",
                "Devices (on each row, and in the footer for the open blueprint) names the devices that failed, are pending or succeeded. Filter by result, search by name, or copy the names or a CSV.",
                "Open Error details on a failed device for each failed setting: the step and component, Jamf's error code and message, the channel and the declaration identifier. Copy Error Report copies one device, and Copy Failed Report copies every failed device.",
                "Large groups load a page of 100 devices at a time. Check next 100 adds the next page, Check all remaining does the rest (Stop ends it early), and up to 20,000 devices in scope can be listed. Filters and search apply to the devices checked so far.",
                "Counts need blueprints:read. Devices also needs devices:read and declarations:read (and device-groups:read) on the API client. Test Platform API checks them, and the Devices window warns and names what to grant if one is missing."
            ])
            subsection("Home Screen Layout: apps and web clips")
            bullets([
                "In a Home Screen Layout payload, the Dock and each page have Add app or web clip... It opens a search over your Jamf Pro apps and Apple's built-in apps. Search by name or bundle ID, click several apps to select them, then add them together.",
                "If an app is not listed, type its bundle ID in the search box and choose Use this bundle ID as typed. The Web Clip tab takes a name and a web address that starts with https:// or http://.",
                "Add folder creates a folder you can fill the same way, and Add page adds a page. Apps already on the layout are marked Already on a page.",
                "Your Jamf Pro apps come from the Classic API, which needs the Read Mobile Device Apps privilege on the API client. Without it the list shows Apple's apps only and a note says why."
            ])
            subsection("Errors and warnings")
            paragraph("The editor checks your draft as you work, using Jamf's Blueprints API documentation and Apple's device-management schema. Problems show next to the field, as a count beside the step or component in the outline, and in the Problems list above the footer, where Show jumps to the place and a button applies the suggested fix.")
            bullets([
                "Errors (red) are things Jamf's documentation says it will refuse: a missing required setting, a wrong type, a value outside its range or choices, a payload with no payloadType, an unsupported payload type, a declaration key used twice, an asset reference that points at nothing, or a name, step or condition over its length limit. Save and Save and Deploy stay disabled until they are fixed.",
                "Warnings (orange) are less certain: a setting the documentation does not list, an unknown payload or declaration type, a deprecated or removed Apple key, or an Apple-required key that Jamf does not require. You can still save, and the confirmation lists them.",
                "A rule can be wrong or out of date. If Jamf refuses something these checks allowed, the message from Jamf is shown as it is. Tell us so the rule can be added."
            ])
            subsection("Saving")
            numbered([
                "Edit what you need. The footer counts unsaved changes.",
                "Choose Save Changes. BCU checks the name, scope, steps, components and condition length first and lists any problem.",
                "Review the confirmation, which names the changed items, then confirm.",
                "BCU confirms the Blueprint has not changed in Jamf since you opened it, saves it, and reads it back."
            ])
            bullets([
                "Revert discards your edits and restores what was loaded.",
                "Opening another Blueprint or closing the Explorer with unsaved changes asks before discarding them.",
                "If someone changed the Blueprint in Jamf after you opened it, BCU refuses to save. Reopen it and reapply your edits so nothing is overwritten.",
                "A Blueprint assigned to a division can be refused by Jamf. The message from Jamf is shown as is."
            ])
            subsection("Deploying and undeploying")
            bullets([
                "A deployed Blueprint shows Out of date after a save until it is deployed again.",
                "Deploy (or Redeploy) sends the saved Blueprint to its scoped groups. It is disabled while you have unsaved changes.",
                "Save and Deploy does both in one confirmed step.",
                "Undeploy removes the Blueprint from its scoped devices.",
                "After each action BCU reads the state back from Jamf and updates the badge. A state that has not settled yet can take a short while to show; use Refresh to check again."
            ])
            warning("Deploying or undeploying changes what managed devices receive. Confirm the scope and the Blueprint's contents first.")
            subsection("What the Explorer does not do")
            bullets([
                "It does not delete, duplicate or export Blueprints.",
                "It does not change source Configuration Profiles or their scope.",
                "It does not guarantee that Jamf's own Blueprint page can edit a component you changed here."
            ])

        case .platform:
            heading("Platform API", "Connection and permissions")
            paragraph("Connections requires the regional Platform URL, client ID, client secret, and Platform Environment ID. The client secret is stored in macOS Keychain.")
            paragraph("You can save several Platform connections, for example production and sandbox. Use Add in Connections > Platform API, give each a name, then save and test it. With more than one connection, the status pill in the header becomes a menu: choose an environment to test it and reload its profiles and groups. Each connection keeps its own client secret in Keychain, and the bcu command line tool follows the active connection.")
            bullets([
                "OAuth token endpoint: /auth/token",
                "Mobile profiles: /proclassic/mobiledeviceconfigurationprofiles",
                "Computer profiles: /proclassic/osxconfigurationprofiles",
                "Platform groups: /device-groups/v1/device-groups",
                "Blueprint operations: /blueprints/v1/blueprints"
            ])
            subsection("Permission checks")
            paragraph("Test Platform API signs in and then runs read-only checks. The Permissions list in Connections shows each result with what to do about anything missing, and Copy Details copies the report for support. The test never changes anything in Jamf.")
            bullets([
                "Access token: Jamf accepted the Client ID and Client Secret. If not, check both, that the API client is enabled, and that it has not expired.",
                "Configuration profiles (read): needed to list and analyze source profiles. Required for the connection to count as ready.",
                "Device groups (read): needed to choose a target group. If missing, the header shows Limited access and group selection fails.",
                "Blueprints (read): needed by the Blueprints Explorer and deployment checks. If missing, the header shows Limited access.",
                "Read JSS URL (Jamf Pro, recommended, not required): lets BCU find your Jamf Pro address and open a profile's page when unscoping fails. Without it, BCU asks you to type the address once. Nothing else depends on it, and it never affects the header status.",
                "Create, update, deploy, and unscope permissions cannot be checked without changing something, so they show Checked when used. If Jamf refuses one, BCU names the exact permission to grant.",
                "The header shows green API Ready, yellow Limited access, or red Check connection. Hover it to see the first problem, and click it to open Connections."
            ])
            note("After you change an API client's permissions in Jamf, choose Test Platform API again. A new token is needed for new permissions to apply.")
            subsection("Connection test")
            paragraph("The Platform test validates OAuth plus access to both computer and mobile configuration-profile collections. A successful token alone is not treated as a complete test.")
            subsection("Scope header")
            paragraph("The app sends X-Environment-Id for every scoped request using the configured Platform Environment ID.")

        case .cli:
            heading("jamf-cli", "How Jamf conversion code is used")
            paragraph("The application ships Jamf Concepts jamf-cli and a dedicated blueprint-profile-convert helper. The helper is compiled inside the Jamf CLI Go module so it can use internal/profileconvert directly.")
            bullets([
                "Helper location: inside the application bundle (Contents/Resources/bin)",
                "Bundled fallback location: the app's Contents/Resources/bin directory",
                "Passcode payloads can become com.jamf.ddm.passcode-settings.",
                "Supported Safari and software-update settings can become native DDM components.",
                "Compatible remaining payloads are wrapped in com.jamf.ddm-configuration-profile."
            ])
            subsection("Diagnostic tab")
            paragraph("Connections > jamf-cli runs only jamf-cli --version. The contained output shows the exact query, executable, stdout, stderr, exit code, and duration. The test sends no credentials and makes no API request.")
            subsection("Security")
            paragraph("Conversion uses a private temporary directory and mobileconfig file. Credentials are never passed to the helper. Temporary data is deleted after conversion.")

        case .payloads:
            heading("Payload Compatibility", "Native, legacy, and disabled payloads")
            paragraph("The converter promotes mappings supported by Jamf's profileconvert engine and filters payload types that Blueprints explicitly disables.")
            bullets([
                "Native mappings are emitted as dedicated DDM components.",
                "Compatible legacy payloads remain in the configuration-profile component.",
                "Disabled payloads are excluded and surfaced as conversion warnings.",
                "Examples of disabled payloads include com.apple.security.root, com.apple.security.pkcs1, and com.apple.vpn.managed.",
                "If no components remain after filtering, Blueprint creation is blocked and the source profile is not modified."
            ])
            warning("Review all conversion warnings before unscoping the source profile. An excluded payload is not deployed by the resulting Blueprint.")

        case .deployment:
            heading("Deployment and Unscoping", "Safe migration actions")
            bullets([
                "Create Blueprint Only creates the Blueprint and leaves distribution and the source profile unchanged.",
                "Create and Distribute Blueprint creates and deploys the Blueprint but leaves the source profile unchanged.",
                "Create and Distribute Blueprint and Unscope Configuration Profile deploys first, then clears source scope."
            ])
            subsection("Scope removal")
            paragraph("Unscoping sets all-device and all-user flags to false and clears devices, groups, buildings, departments, users, user groups, limitations, and exclusions. The Platform response may return empty self-closing or nested containers; verification checks semantic assignments rather than XML formatting.")
            subsection("Partial completion")
            paragraph("If the Blueprint was deployed but profile cleanup fails, the result is marked partially completed. The Blueprint is retained and the source profile is not reported as modified.")

        case .groups:
            heading("Device Groups", "Family-aware target selection")
            paragraph("The device-group picker is filtered by the selected source type.")
            bullets([
                "Computers shows confirmed computer or macOS groups only.",
                "Mobile Devices shows confirmed mobile, iOS, or iPadOS groups only.",
                "Switching device family clears incompatible selections.",
                "Automatic matching compares the source scope with compatible Platform groups.",
                "No Platform group matched is informational; select a compatible target manually."
            ])

        case .troubleshooting:
            heading("Troubleshooting", "Common failures and next steps")
            subsection("HTTP 400 configuration validation")
            paragraph("Inspect the reported component path and conversion warnings. Disabled or unsupported payloads must not remain in the legacy component.")
            subsection("No Platform group matched")
            paragraph("Choose a compatible target group manually. This message does not mean profile conversion or unscoping failed.")
            subsection("Profile cleanup verification")
            paragraph("The result includes active scope indicators and a bounded XML snippet only when an all-device flag or assigned object ID/name remains.")
            subsection("Take over is part of the Create and Deploy buttons")
            paragraph("When take over is the chosen approach, whether the app recommended it or you picked it, the buttons say so: Take Over and Deploy Now, and Take Over (Scope Only, Don't Deploy). They always run with jamf-cli's take-over-only mode, so a Blueprint is created only if it can adopt the profile already installed on devices. If it cannot, nothing is created and the reasons are shown. Convert mode keeps its own Create Converted Blueprint buttons and a note that the result installs beside the Classic profile.")
            subsection("When take over fails: Convert Instead")
            paragraph("If Jamf's Blueprints API will not accept the profile as installed, take over creates nothing and the failure window offers Convert Instead. It asks you to confirm, switches the approach to Convert as your own choice, and runs the same action again, keeping your choice of create only or create and deploy. A converted Blueprint installs beside the Classic profile and both stay active, so check for conflicting settings before deploying.")
            subsection("When unscoping fails: open the profile in Jamf Pro")
            paragraph("If the Blueprint is created and deployed but Jamf Pro refuses to remove the Classic profile's scope, the failure window shows the reason and an Open Profile in Jamf Pro button that opens that profile's page so you can remove the scope by hand. BCU asks Jamf for your Jamf Pro address through the Platform API (this needs the Jamf Pro Read JSS URL privilege) and saves it with the connection. If that lookup is refused, it asks you for the address you use to sign in, not the Platform API address. The saved address can be edited in Connections. Before giving up on an unscope, BCU retries a conflict once, then tries clearing only the targets, then a full-profile update, and the failure window lists each attempt. The original scope is saved before every attempt in ~/Library/Application Support/Blueprint Conversion Utility/Scope Backups.")
            subsection("A create or deploy failed")
            paragraph("When creating or deploying a Blueprint fails, a failure window opens with a one-line reason and the full details: the profile, the action, the exact jamf-cli command, its exit code, and everything it printed. Choose Copy Details to share it, or View Logs to see it in context.")
            bullets([
                "Create only works but deploy fails: the details show Jamf's or jamf-cli's reason, for example a missing Blueprints Deploy permission on the API client. Run Test Platform API in Connections to check permissions.",
                "A Blueprint that cannot take over the installed profile installs beside the Classic profile and both stay active. Choosing a deploying action confirms that intent, so the app passes --yes to jamf-cli.",
                "A Blueprint can be created even when a later step fails. The result says whether one exists, so check Jamf before retrying to avoid a duplicate."
            ])
            subsection("Logs")
            paragraph("View Logs opens two tabs. Activity is the app's own detailed record: every jamf-cli run with its full output, every failed Jamf request with its response and trace headers, connection tests, and each step of a conversion. Filter by level or category, search the output, copy or export it, or open the file at ~/Library/Logs/Blueprint Conversion Utility/activity.log. Client secrets and access tokens are removed before anything is recorded. System Log shows macOS unified logging, where private values appear as <private>.")
            subsection("Diagnostic information")
            bullets([
                "Open View Logs from the header or the Help menu, and use the Activity tab.",
                "Use Connections > jamf-cli > Test jamf-cli.",
                "Include Platform trace IDs and the failed phase in support reports.",
                "Do not repeat a completed create-and-distribute operation solely to retry cleanup."
            ])

        case .updates:
            heading("Updates and Support", "GitHub release checks")
            paragraph("The app checks the latest release from github.com/jawheelr/Blueprint-Conversion-Utility on first launch and then no more than once every seven days. If a newer semantic version exists, an Update Available window shows release notes and opens the official GitHub release page.")
            bullets([
                "No update is installed silently.",
                "No GitHub credentials are required for public releases.",
                "Use Blueprint Conversion Utility > Check for Updates to run a manual check.",
                "A failed weekly background check is logged without blocking startup. The next automatic attempt occurs after the seven-day interval.",
                "Manual checks report whether the current version is up to date.",
                "Release notes describe what changed and why. They are read from the GitHub release; nothing about you or your Jamf tenant is sent."
            ])
            ReleaseNotesPanel()
        }
    }

    private func heading(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.largeTitle.bold())
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
        }
    }
    private func subsection(_ value: String) -> some View { Text(value).font(.title2.bold()) }
    private func paragraph(_ value: String) -> some View { Text(value).textSelection(.enabled) }
    private func bullets(_ values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(values, id: \.self) { value in
                HStack(alignment: .top) { Text("•").bold(); Text(value).textSelection(.enabled) }
            }
        }
    }
    private func numbered(_ values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                HStack(alignment: .top) { Text("\(index + 1).").bold().frame(width: 24, alignment: .trailing); Text(value) }
            }
        }
    }
    private func note(_ value: String) -> some View {
        Label(value, systemImage: "info.circle.fill").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func warning(_ value: String) -> some View {
        Label(value, systemImage: "exclamationmark.triangle.fill").padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func icon(for topic: KBTopic) -> String {
        switch topic {
        case .adminStart: return "checklist"
        case .overview: return "app.badge"
        case .workflow: return "arrow.triangle.2.circlepath"
        case .profileInspector: return "doc.text.magnifyingglass"
        case .takeover: return "arrow.trianglehead.2.clockwise.rotate.90"
        case .explain: return "sparkles"
        case .editor: return "slider.horizontal.3"
        case .explorer: return "square.stack.3d.up"
        case .platform: return "network"
        case .cli: return "terminal"
        case .payloads: return "shippingbox"
        case .deployment: return "paperplane"
        case .groups: return "person.3"
        case .troubleshooting: return "wrench.and.screwdriver"
        case .updates: return "arrow.down.circle"
        }
    }
}
