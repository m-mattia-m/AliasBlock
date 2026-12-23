import SwiftUI

/// Suggests a random address to copy. Nothing is saved or registered.
struct GeneratorView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    /// Called when the user wants to see the mail sent to the suggested address.
    let showMail: (EmailAddress) -> Void
    @State private var domain: String
    @State private var suggestion: EmailAddress
    @State private var copyCount = 0

    init(startDomain: String, showMail: @escaping (EmailAddress) -> Void) {
        self.showMail = showMail
        _domain = State(initialValue: startDomain)
        _suggestion = State(initialValue: AddressGenerator.suggest(domain: startDomain))
    }

    var body: some View {
        NavigationStack {
            CardForm {
                Section {
                    Text(verbatim: suggestion.description)
                        .font(.title3.weight(.semibold))
                        .textSelection(.enabled)
                    Button("Another suggestion", systemImage: "shuffle") { suggest() }
                    Button(copyCount == 0 ? "Copy address" : "Copied", systemImage: copyCount == 0 ? "doc.on.doc" : "checkmark") {
                        UIPasteboard.general.string = suggestion.description
                        copyCount += 1
                    }
                    Button("Show mail to this address", systemImage: "tray.and.arrow.down") {
                        dismiss()
                        showMail(suggestion)
                    }
                    Picker("Domain", selection: $domain) {
                        ForEach(workspace.allNames, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                } footer: {
                    Text("You can use it right away. It appears in the list once it receives mail.")
                }
            }
            .navigationTitle("Suggest address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: domain) { suggest() }
            .sensoryFeedback(.success, trigger: copyCount) { _, new in new > 0 }
        }
        .presentationDetents([.medium, .large])
    }

    private func suggest() {
        suggestion = AddressGenerator.suggest(domain: domain)
        copyCount = 0
    }
}
