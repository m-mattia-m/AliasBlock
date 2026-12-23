import Foundation
import Observation

/// Decides what the app shows: the setup, or the main screens for a connected account.
@MainActor @Observable
final class AppState {
    enum Phase {
        case setup
        case main(Workspace)
        /// The Keychain could not be read. Nothing is deleted, so trying again is safe.
        case credentialsUnavailable(String)
    }

    private(set) var phase: Phase = .setup
    let lock = AppLock()
    let services: AppServices

    init(services: AppServices = .live) {
        self.services = services
        openSavedAccount()
    }

    func openSavedAccount() {
        guard let settings = services.settings.load() else { return phase = .setup }
        do {
            guard let account = try services.credentials.account() else { return phase = .setup }
            open(services: services, account: account, settings: settings)
            lock.lockIfNeeded(isEnabled: settings.isAppLockEnabled)
        } catch {
            phase = .credentialsUnavailable(error.localizedDescription)
        }
    }

    func finishSetup(_ result: SetupModel.Result) throws {
        // Removes logins that are left over from an earlier installation.
        try services.credentials.deleteAll()
        try services.credentials.save(result.account)
        for (domain, login) in result.logins { try services.credentials.save(login, for: domain) }
        services.cache.delete()
        services.settings.save(result.settings)
        services.blockTimers.save(result.blockTimers)
        open(services: services, account: result.account, settings: result.settings)
    }

    func startDemo() {
        let demo = AppServices.demo()
        guard let account = try? demo.credentials.account(), let settings = demo.settings.load() else { return }
        open(services: demo, account: account, settings: settings)
    }

    /// Removes everything the app stored on this device. Nothing changes in Migadu.
    func signOut() throws {
        if case .main(let workspace) = phase { try workspace.deleteLocalData() }
        phase = .setup
    }

    private func open(services: AppServices, account: MigaduAccount, settings: AppSettings) {
        phase = .main(Workspace(services: services, account: account, settings: settings))
    }
}
