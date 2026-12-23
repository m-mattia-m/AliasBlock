import Foundation
import Synchronization

/// Stores for demo mode, previews and tests. Nothing is written to the device.
final class InMemoryCredentialStore: CredentialStore {
    private struct Content {
        var account: MigaduAccount?
        var logins: [SelectedDomain: MailboxLogin] = [:]
    }
    private let content = Mutex(Content())

    func account() throws -> MigaduAccount? { content.withLock { $0.account } }
    func save(_ account: MigaduAccount) throws { content.withLock { $0.account = account } }
    func mailboxLogin(for domain: SelectedDomain) throws -> MailboxLogin? { content.withLock { $0.logins[domain] } }
    func save(_ login: MailboxLogin?, for domain: SelectedDomain) throws { content.withLock { $0.logins[domain] = login } }
    func deleteAll() throws { content.withLock { $0 = Content() } }
}

final class InMemorySettingsStore: SettingsStore {
    private let settings = Mutex<AppSettings?>(nil)

    func load() -> AppSettings? { settings.withLock { $0 } }
    func save(_ settings: AppSettings) { self.settings.withLock { $0 = settings } }
    func delete() { settings.withLock { $0 = nil } }
}

final class InMemorySnapshotCache: SnapshotCache {
    private let snapshots = Mutex<[DomainSnapshot]>([])

    func load() -> [DomainSnapshot] { snapshots.withLock { $0 } }
    func save(_ snapshots: [DomainSnapshot]) { self.snapshots.withLock { $0 = snapshots } }
    func delete() { snapshots.withLock { $0 = [] } }
}

final class InMemoryBlockTimerStore: BlockTimerStore {
    private let timers = Mutex<[BlockTimer]>([])

    func load() -> [BlockTimer] { timers.withLock { $0 } }
    func save(_ timers: [BlockTimer]) { self.timers.withLock { $0 = timers } }
}

final class InMemorySetupCopyStore: SetupCopyStore {
    private let copy = Mutex<SetupCopy?>(nil)

    func load() -> SetupCopy? { copy.withLock { $0 } }
    func save(_ copy: SetupCopy) -> Bool {
        self.copy.withLock { $0 = copy }
        return true
    }
    func delete() { copy.withLock { $0 = nil } }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

final class InMemorySharedDomainsStore: SharedDomainsStore {
    private let domains = Mutex<SharedDomains?>(nil)

    func load() -> SharedDomains? { domains.withLock { $0 } }
    func save(_ domains: SharedDomains?) { self.domains.withLock { $0 = domains } }
}
