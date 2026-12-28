import Testing
@testable import AliasBlock

/// The most important rules: existing blocks survive, and nothing is written after a failed read.
struct BlockingServiceTests {
    private let mailbox = EmailAddress("catchall@example.com")!
    private let shop = EmailAddress("shop@example.com")!

    private let domain = DomainNames(main: "example.com")
    private let withAlias = DomainNames(main: "example.com", aliases: ["e.example.net"])

    private func makeAPI(denylist: [String] = [], catchAll: [String] = ["catchall@example.com"], aliases: [MigaduAlias]? = nil) -> DemoMigaduAPI {
        DemoMigaduAPI(
            domains: [MigaduDomain(name: "example.com", catchAllDestinations: catchAll)],
            mailboxes: [MigaduMailbox(address: mailbox, recipientDenylist: denylist)],
            aliases: aliases ?? [info]
        )
    }

    private func aliases(_ api: DemoMigaduAPI) async throws -> [MigaduAlias] { try await api.aliases(in: "example.com") }
    private var info: MigaduAlias { MigaduAlias(address: EmailAddress("info@example.com")!, destinations: ["catchall@example.com"]) }
    private var shopBlock: MigaduAlias { MigaduAlias(address: shop, destinations: ["catchall@example.com"], isInternal: true) }

    @Test func blockingCreatesOneInternalAlias() async throws {
        let api = makeAPI(denylist: ["spam-*@example.com"])
        let service = BlockingService(api: api)
        #expect(try await service.block(shop, in: domain).contains(shop))
        _ = try await service.block(shop, in: domain)
        #expect(try await aliases(api) == [info, shopBlock])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["spam-*@example.com"])
    }

    @Test func unblockingRemovesOnlyThatAddress() async throws {
        let api = makeAPI(denylist: ["Shop@example.com", "other@example.com"])
        let service = BlockingService(api: api)
        _ = try await service.block(shop, in: domain)
        #expect(try await service.unblock(shop, in: domain) == [EmailAddress("other@example.com")!])
        #expect(try await aliases(api) == [info])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["other@example.com"])
    }

    @Test func anAliasDomainIsBlockedOnTheMainDomain() async throws {
        let api = makeAPI()
        let service = BlockingService(api: api)
        #expect(try await service.block(EmailAddress("shop@e.example.net")!, in: withAlias) == [shop])
        #expect(try await aliases(api) == [info, shopBlock])
        #expect(try await service.unblock(shop, in: withAlias).isEmpty)
    }

    /// Unblocking deletes an alias, so the user's own aliases must never look like blocks.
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
        #expect(try await aliases(api) == [own])
    }

    @Test func movesOldBlocksAndKeepsOtherEntries() async throws {
        let api = makeAPI(denylist: ["Shop@example.com", "shop@e.example.net", "spam-*@example.com", "info@example.com", "x@other.example"])
        let service = BlockingService(api: api)
        #expect(try await service.status(of: withAlias).oldBlocks == [shop])
        #expect(try await service.moveOldBlocks(in: withAlias).contains(shop))
        #expect(try await aliases(api) == [info, shopBlock])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["spam-*@example.com", "info@example.com", "x@other.example"])
        #expect(try await service.status(of: withAlias).oldBlocks.isEmpty)
    }

    @Test func keepsTheOldBlockWhenTheAliasIsNotConfirmed() async throws {
        let base = makeAPI(denylist: ["shop@example.com"])
        let api = UnreliableAPI(base: base, ignoresWrites: true)
        await #expect(throws: BlockingError.notConfirmed) { try await BlockingService(api: api).moveOldBlocks(in: domain) }
        #expect(await api.writeCount == 1)
        #expect(try await base.mailbox(mailbox).recipientDenylist == ["shop@example.com"])
    }

    /// A normal alias would deliver the mail instead of refusing it.
    @Test func removesAnAliasThatMigaduDidNotMakeInternal() async throws {
        let base = makeAPI()
        let api = UnreliableAPI(base: base, forgetsInternal: true)
        await #expect(throws: BlockingError.notConfirmed) { try await BlockingService(api: api).block(shop, in: domain) }
        #expect(try await aliases(base) == [info])
    }

    @Test func refusesARealMailboxOnAnAliasDomain() async throws {
        let address = EmailAddress("info@e.example.net")!
        await #expect(throws: BlockingError.addressInUse(address)) {
            try await BlockingService(api: makeAPI()).block(address, in: withAlias)
        }
    }

    @Test func recognisesABlockWrittenWithTheAliasDomain() async throws {
        let api = makeAPI(denylist: ["shop@e.example.net"])
        #expect(try await BlockingService(api: api).status(of: withAlias).blocked == [shop])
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
        #expect(try await aliases(api).count == 21)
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
        let api = UnreliableAPI(base: makeAPI(denylist: ["old@example.com"]), failsReadingMailbox: true)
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
    let forgetsInternal: Bool
    private(set) var writeCount = 0

    init(base: DemoMigaduAPI, failsReadingMailbox: Bool = false, ignoresWrites: Bool = false, forgetsInternal: Bool = false) {
        self.base = base
        self.failsReadingMailbox = failsReadingMailbox
        self.ignoresWrites = ignoresWrites
        self.forgetsInternal = forgetsInternal
    }

    func domains() async throws -> [MigaduDomain] { try await base.domains() }
    func domain(named name: String) async throws -> MigaduDomain { try await base.domain(named: name) }
    func diagnostics(for domain: String) async throws -> DiagnosticsReport { try await base.diagnostics(for: domain) }
    func mailboxes(in domain: String) async throws -> [MigaduMailboxSummary] { try await base.mailboxes(in: domain) }

    func aliases(in domain: String) async throws -> [MigaduAlias] {
        let aliases = try await base.aliases(in: domain)
        return forgetsInternal ? aliases.map { MigaduAlias(address: $0.address, destinations: $0.destinations) } : aliases
    }

    func createInternalAlias(_ address: EmailAddress, destination: EmailAddress) async throws {
        writeCount += 1
        if !ignoresWrites { try await base.createInternalAlias(address, destination: destination) }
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
