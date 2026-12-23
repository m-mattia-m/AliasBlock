import Foundation
import Observation

/// The optional Face ID lock.
@MainActor @Observable
final class AppLock {
    private(set) var isLocked = false
    private var isAsking = false
    private let authenticator = DeviceAuthenticator()

    func lockIfNeeded(isEnabled: Bool) {
        // Without a passcode there is no way to unlock, so the app would be stuck.
        if isEnabled && authenticator.isAvailable { isLocked = true }
    }

    func unlock() async {
        guard isLocked, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        if await authenticator.authenticate() { isLocked = false }
    }
}
