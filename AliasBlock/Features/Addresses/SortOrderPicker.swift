import SwiftUI

/// The choice of sort orders. Used by the address list and by Settings.
struct SortOrderPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: AddressSortOrder

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Newest mail").tag(AddressSortOrder.newest)
            Text("Oldest mail").tag(AddressSortOrder.oldest)
            Text("Most messages").tag(AddressSortOrder.mostMessages)
            Text("Fewest messages").tag(AddressSortOrder.fewestMessages)
            Text("Alphabetical (A–Z)").tag(AddressSortOrder.alphabetical)
            Text("Alphabetical (Z–A)").tag(AddressSortOrder.alphabeticalDescending)
        }
    }
}
