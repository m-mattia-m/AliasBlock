import SwiftUI

/// The steps around blocking: confirm, run, report an error, offer Undo. Shared by the list, detail and sheet.
@MainActor @Observable
final class BlockFlow {
    struct Request: Hashable {
        let address: EmailAddress
        let duration: BlockDuration
    }

    /// A sender, and the address whose messages the user was looking at.
    struct SenderRequest: Hashable {
        let sender: EmailAddress
        let address: EmailAddress
        let domain: String
    }

    var requestToConfirm: Request?
    var senderToConfirm: SenderRequest?
    var errorMessage: String?
    private(set) var recentlyUnblocked: EmailAddress?
    /// The end date to restore when the last unblock is undone.
    private var undoTimer: BlockTimer?
    /// Goes up with each successful change. Drives the haptic feedback.
    private(set) var successCount = 0

    func askToBlock(_ address: EmailAddress, for duration: BlockDuration) {
        requestToConfirm = Request(address: address, duration: duration)
    }

    func block(_ request: Request, in book: AddressBook) {
        run { try await book.block(request.address, for: request.duration) }
    }

    func blockSender(_ request: SenderRequest, in book: AddressBook) {
        run { try await book.blockSender(request.sender, in: request.domain) }
    }

    func unblockSender(_ sender: EmailAddress, in domain: String, _ book: AddressBook) {
        run { try await book.unblockSender(sender, in: domain) }
    }

    func undoUnblock(in book: AddressBook) {
        guard let address = recentlyUnblocked else { return }
        let timer = undoTimer
        run { try await book.block(address, timer: timer) }
    }

    private func run(_ block: @escaping () async throws -> Void) {
        recentlyUnblocked = nil
        Task {
            do {
                try await block()
                successCount += 1
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func unblock(_ address: EmailAddress, in book: AddressBook) {
        let timer = book.blockTimer(for: address)
        Task {
            do {
                try await book.unblock(address)
                successCount += 1
                undoTimer = timer
                recentlyUnblocked = address
                try? await Task.sleep(for: .seconds(8))
                if recentlyUnblocked == address { recentlyUnblocked = nil }
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

/// The confirmation and error alerts. `isActive` is false while a sheet shows its own.
struct BlockFlowAlerts: ViewModifier {
    @Environment(Workspace.self) private var workspace
    @Bindable var blocker: BlockFlow
    var isActive = true
    var didConfirm: () -> Void = {}

    func body(content: Content) -> some View {
        content
            .alert(
                "Block this address?",
                isPresented: Binding { isActive && blocker.requestToConfirm != nil } set: { if !$0 { blocker.requestToConfirm = nil } },
                presenting: blocker.requestToConfirm
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button("Block", role: .destructive) {
                    blocker.block(request, in: workspace.addressBook)
                    didConfirm()
                }
            } message: { request in
                let spellings = [request.address] + workspace.addressBook.otherSpellings(of: request.address)
                Text("\(spellings.map(\.description).joined(separator: "\n"))\n\nMigadu will reject all mail to this address, including password resets and receipts.\n\nBlocking time: \(request.duration.name)")
            }
            .alert(
                "Block this sender?",
                isPresented: Binding { isActive && blocker.senderToConfirm != nil } set: { if !$0 { blocker.senderToConfirm = nil } },
                presenting: blocker.senderToConfirm
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button("Block sender", role: .destructive) { blocker.blockSender(request, in: workspace.addressBook) }
            } message: { request in
                Text("\(request.sender.description)\n\nMigadu blocks this sender for all addresses of \(request.domain), not only for \(request.address.localPart). Your address stays active. The block stays until you remove it.")
            }
            .errorAlert(Binding { isActive ? blocker.errorMessage : nil } set: { blocker.errorMessage = $0 })
            .sensoryFeedback(.success, trigger: blocker.successCount) { _, _ in isActive }
    }
}

/// Offers to block an address again right after it was unblocked.
struct UndoBanner: View {
    @Environment(Workspace.self) private var workspace
    let blocker: BlockFlow

    var body: some View {
        if let address = blocker.recentlyUnblocked {
            HStack {
                Text("Unblocked \(address.localPart)").lineLimit(1)
                Spacer()
                Button("Undo") { blocker.undoUnblock(in: workspace.addressBook) }.bold()
            }
            .padding()
            .glassEffect()
            .padding(.horizontal)
            .padding(.bottom, 64)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
