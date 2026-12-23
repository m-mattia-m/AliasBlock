import Foundation

/// Everything the app needs from the outside world. `live` uses the real services, `demo` made-up data.
struct AppServices: Sendable {
    let credentials: any CredentialStore
    let settings: any SettingsStore
    let cache: any SnapshotCache
    let blockTimers: any BlockTimerStore
    var localCopy: any SetupCopyStore = InMemorySetupCopyStore()
    var cloudCopy: any SetupCopyStore = InMemorySetupCopyStore()
    /// Whether the app offers the iCloud copy.
    var isCloudAvailable = true
    let mailboxReader: any MailboxReader
    var dnsResolver: any DNSResolver = DemoDNSResolver()
    /// What the Safari and AutoFill extensions may see. Demo data never gets there.
    var sharedDomains: any SharedDomainsStore = InMemorySharedDomainsStore()
    let connect: @Sendable (MigaduAccount) -> any MigaduAPI
    let isDemo: Bool

    /// iCloud needs a paid Apple developer account. See "Turn on iCloud" in docs/development.md.
    private static let isSignedForCloud = false

    static let live = AppServices(
        credentials: KeychainCredentialStore(),
        settings: UserDefaultsSettingsStore(),
        cache: FileSnapshotCache(),
        blockTimers: UserDefaultsBlockTimerStore(),
        localCopy: LocalSetupCopyStore(),
        cloudCopy: isSignedForCloud ? CloudSetupCopyStore() : InMemorySetupCopyStore(),
        isCloudAvailable: isSignedForCloud,
        mailboxReader: IMAPMailboxReader(),
        dnsResolver: SystemDNSResolver(),
        sharedDomains: AppGroupDomainsStore(),
        connect: { MigaduClient(account: $0) },
        isDemo: false
    )

    /// A ready-to-use demo account with two domains.
    static func demo() -> AppServices {
        let api = DemoData.makeAPI()
        let services = AppServices(
            credentials: InMemoryCredentialStore(),
            settings: InMemorySettingsStore(),
            cache: InMemorySnapshotCache(),
            blockTimers: InMemoryBlockTimerStore(),
            isCloudAvailable: isSignedForCloud,
            mailboxReader: DemoData.makeReader(),
            connect: { _ in api },
            isDemo: true
        )
        let domains = ["apps.example.com", "shop.example.org"].map {
            SelectedDomain(accountID: DemoData.account.id, name: $0)
        }
        // The in-memory stores never throw.
        try? services.credentials.save(DemoData.account)
        for domain in domains {
            try? services.credentials.save(MailboxLogin(username: "reader@\(domain.name)", password: Secret("demo")), for: domain)
        }
        services.settings.save(AppSettings(selectedDomains: domains, aliasDomains: DemoData.aliasDomains))
        return services
    }
}
