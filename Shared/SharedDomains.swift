import Foundation

/// The only data the extensions get from the app: domain names. Never logins, addresses or mail.
struct SharedDomains: Codable, Equatable, Sendable {
    /// Main domains and alias domains.
    let names: [String]
    let defaultName: String
}

protocol SharedDomainsStore: Sendable {
    func load() -> SharedDomains?
    /// `nil` removes the data.
    func save(_ domains: SharedDomains?)
}

/// Storage that the app and its extensions can both open.
struct AppGroupDomainsStore: SharedDomainsStore {
    private let key = "domains"
    private var defaults: UserDefaults? { UserDefaults(suiteName: "group.ch.mattiamueggler.aliasblock") }

    func load() -> SharedDomains? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(SharedDomains.self, from: $0) }
    }

    func save(_ domains: SharedDomains?) {
        defaults?.set(domains.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}
