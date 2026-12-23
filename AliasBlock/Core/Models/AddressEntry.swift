import Foundation

/// What the received mail tells us about one address.
struct AddressActivity: Codable, Hashable, Sendable {
    let address: EmailAddress
    var lastSender: String
    var lastReceived: Date
    var messageCount: Int
    /// Newest first. Never saved on the device, because subjects can contain login codes and other
    /// private text. Empty until the mailbox was read.
    var messages: [MessageSummary] = []

    private enum CodingKeys: String, CodingKey { case address, lastSender, lastReceived, messageCount }
}

/// What the app shows about one received message.
struct MessageSummary: Hashable, Sendable {
    let subject: String
    let sender: String
    let senderAddress: String
    let date: Date
}

/// One row in the address list.
struct AddressEntry: Identifiable, Hashable, Sendable {
    enum Status: Hashable, Sendable { case active, blocked }

    let address: EmailAddress
    let status: Status
    /// `nil` when the address is blocked but no mail for it was found.
    let activity: AddressActivity?

    var id: EmailAddress { address }
}
