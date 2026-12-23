import Foundation

/// Saves when blocks end. Unlike the address cache, this can't be fetched again from Migadu.
protocol BlockTimerStore: Sendable {
    func load() -> [BlockTimer]
    func save(_ timers: [BlockTimer])
}

struct UserDefaultsBlockTimerStore: BlockTimerStore {
    private let key = "block-timers"

    func load() -> [BlockTimer] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([BlockTimer].self, from: $0) } ?? []
    }

    func save(_ timers: [BlockTimer]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(timers), forKey: key)
    }
}
