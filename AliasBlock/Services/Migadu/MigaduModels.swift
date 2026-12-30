import Foundation

struct MigaduDomain: Decodable, Hashable, Sendable {
    let name: String
    let catchAllDestinations: [String]
    /// Addresses whose mail Migadu refuses, on the domain and its alias domains.
    /// `nil` when Migadu did not send the list. It must not be changed then, or existing entries would be lost.
    let recipientDenylist: [String]?

    enum CodingKeys: String, CodingKey {
        case name
        case catchAllDestinations = "catchall_destinations"
        case recipientDenylist = "recipient_denylist"
    }

    init(name: String, catchAllDestinations: [String], recipientDenylist: [String]? = []) {
        self.name = name
        self.catchAllDestinations = catchAllDestinations
        self.recipientDenylist = recipientDenylist
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        catchAllDestinations = try values.decodeIfPresent(TextList.self, forKey: .catchAllDestinations)?.items ?? []
        recipientDenylist = try values.decodeIfPresent(TextList.self, forKey: .recipientDenylist)?.items
    }
}

/// A mailbox as it appears in the list of all mailboxes.
struct MigaduMailboxSummary: Decodable, Hashable, Sendable {
    let address: EmailAddress
    let identities: [EmailAddress]

    enum CodingKeys: String, CodingKey { case address, identities }
    private struct Identity: Decodable { let address: String }

    init(address: EmailAddress, identities: [EmailAddress] = []) {
        self.address = address
        self.identities = identities
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        address = try values.decodeAddress(forKey: .address)
        let identities = try values.decodeIfPresent([Identity].self, forKey: .identities) ?? []
        self.identities = identities.compactMap { EmailAddress($0.address) }
    }
}

/// A single mailbox with its denylists.
struct MigaduMailbox: Decodable, Hashable, Sendable {
    let address: EmailAddress
    let recipientDenylist: [String]
    /// `nil` when Migadu did not send the list. It must not be changed then, or existing entries would be lost.
    let senderDenylist: [String]?

    enum CodingKeys: String, CodingKey {
        case address
        case recipientDenylist = "recipient_denylist"
        case senderDenylist = "sender_denylist"
    }

    init(address: EmailAddress, recipientDenylist: [String], senderDenylist: [String]? = []) {
        self.address = address
        self.recipientDenylist = recipientDenylist
        self.senderDenylist = senderDenylist
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        address = try values.decodeAddress(forKey: .address)
        // Must fail when the field is missing. Treating it as an empty list
        // would delete all existing blocks with the next change.
        recipientDenylist = try values.decode(TextList.self, forKey: .recipientDenylist).items
        senderDenylist = try values.decodeIfPresent(TextList.self, forKey: .senderDenylist)?.items
    }
}

struct MigaduAlias: Decodable, Hashable, Sendable {
    let address: EmailAddress
    let destinations: [String]
    /// Internal aliases accept no mail from outside Migadu.
    let isInternal: Bool

    enum CodingKeys: String, CodingKey {
        case address, destinations
        case isInternal = "is_internal"
    }

    init(address: EmailAddress, destinations: [String] = [], isInternal: Bool = false) {
        self.address = address
        self.destinations = destinations
        self.isInternal = isInternal
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        address = try values.decodeAddress(forKey: .address)
        destinations = try values.decodeIfPresent(TextList.self, forKey: .destinations)?.items ?? []
        // Without a clear "yes" it counts as a normal alias, which the app never changes.
        isInternal = try values.decodeIfPresent(Bool.self, forKey: .isInternal) ?? false
    }

    /// Whether this is a block from an earlier version of the app: it is internal and points only to the catch-all mailbox.
    func isBlock(for catchAll: EmailAddress) -> Bool {
        isInternal && destinations.map { EmailAddress($0, defaultDomain: address.domain) } == [catchAll]
    }
}

/// Migadu documents these fields as "Array or CSV String", so both are accepted.
struct TextList: Decodable {
    let items: [String]

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        let entries = try (try? value.decode([String].self)) ?? value.decode(String.self).components(separatedBy: ",")
        items = entries.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// Migadu does not document how lists are wrapped.
/// This accepts a plain array or an object with exactly one array in it, e.g. `{"domains": [...]}`.
struct WrappedList<Element: Decodable>: Decodable {
    let elements: [Element]

    private struct AnyKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private struct AnyArray: Decodable {
        init(from decoder: any Decoder) throws { _ = try decoder.unkeyedContainer() }
    }

    init(from decoder: any Decoder) throws {
        if (try? decoder.unkeyedContainer()) != nil {
            elements = try [Element](from: decoder)
            return
        }
        let object = try decoder.container(keyedBy: AnyKey.self)
        let arrayKeys = object.allKeys.filter { (try? object.decode(AnyArray.self, forKey: $0)) != nil }
        guard arrayKeys.count == 1, let key = arrayKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected exactly one list"))
        }
        elements = try object.decode([Element].self, forKey: key)
    }
}

private extension KeyedDecodingContainer {
    func decodeAddress(forKey key: Key) throws -> EmailAddress {
        let text = try decode(String.self, forKey: key)
        guard let address = EmailAddress(text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "Not an email address")
        }
        return address
    }
}
