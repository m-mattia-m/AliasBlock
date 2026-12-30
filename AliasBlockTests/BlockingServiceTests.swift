import Testing
@testable import AliasBlock

/// The most important rules: existing blocks survive, and nothing is written after a failed read.
struct BlockingServiceTests {
    private let mailbox = EmailAddress("catchall@example.com")!
    private let shop = EmailAddress("shop@example.com")!

    private let domain = DomainNames(main: "example.com")
    private let withAlias = DomainNames(main: "example.com", aliases: ["e.example.net"])

    /// `denylist` is the domain's list. `oldDenylist` belongs to the mailbox and was used by earlier versions.
    private func makeAPI(
        denylist: [String]? = [], oldDenylist: [String] = [],
        catchAll: [String] = ["catchall@example.com"], aliases: [MigaduAlias]? = nil
    ) -> DemoMigaduAPI {
        DemoMigaduAPI(
            domains: [MigaduDomain(name: "example.com", catchAllDestinations: catchAll, recipientDenylist: denylist)],
            mailboxes: [MigaduMailbox(address: mailbox, recipientDenylist: oldDenylist)],
            aliases: aliases ?? [info]
        )
    }

    private func denylist(_ api: DemoMigaduAPI) async throws -> [String]? { try await api.domain(named: "example.com").recipientDenylist }
    private func aliases(_ api: DemoMigaduAPI) async throws -> [MigaduAlias] { try await api.aliases(in: "example.com") }
    private var info: MigaduAlias { MigaduAlias(address: EmailAddress("info@example.com")!, destinations: ["catchall@example.com"]) }
    private var oldShopBlock: MigaduAlias { MigaduAlias(address: shop, destinations: ["catchall@example.com"], isInternal: true) }

    @Test func blockingAddsOneEntryAndKeepsTheOthers() async throws {
        let api = makeAPI(denylist: ["Old@example.com", "x@other.example"])
        let service = BlockingService(api: api)
        #expect(try await service.block(shop, in: domain).contains(shop))
        _ = try await service.block(shop, in: domain)
        #expect(try await denylist(api) == ["Old@example.com", "x@other.example", "shop@example.com"])
        #expect(try await aliases(api) == [info])
    }

    @Test func unblockingRemovesOnlyThatAddress() async throws {
        let api = makeAPI(denylist: ["Shop@example.com", "other@example.com"])
        #expect(try await BlockingService(api: api).unblock(shop, in: domain) == [EmailAddress("other@example.com")!])
        #expect(try await denylist(api) == ["other@example.com"])
    }

    /// Migadu compares the address as it was sent, so the alias domain needs its own entry.
    @Test(arguments: ["shop@example.com", "shop@e.example.net"])
    func blocksAndUnblocksEverySpelling(text: String) async throws {
        let api = makeAPI()
        let service = BlockingService(api: api)
        #expect(try await service.block(EmailAddress(text)!, in: withAlias) == [shop])
        #expect(try await denylist(api) == ["shop@example.com", "shop@e.example.net"])
        #expect(try await service.status(of: withAlias).needsRenewal == false)
        #expect(try await service.unblock(EmailAddress(text)!, in: withAlias).isEmpty)
        #expect(try await denylist(api) == [])
    }

    /// Old blocks are deleted, so the user's own aliases must never look like one.
    @Test(arguments: [
        MigaduAlias(address: EmailAddress("team@example.com")!, destinations: ["catchall@example.com"]),
        MigaduAlias(address: EmailAddress("team@example.com")!, destinations: ["boss@example.com"], isInternal: true),
        MigaduAlias(address: EmailAddress("team@example.com")!, destinations: ["catchall@example.com", "boss@example.com"], isInternal: true),
    ])
    func neverTouchesOtherAliases(own: MigaduAlias) async throws {
        let api = makeAPI(aliases: [own])
        let service = BlockingService(api: api)
        #expect(try await service.status(of: domain).blocked.isEmpty)
        await #expect(throws: BlockingError.addressInUse(own.address)) { try await service.block(own.address, in: domain) }
        _ = try await service.unblock(own.address, in: domain)
        _ = try await service.renewBlocks(in: domain)
        #expect(try await aliases(api) == [own])
    }

    /// Migadu needs a few minutes to apply an entry, so the old block stays until the next refresh.
    @Test func replacesOldBlocksInTwoSteps() async throws {
        let other = ["spam-*@example.com", "info@example.com", "x@other.example"]
        let api = makeAPI(oldDenylist: ["Forum@example.com"] + other, aliases: [info, oldShopBlock])
        let service = BlockingService(api: api)
        let forum = EmailAddress("forum@example.com")!
        #expect(try await service.status(of: withAlias).needsRenewal)

        #expect(try await service.renewBlocks(in: withAlias).isSuperset(of: [shop, forum]))
        #expect(try await denylist(api) == ["forum@example.com", "forum@e.example.net", "shop@example.com", "shop@e.example.net"])
        #expect(try await aliases(api) == [info, oldShopBlock])
        #expect(try await service.status(of: withAlias).needsRenewal)

        #expect(try await service.renewBlocks(in: withAlias).isSuperset(of: [shop, forum]))
        #expect(try await aliases(api) == [info])
        #expect(try await api.mailbox(mailbox).recipientDenylist == other)
        #expect(try await service.status(of: withAlias).needsRenewal == false)
    }

    @Test func keepsTheOldBlockWhenTheNewOneIsNotConfirmed() async throws {
        let base = makeAPI(oldDenylist: ["shop@example.com"], aliases: [oldShopBlock])
        let api = UnreliableAPI(base: base, ignoresWrites: true)
        await #expect(throws: BlockingError.notConfirmed) { try await BlockingService(api: api).renewBlocks(in: domain) }
        #expect(await api.writeCount == 1)
        #expect(try await aliases(base) == [oldShopBlock])
        #expect(try await base.mailbox(mailbox).recipientDenylist == ["shop@example.com"])
    }

    @Test func unblockingAlsoRemovesOldBlocks() async throws {
        let api = makeAPI(denylist: ["shop@example.com"], oldDenylist: ["shop@example.com", "x@other.example"], aliases: [info, oldShopBlock])
        #expect(try await BlockingService(api: api).unblock(shop, in: domain).isEmpty)
        #expect(try await denylist(api) == [])
        #expect(try await aliases(api) == [info])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["x@other.example"])
    }

    /// For example an entry from the admin panel, or a block from before the alias domain was added.
    @Test func completesABlockWithAMissingSpelling() async throws {
        let api = makeAPI(denylist: ["shop@e.example.net"])
        let service = BlockingService(api: api)
        #expect(try await service.status(of: withAlias).blocked == [shop])
        #expect(try await service.renewBlocks(in: withAlias) == [shop])
        #expect(try await denylist(api) == ["shop@e.example.net", "shop@example.com"])
    }

    /// Treating a missing list as empty would delete all existing blocks.
    @Test func neverChangesADenylistItCouldNotRead() async throws {
        let api = UnreliableAPI(base: makeAPI(denylist: nil))
        let service = BlockingService(api: api)
        await #expect(throws: MigaduError.unexpectedResponse) { try await service.block(shop, in: domain) }
        await #expect(throws: MigaduError.unexpectedResponse) { try await service.status(of: domain) }
        #expect(await api.writeCount == 0)
    }

    @Test func refusesARealMailboxOnAnAliasDomain() async throws {
        let address = EmailAddress("info@e.example.net")!
        await #expect(throws: BlockingError.addressInUse(address)) {
            try await BlockingService(api: makeAPI()).block(address, in: withAlias)
        }
    }

    @Test func simultaneousBlocksAreAllKept() async throws {
        let api = makeAPI()
        let service = BlockingService(api: api)
        try await withThrowingTaskGroup { group in
            for number in 1...20 {
                group.addTask { _ = try await service.block(EmailAddress("a\(number)@example.com")!, in: domain) }
            }
            try await group.waitForAll()
        }
        #expect(try await denylist(api)?.count == 20)
    }

    @Test func blockingASenderKeepsBothListsIntact() async throws {
        let news = EmailAddress("news@sender.example")!
        let api = DemoMigaduAPI(
            domains: [MigaduDomain(name: "example.com", catchAllDestinations: ["catchall@example.com"])],
            mailboxes: [MigaduMailbox(address: mailbox, recipientDenylist: ["old@example.com"], senderDenylist: ["Spam@bad.example", "bad.example"])]
        )
        let service = BlockingService(api: api)
        #expect(try await service.blockSender(news, in: domain) == [news, EmailAddress("spam@bad.example")!])
        #expect(try await api.mailbox(mailbox).senderDenylist == ["Spam@bad.example", "bad.example", "news@sender.example"])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["old@example.com"])

        _ = try await service.block(shop, in: domain)
        _ = try await service.unblockSender(news, in: domain)
        #expect(try await api.mailbox(mailbox).senderDenylist == ["Spam@bad.example", "bad.example"])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["old@example.com"])
    }

    @Test func neverChangesASenderListItCouldNotRead() async throws {
        let api = UnreliableAPI(base: DemoMigaduAPI(
            domains: [MigaduDomain(name: "example.com", catchAllDestinations: ["catchall@example.com"])],
            mailboxes: [MigaduMailbox(address: mailbox, recipientDenylist: [], senderDenylist: nil)]
        ))
        await #expect(throws: MigaduError.unexpectedResponse) { try await BlockingService(api: api).blockSender(shop, in: domain) }
        #expect(await api.writeCount == 0)
    }

    @Test func nothingIsWrittenWhenReadingFails() async throws {
        let api = UnreliableAPI(base: makeAPI(oldDenylist: ["old@example.com"]), failsReadingMailbox: true)
        await #expect(throws: MigaduError.unexpectedResponse) { try await BlockingService(api: api).block(shop, in: domain) }
        #expect(await api.writeCount == 0)
    }

    @Test func reportsAChangeThatMigaduDidNotKeep() async throws {
        let api = UnreliableAPI(base: makeAPI(), ignoresWrites: true)
        await #expect(throws: BlockingError.notConfirmed) { try await BlockingService(api: api).block(shop, in: domain) }
        #expect(await api.writeCount == 1)
    }

    @Test(arguments: ["catchall@example.com", "info@example.com"])
    func refusesRealMailboxesAndAliases(text: String) async throws {
        let address = EmailAddress(text)!
        await #expect(throws: BlockingError.addressInUse(address)) {
            try await BlockingService(api: makeAPI()).block(address, in: domain)
        }
    }

    @Test func needsExactlyOneCatchAllMailbox() async throws {
        let cases: [([String], CatchAll)] = [
            ([], .notConfigured),
            (["catchall"], .mailbox(mailbox)),
            (["info@example.com"], .notAMailbox("info@example.com")),
            (["catchall@example.com", "b@example.com"], .severalDestinations(["catchall@example.com", "b@example.com"])),
        ]
        for (destinations, expected) in cases {
            let service = BlockingService(api: makeAPI(catchAll: destinations))
            #expect(try await service.findCatchAll(of: "example.com") == expected)
            if expected.mailbox == nil {
                await #expect(throws: BlockingError.catchAllNotReady(expected)) { try await service.block(shop, in: domain) }
            }
        }
    }
}

/// Wraps the demo API and misbehaves on purpose.
actor UnreliableAPI: MigaduAPI {
    let base: DemoMigaduAPI
    let failsReadingMailbox: Bool
    let ignoresWrites: Bool
    private(set) var writeCount = 0

    init(base: DemoMigaduAPI, failsReadingMailbox: Bool = false, ignoresWrites: Bool = false) {
        self.base = base
        self.failsReadingMailbox = failsReadingMailbox
        self.ignoresWrites = ignoresWrites
    }

    func domains() async throws -> [MigaduDomain] { try await base.domains() }
    func domain(named name: String) async throws -> MigaduDomain { try await base.domain(named: name) }
    func diagnostics(for domain: String) async throws -> DiagnosticsReport { try await base.diagnostics(for: domain) }
    func mailboxes(in domain: String) async throws -> [MigaduMailboxSummary] { try await base.mailboxes(in: domain) }

    func aliases(in domain: String) async throws -> [MigaduAlias] { try await base.aliases(in: domain) }

    func updateRecipientDenylist(_ entries: [String], ofDomain domain: String) async throws {
        writeCount += 1
        if !ignoresWrites { try await base.updateRecipientDenylist(entries, ofDomain: domain) }
    }

    func deleteAlias(_ address: EmailAddress) async throws {
        writeCount += 1
        if !ignoresWrites { try await base.deleteAlias(address) }
    }

    func mailbox(_ address: EmailAddress) async throws -> MigaduMailbox {
        if failsReadingMailbox { throw MigaduError.unexpectedResponse }
        return try await base.mailbox(address)
    }

    func updateRecipientDenylist(_ entries: [String], of mailbox: EmailAddress) async throws {
        writeCount += 1
        if !ignoresWrites { try await base.updateRecipientDenylist(entries, of: mailbox) }
    }

    func updateSenderDenylist(_ entries: [String], of mailbox: EmailAddress) async throws {
        writeCount += 1
        if !ignoresWrites { try await base.updateSenderDenylist(entries, of: mailbox) }
    }
}
