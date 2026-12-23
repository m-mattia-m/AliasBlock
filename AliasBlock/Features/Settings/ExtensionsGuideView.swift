import AuthenticationServices
import SwiftUI

/// Explains how to turn on the two extensions. Apps can't turn them on by themselves.
struct ExtensionsGuideView: View {
    /// Left out of iPhone builds without a paid Apple team. See "Turn on AutoFill" in docs/development.md.
    private var hasAutoFill: Bool {
        Bundle.main.builtInPlugInsURL.map { FileManager.default.fileExists(atPath: $0.appending(path: "AutoFillExtension.appex").path) } ?? false
    }

    var body: some View {
        CardList {
            Section {
                NumberedSteps(steps: [
                    "Open iOS Settings and choose Apps, Safari, Extensions.",
                    "Turn on AliasBlock. Under All Websites, choose Allow, or keep Ask and allow each website once.",
                    "On a website, tap the email field and then Suggest address.",
                ])
            } header: {
                Text("Safari")
            } footer: {
                Text("iOS warns that extensions can read web pages. AliasBlock only looks for the email field you tap, and saves and sends nothing. If the button does not appear, open AliasBlock from Safari's page menu to copy an address.")
            }
            if hasAutoFill { autoFill }
            Section {
                Text("The extension only knows your domain names, not your logins or mail. An address appears in AliasBlock once it has received mail.")
            }
        }
        .navigationTitle("Address suggestions")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var autoFill: some View {
        Section {
            NumberedSteps(steps: [
                "Open iOS Settings and choose General, AutoFill & Passwords.",
                "Turn on AliasBlock. Your password manager can stay on.",
                "In any app, tap a text field again to open its menu. Choose AutoFill, Passwords, then AliasBlock.",
            ])
            Button("Open AutoFill settings") {
                Task { try? await ASSettingsHelper.openCredentialProviderAppSettings() }
            }
        } header: {
            Text("AutoFill")
        } footer: {
            Text("Works in all apps. AliasBlock only inserts addresses and never sees your passwords.")
        }
    }
}
