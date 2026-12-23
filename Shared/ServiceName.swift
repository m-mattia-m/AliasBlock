import Foundation

/// Turns a website or a typed name into the part before the "@", such as `netflix`.
enum ServiceName {
    /// "www.netflix.com" becomes "netflix". Returns `nil` when the host has no usable name.
    static func from(host: String) -> String? {
        var labels = host.lowercased().split(separator: ".").map(String.init)
        if labels.first == "www" { labels.removeFirst() }
        guard labels.count > 1, let ending = labels.popLast(), !ending.allSatisfy(\.isNumber) else { return nil }
        // Endings with two parts, such as "co.uk" or "com.au".
        if labels.count > 1, ending.count == 2, let last = labels.last, secondLevelEndings.contains(last) { labels.removeLast() }
        // Names with special characters are encoded and unreadable, for example "xn--mller-kva".
        guard let name = labels.last, !name.hasPrefix("xn--") else { return nil }
        return clean(name)
    }

    /// Keeps only characters that every website accepts in an address.
    static func clean(_ text: String) -> String? {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
        let allowed = plain.lowercased().filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) || "-_.".contains($0) }
        let name = allowed.replacing(/\.{2,}/, with: ".").trimmingCharacters(in: CharacterSet(charactersIn: "-_."))
        return name.isEmpty ? nil : String(name.prefix(64))
    }

    private static let secondLevelEndings: Set = ["ac", "co", "com", "edu", "gob", "gov", "gv", "ne", "net", "or", "org"]
}
