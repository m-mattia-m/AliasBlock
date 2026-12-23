import Foundation

/// Remembers the last known address lists, so the app can show something while it refreshes.
protocol SnapshotCache: Sendable {
    func load() -> [DomainSnapshot]
    func save(_ snapshots: [DomainSnapshot])
    func delete()
}

/// Saves to the Caches folder, which iOS leaves out of backups and may empty at any time.
struct FileSnapshotCache: SnapshotCache {
    private let file = URL.cachesDirectory.appending(path: "address-snapshots.json")

    func load() -> [DomainSnapshot] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([DomainSnapshot].self, from: data)) ?? []
    }

    func save(_ snapshots: [DomainSnapshot]) {
        guard let data = try? JSONEncoder().encode(snapshots) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    func delete() { try? FileManager.default.removeItem(at: file) }
}
