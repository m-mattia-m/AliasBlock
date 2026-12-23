import SwiftUI

/// The choice of blocking times. Used by an address and by Settings.
struct BlockDurationPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: BlockDuration

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(BlockDuration.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
        }
    }
}
