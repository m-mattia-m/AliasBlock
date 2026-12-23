import Foundation

/// The order of the address list. Blocked addresses without mail have no date and no messages,
/// so they come last in every order except the alphabetical ones.
enum AddressSortOrder: String, Codable, CaseIterable, Sendable {
    case newest, oldest, mostMessages, fewestMessages, alphabetical, alphabeticalDescending

    func sort(_ entries: [AddressEntry]) -> [AddressEntry] {
        entries.sorted { left, right in
            switch self {
            case .newest:
                Self.compare(left, right, by: { $0.activity?.lastReceived ?? .distantPast }, >)
            case .oldest:
                Self.compare(left, right, by: { $0.activity?.lastReceived ?? .distantFuture }, <)
            case .mostMessages:
                Self.compare(left, right, by: { $0.activity?.messageCount ?? 0 }, >)
            case .fewestMessages:
                Self.compare(left, right, by: { $0.activity?.messageCount ?? .max }, <)
            case .alphabetical:
                left.address < right.address
            case .alphabeticalDescending:
                left.address > right.address
            }
        }
    }

    /// Equal values are sorted alphabetically, so the order never jumps around.
    private static func compare<Value: Comparable>(
        _ left: AddressEntry, _ right: AddressEntry,
        by value: (AddressEntry) -> Value, _ comesFirst: (Value, Value) -> Bool
    ) -> Bool {
        let (leftValue, rightValue) = (value(left), value(right))
        return leftValue == rightValue ? left.address < right.address : comesFirst(leftValue, rightValue)
    }
}
