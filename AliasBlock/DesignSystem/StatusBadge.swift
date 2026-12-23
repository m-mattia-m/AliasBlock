import SwiftUI

/// Shows Active or Blocked with an icon and text, so it does not depend on colour alone.
struct StatusBadge: View {
    let status: AddressEntry.Status

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status == .blocked ? "nosign" : "checkmark.circle.fill").accessibilityHidden(true)
            Text(title)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(status == .blocked ? Color(.blocked) : Color(.active))
    }

    private var title: LocalizedStringKey { status == .blocked ? "Blocked" : "Active" }
}
