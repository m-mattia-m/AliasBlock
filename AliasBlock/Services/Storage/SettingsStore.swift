import Foundation

/// Simple, non-secret settings.
struct AppSettings: Codable, Equatable, Sendable {
    var selectedDomains: [SelectedDomain] = []
    var isAppLockEnabled = false
    /// Whether a `SetupCopy` is kept in the user's iCloud.
    var isCloudCopyEnabled = false
    /// Used for a new block unless another time is chosen for the address.
    var defaultBlockDuration = BlockDuration.forever
    /// The order the address list starts with.
    var sortOrder = AddressSortOrder.newest
    /// How far back received mail is read. "Load older" adds another year.
    var monthsOfMail = 12
    /// Alias domains by main domain. Entered by the user, because Migadu's API does not list them.
    var aliasDomains: [String: [String]] = [:]
    /// Suggested alias domains the user declined. They are no longer shown above the list.
    var ignoredAliasDomains: [String] = []
    /// The domain or alias domain that is selected first for a new address. `nil` means the first one.
    var defaultDomain: String?

    func names(of domain: SelectedDomain) -> DomainNames {
        DomainNames(main: domain.name, aliases: aliasDomains[domain.name] ?? [])
    }
}

extension AppSettings {
    /// Settings saved by an older version may miss newer fields. They must still load.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        selectedDomains = try values.decodeIfPresent([SelectedDomain].self, forKey: .selectedDomains) ?? defaults.selectedDomains
        isAppLockEnabled = try values.decodeIfPresent(Bool.self, forKey: .isAppLockEnabled) ?? defaults.isAppLockEnabled
        defaultBlockDuration = (try? values.decode(BlockDuration.self, forKey: .defaultBlockDuration)) ?? defaults.defaultBlockDuration
        sortOrder = (try? values.decode(AddressSortOrder.self, forKey: .sortOrder)) ?? defaults.sortOrder
        isCloudCopyEnabled = try values.decodeIfPresent(Bool.self, forKey: .isCloudCopyEnabled) ?? defaults.isCloudCopyEnabled
        monthsOfMail = try values.decodeIfPresent(Int.self, forKey: .monthsOfMail) ?? defaults.monthsOfMail
        aliasDomains = try values.decodeIfPresent([String: [String]].self, forKey: .aliasDomains) ?? defaults.aliasDomains
        ignoredAliasDomains = try values.decodeIfPresent([String].self, forKey: .ignoredAliasDomains) ?? defaults.ignoredAliasDomains
        defaultDomain = try values.decodeIfPresent(String.self, forKey: .defaultDomain)
    }
}

protocol SettingsStore: Sendable {
    func load() -> AppSettings?
    func save(_ settings: AppSettings)
    func delete()
}

struct UserDefaultsSettingsStore: SettingsStore {
    private let key = "settings"

    func load() -> AppSettings? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }
    }

    func save(_ settings: AppSettings) {
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: key)
    }

    func delete() { UserDefaults.standard.removeObject(forKey: key) }
}
