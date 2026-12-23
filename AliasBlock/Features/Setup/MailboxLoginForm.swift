import SwiftUI

/// Asks for the IMAP login of one domain. Used in the setup and in Settings.
struct MailboxLoginForm: View {
    let domain: String
    let save: (MailboxLogin) async throws -> Void

    @State private var username: String
    @State private var password = ""

    init(domain: String, username: String = "", save: @escaping (MailboxLogin) async throws -> Void) {
        self.domain = domain
        self.save = save
        _username = State(initialValue: username)
    }

    var body: some View {
        Section {
            TextField("Username", text: $username, prompt: Text(verbatim: "aliasblock@\(domain)"))
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $password)
                .textContentType(.password)
            AsyncButton("Check and save") {
                try await save(MailboxLogin(username: username.trimmingCharacters(in: .whitespaces), password: Secret(password)))
                password = ""
            }
            .disabled(EmailAddress(username) == nil || password.isEmpty)
        } header: {
            Text("Mailbox login")
        } footer: {
            Text("Used to read the headers of received mail, so the app can list the addresses you use.")
        }
        Section("Create a separate login (recommended)") {
            GuideSteps(steps: [
                "In the Migadu admin panel, open the domain and then its catch-all mailbox.",
                "Open Identities and create one, for example aliasblock.",
                "Give it its own password and allow only IMAP.",
                "Enter its address and password here. You can revoke it at any time.",
            ])
        }
    }
}
