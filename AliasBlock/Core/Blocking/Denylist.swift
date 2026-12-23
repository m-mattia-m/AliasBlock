import Foundation

/// A mailbox's recipient or sender denylist, exactly as Migadu returned it.
///
/// Entries added in the Migadu admin panel are kept untouched, even ones this app does not understand.
struct Denylist: Equatable, Sendable {
    let rawEntries: [String]
    /// The mailbox's own domain. Used for recipients that have no "@". `nil` for senders,
    /// because an entry without "@" may be a whole domain there.
    let mailboxDomain: String?

    /// The blocked addresses of a domain, each in its main spelling.
    func addresses(in names: DomainNames) -> Set<EmailAddress> {
        Set(rawEntries.compactMap(address(for:)).filter(names.contains).map(names.mainSpelling))
    }

    /// Every entry that is an email address.
    var addresses: Set<EmailAddress> { Set(rawEntries.compactMap(address(for:))) }

    func contains(_ address: EmailAddress) -> Bool {
        rawEntries.contains { self.address(for: $0) == address }
    }

    func adding(_ addresses: [EmailAddress]) -> Denylist {
        let missing = addresses.filter { !contains($0) }.map(\.description)
        return Denylist(rawEntries: rawEntries + missing, mailboxDomain: mailboxDomain)
    }

    func removing(_ addresses: [EmailAddress]) -> Denylist {
        let kept = rawEntries.filter { entry in !addresses.contains { $0 == address(for: entry) } }
        return Denylist(rawEntries: kept, mailboxDomain: mailboxDomain)
    }

    /// Compares two lists, ignoring order and capitalisation.
    func hasSameEntries(as other: Denylist) -> Bool {
        Set(rawEntries.map(normalized)) == Set(other.rawEntries.map(normalized))
    }

    private func address(for entry: String) -> EmailAddress? {
        mailboxDomain.map { EmailAddress(entry, defaultDomain: $0) } ?? EmailAddress(entry)
    }

    private func normalized(_ entry: String) -> String {
        address(for: entry)?.description ?? entry.lowercased()
    }
}
