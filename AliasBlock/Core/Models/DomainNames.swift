import Foundation

/// A domain together with its alias domains.
///
/// Migadu rewrites mail for an alias domain to the same name on the main domain before it looks up
/// the mailbox. With "s.example.com" as an alias of "services.example.com", the addresses
/// taxi@s.example.com and taxi@services.example.com are therefore one address with two spellings.
/// See https://migadu.com/guides/domain_aliasing/
struct DomainNames: Codable, Hashable, Sendable {
    /// The domain as it appears in Migadu.
    let main: String
    let aliases: [String]

    init(main: String, aliases: [String] = []) {
        self.main = main.lowercased()
        self.aliases = aliases.map { $0.lowercased() }
    }

    var all: [String] { [main] + aliases }

    func contains(_ address: EmailAddress) -> Bool { all.contains(address.domain) }

    /// The spelling Migadu uses to deliver the mail.
    func mainSpelling(of address: EmailAddress) -> EmailAddress {
        contains(address) ? EmailAddress(localPart: address.localPart, domain: main) : address
    }

    /// Every spelling of the address, starting with the one on the main domain.
    func spellings(of address: EmailAddress) -> [EmailAddress] {
        contains(address) ? all.map { EmailAddress(localPart: address.localPart, domain: $0) } : [address]
    }
}
