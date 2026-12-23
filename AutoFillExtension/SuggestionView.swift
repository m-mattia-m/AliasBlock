import SwiftUI

/// Suggests an address for a typed service name, and a random one.
struct SuggestionView: View {
    let domains: SharedDomains?
    let onChoose: (EmailAddress) -> Void
    let onCancel: () -> Void

    @State private var service: String
    @State private var domain: String
    @State private var random = AddressGenerator.suggest(domain: "")

    init(domains: SharedDomains?, service: String, onChoose: @escaping (EmailAddress) -> Void, onCancel: @escaping () -> Void) {
        self.domains = domains
        self.onChoose = onChoose
        self.onCancel = onCancel
        _service = State(initialValue: service)
        _domain = State(initialValue: domains?.defaultName ?? "")
    }

    var body: some View {
        NavigationStack {
            Group {
                if let domains { form(domains) } else {
                    ContentUnavailableView("No domains yet", systemImage: "at", description: Text("Open AliasBlock and connect Migadu first."))
                }
            }
            .navigationTitle("Suggest address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
            }
        }
    }

    private func form(_ domains: SharedDomains) -> some View {
        Form {
            Section {
                TextField("Service name", text: $service)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if domains.names.count > 1 {
                    Picker("Domain", selection: $domain) {
                        ForEach(domains.names, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                }
            }
            Section {
                if let name = ServiceName.clean(service) { button(for: name) }
                HStack {
                    button(for: random.localPart)
                    Spacer()
                    Button("Random address", systemImage: "shuffle") { random = AddressGenerator.suggest(domain: "") }
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            } footer: {
                Text("Tap an address to insert it.")
            }
        }
    }

    private func button(for localPart: String) -> some View {
        let address = EmailAddress(localPart: localPart, domain: domain)
        return Button { onChoose(address) } label: { Text(verbatim: address.description) }
    }
}
