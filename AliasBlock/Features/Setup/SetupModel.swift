import Foundation
import Observation

/// Collects the answers of the setup. Nothing is saved until the last step.
@MainActor @Observable
final class SetupModel {
    enum Step: Hashable { case account, domains, mailboxLogin(SelectedDomain), security }

    struct Result {
        let account: MigaduAccount
        let settings: AppSettings
        let logins: [SelectedDomain: MailboxLogin]
        let blockTimers: [BlockTimer]
    }

    var path: [Step] = []
    var email = ""
    var apiKey = ""
    var selectedNames: Set<String> = []
    var isAppLockEnabled = false
    private(set) var availableDomains: [String] = []

    /// A setup from another iPhone or an earlier installation that can be restored.
    private(set) var foundCopy: SetupCopy?
    /// The copy the user chose to restore.
    private var restored: SetupCopy?

    private let services: AppServices
    private var account: MigaduAccount?
    private var logins: [SelectedDomain: MailboxLogin] = [:]

    init(services: AppServices) { self.services = services }

    var canConnect: Bool { EmailAddress(email) != nil && !apiKey.trimmingCharacters(in: .whitespaces).isEmpty }

    private var selectedDomains: [SelectedDomain] {
        guard let account else { return [] }
        return selectedNames.sorted().map { SelectedDomain(accountID: account.id, name: $0) }
    }

    // MARK: - Restoring

    /// Looks for a copy now and whenever iCloud delivers one, which can take a moment on a new iPhone.
    func watchForCopies() async {
        findCopy()
        for await _ in services.cloudCopy.changes() { findCopy() }
    }

    func findCopy() {
        foundCopy = [services.cloudCopy.load(), services.localCopy.load()].compactMap(\.self).max { $0.savedAt < $1.savedAt }
    }

    /// Fills in everything except the API key and the passwords.
    func restore(_ copy: SetupCopy) {
        restored = copy
        email = copy.accountEmail
        selectedNames = Set(copy.settings.selectedDomains.map(\.name))
        isAppLockEnabled = copy.settings.isAppLockEnabled
        path.append(.account)
    }

    func startFresh() {
        if restored != nil {
            restored = nil
            email = ""
            selectedNames = []
            isAppLockEnabled = false
        }
        path.append(.account)
    }

    func savedUsername(for domain: SelectedDomain) -> String { restored?.mailboxUsernames[domain.name] ?? "" }

    // MARK: - Steps

    /// Step 1: check the account and load its domains.
    func connect() async throws {
        let account = MigaduAccount(
            id: restored?.accountID ?? UUID(),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: Secret(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
        )
        availableDomains = try await services.connect(account).domains().map(\.name).sorted()
        self.account = account
        logins = [:]
        selectedNames.formIntersection(availableDomains)
        // From here on the key is only kept in `account`, which never shows it.
        apiKey = ""
        path.append(.domains)
    }

    /// Step 2: continue with the first domain's mailbox login.
    func confirmDomains() {
        guard let first = selectedDomains.first else { return }
        logins = logins.filter { selectedDomains.contains($0.key) }
        path.append(.mailboxLogin(first))
    }

    /// Step 3, once per domain. Passing `nil` skips the domain.
    func setLogin(_ login: MailboxLogin?, for domain: SelectedDomain) async throws {
        if let login { try await services.mailboxReader.checkLogin(login) }
        logins[domain] = login
        let domains = selectedDomains
        if let index = domains.firstIndex(of: domain), index + 1 < domains.count {
            path.append(.mailboxLogin(domains[index + 1]))
        } else {
            path.append(.security)
        }
    }

    /// Step 4: everything the app needs to start.
    func result() -> Result? {
        guard let account else { return nil }
        var settings = restored?.settings ?? AppSettings()
        settings.selectedDomains = selectedDomains
        settings.isAppLockEnabled = isAppLockEnabled
        settings.aliasDomains = settings.aliasDomains.filter { selectedNames.contains($0.key) }
        return Result(account: account, settings: settings, logins: logins, blockTimers: restored?.blockTimers ?? [])
    }

    func catchAll(of domain: String) async throws -> CatchAll {
        guard let account else { return .notConfigured }
        return try await BlockingService(api: services.connect(account)).findCatchAll(of: domain)
    }
}
