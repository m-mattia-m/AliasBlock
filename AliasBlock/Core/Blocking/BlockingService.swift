import Foundation

/// Blocks and unblocks addresses and senders on the catch-all mailbox's two denylists.
///
/// Migadu can only replace the whole list, so every change follows the same steps:
/// read the current list, change one entry, send it back, read it again to confirm.
///
/// An address on a domain with alias domains is changed in all its spellings, because Migadu does not
/// document whether it compares the denylist before or after rewriting an alias domain.
actor BlockingService {
    struct DomainStatus: Equatable, Sendable {
        let catchAll: CatchAll
        /// In their main spelling, see `DomainNames`.
        let blocked: Set<EmailAddress>
        /// Blocked for every address of the domain.
        let blockedSenders: Set<EmailAddress>
        /// Real mailboxes, identities and aliases. They must never be blocked.
        let addressesInUse: Set<EmailAddress>
    }

    private enum List { case recipients, senders }

    private let api: any MigaduAPI
    /// The change that is currently running. Changes wait for each other so none gets overwritten.
    private var lastChange: Task<Set<EmailAddress>, any Error>?

    init(api: any MigaduAPI) { self.api = api }

    func status(of names: DomainNames) async throws -> DomainStatus {
        async let addressesInUse = addressesInUse(in: names.main)
        let catchAll = try await findCatchAll(of: names.main)
        var blocked: Set<EmailAddress> = []
        var blockedSenders: Set<EmailAddress> = []
        if let mailbox = catchAll.mailbox {
            let settings = try await api.mailbox(mailbox)
            blocked = Denylist(rawEntries: settings.recipientDenylist, mailboxDomain: mailbox.domain).addresses(in: names)
            blockedSenders = Denylist(rawEntries: settings.senderDenylist ?? [], mailboxDomain: nil).addresses
        }
        return DomainStatus(catchAll: catchAll, blocked: blocked, blockedSenders: blockedSenders, addressesInUse: try await addressesInUse)
    }

    /// Returns the domain's blocked addresses after the change, as confirmed by Migadu.
    func block(_ address: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            guard try await !addressesInUse(in: names.main).contains(names.mainSpelling(of: address)) else {
                throw BlockingError.addressInUse(address)
            }
            return try await change(.recipients, of: names) { $0.adding(names.spellings(of: address)) }.addresses(in: names)
        }
    }

    /// Returns the domain's blocked addresses after the change, as confirmed by Migadu.
    func unblock(_ address: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            try await change(.recipients, of: names) { $0.removing(names.spellings(of: address)) }.addresses(in: names)
        }
    }

    /// Migadu blocks the sender for the whole mailbox, so for every address of the domain.
    /// Returns the blocked senders after the change, as confirmed by Migadu.
    func blockSender(_ sender: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            try await change(.senders, of: names) { $0.adding([sender]) }.addresses
        }
    }

    /// Returns the blocked senders after the change, as confirmed by Migadu.
    func unblockSender(_ sender: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            try await change(.senders, of: names) { $0.removing([sender]) }.addresses
        }
    }

    func findCatchAll(of domain: String) async throws -> CatchAll {
        let destinations = try await api.domain(named: domain).catchAllDestinations
        guard let destination = destinations.first else { return .notConfigured }
        guard destinations.count == 1 else { return .severalDestinations(destinations) }
        guard let address = EmailAddress(destination, defaultDomain: domain) else { return .notAMailbox(destination) }

        let mailboxes = try await api.mailboxes(in: address.domain)
        return mailboxes.contains { $0.address == address } ? .mailbox(address) : .notAMailbox(destination)
    }

    // MARK: - Steps

    /// Returns the list as confirmed by Migadu.
    private func change(
        _ list: List,
        of names: DomainNames,
        _ change: @Sendable (Denylist) -> Denylist
    ) async throws -> Denylist {
        let catchAll = try await findCatchAll(of: names.main)
        guard let mailbox = catchAll.mailbox else { throw BlockingError.catchAllNotReady(catchAll) }

        let current = try await denylist(list, of: mailbox)
        let wanted = change(current)
        guard wanted != current else { return current }

        switch list {
        case .recipients: try await api.updateRecipientDenylist(wanted.rawEntries, of: mailbox)
        case .senders: try await api.updateSenderDenylist(wanted.rawEntries, of: mailbox)
        }

        let confirmed = try await denylist(list, of: mailbox)
        guard confirmed.hasSameEntries(as: wanted) else { throw BlockingError.notConfirmed }
        return confirmed
    }

    private func denylist(_ list: List, of mailbox: EmailAddress) async throws -> Denylist {
        let settings = try await api.mailbox(mailbox)
        switch list {
        case .recipients:
            return Denylist(rawEntries: settings.recipientDenylist, mailboxDomain: mailbox.domain)
        case .senders:
            guard let entries = settings.senderDenylist else { throw MigaduError.unexpectedResponse }
            return Denylist(rawEntries: entries, mailboxDomain: nil)
        }
    }

    private func addressesInUse(in domain: String) async throws -> Set<EmailAddress> {
        async let mailboxes = api.mailboxes(in: domain)
        async let aliases = api.aliases(in: domain)
        return Set(try await mailboxes.flatMap { [$0.address] + $0.identities }).union(try await aliases)
    }

    private func runAfterPreviousChange(
        _ change: @escaping @Sendable () async throws -> Set<EmailAddress>
    ) async throws -> Set<EmailAddress> {
        let previous = lastChange
        let task = Task {
            _ = await previous?.result
            return try await change()
        }
        lastChange = task
        return try await task.value
    }
}
