import Foundation

/// Blocks and unblocks addresses and senders.
///
/// An address is blocked with an internal alias of the same name. It takes the address away from the
/// catch-all and accepts no mail from outside, so the mail is refused before any mailbox or forwarding.
/// Migadu rewrites alias domains first, so one alias on the main domain covers all spellings.
///
/// Earlier versions used the mailbox's recipient denylist. Migadu drops that mail silently and still
/// forwards it, so `moveOldBlocks` replaces those entries.
///
/// A sender is blocked on the mailbox's sender denylist. Migadu can only replace the whole list, so every
/// change reads it, changes one entry, sends it back and reads it again to confirm.
actor BlockingService {
    struct DomainStatus: Equatable, Sendable {
        let catchAll: CatchAll
        /// In their main spelling, see `DomainNames`.
        let blocked: Set<EmailAddress>
        /// The part of `blocked` that is only on the recipient denylist and still has to be moved.
        let oldBlocks: Set<EmailAddress>
        /// Blocked for every address of the domain.
        let blockedSenders: Set<EmailAddress>
        /// Real mailboxes, identities and aliases. They must never be blocked.
        let addressesInUse: Set<EmailAddress>
    }

    /// What Migadu currently knows about a domain's addresses.
    private struct State {
        let mailbox: EmailAddress
        let settings: MigaduMailbox
        let blockingAliases: Set<EmailAddress>
        let addressesInUse: Set<EmailAddress>

        var denylist: Denylist { Denylist(rawEntries: settings.recipientDenylist, mailboxDomain: mailbox.domain) }
        func onDenylist(_ names: DomainNames) -> Set<EmailAddress> { denylist.addresses(in: names) }
        func blocked(_ names: DomainNames) -> Set<EmailAddress> { blockingAliases.union(onDenylist(names)) }
        func oldBlocks(_ names: DomainNames) -> Set<EmailAddress> {
            // Patterns such as "spam-*" stay on the denylist, because an alias covers only one address.
            onDenylist(names).subtracting(blockingAliases).subtracting(addressesInUse)
                .filter { !$0.localPart.contains { "*?%".contains($0) } }
        }
    }

    private let api: any MigaduAPI
    /// The change that is currently running. Changes wait for each other so none gets overwritten.
    private var lastChange: Task<Set<EmailAddress>, any Error>?

    init(api: any MigaduAPI) { self.api = api }

    func status(of names: DomainNames) async throws -> DomainStatus {
        let catchAll = try await findCatchAll(of: names.main)
        guard let mailbox = catchAll.mailbox else {
            let inUse = try await addresses(in: names.main, catchAll: nil).inUse
            return DomainStatus(catchAll: catchAll, blocked: [], oldBlocks: [], blockedSenders: [], addressesInUse: inUse)
        }
        let state = try await state(of: names, mailbox: mailbox)
        return DomainStatus(
            catchAll: catchAll,
            blocked: state.blocked(names),
            oldBlocks: state.oldBlocks(names),
            blockedSenders: Denylist(rawEntries: state.settings.senderDenylist ?? [], mailboxDomain: nil).addresses,
            addressesInUse: state.addressesInUse
        )
    }

    /// Returns the domain's blocked addresses after the change, as confirmed by Migadu.
    func block(_ address: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            let state = try await state(of: names)
            let main = names.mainSpelling(of: address)
            guard !state.addressesInUse.contains(main) else { throw BlockingError.addressInUse(address) }
            return try await addBlock(main, to: state, in: names).blocked(names)
        }
    }

    /// Returns the domain's blocked addresses after the change, as confirmed by Migadu.
    func unblock(_ address: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            let state = try await state(of: names)
            let main = names.mainSpelling(of: address)
            if state.blockingAliases.contains(main) { try await api.deleteAlias(main) }
            try await removeFromDenylist(main, state, in: names)

            let blocked = try await self.state(of: names, mailbox: state.mailbox).blocked(names)
            guard !blocked.contains(main) else { throw BlockingError.notConfirmed }
            return blocked
        }
    }

    /// Replaces blocks on the recipient denylist with internal aliases. An entry is only removed
    /// from the denylist once Migadu has confirmed its alias. Entries the app does not understand stay.
    /// Returns the domain's blocked addresses after the change.
    func moveOldBlocks(in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            var state = try await state(of: names)
            for address in state.oldBlocks(names).sorted() {
                state = try await addBlock(address, to: state, in: names)
                try await removeFromDenylist(address, state, in: names)
                state = try await self.state(of: names, mailbox: state.mailbox)
            }
            return state.blocked(names)
        }
    }

    /// Migadu blocks the sender for the whole mailbox, so for every address of the domain.
    /// Returns the blocked senders after the change, as confirmed by Migadu.
    func blockSender(_ sender: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in try await changeSenders(of: names) { $0.adding([sender]) } }
    }

    /// Returns the blocked senders after the change, as confirmed by Migadu.
    func unblockSender(_ sender: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in try await changeSenders(of: names) { $0.removing([sender]) } }
    }

    func findCatchAll(of domain: String) async throws -> CatchAll {
        let destinations = try await api.domain(named: domain).catchAllDestinations
        guard let destination = destinations.first else { return .notConfigured }
        guard destinations.count == 1 else { return .severalDestinations(destinations) }
        guard let address = EmailAddress(destination, defaultDomain: domain) else { return .notAMailbox(destination) }

        let mailboxes = try await api.mailboxes(in: address.domain)
        return mailboxes.contains { $0.address == address } ? .mailbox(address) : .notAMailbox(destination)
    }

    // MARK: - Reading

    private func catchAllMailbox(of names: DomainNames) async throws -> EmailAddress {
        let catchAll = try await findCatchAll(of: names.main)
        guard let mailbox = catchAll.mailbox else { throw BlockingError.catchAllNotReady(catchAll) }
        return mailbox
    }

    private func state(of names: DomainNames, mailbox known: EmailAddress? = nil) async throws -> State {
        let mailbox: EmailAddress
        if let known { mailbox = known } else { mailbox = try await catchAllMailbox(of: names) }
        async let settings = api.mailbox(mailbox)
        let found = try await addresses(in: names.main, catchAll: mailbox)
        return State(mailbox: mailbox, settings: try await settings, blockingAliases: found.blocks, addressesInUse: found.inUse)
    }

    private func addresses(
        in domain: String, catchAll: EmailAddress?
    ) async throws -> (blocks: Set<EmailAddress>, inUse: Set<EmailAddress>) {
        async let mailboxes = api.mailboxes(in: domain)
        let aliases = try await api.aliases(in: domain)
        let blocks = Set(aliases.filter { alias in catchAll.map(alias.isBlock) ?? false }.map(\.address))
        let real = try await mailboxes.flatMap { [$0.address] + $0.identities }
        return (blocks, Set(real).union(aliases.map(\.address)).subtracting(blocks))
    }

    // MARK: - Changing

    /// Creates the alias if it is missing, and returns the state that Migadu confirmed.
    private func addBlock(_ address: EmailAddress, to state: State, in names: DomainNames) async throws -> State {
        guard !state.blockingAliases.contains(address) else { return state }
        try await api.createInternalAlias(address, destination: state.mailbox)

        let confirmed = try await self.state(of: names, mailbox: state.mailbox)
        guard confirmed.blockingAliases.contains(address) else {
            // It did not exist before, so this is the alias from above. As a normal alias it would deliver mail.
            if confirmed.addressesInUse.contains(address) { try await api.deleteAlias(address) }
            throw BlockingError.notConfirmed
        }
        return confirmed
    }

    private func removeFromDenylist(_ address: EmailAddress, _ state: State, in names: DomainNames) async throws {
        let wanted = state.denylist.removing(names.spellings(of: address))
        guard wanted != state.denylist else { return }
        try await api.updateRecipientDenylist(wanted.rawEntries, of: state.mailbox)

        let confirmed = try await api.mailbox(state.mailbox).recipientDenylist
        guard Denylist(rawEntries: confirmed, mailboxDomain: state.mailbox.domain).hasSameEntries(as: wanted) else {
            throw BlockingError.notConfirmed
        }
    }

    private func changeSenders(
        of names: DomainNames, _ change: @Sendable (Denylist) -> Denylist
    ) async throws -> Set<EmailAddress> {
        let mailbox = try await catchAllMailbox(of: names)
        let current = try await senders(of: mailbox)
        let wanted = change(current)
        guard wanted != current else { return current.addresses }
        try await api.updateSenderDenylist(wanted.rawEntries, of: mailbox)

        let confirmed = try await senders(of: mailbox)
        guard confirmed.hasSameEntries(as: wanted) else { throw BlockingError.notConfirmed }
        return confirmed.addresses
    }

    private func senders(of mailbox: EmailAddress) async throws -> Denylist {
        guard let entries = try await api.mailbox(mailbox).senderDenylist else { throw MigaduError.unexpectedResponse }
        return Denylist(rawEntries: entries, mailboxDomain: nil)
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
