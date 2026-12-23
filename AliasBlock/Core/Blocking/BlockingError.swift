import Foundation

enum BlockingError: LocalizedError, Equatable {
    case catchAllNotReady(CatchAll)
    /// The address belongs to a real mailbox, identity or alias.
    case addressInUse(EmailAddress)
    case wrongDomain(EmailAddress)
    /// The change was sent, but reading the list again did not show the expected result.
    case notConfirmed

    var errorDescription: String? {
        switch self {
        case .catchAllNotReady(.severalDestinations):
            String(localized: "This domain has several catch-all destinations. Blocking only works with exactly one mailbox.")
        case .catchAllNotReady(.notAMailbox(let destination)):
            String(localized: "The catch-all destination \(destination) is not a mailbox, so there is no denylist to change.")
        case .catchAllNotReady:
            String(localized: "This domain has no catch-all mailbox, so there is no denylist to change.")
        case .addressInUse(let address):
            String(localized: "\(address.description) is a real mailbox or alias in Migadu. It can't be blocked here.")
        case .wrongDomain(let address):
            String(localized: "\(address.domain) is not one of your selected domains.")
        case .notConfirmed:
            String(localized: "Migadu did not confirm the change. Refresh the list and check the address.")
        }
    }
}
