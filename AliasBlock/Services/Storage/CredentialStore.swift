import Foundation

/// Stores the API key and mailbox logins.
protocol CredentialStore: Sendable {
    func account() throws -> MigaduAccount?
    func save(_ account: MigaduAccount) throws
    func mailboxLogin(for domain: SelectedDomain) throws -> MailboxLogin?
    func save(_ login: MailboxLogin?, for domain: SelectedDomain) throws
    func deleteAll() throws
}
