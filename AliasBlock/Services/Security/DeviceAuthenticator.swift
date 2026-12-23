import LocalAuthentication

/// Asks for Face ID, with the iPhone passcode as fallback.
struct DeviceAuthenticator: Sendable {
    /// `false` when the iPhone has no passcode, because then there is nothing to ask for.
    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    func authenticate() async -> Bool {
        let reason = String(localized: "Unlock AliasBlock")
        return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
