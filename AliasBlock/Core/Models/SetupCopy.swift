import Foundation

/// Everything needed to set the app up again on a new iPhone, except the secrets.
///
/// The API key and the mailbox passwords must never be added here: this leaves the device
/// through iCloud or an iPhone backup.
struct SetupCopy: Codable, Equatable, Sendable {
    let accountID: UUID
    let accountEmail: String
    /// IMAP usernames by domain.
    let mailboxUsernames: [String: String]
    let settings: AppSettings
    let blockTimers: [BlockTimer]
    let savedAt: Date
}
