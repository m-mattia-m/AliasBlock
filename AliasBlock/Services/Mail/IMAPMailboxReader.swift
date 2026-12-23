import Foundation
import SwiftMail

/// Reads headers over IMAP with SwiftMail. This is the only file that uses the library.
///
/// SwiftMail has its own `EmailAddress`, so this file writes `AliasBlock.EmailAddress` for the app's type.
struct IMAPMailboxReader: MailboxReader {
    /// Mail servers write the address a message was really delivered to into one of these headers.
    /// "To" is not enough, because newsletters and BCC mail often show another address there.
    static let deliveryHeaders = ["Delivered-To", "X-Original-To", "X-Envelope-To", "Envelope-To"]

    /// Large folders are read in several smaller requests.
    private static let batchSize = 500

    func checkLogin(_ login: MailboxLogin) async throws {
        try await withConnection(login) { _ in }
    }

    func messages(for login: MailboxLogin, since: Date) async throws -> [ReceivedMessage] {
        try await withConnection(login) { server in
            var messages: [ReceivedMessage] = []
            for folder in try await server.listMailboxes() where Self.shouldRead(folder.name, attributes: folder.attributes) {
                messages += try await Self.messages(in: folder.name, since: since, server)
            }
            return messages
        }
    }

    // MARK: - IMAP steps

    static func shouldRead(_ folder: String, attributes: Mailbox.Info.Attributes) -> Bool {
        guard attributes.isDisjoint(with: [.noSelect, .sent, .drafts]) else { return false }
        // Not every server marks its special folders, so check the usual names too.
        let name = folder.split(whereSeparator: { $0 == "/" || $0 == "." }).last?.lowercased() ?? ""
        return !["sent", "sent items", "sent messages", "sent mail", "drafts"].contains(name)
    }

    private static func messages(in folder: String, since: Date, _ server: IMAPServer) async throws -> [ReceivedMessage] {
        // "Examine" opens the folder read-only, so nothing can be marked as read.
        _ = try await server.examineMailbox(folder)
        let found: ExtendedSearchResult<UID> = try await server.extendedSearch(criteria: [.since(since)])
        let ids = found.all?.toArray() ?? found.ordered ?? []

        var messages: [ReceivedMessage] = []
        for start in stride(from: 0, to: ids.count, by: batchSize) {
            try Task.checkCancellation()
            let batch = Array(ids[start..<min(start + batchSize, ids.count)])
            let infos = try await server.fetchMessageInfosBulk(
                using: UIDSet(batch), options: [.envelope, .internalDate], headerFields: deliveryHeaders
            )
            messages += infos.map(receivedMessage)
        }
        return messages
    }

    private static func receivedMessage(_ info: MessageInfo) -> ReceivedMessage {
        let visible = (info.toAddresses + info.ccAddresses + info.bccAddresses)
            .flatMap(\.mailboxes)
            .compactMap { AliasBlock.EmailAddress($0.address) }
        let wanted = Set(deliveryHeaders.map { $0.lowercased() })
        let delivered = (info.additionalHeaderFields ?? [])
            .filter { wanted.contains($0.name.lowercased()) }
            .flatMap { addresses(inHeader: $0.value) }
        let sender = info.fromAddresses.flatMap(\.mailboxes).first
        let senderName = sender?.name ?? ""
        return ReceivedMessage(
            messageID: info.messageId?.description,
            recipients: Set(visible + delivered),
            sender: senderName.isEmpty ? (sender?.address ?? "") : senderName,
            senderAddress: sender?.address ?? "",
            subject: (info.subject ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            date: info.internalDate ?? info.date ?? .distantPast
        )
    }

    static func addresses(inHeader value: String) -> [AliasBlock.EmailAddress] {
        value
            .components(separatedBy: CharacterSet(charactersIn: ",; \t\r\n<>"))
            .compactMap { AliasBlock.EmailAddress($0) }
    }

    // MARK: - Connection

    /// Signs in, runs the work on one connection, and always disconnects.
    private func withConnection<Result: Sendable>(
        _ login: MailboxLogin,
        _ work: (IMAPServer) async throws -> Result
    ) async throws -> Result {
        let server = IMAPServer(
            host: "imap.migadu.com",
            port: 993,
            transportSecurity: .implicitTLS,
            certificateVerificationPolicy: .fullVerification,
            minimumCommandTimeoutSeconds: 60
        )
        do {
            do {
                try await server.connect()
            } catch {
                throw MailboxReaderError.offline
            }
            try await server.login(username: login.username, password: login.password.reveal())
            let result = try await work(server)
            try? await server.disconnect()
            return result
        } catch {
            try? await server.disconnect()
            throw Self.readable(error)
        }
    }

    private static func readable(_ error: any Error) -> any Error {
        switch error {
        case is MailboxReaderError, is CancellationError: error
        case IMAPError.loginFailed, IMAPError.authFailed: MailboxReaderError.wrongCredentials
        case IMAPError.connectionFailed, IMAPError.timeout: MailboxReaderError.offline
        default: MailboxReaderError.failed
        }
    }
}
