import SwiftUI

struct AddressRow: View {
    let entry: AddressEntry
    let showsDomain: Bool
    let isChanging: Bool
    /// When the block ends, or `nil` when it never does.
    let blockEnd: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: entry.address.localPart).font(.headline).lineLimit(2)
                Spacer()
                if isChanging { ProgressView() } else { StatusBadge(status: entry.status) }
            }
            HStack {
                if showsDomain { Text(verbatim: "@\(entry.address.domain)") }
                Spacer()
                if let activity = entry.activity { Text("\(activity.messageCount) messages") }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if let activity = entry.activity {
                HStack {
                    Text(verbatim: activity.lastSender).lineLimit(1)
                    Spacer()
                    Text(activity.lastReceived, format: .relative(presentation: .named))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else {
                Text("No mail found").font(.subheadline).foregroundStyle(.secondary)
            }
            if entry.status == .blocked, let blockEnd {
                Text("Blocked until \(blockEnd.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(Color(.blocked))
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
