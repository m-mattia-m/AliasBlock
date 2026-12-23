import Foundation

/// A password or API key. Printing or logging it never shows the value.
struct Secret: Codable, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let value: String

    init(_ value: String) { self.value = value }

    var description: String { "<hidden>" }
    var debugDescription: String { "<hidden>" }
    var customMirror: Mirror { Mirror(self, children: []) }

    /// Only for the code that sends the secret to Migadu. Never show the result on screen.
    func reveal() -> String { value }
}
