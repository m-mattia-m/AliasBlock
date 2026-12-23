import Foundation
import Observation

/// The connected account with its settings and data. Shared by the three tabs.
@MainActor @Observable
final class Workspace {
    private(set) var settings: AppSettings
    private(set) var addressBook: AddressBook
    private(set) var health: HealthModel

    var isDemo: Bool { services.isDemo }
    var accountEmail: String { account.email }
    var domains: [SelectedDomain] { settings.selectedDomains }

    /// All selected domains and their alias domains.
    var allNames: [String] { settings.selectedDomains.flatMap { settings.names(of: $0).all } }

    /// Selected first when suggesting or typing an address. Falls back to the first domain
    /// when the chosen one was removed.
    var defaultDomain: String {
        settings.defaultDomain.flatMap { allNames.contains($0) ? $0 : nil } ?? allNames.first ?? ""
    }

    private let services: AppServices
    private var account: MigaduAccount
    private var api: any MigaduAPI

    init(services: AppServices, account: MigaduAccount, settings: AppSettings) {
        self.services = services
        self.account = account
        self.settings = settings
        let api = services.connect(account)
        self.api = api
        addressBook = AddressBook(api: api, services: services, settings: settings)
        health = HealthModel(api: api, services: services, settings: settings)
        addressBook.onTimersChanged = { [weak self] in self?.saveCopies() }
        shareDomains()
        saveCopies()
    }

    // MARK: - Changing settings

    func setAppLock(_ isEnabled: Bool) {
        settings.isAppLockEnabled = isEnabled
        saveSettings()
    }

    func setSortOrder(_ order: AddressSortOrder) {
        settings.sortOrder = order
        saveSettings()
    }

    func setDefaultBlockDuration(_ duration: BlockDuration) {
        settings.defaultBlockDuration = duration
        saveSettings()
    }

    func setDefaultDomain(_ name: String) {
        settings.defaultDomain = name
        saveSettings()
    }

    func loadOlderMail() async {
        settings.monthsOfMail += 12
        saveSettings()
        await addressBook.refresh(monthsOfMail: settings.monthsOfMail)
    }

    func allDomainNames() async throws -> [String] {
        try await api.domains().map(\.name).sorted()
    }

    func catchAll(of domain: String) async throws -> CatchAll {
        try await BlockingService(api: api).findCatchAll(of: domain)
    }

    func selectDomains(_ names: Set<String>) throws {
        for removed in domains where !names.contains(removed.name) {
            try services.credentials.save(nil, for: removed)
        }
        settings.selectedDomains = names.sorted().map { SelectedDomain(accountID: account.id, name: $0) }
        settings.aliasDomains = settings.aliasDomains.filter { names.contains($0.key) }
        saveSettings()
        reload()
    }

    /// Tells the app that Migadu treats `text` as another name of `domain`. Nothing changes in Migadu.
    func addAliasDomain(_ text: String, to domain: SelectedDomain) throws {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "@"))).lowercased()
        guard EmailAddress("name@\(name)") != nil else { throw WorkspaceError.notADomain }
        guard !allNames.contains(name) else { throw WorkspaceError.domainAlreadyUsed(name) }
        settings.aliasDomains[domain.name, default: []].append(name)
        saveSettings()
        reload()
    }

    /// Suggestions to show above the address list.
    var newAliasSuggestions: [AddressBook.AliasSuggestion] {
        addressBook.aliasSuggestions.filter { !settings.ignoredAliasDomains.contains($0.name) }
    }

    func accept(_ suggestion: AddressBook.AliasSuggestion) throws {
        guard let domain = domains.first(where: { $0.name == suggestion.main }) else { return }
        try addAliasDomain(suggestion.name, to: domain)
    }

    func ignore(_ suggestion: AddressBook.AliasSuggestion) {
        settings.ignoredAliasDomains.append(suggestion.name)
        saveSettings()
    }

    func removeAliasDomain(_ name: String, from domain: SelectedDomain) {
        settings.aliasDomains[domain.name]?.removeAll { $0 == name }
        saveSettings()
        reload()
    }

    /// Checks the new credentials with Migadu before replacing the old ones.
    func replaceAccount(email: String, apiKey: String) async throws {
        let new = MigaduAccount(id: account.id, email: email, apiKey: Secret(apiKey))
        let newAPI = services.connect(new)
        let available = Set(try await newAPI.domains().map(\.name))
        guard domains.allSatisfy({ available.contains($0.name) }) else { throw WorkspaceError.domainsMissing }
        try services.credentials.save(new)
        account = new
        api = newAPI
        saveCopies()
        reload()
    }

    func hasMailboxLogin(for domain: SelectedDomain) -> Bool {
        (try? services.credentials.mailboxLogin(for: domain)) != nil
    }

    /// Checks the login with the mail server before saving it.
    func saveMailboxLogin(_ login: MailboxLogin, for domain: SelectedDomain) async throws {
        try await services.mailboxReader.checkLogin(login)
        try services.credentials.save(login, for: domain)
        saveCopies()
        reload()
    }

    func removeMailboxLogin(for domain: SelectedDomain) throws {
        try services.credentials.save(nil, for: domain)
        saveCopies()
        services.cache.delete()
        reload()
    }

    func clearCache() {
        services.cache.delete()
        reload()
    }

    func deleteLocalData() throws {
        addressBook.stop()
        try services.credentials.deleteAll()
        services.settings.delete()
        services.blockTimers.save([])
        // The iCloud copy stays, so that the user can restore it. Turning the option off deletes it.
        services.localCopy.delete()
        services.sharedDomains.save(nil)
        services.cache.delete()
    }

    // MARK: - Copies for a new iPhone

    var isCloudAvailable: Bool { services.isCloudAvailable }

    /// Turning it off deletes the copy from iCloud.
    func setCloudCopy(_ isEnabled: Bool) throws {
        settings.isCloudCopyEnabled = isEnabled
        if !isEnabled {
            services.cloudCopy.delete()
        } else if !services.cloudCopy.save(makeCopy()) {
            settings.isCloudCopyEnabled = false
            throw WorkspaceError.cloudUnavailable
        }
        saveSettings()
    }

    private func saveSettings() {
        services.settings.save(settings)
        shareDomains()
        saveCopies()
    }

    private func shareDomains() {
        services.sharedDomains.save(allNames.isEmpty ? nil : SharedDomains(names: allNames, defaultName: defaultDomain))
    }

    private func saveCopies() {
        let copy = makeCopy()
        services.localCopy.save(copy)
        if settings.isCloudCopyEnabled { services.cloudCopy.save(copy) }
    }

    private func makeCopy() -> SetupCopy {
        let usernames = domains.compactMap { domain in
            (try? services.credentials.mailboxLogin(for: domain)).map { (domain.name, $0.username) }
        }
        return SetupCopy(
            accountID: account.id,
            accountEmail: account.email,
            mailboxUsernames: Dictionary(usernames) { $1 },
            settings: settings,
            blockTimers: services.blockTimers.load(),
            savedAt: .now
        )
    }

    private func reload() {
        addressBook.stop()
        addressBook = AddressBook(api: api, services: services, settings: settings)
        addressBook.onTimersChanged = { [weak self] in self?.saveCopies() }
        health = HealthModel(api: api, services: services, settings: settings)
    }
}

enum WorkspaceError: LocalizedError {
    case domainsMissing
    case notADomain
    case cloudUnavailable
    case domainAlreadyUsed(String)

    var errorDescription: String? {
        switch self {
        case .domainsMissing: String(localized: "This API key can't access all of your selected domains. Remove those domains first.")
        case .notADomain: String(localized: "Enter a domain such as a.example.com.")
        case .cloudUnavailable: String(localized: "iCloud is not available. Check in iOS Settings that you are signed in to iCloud.")
        case .domainAlreadyUsed(let name): String(localized: "\(name) is already in the app.")
        }
    }
}
