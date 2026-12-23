import SwiftUI

/// A button for work that takes time. Shows progress, prevents double taps and reports errors.
struct AsyncButton: View {
    let title: LocalizedStringKey
    var role: ButtonRole?
    let action: () async throws -> Void

    @State private var isRunning = false
    @State private var errorMessage: String?

    init(_ title: LocalizedStringKey, role: ButtonRole? = nil, action: @escaping () async throws -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role) {
            isRunning = true
            Task {
                do { try await action() } catch { errorMessage = error.localizedDescription }
                isRunning = false
            }
        } label: {
            HStack {
                Text(title)
                if isRunning {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isRunning)
        .errorAlert($errorMessage)
    }
}

extension View {
    /// Shows the message in an alert until it is dismissed.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "That didn't work",
            isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } },
            presenting: message.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: { text in
            Text(verbatim: text)
        }
    }
}
