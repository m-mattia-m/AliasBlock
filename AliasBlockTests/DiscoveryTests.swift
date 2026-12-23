import Foundation
import Testing
@testable import AliasBlock

struct DiscoveryTests {
    private func message(_ id: String?, to recipients: [String], from sender: String = "Shop", at seconds: Double) -> ReceivedMessage {
        ReceivedMessage(messageID: id, recipients: Set(recipients.compactMap { EmailAddress($0) }), sender: sender, date: Date(timeIntervalSince1970: seconds))
    }

    private func summarize(_ messages: [ReceivedMessage], ignoring: Set<EmailAddress> = []) -> [AddressActivity] {
        AddressScanner.summarize(messages, names: DomainNames(main: "example.com", aliases: ["e.example.net"]), ignoring: ignoring)
    }

    @Test func countsMailAndKeepsTheNewestSender() {
        let result = summarize([
            message("1", to: ["shop@example.com"], from: "Old", at: 10),
            message("2", to: ["SHOP@example.com", "friend@elsewhere.org"], from: "New", at: 20),
            message("3", to: ["club@example.com"], at: 5),
        ])
        #expect(result.map(\.address.localPart) == ["shop", "club"])
        #expect(result[0].messageCount == 2)
        #expect(result[0].lastSender == "New")
    }

    @Test func listsSubjectsNewestFirstButNeverSavesThem() throws {
        func mail(_ id: String, _ subject: String, at seconds: Double) -> ReceivedMessage {
            ReceivedMessage(messageID: id, recipients: [EmailAddress("shop@example.com")!], sender: "Shop", senderAddress: "\(id)@shop.example", subject: subject, date: Date(timeIntervalSince1970: seconds))
        }
        let activity = try #require(summarize([mail("1", "Old", at: 1), mail("2", "New", at: 2), mail("2", "New", at: 2)]).first)
        #expect(activity.messages.map(\.subject) == ["New", "Old"])
        // The same name, but different addresses.
        #expect(activity.messages.map(\.sender) == ["Shop", "Shop"])
        #expect(activity.messages.map(\.senderAddress) == ["2@shop.example", "1@shop.example"])

        let saved = try JSONEncoder().encode(activity)
        #expect(!String(decoding: saved, as: UTF8.self).contains("New"))
        #expect(try JSONDecoder().decode(AddressActivity.self, from: saved).messageCount == 2)
    }

    @Test func countsCopiesInSeveralFoldersOnce() {
        let copy = message("1", to: ["shop@example.com"], at: 10)
        #expect(summarize([copy, copy]).first?.messageCount == 1)
    }

    @Test func keepsBothAddressesOfABCC() {
        let result = summarize([message("1", to: ["a@example.com"], at: 1), message("1", to: ["b@example.com"], at: 1)])
        #expect(result.count == 2)
    }

    @Test func findsMailToAliasDomainsOnce() {
        let result = summarize([
            message("1", to: ["taxi@e.example.net"], at: 1),
            // Migadu may add the rewritten address in a delivery header.
            message("2", to: ["taxi@e.example.net", "taxi@example.com"], at: 2),
            message("3", to: ["taxi@unrelated.example.net"], at: 3),
        ])
        #expect(result.map(\.address.description) == ["taxi@e.example.net"])
        #expect(result.first?.messageCount == 2)
        #expect(summarize([message("4", to: ["info@e.example.net"], at: 1)], ignoring: [EmailAddress("info@example.com")!]).isEmpty)
    }

    @Test func suggestsSiblingDomainsFoundInTheMail() {
        let messages = [
            message("1", to: ["a@x.example.com"], at: 1),
            message("2", to: ["b@s.example.com", "c@s.example.com"], at: 2),
            message("3", to: ["d@s.example.com", "me@example.com"], at: 3),
            message("4", to: ["e@services.example.com", "f@known.example.com", "g@elsewhere.org", "h@notexample.com"], at: 4),
        ]
        let names = DomainNames(main: "services.example.com", aliases: ["known.example.com"])
        #expect(AddressScanner.possibleAliases(in: messages, of: names) == ["s.example.com", "x.example.com"])
    }

    @Test func ignoresRealMailboxes() {
        #expect(summarize([message("1", to: ["info@example.com"], at: 1)], ignoring: [EmailAddress("info@example.com")!]).isEmpty)
    }

    @Test func readsAddressesFromDeliveryHeaders() {
        #expect(IMAPMailboxReader.addresses(inHeader: "<Shop@example.com>, b@example.com").map(\.description) == ["shop@example.com", "b@example.com"])
    }

    @Test func skipsSentAndDraftFolders() {
        #expect(IMAPMailboxReader.shouldRead("INBOX", attributes: []))
        #expect(IMAPMailboxReader.shouldRead("Junk", attributes: .junk))
        #expect(IMAPMailboxReader.shouldRead("Trash", attributes: .trash))
        #expect(!IMAPMailboxReader.shouldRead("Gesendet", attributes: .sent))
        #expect(!IMAPMailboxReader.shouldRead("INBOX/Drafts", attributes: []))
        #expect(!IMAPMailboxReader.shouldRead("Archive", attributes: .noSelect))
    }

    @Test(arguments: [
        ("www.netflix.com", "netflix"), ("netflix.com", "netflix"), ("signup.shop.co.uk", "shop"), ("www.co.ch", "co"),
        ("my-shop.com.au", "my-shop"), ("localhost", nil), ("192.168.1.20", nil), ("xn--mller-kva.ch", nil), ("", nil),
    ])
    func namesAddressesAfterTheWebsite(host: String, name: String?) {
        #expect(ServiceName.from(host: host) == name)
    }

    @Test func cleansTypedServiceNames() {
        #expect(ServiceName.clean(" Café Zürich! ") == "cafezurich")
        #expect(ServiceName.clean("..my..shop.") == "my.shop")
        #expect(ServiceName.clean("!@ ") == nil)
    }

    @Test func suggestionsAreValidAddresses() {
        for _ in 0..<200 {
            let suggestion = AddressGenerator.suggest(domain: "example.com")
            #expect(EmailAddress(suggestion.description) == suggestion)
        }
    }
}
