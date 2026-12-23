import Testing
@testable import AliasBlock

/// The most important rules: existing blocks survive, and nothing is written after a failed read.
struct BlockingServiceTests {
    private let mailbox = EmailAddress("catchall@example.com")!
    private let shop = EmailAddress("shop@example.com")!

    private let domain = DomainNames(main: "example.com")
    private let withAlias = DomainNames(main: "example.com", aliases: ["e.example.net"])

    private func makeAPI(denylist: [String] = [], catchAll: [String] = ["catchall@example.com"]) -> DemoMigaduAPI {
        DemoMigaduAPI(
            domains: [MigaduDomain(name: "example.com", catchAllDestinations: catchAll)],
            mailboxes: [MigaduMailbox(address: mailbox, recipientDenylist: denylist)],
            aliases: [EmailAddress("info@example.com")!]
        )
    }

    @Test func blockingKeepsExistingEntriesExactlyAsTheyWere() async throws {
        let api = makeAPI(denylist: ["Old@Example.com", "spam-*@example.com", "not an address"])
        let blocked = try await BlockingService(api: api).block(shop, in: domain)
        #expect(blocked.contains(shop))
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["Old@Example.com", "spam-*@example.com", "not an address", "shop@example.com"])
    }

    @Test func blockingTwiceAddsOneEntry() async throws {
        let api = makeAPI(denylist: ["SHOP@example.com"])
        _ = try await BlockingService(api: api).block(shop, in: domain)
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["SHOP@example.com"])
    }

    @Test func unblockingRemovesOnlyThatAddress() async throws {
        let api = makeAPI(denylist: ["Shop@example.com", "other@example.com"])
        let blocked = try await BlockingService(api: api).unblock(shop, in: domain)
        #expect(blocked == [EmailAddress("other@example.com")!])
    }

    @Test func blockingCoversEveryDomainName() async throws {
        let api = makeAPI(denylist: ["old@example.com"])
        let service = BlockingService(api: api)
        let viaAlias = EmailAddress("shop@e.example.net")!

        #expect(try await service.block(viaAlias, in: withAlias) == [shop, EmailAddress("old@example.com")!])
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["old@example.com", "shop@example.com", "shop@e.example.net"])

        _ = try await service.unblock(shop, in: withAlias)
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["old@example.com"])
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
        #expect(try await api.mailbox(mailbox).recipientDenylist.count == 20)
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
        #expect(try await api.mailbox(mailbox).recipientDenylist == ["old@example.com", "shop@example.com"])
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
    func aliases(in domain: String) async throws -> [EmailAddress] { try await base.aliases(in: domain) }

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
