import Foundation
import Testing
@testable import AliasBlock

@MainActor
struct AddressBookTests {
    private let music = EmailAddress("musicstream@apps.example.com")!

    private func makeBook(
        api: DemoMigaduAPI = DemoData.makeAPI(),
        reader: DemoMailboxReader = DemoData.makeReader(),
        cache: InMemorySnapshotCache = InMemorySnapshotCache(),
        timers: InMemoryBlockTimerStore = InMemoryBlockTimerStore(),
        now: @escaping () -> Date = { .now }
    ) throws -> AddressBook {
        let demo = AppServices.demo()
        let services = AppServices(
            credentials: demo.credentials, settings: demo.settings, cache: cache, blockTimers: timers,
            mailboxReader: reader, connect: { _ in api }, isDemo: true
        )
        return AddressBook(api: api, services: services, settings: try #require(demo.settings.load()), now: now)
    }

    @Test func combinesMailWithBlockedAddresses() async throws {
        let book = try makeBook()
        await book.refresh()
        #expect(book.entries().first?.address == music)
        #expect(book.entries(filter: .blocked).map(\.address.localPart) == ["freegames", "raffle", "old-forum"])
        #expect(book.entries(domain: "shop.example.org").count == 3)
        #expect(book.entries(search: "book club").map(\.address.localPart) == ["bookclub"])
        #expect(book.savedDataDate == nil)
    }

    @Test func blockAndUnblockUpdateTheList() async throws {
        let book = try makeBook()
        await book.refresh()
        try await book.block(music)
        #expect(book.entry(for: music)?.status == .blocked)
        try await book.unblock(music)
        #expect(book.entry(for: music)?.status == .active)
    }

    @Test func blockingASenderLeavesTheAddressActive() async throws {
        let api = DemoData.makeAPI()
        let book = try makeBook(api: api)
        let sender = EmailAddress("news@musicstream.example")!
        await book.refresh()
        try await book.blockSender(sender, in: "apps.example.com")
        #expect(book.isSenderBlocked(sender, for: music))
        #expect(!book.isSenderBlocked(sender, for: EmailAddress("officeshop@shop.example.org")!))
        #expect(book.entry(for: music)?.status == .active)

        let reopened = try makeBook(api: api)
        await reopened.refresh()
        #expect(reopened.blockedSenders(in: "apps.example.com").contains(sender))
        try await reopened.unblockSender(sender, in: "apps.example.com")
        #expect(!reopened.isSenderBlocked(sender, for: music))
    }

    @Test func showsSavedDataButNoChangesWhileOffline() async throws {
        let cache = InMemorySnapshotCache()
        await (try makeBook(cache: cache)).refresh()

        let api = DemoData.makeAPI()
        await api.fail(with: .offline)
        let book = try makeBook(api: api, cache: cache)
        await book.refresh()

        #expect(!book.entries().isEmpty)
        #expect(book.savedDataDate != nil)
        #expect(book.reasonChangesAreUnavailable(for: music) == MigaduError.offline.localizedDescription)
        await #expect(throws: MigaduError.offline) { try await book.block(music) }
        #expect(book.entry(for: music)?.status == .active)
    }

    @Test func blockingStillWorksWhenMailCannotBeRead() async throws {
        let book = try makeBook(reader: DemoMailboxReader(failure: .wrongCredentials))
        await book.refresh()
        #expect(book.mailProblems.count == 2)
        try await book.block(music)
        #expect(book.entry(for: music)?.status == .blocked)
    }

    @Test func picksUpChangesMadeInTheAdminPanel() async throws {
        let api = DemoData.makeAPI()
        let book = try makeBook(api: api)
        await book.refresh()
        try await api.updateRecipientDenylist([music.description, "musicstream@a.example.com"], ofDomain: "apps.example.com")
        await book.refresh()
        #expect(book.entry(for: music)?.status == .blocked)
        #expect(book.entry(for: EmailAddress("freegames@apps.example.com")!)?.status == .active)
    }

    @Test func renewsOldBlocksOnRefresh() async throws {
        let api = DemoData.makeAPI()
        let mailbox = EmailAddress("catchall@apps.example.com")!
        try await api.updateRecipientDenylist([music.description], of: mailbox)
        let book = try makeBook(api: api)
        await book.refresh()
        #expect(book.entry(for: music)?.status == .blocked)
        #expect(book.renewalProblems.isEmpty)
        let entries = try #require(try await api.domain(named: "apps.example.com").recipientDenylist)
        #expect(Set(entries).isSuperset(of: ["musicstream@apps.example.com", "musicstream@a.example.com", "freegames@apps.example.com"]))

        await book.refresh()
        #expect(book.entry(for: music)?.status == .blocked)
        #expect(try await api.mailbox(mailbox).recipientDenylist.isEmpty)
    }

    /// Blocked addresses come from Migadu, so deleting their mail must not hide them.
    @Test func showsBlockedAddressesWithAnEmptyMailbox() async throws {
        let book = try makeBook(reader: DemoMailboxReader(messages: []))
        await book.refresh()
        #expect(book.entries(filter: .active).isEmpty)
        #expect(book.entries(filter: .blocked).map(\.address.localPart) == ["freegames", "old-forum", "raffle"])
    }

    @Test func domainChangesAreSavedImmediately() throws {
        let services = AppServices.demo()
        let workspace = Workspace(services: services, account: DemoData.account, settings: try #require(services.settings.load()))
        let removed = try #require(workspace.domains.first { $0.name == "shop.example.org" })

        try workspace.selectDomains(["apps.example.com", "old.example.net"])

        #expect(services.settings.load()?.selectedDomains.map(\.name) == ["apps.example.com", "old.example.net"])
        #expect(workspace.addressBook.domains == workspace.domains)
        #expect(try services.credentials.mailboxLogin(for: removed) == nil)
    }

    @Test func blocksAndUnblocksAnAddressOnAnAliasDomain() async throws {
        let book = try makeBook()
        await book.refresh()
        let coffee = EmailAddress("coffeebar@a.example.com")!
        #expect(book.entries(search: "coffee").map(\.address) == [coffee])
        #expect(book.otherSpellings(of: coffee) == [EmailAddress("coffeebar@apps.example.com")!])

        try await book.block(coffee)
        #expect(book.entries(filter: .blocked, search: "coffee").map(\.address) == [coffee])
        try await book.unblock(coffee)
        #expect(book.entry(for: coffee)?.status == .active)
    }

    @Test func aliasDomainsAreCheckedAndSaved() throws {
        let services = AppServices.demo()
        let workspace = Workspace(services: services, account: DemoData.account, settings: try #require(services.settings.load()))
        let shop = try #require(workspace.domains.first { $0.name == "shop.example.org" })

        try workspace.addAliasDomain(" @S.example.org ", to: shop)
        #expect(services.settings.load()?.names(of: shop).aliases == ["s.example.org"])
        #expect(workspace.addressBook.names(for: EmailAddress("taxi@s.example.org")!)?.main == "shop.example.org")
        for invalid in ["", "nonsense", "a b.com", "apps.example.com", "s.example.org"] {
            #expect(throws: WorkspaceError.self) { try workspace.addAliasDomain(invalid, to: shop) }
        }

        workspace.removeAliasDomain("s.example.org", from: shop)
        #expect(services.settings.load()?.names(of: shop).aliases == [])
    }

    @Test func addingASuggestedAliasDomainShowsItsMail() async throws {
        let services = AppServices.demo()
        let workspace = Workspace(services: services, account: DemoData.account, settings: try #require(services.settings.load()))
        await workspace.addressBook.refresh()
        let suggestion = try #require(workspace.newAliasSuggestions.first)
        #expect(workspace.newAliasSuggestions == [.init(name: "s.example.org", main: "shop.example.org")])
        #expect(workspace.addressBook.entries(search: "taxi").isEmpty)

        workspace.ignore(suggestion)
        #expect(workspace.newAliasSuggestions.isEmpty)
        #expect(workspace.addressBook.aliasSuggestions == [suggestion])

        try workspace.accept(suggestion)
        await workspace.addressBook.refresh()
        #expect(workspace.addressBook.entries(search: "taxi").map(\.address.description) == ["taxi@s.example.org"])
        #expect(workspace.addressBook.aliasSuggestions.isEmpty)
    }

    @Test func sortsTheList() async throws {
        let book = try makeBook()
        await book.refresh()
        func names(_ order: AddressSortOrder) -> [String] {
            book.entries(domain: "apps.example.com", order: order).map(\.address.localPart)
        }
        #expect(names(.newest).first == "musicstream")
        #expect(names(.oldest).first == "cloudstorage")
        #expect(names(.mostMessages).prefix(3) == ["freegames", "bookclub", "musicstream"])
        #expect(names(.fewestMessages).prefix(2) == ["coffeebar", "traintickets"])
        #expect(names(.alphabetical) == names(.newest).sorted())
        #expect(names(.alphabeticalDescending) == names(.newest).sorted().reversed())
        // It is blocked and has no mail.
        for order in [AddressSortOrder.newest, .oldest, .mostMessages, .fewestMessages] { #expect(names(order).last == "old-forum") }
    }

    // MARK: - Timed blocks

    private let later = Date.now.addingTimeInterval(8 * 24 * 3600)

    @Test func endsABlockWhenItsTimeIsOver() async throws {
        let api = DemoData.makeAPI()
        let timers = InMemoryBlockTimerStore()
        let coffee = EmailAddress("coffeebar@a.example.com")!
        let book = try makeBook(api: api, timers: timers)
        await book.refresh()
        try await book.block(music, for: .week)
        try await book.block(coffee, for: .month)
        await book.refresh()
        #expect(book.entry(for: music)?.status == .blocked)

        // The app is opened again eight days later.
        let reopened = try makeBook(api: api, timers: timers, now: { [later] in later })
        await reopened.refresh()
        #expect(reopened.entry(for: music)?.status == .active)
        #expect(reopened.blockTimer(for: music) == nil)
        // A month is not over yet, and blocks without a timer never end.
        #expect(reopened.entry(for: coffee)?.status == .blocked)
        #expect(reopened.entry(for: EmailAddress("freegames@apps.example.com")!)?.status == .blocked)
        #expect(timers.load().map(\.duration) == [.month])
    }

    @Test func theTimeOfABlockCanBeChanged() async throws {
        let api = DemoData.makeAPI()
        let timers = InMemoryBlockTimerStore()
        let book = try makeBook(api: api, timers: timers)
        await book.refresh()
        try await book.block(music, for: .day)
        book.setBlockDuration(.forever, for: music)
        #expect(book.blockTimer(for: music) == nil)
        book.setBlockDuration(.year, for: music)

        let reopened = try makeBook(api: api, timers: timers, now: { [later] in later })
        await reopened.refresh()
        #expect(reopened.entry(for: music)?.status == .blocked)
        #expect(reopened.blockTimer(for: music)?.duration == .year)
    }

    /// Unblocked in the admin panel and later blocked there again: the old end date must not count.
    @Test func forgetsTheTimeOfAnAddressUnblockedElsewhere() async throws {
        let api = DemoData.makeAPI()
        let timers = InMemoryBlockTimerStore()
        let book = try makeBook(api: api, timers: timers)
        await book.refresh()
        try await book.block(music, for: .day)

        try await api.updateRecipientDenylist([], ofDomain: "apps.example.com")
        await book.refresh()
        #expect(timers.load().isEmpty)

        try await api.updateRecipientDenylist([music.description], ofDomain: "apps.example.com")
        let reopened = try makeBook(api: api, timers: timers, now: { [later] in later })
        await reopened.refresh()
        #expect(reopened.entry(for: music)?.status == .blocked)
    }

    @Test func triesAgainWhenABlockCouldNotBeEnded() async throws {
        let api = DemoData.makeAPI()
        let timers = InMemoryBlockTimerStore()
        let book = try makeBook(api: api, timers: timers)
        await book.refresh()
        try await book.block(music, for: .day)

        await api.fail(with: .offline)
        let reopened = try makeBook(api: api, timers: timers, now: { [later] in later })
        await reopened.refresh()
        #expect(timers.load().count == 1)

        await api.fail(with: nil)
        await reopened.refresh()
        #expect(reopened.entry(for: music)?.status == .active)
        #expect(timers.load().isEmpty)
    }

    @Test func undoKeepsTheOriginalEndDate() async throws {
        let book = try makeBook()
        await book.refresh()
        try await book.block(music, for: .week)
        let timer = try #require(book.blockTimer(for: music))
        try await book.unblock(music)
        #expect(book.blockTimer(for: music) == nil)
        try await book.block(music, timer: timer)
        #expect(book.blockTimer(for: music) == timer)
    }

    @Test func remembersSortOrderAndBlockingTime() throws {
        let services = AppServices.demo()
        let workspace = Workspace(services: services, account: DemoData.account, settings: try #require(services.settings.load()))
        workspace.setSortOrder(.mostMessages)
        #expect(workspace.settings.defaultBlockDuration == .forever)
        workspace.setDefaultBlockDuration(.month)
        let saved = try JSONEncoder().encode(services.settings.load())
        let loaded = try JSONDecoder().decode(AppSettings.self, from: saved)
        #expect(loaded.sortOrder == .mostMessages)
        #expect(loaded.defaultBlockDuration == .month)
    }

    @Test func remembersTheDefaultDomain() throws {
        let services = AppServices.demo()
        let workspace = Workspace(services: services, account: DemoData.account, settings: try #require(services.settings.load()))
        let apps = try #require(workspace.domains.first { $0.name == "apps.example.com" })
        #expect(workspace.defaultDomain == "apps.example.com")

        workspace.setDefaultDomain("a.example.com")
        #expect(workspace.defaultDomain == "a.example.com")
        #expect(services.settings.load()?.defaultDomain == "a.example.com")

        // A removed domain must not stay selected.
        workspace.removeAliasDomain("a.example.com", from: apps)
        #expect(workspace.defaultDomain == "apps.example.com")
    }

    /// An update of the app must not send the user back to the setup.
    @Test func loadsSettingsFromBeforeAliasDomains() throws {
        let domain = SelectedDomain(accountID: UUID(), name: "example.com")
        let old = try JSONEncoder().encode(OldSettings(selectedDomains: [domain], isAppLockEnabled: true, monthsOfMail: 24))
        let settings = try JSONDecoder().decode(AppSettings.self, from: old)
        #expect(settings == AppSettings(selectedDomains: [domain], isAppLockEnabled: true, monthsOfMail: 24))
    }

    private struct OldSettings: Encodable {
        let selectedDomains: [SelectedDomain]
        let isAppLockEnabled: Bool
        let monthsOfMail: Int
    }
}
