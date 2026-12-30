import Foundation
import Observation

/// The addresses of all selected domains, with their current state.
///
/// Migadu decides what is blocked. Saved data is only shown until Migadu answers,
/// and nothing can be blocked or unblocked before that.
@MainActor @Observable
final class AddressBook {
    /// A domain found in the mail that is probably another name of `main`.
    struct AliasSuggestion: Hashable, Identifiable {
        let name: String
        let main: String
        var id: String { "\(main)/\(name)" }
    }

    enum StatusFilter: CaseIterable, Hashable { case all, active, blocked }

    let domains: [SelectedDomain]
    /// The selected domains with their alias domains.
    let domainNames: [DomainNames]
    private(set) var isRefreshing = false
    /// Why a domain could not be updated.
    private(set) var serverProblems: [String: String] = [:]
    /// Why the received mail of a domain could not be read.
    private(set) var mailProblems: [String: String] = [:]
    /// Why blocks that have ended could not be removed yet.
    private(set) var timerProblems: [String: String] = [:]
    /// Why incomplete blocks and blocks from earlier versions could not be renewed yet.
    private(set) var renewalProblems: [String: String] = [:]
    /// When blocks end, by address in its main spelling.
    private var timers: [EmailAddress: BlockTimer]
    /// Addresses that are being blocked or unblocked right now, in their main spelling.
    private var changing: Set<EmailAddress> = []
    /// Senders that are being blocked or unblocked right now.
    private var changingSenders: Set<EmailAddress> = []

    private var snapshots: [String: DomainSnapshot]
    /// Domains whose state Migadu confirmed since the app was opened.
    private var confirmedDomains: Set<String> = []
    /// Counts changes, so that a refresh started before a change can't undo it on screen.
    private var changeCounts: [String: Int] = [:]
    private var refreshTask: Task<Void, Never>?
    private var monthsOfMail: Int
    private var isStopped = false

    private let blocking: BlockingService
    private let scanner: AddressScanner
    private let credentials: any CredentialStore
    private let cache: any SnapshotCache
    /// Called after a blocking time was saved or removed.
    @ObservationIgnored var onTimersChanged: () -> Void = {}
    private let timerStore: any BlockTimerStore
    private let now: () -> Date

    init(api: any MigaduAPI, services: AppServices, settings: AppSettings, now: @escaping () -> Date = { .now }) {
        domains = settings.selectedDomains
        let domainNames = settings.selectedDomains.map(settings.names)
        self.domainNames = domainNames
        monthsOfMail = settings.monthsOfMail
        blocking = BlockingService(api: api)
        scanner = AddressScanner(reader: services.mailboxReader)
        credentials = services.credentials
        cache = services.cache
        timerStore = services.blockTimers
        self.now = now
        timers = Dictionary(services.blockTimers.load().map { ($0.address, $0) }) { $1 }
        let saved = services.cache.load().compactMap { snapshot in
            // The alias domains may have changed since the snapshot was saved.
            domainNames.first { $0.main == snapshot.domain }.map { names in
                var snapshot = snapshot
                snapshot.names = names
                return snapshot
            }
        }
        snapshots = Dictionary(saved.map { ($0.domain, $0) }) { $1 }
    }

    // MARK: - Reading

    func entries(
        domain: String? = nil,
        filter: StatusFilter = .all,
        search: String = "",
        order: AddressSortOrder = .newest
    ) -> [AddressEntry] {
        let search = search.trimmingCharacters(in: .whitespaces)
        let matching = snapshots.values
            .filter { domain == nil || $0.domain == domain }
            .flatMap(\.entries)
            .filter { entry in
                switch filter {
                case .all: true
                case .active: entry.status == .active
                case .blocked: entry.status == .blocked
                }
            }
            .filter { entry in
                search.isEmpty
                    || entry.address.description.localizedStandardContains(search)
                    || entry.activity?.lastSender.localizedStandardContains(search) == true
            }
        return order.sort(matching)
    }

    func entry(for address: EmailAddress) -> AddressEntry? {
        guard let names = names(for: address), let entries = snapshots[names.main]?.entries else { return nil }
        return entries.first { $0.address == address }
            ?? entries.first { names.mainSpelling(of: $0.address) == names.mainSpelling(of: address) }
    }

    /// The selected domain this address belongs to, directly or through an alias domain.
    func names(for address: EmailAddress) -> DomainNames? {
        domainNames.first { $0.contains(address) }
    }

    /// The same address on the domain's other names. Blocking always covers these too.
    func otherSpellings(of address: EmailAddress) -> [EmailAddress] {
        names(for: address)?.spellings(of: address).filter { $0 != address } ?? []
    }

    /// Probable alias domains that were not added yet.
    var aliasSuggestions: [AliasSuggestion] {
        let known = Set(domainNames.flatMap(\.all))
        return domainNames.flatMap { names in
            (snapshots[names.main]?.possibleAliases ?? [])
                .filter { !known.contains($0) }
                .map { AliasSuggestion(name: $0, main: names.main) }
        }
    }

    func isChanging(_ address: EmailAddress) -> Bool {
        changing.contains(mainSpelling(of: address))
    }

    /// The oldest confirmation among the domains that show saved data.
    var savedDataDate: Date? {
        snapshots.values.filter { !confirmedDomains.contains($0.domain) }.map(\.updatedAt).min()
    }

    /// Explains why this address can't be blocked or unblocked, or `nil` when it can.
    func reasonChangesAreUnavailable(for address: EmailAddress) -> String? {
        guard let domain = names(for: address)?.main else { return BlockingError.wrongDomain(address).localizedDescription }
        guard confirmedDomains.contains(domain), let snapshot = snapshots[domain] else {
            return serverProblems[domain] ?? String(localized: "Waiting for Migadu to confirm the current list.")
        }
        guard snapshot.catchAll.mailbox != nil else {
            return BlockingError.catchAllNotReady(snapshot.catchAll).localizedDescription
        }
        return nil
    }

    // MARK: - Refreshing

    func refresh(monthsOfMail: Int? = nil) async {
        if let monthsOfMail {
            // The running refresh reads a shorter period, so wait for it and start again.
            self.monthsOfMail = monthsOfMail
            await refreshTask?.value
        }
        if let refreshTask { return await refreshTask.value }

        // Runs in its own task, because SwiftUI may cancel a pull-to-refresh early.
        let task = Task {
            isRefreshing = true
            await withTaskGroup { group in
                for (domain, names) in zip(domains, domainNames) {
                    group.addTask { await self.refresh(domain, names) }
                }
            }
            isRefreshing = false
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    /// Ends all work before this object is replaced.
    func stop() {
        isStopped = true
        refreshTask?.cancel()
    }

    private func refresh(_ domain: SelectedDomain, _ names: DomainNames) async {
        let name = domain.name
        let changeCount = changeCounts[name, default: 0]
        let addressesInUse: Set<EmailAddress>
        do {
            let status = try await blocking.status(of: names)
            guard !isStopped else { return }
            addressesInUse = status.addressesInUse
            let changedMeanwhile = changeCounts[name, default: 0] != changeCount
            snapshots[name] = DomainSnapshot(
                names: names,
                catchAll: status.catchAll,
                blocked: changedMeanwhile ? (snapshots[name]?.blocked ?? status.blocked) : status.blocked,
                blockedSenders: changedMeanwhile ? (snapshots[name]?.blockedSenders ?? status.blockedSenders) : status.blockedSenders,
                activity: snapshots[name]?.activity ?? [],
                possibleAliases: snapshots[name]?.possibleAliases ?? [],
                updatedAt: .now
            )
            confirmedDomains.insert(name)
            serverProblems[name] = nil
            saveToCache()
            if !changedMeanwhile { forgetTimersOfUnblockedAddresses(in: names) }
            await endBlocks(in: names)
            if status.needsRenewal { await renewBlocks(in: names) } else { renewalProblems[name] = nil }
            guard !isStopped else { return }
        } catch {
            guard !isStopped else { return }
            confirmedDomains.remove(name)
            serverProblems[name] = error.localizedDescription
            return
        }

        do {
            guard let login = try credentials.mailboxLogin(for: domain) else { return mailProblems[name] = nil }
            let since = Calendar.current.date(byAdding: .month, value: -monthsOfMail, to: .now) ?? .distantPast
            let found = try await scanner.scan(names: names, login: login, since: since, ignoring: addressesInUse)
            guard !isStopped else { return }
            snapshots[name]?.activity = found.activity
            snapshots[name]?.possibleAliases = found.possibleAliases
            mailProblems[name] = nil
            saveToCache()
        } catch {
            guard !isStopped else { return }
            mailProblems[name] = error.localizedDescription
        }
    }

    // MARK: - Blocking

    func block(_ address: EmailAddress, for duration: BlockDuration = .forever) async throws {
        try await block(address, timer: BlockTimer(address: mainSpelling(of: address), duration: duration, start: now()))
    }

    /// Blocks with an existing timer, so that Undo keeps the original end date.
    func block(_ address: EmailAddress, timer: BlockTimer?) async throws {
        try await change(address, timer: timer) { try await self.blocking.block(address, in: $0) }
    }

    func unblock(_ address: EmailAddress) async throws {
        try await change(address, timer: nil) { try await self.blocking.unblock(address, in: $0) }
    }

    // MARK: - Blocking senders

    func blockedSenders(in domain: String) -> [EmailAddress] {
        (snapshots[domain]?.blockedSenders ?? []).sorted()
    }

    /// Whether mail from this sender to this address is blocked.
    func isSenderBlocked(_ sender: EmailAddress, for address: EmailAddress) -> Bool {
        names(for: address).flatMap { snapshots[$0.main]?.blockedSenders.contains(sender) } ?? false
    }

    func isChangingSender(_ sender: EmailAddress) -> Bool { changingSenders.contains(sender) }

    /// Blocks the sender for every address of the domain. `domain` is its main name.
    func blockSender(_ sender: EmailAddress, in domain: String) async throws {
        try await changeSender(sender, in: domain) { try await self.blocking.blockSender(sender, in: $0) }
    }

    func unblockSender(_ sender: EmailAddress, in domain: String) async throws {
        try await changeSender(sender, in: domain) { try await self.blocking.unblockSender(sender, in: $0) }
    }

    private func changeSender(
        _ sender: EmailAddress, in domain: String, _ work: (DomainNames) async throws -> Set<EmailAddress>
    ) async throws {
        guard let names = domainNames.first(where: { $0.main == domain }) else { return }
        changingSenders.insert(sender)
        defer { changingSenders.remove(sender) }

        do {
            let senders = try await work(names)
            changeCounts[domain, default: 0] += 1
            snapshots[domain]?.blockedSenders = senders
            if !isStopped { saveToCache() }
        } catch let error as BlockingError where error != .notConfirmed {
            throw error
        } catch {
            // The change may or may not have arrived, so ask Migadu for the real state.
            confirmedDomains.remove(domain)
            Task { await refresh() }
            throw error
        }
    }

    // MARK: - Blocking times

    /// `nil` when the address is not blocked or the block never ends.
    func blockTimer(for address: EmailAddress) -> BlockTimer? { timers[mainSpelling(of: address)] }

    /// Starts a new blocking time, counted from now, for an address that is already blocked.
    func setBlockDuration(_ duration: BlockDuration, for address: EmailAddress) {
        let address = mainSpelling(of: address)
        setTimer(BlockTimer(address: address, duration: duration, start: now()), for: address)
    }

    /// Unblocks addresses whose blocking time is over. Without background work this happens on a refresh.
    private func endBlocks(in names: DomainNames) async {
        timerProblems[names.main] = nil
        let addresses = timers.values.filter { $0.address.domain == names.main }.sorted { $0.endsAt < $1.endsAt }.map(\.address)
        for address in addresses {
            // Checked for each address, because the user may have changed the time in the meantime.
            guard !isStopped, let timer = timers[address], timer.endsAt <= now() else { continue }
            do {
                let blocked = try await blocking.unblock(address, in: names)
                guard !isStopped else { return }
                changeCounts[names.main, default: 0] += 1
                snapshots[names.main]?.blocked = blocked
                setTimer(nil, for: address)
                saveToCache()
            } catch {
                // The timer stays, so the next refresh tries again.
                timerProblems[names.main] = error.localizedDescription
                return
            }
        }
    }

    /// Incomplete blocks and blocks from earlier versions let some mail through, so every refresh repairs them.
    private func renewBlocks(in names: DomainNames) async {
        guard !isStopped else { return }
        do {
            let blocked = try await blocking.renewBlocks(in: names)
            guard !isStopped else { return }
            changeCounts[names.main, default: 0] += 1
            snapshots[names.main]?.blocked = blocked
            renewalProblems[names.main] = nil
            saveToCache()
        } catch {
            renewalProblems[names.main] = error.localizedDescription
        }
    }

    /// An address that was unblocked elsewhere may be blocked again later. An old timer must not end that block.
    private func forgetTimersOfUnblockedAddresses(in names: DomainNames) {
        let blocked = snapshots[names.main]?.blocked ?? []
        for address in timers.keys where address.domain == names.main && !blocked.contains(address) {
            setTimer(nil, for: address)
        }
    }

    private func setTimer(_ timer: BlockTimer?, for address: EmailAddress) {
        guard !isStopped else { return }
        timers[address] = timer
        timerStore.save(Array(timers.values))
        onTimersChanged()
    }

    private func mainSpelling(of address: EmailAddress) -> EmailAddress {
        names(for: address)?.mainSpelling(of: address) ?? address
    }

    private func change(_ address: EmailAddress, timer: BlockTimer?, _ work: (DomainNames) async throws -> Set<EmailAddress>) async throws {
        guard let names = names(for: address) else { throw BlockingError.wrongDomain(address) }
        let domain = names.main
        let mainSpelling = names.mainSpelling(of: address)
        changing.insert(mainSpelling)
        defer { changing.remove(mainSpelling) }

        do {
            let blocked = try await work(names)
            changeCounts[domain, default: 0] += 1
            snapshots[domain]?.blocked = blocked
            snapshots[domain]?.updatedAt = .now
            setTimer(timer, for: mainSpelling)
            if !isStopped { saveToCache() }
        } catch let error as BlockingError where error != .notConfirmed {
            // Refused before anything was sent, so the list on screen is still right.
            throw error
        } catch {
            // The change may or may not have arrived, so ask Migadu for the real state.
            // Keep the end date in case the block did arrive. Otherwise the refresh forgets it.
            if let timer { setTimer(timer, for: mainSpelling) }
            confirmedDomains.remove(domain)
            Task { await refresh() }
            throw error
        }
    }

    private func saveToCache() {
        cache.save(Array(snapshots.values))
    }
}
