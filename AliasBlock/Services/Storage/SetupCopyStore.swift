import Foundation

/// Keeps a `SetupCopy` that survives a change of iPhone.
protocol SetupCopyStore: Sendable {
    func load() -> SetupCopy?
    /// Returns `false` when the copy could not be stored.
    @discardableResult func save(_ copy: SetupCopy) -> Bool
    func delete()
    /// Reports when another copy arrives, for example from iCloud after the first launch.
    func changes() -> AsyncStream<Void>
}

/// Part of the normal iPhone backup. Helps when a new iPhone is set up from the old one,
/// because the Keychain items of this app are not transferred.
struct LocalSetupCopyStore: SetupCopyStore {
    private let key = "setup-copy"

    func load() -> SetupCopy? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SetupCopy.self, from: $0) }
    }

    func save(_ copy: SetupCopy) -> Bool {
        guard let data = try? JSONEncoder().encode(copy) else { return false }
        UserDefaults.standard.set(data, forKey: key)
        return true
    }

    func delete() { UserDefaults.standard.removeObject(forKey: key) }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

/// The user's own iCloud. Only used when the user turned it on.
struct CloudSetupCopyStore: SetupCopyStore {
    private let key = "setup-copy"
    private var store: NSUbiquitousKeyValueStore { .default }

    func load() -> SetupCopy? {
        store.synchronize()
        return store.data(forKey: key).flatMap { try? JSONDecoder().decode(SetupCopy.self, from: $0) }
    }

    func save(_ copy: SetupCopy) -> Bool {
        guard let data = try? JSONEncoder().encode(copy) else { return false }
        store.set(data, forKey: key)
        return store.synchronize()
    }

    func delete() {
        store.removeObject(forKey: key)
        store.synchronize()
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await _ in NotificationCenter.default.notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification).map({ _ in () }) {
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
