import Foundation

/// The header fields the app needs from one received message. Message bodies are never read.
struct ReceivedMessage: Hashable, Sendable {
    let messageID: String?
    let recipients: Set<EmailAddress>
    /// The sender's name, or the address when there is no name.
    let sender: String
    var senderAddress = ""
    var subject = ""
    let date: Date
}

/// Reads message headers from a mailbox.
///
/// This hides the mail library from the rest of the app, so it can be replaced in one place.
protocol MailboxReader: Sendable {
    func checkLogin(_ login: MailboxLogin) async throws
    /// Returns messages from all folders except Sent and Drafts.
    func messages(for login: MailboxLogin, since: Date) async throws -> [ReceivedMessage]
}

enum MailboxReaderError: LocalizedError, Equatable {
    case wrongCredentials
    case offline
    case failed

    var errorDescription: String? {
        switch self {
        case .wrongCredentials: String(localized: "The mailbox login was not accepted. Check the username and password.")
        case .offline: String(localized: "The mail server can't be reached. Check your internet connection and try again.")
        case .failed: String(localized: "The mail server could not list the received mail.")
        }
    }
}
