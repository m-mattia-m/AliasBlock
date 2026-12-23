import SwiftUI

/// Lets the user choose domains, and shows where each chosen one delivers its mail.
struct DomainPicker: View {
    let names: [String]
    @Binding var selection: Set<String>
    /// Keeps the last selected domain switched on.
    var needsOneDomain = false
    let catchAll: (String) async throws -> CatchAll

    var body: some View {
        Section {
            ForEach(names, id: \.self) { name in
                Toggle(isOn: isSelected(name)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name)
                        if selection.contains(name) { CatchAllLabel(domain: name, load: catchAll) }
                    }
                }
                .disabled(needsOneDomain && selection == [name])
            }
            if names.isEmpty { Text("This account has no domains.").foregroundStyle(.secondary) }
        } footer: {
            Text("Choose the domains whose catch-all addresses you want to manage.")
        }
    }

    private func isSelected(_ name: String) -> Binding<Bool> {
        Binding {
            selection.contains(name)
        } set: { isOn in
            if isOn { selection.insert(name) } else { selection.remove(name) }
        }
    }
}

private struct CatchAllLabel: View {
    let domain: String
    let load: (String) async throws -> CatchAll
    @State private var text = String(localized: "Checking catch-all…")
    @State private var isProblem = false

    var body: some View {
        // Not a Label, because a Toggle puts a second label's icon on its own line.
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: isProblem ? "exclamationmark.triangle" : "tray.and.arrow.down").accessibilityHidden(true)
            Text(verbatim: text)
        }
        .font(.footnote)
        .foregroundStyle(isProblem ? Color(.blocked) : .secondary)
        .task {
            do {
                let catchAll = try await load(domain)
                isProblem = catchAll.mailbox == nil
                text = catchAll.mailbox?.description ?? BlockingError.catchAllNotReady(catchAll).localizedDescription
            } catch {
                isProblem = true
                text = error.localizedDescription
            }
        }
    }
}
