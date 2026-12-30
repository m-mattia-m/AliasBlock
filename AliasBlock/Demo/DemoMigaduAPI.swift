import Foundation

/// Behaves like a small Migadu account, entirely in memory. Used by demo mode, previews and tests.
actor DemoMigaduAPI: MigaduAPI {
    private var domainList: [MigaduDomain]
    private var mailboxList: [MigaduMailbox]
    private var aliasList: [MigaduAlias]
    /// When set, every request fails with this error.
    private var failure: MigaduError?

    init(domains: [MigaduDomain], mailboxes: [MigaduMailbox], aliases: [MigaduAlias] = []) {
        domainList = domains
        mailboxList = mailboxes
        aliasList = aliases
    }

    func fail(with error: MigaduError?) { failure = error }

    func domains() async throws -> [MigaduDomain] {
        try check()
        return domainList
    }

    func domain(named name: String) async throws -> MigaduDomain {
        try check()
        guard let domain = domainList.first(where: { $0.name == name }) else { throw MigaduError.notFound }
        return domain
    }

    func diagnostics(for domain: String) async throws -> DiagnosticsReport {
        try check()
        guard domainList.contains(where: { $0.name == domain }) else { throw MigaduError.notFound }
        return DiagnosticsReport(results: ["mx": true, "spf": true, "dkim": true, "dmarc": true])
    }

    func mailboxes(in domain: String) async throws -> [MigaduMailboxSummary] {
        try check()
        return mailboxList.filter { $0.address.domain == domain }.map { MigaduMailboxSummary(address: $0.address) }
    }

    func mailbox(_ address: EmailAddress) async throws -> MigaduMailbox {
        try check()
        guard let mailbox = mailboxList.first(where: { $0.address == address }) else { throw MigaduError.notFound }
        return mailbox
    }

    func aliases(in domain: String) async throws -> [MigaduAlias] {
        try check()
        return aliasList.filter { $0.address.domain == domain }
    }

    func deleteAlias(_ address: EmailAddress) async throws {
        try check()
        guard aliasList.contains(where: { $0.address == address }) else { throw MigaduError.notFound }
        aliasList.removeAll { $0.address == address }
    }

    func updateRecipientDenylist(_ entries: [String], ofDomain domain: String) async throws {
        try check()
        guard let index = domainList.firstIndex(where: { $0.name == domain }) else { throw MigaduError.notFound }
        domainList[index] = MigaduDomain(
            name: domain, catchAllDestinations: domainList[index].catchAllDestinations, recipientDenylist: entries
        )
    }

    func updateRecipientDenylist(_ entries: [String], of mailbox: EmailAddress) async throws {
        try check()
        guard let index = mailboxList.firstIndex(where: { $0.address == mailbox }) else { throw MigaduError.notFound }
        mailboxList[index] = MigaduMailbox(
            address: mailbox, recipientDenylist: entries, senderDenylist: mailboxList[index].senderDenylist
        )
    }

    func updateSenderDenylist(_ entries: [String], of mailbox: EmailAddress) async throws {
        try check()
        guard let index = mailboxList.firstIndex(where: { $0.address == mailbox }) else { throw MigaduError.notFound }
        mailboxList[index] = MigaduMailbox(
            address: mailbox, recipientDenylist: mailboxList[index].recipientDenylist, senderDenylist: entries
        )
    }

    private func check() throws {
        if let failure { throw failure }
    }
}
