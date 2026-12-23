import Foundation

/// Suggests readable random addresses such as `quiet-maple-47`.
/// Nothing is registered: the catch-all mailbox accepts any address.
enum AddressGenerator {
    static func suggest(domain: String) -> EmailAddress {
        var random = SystemRandomNumberGenerator()
        return suggest(domain: domain, using: &random)
    }

    static func suggest(domain: String, using random: inout some RandomNumberGenerator) -> EmailAddress {
        let adjective = adjectives.randomElement(using: &random) ?? "quiet"
        let noun = nouns.randomElement(using: &random) ?? "maple"
        let number = Int.random(in: 10...99, using: &random)
        return EmailAddress(localPart: "\(adjective)-\(noun)-\(number)", domain: domain)
    }

    static let adjectives = [
        "amber", "bold", "brave", "bright", "brisk", "calm", "clever", "cosy", "crisp", "curious",
        "eager", "early", "fancy", "gentle", "golden", "grand", "happy", "honest", "jolly", "keen",
        "kind", "lively", "lucky", "mellow", "merry", "misty", "modest", "noble", "polite", "proud",
        "quick", "quiet", "rapid", "royal", "rustic", "shiny", "silent", "silver", "smooth", "snowy",
        "steady", "sunny", "swift", "tidy", "velvet", "vivid", "warm", "wild", "wise", "witty",
    ]

    static let nouns = [
        "acorn", "anchor", "badger", "beacon", "birch", "breeze", "brook", "canyon", "cedar", "cliff",
        "cloud", "comet", "coral", "falcon", "fern", "forest", "fox", "garden", "glacier", "harbor",
        "hazel", "heron", "island", "juniper", "lagoon", "lantern", "maple", "meadow", "meteor", "mountain",
        "ocean", "orchid", "otter", "panda", "pebble", "pepper", "pine", "planet", "prairie", "raven",
        "reef", "river", "robin", "saffron", "summit", "tulip", "tundra", "valley", "walnut", "willow",
    ]
}
