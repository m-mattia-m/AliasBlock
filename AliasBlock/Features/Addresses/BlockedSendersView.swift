import SwiftUI

/// All blocked senders by domain. They stay reachable here after their mail was deleted.
struct BlockedSendersView: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let book = workspace.addressBook
        let domains = book.domainNames.map(\.main).filter { !book.blockedSenders(in: $0).isEmpty }

        NavigationStack {
            CardList {
                ForEach(domains, id: \.self) { domain in
                    Section {
                        ForEach(book.blockedSenders(in: domain), id: \.self) { sender in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: sender.description).textSelection(.enabled)
                                AsyncButton("Unblock") { try await book.unblockSender(sender, in: domain) }
                                    .buttonStyle(.borderless)
                            }
                        }
                    } header: {
                        Text(verbatim: domain)
                    }
                }
                if domains.isEmpty {
                    ContentUnavailableView(
                        "No blocked senders", systemImage: "person.crop.circle.badge.xmark",
                        description: Text("To block one, open an address and use the menu next to a message.")
                    )
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Blocked senders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
