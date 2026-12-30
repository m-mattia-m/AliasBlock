import Foundation

/// Blocks and unblocks addresses and senders.
///
/// An address is blocked on the domain's recipient denylist. Migadu refuses that mail before any mailbox or
/// forwarding, and the sender gets an error. The list compares the address exactly as the mail was sent,
/// so a block needs one entry for the domain and one for each alias domain.
///
/// Earlier versions used internal aliases or the mailbox's recipient denylist. Neither stops all mail,
/// so `renewBlocks` replaces them.
///
/// A sender is blocked on the mailbox's sender denylist.
///
/// Migadu can only replace a whole list, so every change reads it, changes only the entries in question,
/// sends it back and reads it again to confirm.
actor BlockingService {
    struct DomainStatus: Equatable, Sendable {
        let catchAll: CatchAll
        /// In their main spelling, see `DomainNames`.
        let blocked: Set<EmailAddress>
        /// Whether some blocks miss a spelling or were made by an earlier version, see `renewBlocks`.
        let needsRenewal: Bool
        /// Blocked for every address of the domain.
        let blockedSenders: Set<EmailAddress>
        /// Real mailboxes, identities and aliases. They must never be blocked.
        let addressesInUse: Set<EmailAddress>
    }

    /// What Migadu currently knows about a domain's addresses. All sets contain main spellings.
    private struct State {
        let names: DomainNames
        let denylist: Denylist
        let mailbox: EmailAddress
        let settings: MigaduMailbox
        /// Internal aliases that earlier versions used as blocks.
        let oldAliases: Set<EmailAddress>
        let addressesInUse: Set<EmailAddress>

        var mailboxDenylist: Denylist { Denylist(rawEntries: settings.recipientDenylist, defaultDomain: mailbox.domain) }
        /// Blocks that earlier versions made in other places.
        private var oldBlocks: Set<EmailAddress> { oldAliases.union(mailboxDenylist.addresses(in: names)) }
        var blocked: Set<EmailAddress> { denylist.addresses(in: names).union(oldBlocks) }

        /// Blocks for which at least one spelling is missing on the domain's denylist.
        var incomplete: [EmailAddress] {
            blocked.filter { address in canRenew(address) && !names.spellings(of: address).allSatisfy(denylist.contains) }.sorted()
        }
        /// Old blocks that are no longer needed once nothing is incomplete.
        var leftovers: [EmailAddress] { oldBlocks.filter(canRenew).sorted() }

        /// The domain's denylist takes only complete addresses, so patterns such as "spam-*" stay where they are.
        private func canRenew(_ address: EmailAddress) -> Bool {
            !addressesInUse.contains(address) && !address.localPart.contains { "*?%".contains($0) }
        }
    }

    private let api: any MigaduAPI
    /// The change that is currently running. Changes wait for each other so none gets overwritten.
    private var lastChange: Task<Set<EmailAddress>, any Error>?

    init(api: any MigaduAPI) { self.api = api }

    func status(of names: DomainNames) async throws -> DomainStatus {
        let domain = try await api.domain(named: names.main)
        let catchAll = try await findCatchAll(of: domain)
        guard let mailbox = catchAll.mailbox else {
            let inUse = try await addresses(in: names.main, catchAll: nil).inUse
            return DomainStatus(catchAll: catchAll, blocked: [], needsRenewal: false, blockedSenders: [], addressesInUse: inUse)
        }
        let state = try await state(of: names, domain: domain, mailbox: mailbox)
        return DomainStatus(
            catchAll: catchAll,
            blocked: state.blocked,
            needsRenewal: !state.incomplete.isEmpty || !state.leftovers.isEmpty,
            blockedSenders: Denylist(rawEntries: state.settings.senderDenylist ?? [], defaultDomain: nil).addresses,
            addressesInUse: state.addressesInUse
        )
    }

    /// Returns the domain's blocked addresses after the change, as confirmed by Migadu.
    func block(_ address: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            let state = try await state(of: names)
            guard !state.addressesInUse.contains(names.mainSpelling(of: address)) else {
                throw BlockingError.addressInUse(address)
            }
            try await changeDenylist(of: state) { $0.adding(names.spellings(of: address)) }
            return try await self.state(of: names).blocked
        }
    }

    /// Returns the domain's blocked addresses after the change, as confirmed by Migadu.
    func unblock(_ address: EmailAddress, in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            let state = try await state(of: names)
            let main = names.mainSpelling(of: address)
            try await removeOldBlock(main, state)
            try await changeDenylist(of: state) { $0.removing(names.spellings(of: main)) }

            let blocked = try await self.state(of: names).blocked
            guard !blocked.contains(main) else { throw BlockingError.notConfirmed }
            return blocked
        }
    }

    /// Puts every spelling of all blocked addresses on the domain's denylist. This replaces blocks from
    /// earlier versions, and completes blocks after an alias domain was added.
    ///
    /// Migadu needs a few minutes to apply a new entry. Old blocks are therefore only removed
    /// by a later call, when nothing is missing on the denylist any more.
    /// Returns the domain's blocked addresses after the change.
    func renewBlocks(in names: DomainNames) async throws -> Set<EmailAddress> {
        try await runAfterPreviousChange { [self] in
            let state = try await state(of: names)
            let missing = state.incomplete.flatMap(names.spellings)
            if missing.isEmpty {
                for address in state.leftovers {
                    // Read again each time, because every removal changes the mailbox's list.
                    try await removeOldBlock(address, try await self.state(of: names))
                }
            } else {
                try await changeDenylist(of: state) { $0.adding(missing) }
            }
            return try await self.state(of: names).blocked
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
        try await findCatchAll(of: api.domain(named: domain))
    }

    // MARK: - Reading

    private func findCatchAll(of domain: MigaduDomain) async throws -> CatchAll {
        let destinations = domain.catchAllDestinations
        guard let destination = destinations.first else { return .notConfigured }
        guard destinations.count == 1 else { return .severalDestinations(destinations) }
        guard let address = EmailAddress(destination, defaultDomain: domain.name) else { return .notAMailbox(destination) }

        let mailboxes = try await api.mailboxes(in: address.domain)
        return mailboxes.contains { $0.address == address } ? .mailbox(address) : .notAMailbox(destination)
    }

    private func state(of names: DomainNames) async throws -> State {
        let domain = try await api.domain(named: names.main)
        return try await state(of: names, domain: domain, mailbox: try await catchAllMailbox(of: domain))
    }

    private func catchAllMailbox(of domain: MigaduDomain) async throws -> EmailAddress {
        let catchAll = try await findCatchAll(of: domain)
        guard let mailbox = catchAll.mailbox else { throw BlockingError.catchAllNotReady(catchAll) }
        return mailbox
    }

    private func state(of names: DomainNames, domain: MigaduDomain, mailbox: EmailAddress) async throws -> State {
        async let settings = api.mailbox(mailbox)
        let found = try await addresses(in: names.main, catchAll: mailbox)
        return State(
            names: names, denylist: try denylist(of: domain), mailbox: mailbox, settings: try await settings,
            oldAliases: found.oldAliases, addressesInUse: found.inUse
        )
    }

    private func denylist(of domain: MigaduDomain) throws -> Denylist {
        guard let entries = domain.recipientDenylist else { throw MigaduError.unexpectedResponse }
        return Denylist(rawEntries: entries, defaultDomain: domain.name)
    }

    private func addresses(
        in domain: String, catchAll: EmailAddress?
    ) async throws -> (oldAliases: Set<EmailAddress>, inUse: Set<EmailAddress>) {
        async let mailboxes = api.mailboxes(in: domain)
        let aliases = try await api.aliases(in: domain)
        let oldAliases = Set(aliases.filter { alias in catchAll.map(alias.isBlock) ?? false }.map(\.address))
        let real = try await mailboxes.flatMap { [$0.address] + $0.identities }
        return (oldAliases, Set(real).union(aliases.map(\.address)).subtracting(oldAliases))
    }

    // MARK: - Changing

    private func changeDenylist(of state: State, _ change: (Denylist) -> Denylist) async throws {
        let wanted = change(state.denylist)
        guard wanted != state.denylist else { return }
        try await api.updateRecipientDenylist(wanted.rawEntries, ofDomain: state.names.main)

        let confirmed = try denylist(of: await api.domain(named: state.names.main))
        guard confirmed.hasSameEntries(as: wanted) else { throw BlockingError.notConfirmed }
    }

    /// Removes what earlier versions created for this address.
    private func removeOldBlock(_ address: EmailAddress, _ state: State) async throws {
        if state.oldAliases.contains(address) { try await api.deleteAlias(address) }

        let wanted = state.mailboxDenylist.removing(state.names.spellings(of: address))
        guard wanted != state.mailboxDenylist else { return }
        try await api.updateRecipientDenylist(wanted.rawEntries, of: state.mailbox)

        let confirmed = try await api.mailbox(state.mailbox).recipientDenylist
        guard Denylist(rawEntries: confirmed, defaultDomain: state.mailbox.domain).hasSameEntries(as: wanted) else {
            throw BlockingError.notConfirmed
        }
    }

    private func changeSenders(
        of names: DomainNames, _ change: @Sendable (Denylist) -> Denylist
    ) async throws -> Set<EmailAddress> {
        let mailbox = try await catchAllMailbox(of: api.domain(named: names.main))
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
        return Denylist(rawEntries: entries, defaultDomain: nil)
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
