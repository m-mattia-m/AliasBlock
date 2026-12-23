import Foundation

/// Finds out which addresses received mail, by reading message headers in the catch-all mailbox.
struct AddressScanner: Sendable {
    struct Result: Equatable, Sendable {
        let activity: [AddressActivity]
        /// Domains that look like alias domains the user has not added yet, most frequent first.
        let possibleAliases: [String]
    }

    let reader: any MailboxReader

    func scan(
        names: DomainNames,
        login: MailboxLogin,
        since: Date,
        ignoring addressesInUse: Set<EmailAddress>
    ) async throws -> Result {
        let messages = try await reader.messages(for: login, since: since)
        return Result(
            activity: Self.summarize(messages, names: names, ignoring: addressesInUse),
            possibleAliases: Self.possibleAliases(in: messages, of: names)
        )
    }

    static func summarize(
        _ messages: [ReceivedMessage],
        names: DomainNames,
        ignoring addressesInUse: Set<EmailAddress>
    ) -> [AddressActivity] {
        var activities: [EmailAddress: AddressActivity] = [:]
        var counted: Set<String> = []

        for message in messages {
            // The same message can be stored in several folders. Count it once.
            // The recipients are part of the key, because a BCC delivers separate copies with the same ID.
            if let id = message.messageID {
                let recipients = message.recipients.map(\.description).sorted().joined(separator: ",")
                guard counted.insert("\(id) \(recipients)").inserted else { continue }
            }

            for address in originalRecipients(of: message, names: names) where !addressesInUse.contains(names.mainSpelling(of: address)) {
                var activity = activities[address] ?? AddressActivity(
                    address: address, lastSender: message.sender, lastReceived: message.date, messageCount: 0
                )
                activity.messageCount += 1
                activity.messages.append(MessageSummary(
                    subject: message.subject, sender: message.sender, senderAddress: message.senderAddress, date: message.date
                ))
                if message.date > activity.lastReceived {
                    activity.lastReceived = message.date
                    activity.lastSender = message.sender
                }
                activities[address] = activity
            }
        }
        return activities.values
            .map { activity in
                var activity = activity
                activity.messages.sort { $0.date > $1.date }
                return activity
            }
            .sorted { $0.lastReceived > $1.lastReceived }
    }

    /// Mail in this mailbox that was sent to a sibling domain, such as s.example.com next to services.example.com,
    /// most likely arrived through an alias domain. Other domains are ignored, because newsletters
    /// and forwarded mail often show recipients that have nothing to do with the user.
    static func possibleAliases(in messages: [ReceivedMessage], of names: DomainNames) -> [String] {
        let labels = names.main.split(separator: ".")
        let parent = labels.count > 2 ? labels.dropFirst().joined(separator: ".") : names.main
        var counts: [String: Int] = [:]
        for message in messages {
            for domain in Set(message.recipients.map(\.domain)) where domain.hasSuffix(".\(parent)") && !names.all.contains(domain) {
                counts[domain, default: 0] += 1
            }
        }
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }

    /// Mail to an alias domain can show both the original address and the one Migadu rewrote it to.
    /// Only the original counts, because that is the address the user gave away.
    private static func originalRecipients(of message: ReceivedMessage, names: DomainNames) -> Set<EmailAddress> {
        let recipients = message.recipients.filter(names.contains)
        let rewritten = recipients.filter { $0.domain != names.main }.map(names.mainSpelling)
        return recipients.subtracting(rewritten)
    }
}
