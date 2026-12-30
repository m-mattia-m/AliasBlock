import SwiftUI

struct AddressDetailView: View {
    @Environment(Workspace.self) private var workspace
    let address: EmailAddress
    let blocker: BlockFlow
    /// Whether the list of messages starts open.
    var showsMessages = false
    /// Chosen for this address before blocking it. `nil` uses the default from Settings.
    @State private var chosenDuration: BlockDuration?

    var body: some View {
        let book = workspace.addressBook
        let entry = book.entry(for: address)
        let unavailableReason = book.reasonChangesAreUnavailable(for: address)

        CardList {
            Section {
                Text(verbatim: address.description).font(.title3.weight(.semibold)).textSelection(.enabled)
                Button("Copy address", systemImage: "doc.on.doc") { UIPasteboard.general.string = address.description }
                if let entry { LabeledContent("Status") { StatusBadge(status: entry.status) } }
            }
            let otherSpellings = book.otherSpellings(of: address)
            if !otherSpellings.isEmpty {
                Section {
                    ForEach(otherSpellings, id: \.self) { Text(verbatim: $0.description).textSelection(.enabled) }
                } header: {
                    Text("Same address")
                } footer: {
                    Text("Migadu delivers these to the same place, so blocking always covers all of them.")
                }
            }
            if let activity = entry?.activity {
                Section("Received mail") {
                    LabeledContent("Last sender", value: activity.lastSender)
                    LabeledContent("Last received", value: activity.lastReceived.formatted(date: .abbreviated, time: .shortened))
                    ReceivedMessages(activity: activity, blocker: blocker, canChange: unavailableReason == nil, isExpanded: showsMessages)
                }
            } else {
                Section("Received mail") {
                    if !canFindMail {
                        Text("No mailbox login. Received addresses can't be found.")
                    } else if book.isRefreshing {
                        ProgressView("Reading received mail…")
                    } else {
                        Text("No mail found. Pull down to check again.")
                    }
                }
                .foregroundStyle(.secondary)
            }
            let isBlocked = entry?.status == .blocked
            let blockEnd = book.blockTimer(for: address)?.endsAt
            let newDuration = chosenDuration ?? workspace.settings.defaultBlockDuration
            Section {
                BlockDurationPicker(title: "Blocking time", selection: Binding {
                    isBlocked ? book.blockTimer(for: address)?.duration ?? .forever : newDuration
                } set: { duration in
                    if isBlocked { book.setBlockDuration(duration, for: address) } else { chosenDuration = duration }
                })
                .disabled(book.isChanging(address))
                if isBlocked, let blockEnd {
                    LabeledContent("Blocked until", value: blockEnd.formatted(date: .abbreviated, time: .shortened))
                }
                if book.isChanging(address) {
                    ProgressView().frame(maxWidth: .infinity)
                } else if isBlocked {
                    Button("Unblock", systemImage: "checkmark.circle") { blocker.unblock(address, in: book) }
                        .disabled(unavailableReason != nil)
                } else {
                    Button("Block", systemImage: "nosign", role: .destructive) { blocker.askToBlock(address, for: newDuration) }
                        .tint(Color(.blocked))
                        .disabled(unavailableReason != nil)
                }
            } footer: {
                if let unavailableReason {
                    Text(verbatim: unavailableReason)
                } else if isBlocked, blockEnd != nil {
                    Text("Migadu rejects all mail to this address. A new block can take a few minutes to work. Once the time is over, the app unblocks it the next time you open it.")
                } else if isBlocked {
                    Text("Migadu rejects all mail to this address. A new block can take a few minutes to work.")
                } else {
                    Text("Blocking also rejects password resets and receipts sent to this address.")
                }
            }
        }
        .refreshable { await book.refresh() }
        .navigationTitle(address.localPart)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Without a mailbox login the app can't read any mail of this domain.
    private var canFindMail: Bool {
        let main = workspace.addressBook.names(for: address)?.main
        return workspace.domains.first { $0.name == main }.map(workspace.hasMailboxLogin) ?? false
    }
}

/// The number of messages, which opens to show what each one is about.
private struct ReceivedMessages: View {
    @Environment(Workspace.self) private var workspace
    let activity: AddressActivity
    let blocker: BlockFlow
    /// Whether Migadu can be changed right now.
    let canChange: Bool
    @State var isExpanded: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            if activity.messages.isEmpty {
                Text("The subjects appear once the mailbox was read.").foregroundStyle(.secondary)
            }
            ForEach(Array(activity.messages.enumerated()), id: \.offset) { _, message in
                let sender = EmailAddress(message.senderAddress)
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        if message.subject.isEmpty {
                            Text("No subject").italic()
                        } else {
                            Text(verbatim: message.subject).textSelection(.enabled)
                        }
                        Text(verbatim: message.sender).font(.footnote).foregroundStyle(.secondary)
                        // The name can be anything, so the address shows who really sent it.
                        if !message.senderAddress.isEmpty, message.senderAddress != message.sender {
                            Text(verbatim: message.senderAddress).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if let sender, workspace.addressBook.isSenderBlocked(sender, for: activity.address) {
                            Label("Sender blocked", systemImage: "nosign").font(.footnote).foregroundStyle(Color(.blocked))
                        }
                        Text(message.date.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    if let sender {
                        Spacer()
                        senderMenu(for: sender)
                    }
                }
            }
        } label: {
            LabeledContent("Messages", value: activity.messageCount.formatted())
        }
    }

    @ViewBuilder
    private func senderMenu(for sender: EmailAddress) -> some View {
        let book = workspace.addressBook
        if book.isChangingSender(sender) {
            ProgressView()
        } else if let domain = book.names(for: activity.address)?.main {
            Menu {
                Button("Copy sender", systemImage: "doc.on.doc") { UIPasteboard.general.string = sender.description }
                if book.isSenderBlocked(sender, for: activity.address) {
                    Button("Unblock sender", systemImage: "checkmark.circle") { blocker.unblockSender(sender, in: domain, book) }
                        .disabled(!canChange)
                } else {
                    Button("Block sender", systemImage: "nosign", role: .destructive) {
                        blocker.senderToConfirm = BlockFlow.SenderRequest(sender: sender, address: activity.address, domain: domain)
                    }
                    .disabled(!canChange)
                }
            } label: {
                Label("Sender options", systemImage: "ellipsis.circle").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
            }
        }
    }
}
