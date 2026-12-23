import Foundation

/// Everything the app last learned about one domain.
/// It is only a cache: all of it can be fetched from Migadu again.
struct DomainSnapshot: Codable, Hashable, Sendable {
    var names: DomainNames
    var catchAll: CatchAll
    /// In their main spelling, see `DomainNames`.
    var blocked: Set<EmailAddress>
    /// Blocked for every address of the domain.
    var blockedSenders: Set<EmailAddress>
    var activity: [AddressActivity]
    /// Domains found in the mail that may be alias domains, see `AddressScanner`.
    var possibleAliases: [String]
    /// When the blocked list was last confirmed by Migadu.
    var updatedAt: Date

    var domain: String { names.main }

    var entries: [AddressEntry] {
        let found = activity.map {
            AddressEntry(address: $0.address, status: blocked.contains(names.mainSpelling(of: $0.address)) ? .blocked : .active, activity: $0)
        }
        let withMail = Set(activity.map { names.mainSpelling(of: $0.address) })
        let withoutMail = blocked.subtracting(withMail).map {
            AddressEntry(address: $0, status: .blocked, activity: nil)
        }
        return found + withoutMail
    }
}
