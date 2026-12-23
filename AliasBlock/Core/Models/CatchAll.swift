import Foundation

/// Where a domain delivers mail for addresses that do not exist.
enum CatchAll: Codable, Hashable, Sendable {
    /// Exactly one mailbox receives the mail. This is the only state in which blocking works.
    case mailbox(EmailAddress)
    case notConfigured
    case severalDestinations([String])
    /// The destination is, for example, an alias or a mailbox that was deleted.
    case notAMailbox(String)

    var mailbox: EmailAddress? {
        if case .mailbox(let address) = self { address } else { nil }
    }
}
