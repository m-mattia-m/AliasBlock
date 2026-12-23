import SwiftUI

/// Email and API key. A saved key is never filled in: it can only be replaced.
struct AccountFields: View {
    @Binding var email: String
    @Binding var apiKey: String

    var body: some View {
        Section {
            TextField("Account email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("API key", text: $apiKey)
                .textContentType(.password)
        } footer: {
            Text("The key is stored only in this iPhone's Keychain. It can be replaced later, but never shown again.")
        }
        Section("Where do I find the API key?") {
            GuideSteps(steps: [
                "Open the Migadu admin panel and sign in.",
                "Open your account settings and choose API Keys.",
                "Create a key named AliasBlock and copy it here.",
            ])
        }
    }
}
