import Foundation

/// An email address, always stored in lowercase so that two spellings compare as equal.
struct EmailAddress: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    let localPart: String
    let domain: String

    var description: String { "\(localPart)@\(domain)" }

    init(localPart: String, domain: String) {
        self.localPart = localPart.lowercased()
        self.domain = domain.lowercased()
    }

    /// Returns `nil` when the text is not a single, complete address.
    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2,
              Self.isValidPart(parts[0]),
              Self.isValidPart(parts[1]),
              parts[1].contains("."),
              !parts[1].hasPrefix("."),
              !parts[1].hasSuffix(".")
        else { return nil }
        self.init(localPart: String(parts[0]), domain: String(parts[1]))
    }

    /// Accepts either a full address or only the part before the "@".
    init?(_ text: String, defaultDomain: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(trimmed.contains("@") ? trimmed : "\(trimmed)@\(defaultDomain)")
    }

    static func < (left: EmailAddress, right: EmailAddress) -> Bool {
        left.description < right.description
    }

    private static func isValidPart(_ part: Substring) -> Bool {
        // A comma would split the entry in two when Migadu reads the list as CSV.
        let forbidden = CharacterSet.whitespacesAndNewlines
            .union(.controlCharacters)
            .union(CharacterSet(charactersIn: ",;<>\"()"))
        return !part.isEmpty && part.rangeOfCharacter(from: forbidden) == nil
    }
}
