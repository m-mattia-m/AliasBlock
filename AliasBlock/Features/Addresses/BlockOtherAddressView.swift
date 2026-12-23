import SwiftUI

/// Blocks an address that was not found in the received mail.
struct BlockOtherAddressView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    let blocker: BlockFlow
    @State private var domain: String
    @State private var text = ""

    init(blocker: BlockFlow, startDomain: String) {
        self.blocker = blocker
        _domain = State(initialValue: startDomain)
    }

    var body: some View {
        let address = EmailAddress(text, defaultDomain: domain)
        let problem = address.flatMap(workspace.addressBook.reasonChangesAreUnavailable(for:))

        NavigationStack {
            CardForm {
                Section {
                    TextField("Name or full address", text: $text)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !text.contains("@") {
                        Picker("Domain", selection: $domain) {
                            ForEach(workspace.allNames, id: \.self) { Text(verbatim: $0).tag($0) }
                        }
                    }
                } footer: {
                    if let problem {
                        Text(verbatim: problem).foregroundStyle(Color(.blocked))
                    } else if let address {
                        Text("Blocks \(address.description)")
                    }
                }
            }
            .navigationTitle("Block an address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Block") { if let address { blocker.askToBlock(address, for: workspace.settings.defaultBlockDuration) } }
                        .disabled(address == nil || problem != nil)
                }
            }
            .modifier(BlockFlowAlerts(blocker: blocker, didConfirm: { dismiss() }))
        }
        .presentationDetents([.medium, .large])
    }
}
