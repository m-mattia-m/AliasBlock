import Foundation
import Testing
@testable import AliasBlock

@MainActor
struct SetupTests {
    private func makeServices(reader: DemoMailboxReader = DemoMailboxReader()) -> AppServices {
        let api = DemoData.makeAPI()
        return AppServices(
            credentials: InMemoryCredentialStore(), settings: InMemorySettingsStore(), cache: InMemorySnapshotCache(), blockTimers: InMemoryBlockTimerStore(),
            mailboxReader: reader, connect: { _ in api }, isDemo: false
        )
    }

    @Test func savesEverythingOnlyAtTheEnd() async throws {
        let services = makeServices()
        let appState = AppState(services: services)
        let setup = SetupModel(services: services)
        setup.email = "me@example.com"
        setup.apiKey = "key"
        try await setup.connect()
        #expect(setup.apiKey.isEmpty)
        #expect(setup.availableDomains.count == 3)

        setup.selectedNames = ["apps.example.com", "shop.example.org"]
        setup.confirmDomains()
        guard case .mailboxLogin(let first) = setup.path.last else { Issue.record("Expected a login step"); return }
        let login = MailboxLogin(username: "reader@apps.example.com", password: Secret("pw"))
        try await setup.setLogin(login, for: first)
        guard case .mailboxLogin(let second) = setup.path.last else { Issue.record("Expected a login step"); return }
        try await setup.setLogin(nil, for: second)
        #expect(setup.path.last == .security)
        #expect(try services.credentials.account() == nil)

        let result = try #require(setup.result())
        #expect(!result.settings.isAppLockEnabled)
        try appState.finishSetup(result)
        #expect(try services.credentials.mailboxLogin(for: first) == login)
        #expect(try services.credentials.mailboxLogin(for: second) == nil)
        guard case .main = AppState(services: services).phase else { Issue.record("Expected the main screen after a restart"); return }

        try appState.signOut()
        #expect(try services.credentials.account() == nil)
        #expect(services.settings.load() == nil)
    }

    /// Old iPhone → iCloud → new iPhone, where only the secrets are entered again.
    @Test func restoresTheSetupOnANewIPhone() async throws {
        let cloud = InMemorySetupCopyStore()
        var old = makeServices()
        old.cloudCopy = cloud
        let account = MigaduAccount(email: "me@example.com", apiKey: Secret("secret-key"))
        let domain = SelectedDomain(accountID: account.id, name: "apps.example.com")
        let music = EmailAddress("musicstream@apps.example.com")!
        try old.credentials.save(account)
        try old.credentials.save(MailboxLogin(username: "reader@apps.example.com", password: Secret("secret-password")), for: domain)
        let workspace = Workspace(services: old, account: account, settings: AppSettings(selectedDomains: [domain]))
        #expect(cloud.load() == nil)

        try workspace.setCloudCopy(true)
        try workspace.addAliasDomain("a.example.com", to: domain)
        workspace.setSortOrder(.mostMessages)
        workspace.setDefaultBlockDuration(.week)
        await workspace.addressBook.refresh()
        try await workspace.addressBook.block(music, for: .month)

        let sent = String(decoding: try JSONEncoder().encode(cloud.load()), as: UTF8.self)
        #expect(sent.contains("me@example.com"))
        #expect(!sent.contains("secret"))

        var new = makeServices()
        new.cloudCopy = cloud
        let appState = AppState(services: new)
        let setup = SetupModel(services: new)
        setup.findCopy()
        setup.restore(try #require(setup.foundCopy))
        #expect(setup.email == "me@example.com")
        setup.apiKey = "new-key"
        try await setup.connect()
        #expect(setup.selectedNames == ["apps.example.com"])
        setup.confirmDomains()
        #expect(setup.savedUsername(for: domain) == "reader@apps.example.com")
        try await setup.setLogin(nil, for: domain)
        try appState.finishSetup(try #require(setup.result()))

        let settings = try #require(new.settings.load())
        #expect(settings == workspace.settings)
        #expect(new.blockTimers.load().map(\.address) == [music])
        #expect(new.blockTimers.load() == old.blockTimers.load())
    }

    @Test func turningOffICloudDeletesTheCopyButSigningOutKeepsIt() throws {
        let services = makeServices()
        let account = MigaduAccount(email: "me@example.com", apiKey: Secret("key"))
        let workspace = Workspace(services: services, account: account, settings: AppSettings())
        try workspace.setCloudCopy(true)
        try workspace.deleteLocalData()
        #expect(services.cloudCopy.load() != nil)
        #expect(services.localCopy.load() == nil)
        try workspace.setCloudCopy(false)
        #expect(services.cloudCopy.load() == nil)
    }

    /// A new iPhone set up from a backup has the settings, but not the Keychain.
    @Test func offersTheLocalCopyWhenOnlyTheKeychainIsMissing() throws {
        let services = makeServices()
        let account = MigaduAccount(email: "me@example.com", apiKey: Secret("key"))
        try services.credentials.save(account)
        services.settings.save(AppSettings(defaultDomain: "apps.example.com"))
        guard case .main = AppState(services: services).phase else { Issue.record("Expected the main screen"); return }

        try services.credentials.deleteAll()
        guard case .setup = AppState(services: services).phase else { Issue.record("Expected the setup"); return }
        let setup = SetupModel(services: services)
        setup.findCopy()
        #expect(setup.foundCopy?.settings.defaultDomain == "apps.example.com")
    }

    @Test func refusesAWrongMailboxLogin() async throws {
        let setup = SetupModel(services: makeServices(reader: DemoMailboxReader(failure: .wrongCredentials)))
        setup.email = "me@example.com"
        setup.apiKey = "key"
        try await setup.connect()
        setup.selectedNames = ["apps.example.com"]
        setup.confirmDomains()
        guard case .mailboxLogin(let domain) = setup.path.last else { Issue.record("Expected a login step"); return }
        await #expect(throws: MailboxReaderError.wrongCredentials) {
            try await setup.setLogin(MailboxLogin(username: "a@b.ch", password: Secret("x")), for: domain)
        }
        #expect(setup.path.last == .mailboxLogin(domain))
    }

    @Test func healthChecksTheRecordsOfAliasDomains() async {
        func check(_ resolver: DemoDNSResolver) async -> HealthCheck { await AliasDNSCheck(resolver: resolver).check("a.example.com") }
        #expect(await check(DemoDNSResolver()).result == .ok)
        #expect(await check(DemoDNSResolver(mailServers: [])).result == .failed)
        #expect(await check(DemoDNSResolver(mailServers: ["mx.other.example"])).result == .failed)
        #expect(await check(DemoDNSResolver(failure: .lookupFailed)).result == .unknown)

        // Mail can still arrive in these cases.
        #expect(await check(DemoDNSResolver(mailServers: ["aspmx1.migadu.com"])).result == .warning)
        let spf = "v=spf1 include:spf.migadu.com -all"
        for texts in [[], ["v=spf1 -all"], [spf, spf]] { #expect(await check(DemoDNSResolver(texts: texts)).result == .warning) }
        let both = await check(DemoDNSResolver(texts: [], hasDKIM: false))
        #expect(both.result == .warning)
        #expect(both.detail.contains("SPF, DKIM"))
    }

    @Test func showsTheLicenseOfEveryLibrary() {
        let licenses = LibraryLicense.all()
        #expect(licenses.count == 9)
        #expect(licenses.allSatisfy { $0.text.contains("Copyright") || $0.text.contains("Apache License") })
        #expect(licenses.contains { $0.name == "SwiftMail" })
    }

    @MainActor @Test func extensionsOnlyGetDomainNames() throws {
        let services = makeServices()
        let account = DemoData.account
        let domain = SelectedDomain(accountID: account.id, name: "apps.example.com")
        let workspace = Workspace(services: services, account: account, settings: AppSettings(selectedDomains: [domain]))
        #expect(services.sharedDomains.load() == SharedDomains(names: ["apps.example.com"], defaultName: "apps.example.com"))

        try workspace.addAliasDomain("a.example.com", to: domain)
        workspace.setDefaultDomain("a.example.com")
        #expect(services.sharedDomains.load() == SharedDomains(names: ["apps.example.com", "a.example.com"], defaultName: "a.example.com"))

        workspace.removeAliasDomain("a.example.com", from: domain)
        #expect(services.sharedDomains.load()?.defaultName == "apps.example.com")

        try workspace.deleteLocalData()
        #expect(services.sharedDomains.load() == nil)
    }

    @Test func readsBinaryDNSRecords() {
        let name: [UInt8] = [2] + Array("mx".utf8) + [6] + Array("migadu".utf8) + [3] + Array("com".utf8) + [0]
        #expect(DNSRecordType.cname.text(from: name) == "mx.migadu.com")
        #expect(DNSRecordType.mx.text(from: [0, 10] + name) == "mx.migadu.com")
        #expect(DNSRecordType.txt.text(from: [3] + Array("v=s".utf8) + [3] + Array("pf1".utf8)) == "v=spf1")
        #expect(DNSRecordType.txt.text(from: [200, 1]) == nil)
    }

    @Test func healthShowsMissingCatchAll() async {
        let checks = await HealthChecker(api: DemoData.makeAPI(), reader: DemoMailboxReader(), resolver: DemoDNSResolver()).check(domain: "old.example.net", login: nil)
        #expect(checks.first { $0.kind == .catchAll }?.result == .warning)
        #expect(checks.first { $0.kind == .dns }?.result == .ok)
        #expect(checks.first { $0.kind == .mailLogin }?.result == .warning)
    }

    @Test func keychainSavesReplacesAndDeletes() throws {
        let store = KeychainCredentialStore(service: "ch.mattiamueggler.aliasblock.tests")
        defer { try? store.deleteAll() }
        try store.deleteAll()
        #expect(try store.account() == nil)
        let account = MigaduAccount(email: "me@example.com", apiKey: Secret("one"))
        try store.save(account)
        let replaced = MigaduAccount(id: account.id, email: account.email, apiKey: Secret("two"))
        try store.save(replaced)
        #expect(try store.account() == replaced)
        try store.deleteAll()
        #expect(try store.account() == nil)
    }
}
