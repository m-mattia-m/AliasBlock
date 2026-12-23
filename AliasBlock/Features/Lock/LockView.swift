import SwiftUI

struct LockView: View {
    let lock: AppLock
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ContentUnavailableView {
            Label("AliasBlock is locked", systemImage: "lock.fill")
        } actions: {
            Button("Unlock") { Task { await lock.unlock() } }
                .buttonStyle(.glassProminent)
        }
        .screenBackground()
        .task(id: scenePhase) {
            if scenePhase == .active { await lock.unlock() }
        }
    }
}
