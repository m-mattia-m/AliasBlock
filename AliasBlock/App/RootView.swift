import SwiftUI

/// Shows the lock, the setup or the main screens.
struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            // The content is replaced instead of covered, so that open sheets disappear too.
            if appState.lock.isLocked {
                LockView(lock: appState.lock)
            } else {
                switch appState.phase {
                case .setup:
                    SetupView(services: appState.services)
                case .main(let workspace):
                    MainTabView().environment(workspace)
                case .credentialsUnavailable(let message):
                    ContentUnavailableView {
                        Label("Can't read your login", systemImage: "key.slash")
                    } description: {
                        Text(verbatim: message)
                    } actions: {
                        Button("Try again") { appState.openSavedAccount() }
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, case .main(let workspace) = appState.phase {
                appState.lock.lockIfNeeded(isEnabled: workspace.settings.isAppLockEnabled)
            }
        }
    }
}
