import Foundation

/// How long an address stays blocked.
enum BlockDuration: String, Codable, CaseIterable, Sendable {
    case day, week, month, year, forever

    /// `nil` when the block never ends.
    func end(from start: Date) -> Date? {
        let unit: Calendar.Component
        switch self {
        case .day: unit = .day
        case .week: unit = .weekOfYear
        case .month: unit = .month
        case .year: unit = .year
        case .forever: return nil
        }
        return Calendar.current.date(byAdding: unit, value: 1, to: start)
    }

    var name: String {
        switch self {
        case .day: String(localized: "One day")
        case .week: String(localized: "One week")
        case .month: String(localized: "One month")
        case .year: String(localized: "One year")
        case .forever: String(localized: "Forever")
        }
    }
}

/// Remembers when a block ends.
///
/// Only this app knows the end dates. They are not stored in Migadu. A blocked address without
/// a timer, for example one blocked in the admin panel, stays blocked.
struct BlockTimer: Codable, Hashable, Sendable {
    /// In its main spelling, see `DomainNames`.
    let address: EmailAddress
    let duration: BlockDuration
    let endsAt: Date

    /// Returns `nil` for a block that never ends.
    init?(address: EmailAddress, duration: BlockDuration, start: Date) {
        guard let end = duration.end(from: start) else { return nil }
        self.address = address
        self.duration = duration
        endsAt = end
    }
}
