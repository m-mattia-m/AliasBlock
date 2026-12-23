import Foundation

/// Returns made-up messages. Only the ones for the login's own domain are returned.
struct DemoMailboxReader: MailboxReader {
    var messages: [ReceivedMessage] = []
    /// Alias domains that deliver to another domain's mailbox, as Migadu does it.
    var aliasDomains: [String: String] = [:]
    var failure: MailboxReaderError?

    func checkLogin(_ login: MailboxLogin) async throws {
        if let failure { throw failure }
    }

    func messages(for login: MailboxLogin, since: Date) async throws -> [ReceivedMessage] {
        if let failure { throw failure }
        let domain = EmailAddress(login.username)?.domain
        return messages.filter { message in
            message.date >= since && message.recipients.contains { (aliasDomains[$0.domain] ?? $0.domain) == domain }
        }
    }
}
