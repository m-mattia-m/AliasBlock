import SwiftUI

/// The first-run setup: welcome, account, domains, mailbox logins, Face ID.
struct SetupView: View {
    @Environment(AppState.self) private var appState
    @State private var model: SetupModel

    init(services: AppServices) { _model = State(initialValue: SetupModel(services: services)) }

    var body: some View {
        NavigationStack(path: $model.path) {
            WelcomeStep(model: model, startDemo: appState.startDemo)
                .task { await model.watchForCopies() }
                .navigationDestination(for: SetupModel.Step.self) { step in
                    switch step {
                    case .account: AccountStep(model: model)
                    case .domains: DomainsStep(model: model)
                    case .mailboxLogin(let domain): MailboxLoginStep(model: model, domain: domain)
                    case .security: SecurityStep(model: model)
                    }
                }
        }
    }
}

private struct WelcomeStep: View {
    @Environment(AppState.self) private var appState
    let model: SetupModel
    let startDemo: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Image(systemName: "envelope.badge.shield.half.filled")
                    .font(.system(size: 72))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text("AliasBlock").font(.largeTitle.bold())
                    Text("See which of your addresses receive mail, and block the ones you no longer want.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 18) {
                    benefit("Works with your own Migadu account", icon: "person.badge.key")
                    benefit(
                        appState.services.isCloudAvailable
                            ? "Your data goes only to Migadu, and to your iCloud if you want"
                            : "Your data stays between this iPhone and Migadu",
                        icon: "lock.iphone"
                    )
                    benefit("Reads only mail headers, never the content", icon: "eye.slash")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("AliasBlock is an independent app and not affiliated with Migadu.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .padding(.top, 32)
        }
        .screenBackground()
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if let copy = model.foundCopy {
                    Text("Your settings for \(copy.accountEmail) were found.").font(.footnote).foregroundStyle(.secondary)
                    Button { model.restore(copy) } label: { Text("Restore settings").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent)
                    Button(action: model.startFresh) { Text("Start fresh").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                } else {
                    Button(action: model.startFresh) { Text("Connect Migadu").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent)
                }
                Button(action: startDemo) { Text("Try demo").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
            .padding(24)
        }
    }

    private func benefit(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // A fixed width keeps the texts aligned, because the icons differ in size.
            Image(systemName: icon).foregroundStyle(.tint).frame(width: 32).accessibilityHidden(true)
            Text(text)
        }
    }
}

private struct AccountStep: View {
    @Bindable var model: SetupModel

    var body: some View {
        CardForm {
            AccountFields(email: $model.email, apiKey: $model.apiKey)
            Section {
                AsyncButton("Connect") { try await model.connect() }
                    .disabled(!model.canConnect)
            }
        }
        .navigationTitle("Your account")
    }
}

private struct DomainsStep: View {
    @Bindable var model: SetupModel

    var body: some View {
        CardForm {
            DomainPicker(names: model.availableDomains, selection: $model.selectedNames, catchAll: model.catchAll)
            Section {
                Button("Continue") { model.confirmDomains() }
                    .disabled(model.selectedNames.isEmpty)
            }
        }
        .navigationTitle("Your domains")
    }
}

private struct MailboxLoginStep: View {
    let model: SetupModel
    let domain: SelectedDomain

    var body: some View {
        CardForm {
            MailboxLoginForm(domain: domain.name, username: model.savedUsername(for: domain)) { try await model.setLogin($0, for: domain) }
            Section {
                AsyncButton("Skip for now") { try await model.setLogin(nil, for: domain) }
            } footer: {
                Text("Without a login you can still block addresses by typing them, but the app can't find the ones you use.")
            }
        }
        .navigationTitle(domain.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SecurityStep: View {
    @Environment(AppState.self) private var appState
    @Bindable var model: SetupModel
    private let authenticator = DeviceAuthenticator()

    var body: some View {
        CardForm {
            Section {
                Toggle("Lock with Face ID", isOn: $model.isAppLockEnabled)
                    .disabled(!authenticator.isAvailable)
            } header: {
                Label("Recommended", systemImage: "faceid")
            } footer: {
                if authenticator.isAvailable {
                    Text("Your API key can change your whole Migadu account. With the lock on, nobody else can use the app when your iPhone is unlocked. You can change this later in Settings.")
                } else {
                    Text("Set a passcode in iOS Settings to use the lock.")
                }
            }
            Section {
                AsyncButton("Finish") {
                    if let result = model.result() { try appState.finishSetup(result) }
                }
            }
        }
        .navigationTitle("Protect the app")
    }
}
