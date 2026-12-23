import Foundation

/// The Migadu admin account whose API key manages the domains.
/// The `id` lets a later version support several accounts without migrating data.
struct MigaduAccount: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    let email: String
    let apiKey: Secret

    init(id: UUID = UUID(), email: String, apiKey: Secret) {
        self.id = id
        self.email = email
        self.apiKey = apiKey
    }
}

/// The IMAP login used to read the headers of received mail for one domain.
struct MailboxLogin: Codable, Hashable, Sendable {
    let username: String
    let password: Secret
}

/// A domain the user chose to manage in the app.
struct SelectedDomain: Codable, Hashable, Sendable, Identifiable {
    let accountID: UUID
    let name: String

    var id: String { "\(accountID.uuidString)/\(name)" }
}
