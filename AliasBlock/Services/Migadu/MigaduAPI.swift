import Foundation

/// The parts of the Migadu API this app uses. See https://www.migadu.com/api
///
/// `MigaduClient` talks to the real server, `DemoMigaduAPI` returns made-up data.
protocol MigaduAPI: Sendable {
    func domains() async throws -> [MigaduDomain]
    func domain(named name: String) async throws -> MigaduDomain
    func diagnostics(for domain: String) async throws -> DiagnosticsReport
    func mailboxes(in domain: String) async throws -> [MigaduMailboxSummary]
    func mailbox(_ address: EmailAddress) async throws -> MigaduMailbox
    func aliases(in domain: String) async throws -> [MigaduAlias]
    /// Creates an alias that accepts no mail from outside Migadu. Use `BlockingService`.
    func createInternalAlias(_ address: EmailAddress, destination: EmailAddress) async throws
    /// Use `BlockingService`, which only deletes aliases that are blocks.
    func deleteAlias(_ address: EmailAddress) async throws
    /// Replaces the whole list. Use `BlockingService`, which keeps the existing entries.
    func updateRecipientDenylist(_ entries: [String], of mailbox: EmailAddress) async throws
    /// Replaces the whole list. Use `BlockingService`, which keeps the existing entries.
    func updateSenderDenylist(_ entries: [String], of mailbox: EmailAddress) async throws
}
