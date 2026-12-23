import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(Workspace.self) private var workspace
    @State private var isConfirmingSignOut = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            CardForm {
                if workspace.isDemo {
                    Section {
                        Label("You are using made-up demo data.", systemImage: "theatermasks")
                    }
                }
                Section("Account") {
                    LabeledContent("Email", value: workspace.accountEmail)
                    if !workspace.isDemo {
                        NavigationLink("Replace API key") { ReplaceAccountView() }
                    }
                }
                Section {
                    ForEach(workspace.domains) { domain in
                        NavigationLink {
                            DomainSettingsView(domain: domain)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: domain.name)
                                let aliases = workspace.settings.names(of: domain).aliases
                                if !aliases.isEmpty {
                                    Text(verbatim: "+ \(aliases.joined(separator: ", "))").font(.footnote).foregroundStyle(.secondary)
                                }
                                Text(workspace.hasMailboxLogin(for: domain) ? "Finds received addresses" : "No mailbox login")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink("Choose domains") { ChooseDomainsView() }
                    Picker("Default domain", selection: Binding {
                        workspace.defaultDomain
                    } set: { workspace.setDefaultDomain($0) }) {
                        ForEach(workspace.allNames, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                } header: {
                    Text("Domains")
                } footer: {
                    Text("The default domain is selected first when you suggest or block an address.")
                }
                Section("When you sign up") {
                    NavigationLink("Address suggestions") { ExtensionsGuideView() }
                }
                Section {
                    BlockDurationPicker(title: "Default blocking time", selection: Binding {
                        workspace.settings.defaultBlockDuration
                    } set: { workspace.setDefaultBlockDuration($0) })
                } header: {
                    Text("Blocking")
                } footer: {
                    Text("Used for new blocks. You can choose another time for each address. Once the time is over, the app unblocks the address the next time you open it.")
                }
                Section {
                    SortOrderPicker(title: "Default sort", selection: Binding {
                        workspace.settings.sortOrder
                    } set: { workspace.setSortOrder($0) })
                } header: {
                    Text("Address list")
                } footer: {
                    Text("The list starts with this order. The sort button in the list changes it until you close the app.")
                }
                if workspace.isCloudAvailable {
                    Section {
                        Toggle("Keep settings in iCloud", isOn: Binding {
                            workspace.settings.isCloudCopyEnabled
                        } set: { isEnabled in
                            do { try workspace.setCloudCopy(isEnabled) } catch { errorMessage = error.localizedDescription }
                        })
                    } header: {
                        Text("New iPhone")
                    } footer: {
                        Text("Saves your account email, domains, mailbox usernames, preferences and the end dates of blocks, so you can restore them on a new iPhone. Your API key and passwords never leave this iPhone. Turning this off deletes the copy from iCloud.")
                    }
                }
                Section {
                    Toggle("Lock with Face ID", isOn: Binding {
                        workspace.settings.isAppLockEnabled
                    } set: { workspace.setAppLock($0) })
                    .disabled(!DeviceAuthenticator().isAvailable)
                } header: {
                    Text("Security")
                } footer: {
                    Text("Recommended, because the API key can change your whole Migadu account.")
                }
                Section {
                    Button("Clear saved addresses") { workspace.clearCache() }
                } footer: {
                    Text("Removes the saved list from this iPhone and loads it again. Nothing changes in Migadu.")
                }
                Section("About") {
                    NavigationLink("Privacy policy") { PrivacyPolicyView() }
                    NavigationLink("Licenses") { LicensesView() }
                }
                Section {
                    Button(workspace.isDemo ? "Leave demo" : "Sign out", role: .destructive) { isConfirmingSignOut = true }
                } footer: {
                    Text("AliasBlock is an independent app and not affiliated with Migadu.")
                }
            }
            .navigationTitle("Settings")
            .alert(workspace.isDemo ? "Leave demo?" : "Sign out?", isPresented: $isConfirmingSignOut) {
                Button("Cancel", role: .cancel) {}
                Button(workspace.isDemo ? "Leave demo" : "Sign out", role: .destructive) {
                    do { try appState.signOut() } catch { errorMessage = error.localizedDescription }
                }
            } message: {
                Text("This removes your logins and settings from this iPhone. Blocked addresses stay blocked in Migadu, even those with an end date.")
            }
            .errorAlert($errorMessage)
        }
    }
}

private struct ReplaceAccountView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var apiKey = ""

    var body: some View {
        CardForm {
            AccountFields(email: $email, apiKey: $apiKey)
            Section {
                AsyncButton("Check and replace") {
                    try await workspace.replaceAccount(
                        email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                        apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    dismiss()
                }
                .disabled(EmailAddress(email) == nil || apiKey.isEmpty)
            }
        }
        .navigationTitle("Replace API key")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { email = workspace.accountEmail }
    }
}

private struct DomainSettingsView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    let domain: SelectedDomain

    var body: some View {
        CardForm {
            AliasDomainsSection(domain: domain)
            if workspace.hasMailboxLogin(for: domain) {
                Section {
                    Label("A login is saved. Enter a new one to replace it.", systemImage: "checkmark.circle.fill")
                    AsyncButton("Remove login", role: .destructive) {
                        try workspace.removeMailboxLogin(for: domain)
                    }
                }
            }
            MailboxLoginForm(domain: domain.name) { login in
                try await workspace.saveMailboxLogin(login, for: domain)
                dismiss()
            }
        }
        .navigationTitle(domain.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The other names of a domain. The user enters them, because Migadu's API does not list them.
private struct AliasDomainsSection: View {
    @Environment(Workspace.self) private var workspace
    let domain: SelectedDomain
    @State private var newName = ""

    var body: some View {
        Section {
            ForEach(workspace.settings.names(of: domain).aliases, id: \.self) { name in
                HStack {
                    Text(verbatim: name)
                    Spacer()
                    Button("Remove \(name)", systemImage: "minus.circle.fill", role: .destructive) {
                        workspace.removeAliasDomain(name, from: domain)
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Color(.blocked))
                }
                .buttonStyle(.borderless)
            }
            ForEach(workspace.addressBook.aliasSuggestions.filter { $0.main == domain.name }) { suggestion in
                AsyncButton("Add \(suggestion.name)") { try workspace.accept(suggestion) }
            }
            TextField("Alias domain", text: $newName)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            AsyncButton("Add alias domain") {
                try workspace.addAliasDomain(newName, to: domain)
                newName = ""
            }
            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: {
            Text("Alias domains")
        } footer: {
            Text("If \(domain.name) has domain aliases in Migadu, add them here. The app suggests the ones it finds in your mail.")
        }
    }
}

/// Every switch is saved immediately.
private struct ChooseDomainsView: View {
    @Environment(Workspace.self) private var workspace
    @State private var names: [String]?
    @State private var domainToRemove: SelectedDomain?
    @State private var errorMessage: String?

    var body: some View {
        CardForm {
            if let names {
                DomainPicker(names: names, selection: selection, needsOneDomain: true, catchAll: workspace.catchAll)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Choose domains")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
        .alert(
            "Remove this domain?",
            isPresented: Binding { domainToRemove != nil } set: { if !$0 { domainToRemove = nil } },
            presenting: domainToRemove
        ) { domain in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { save(selection.wrappedValue.subtracting([domain.name])) }
        } message: { domain in
            Text("The mailbox login for \(domain.name) is deleted from this iPhone. Nothing changes in Migadu.")
        }
        .task {
            do { names = try await workspace.allDomainNames() } catch { errorMessage = error.localizedDescription }
        }
    }

    private var selection: Binding<Set<String>> {
        Binding {
            Set(workspace.domains.map(\.name))
        } set: { newNames in
            // Switching a domain off deletes its saved login, so an accidental tap must not do that.
            let removed = workspace.domains.first { !newNames.contains($0.name) && workspace.hasMailboxLogin(for: $0) }
            if let removed { domainToRemove = removed } else { save(newNames) }
        }
    }

    private func save(_ names: Set<String>) {
        do { try workspace.selectDomains(names) } catch { errorMessage = error.localizedDescription }
    }
}
