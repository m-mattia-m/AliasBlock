import SwiftUI

/// Numbered instructions with a link to the Migadu admin panel.
struct GuideSteps: View {
    let steps: [LocalizedStringKey]

    var body: some View {
        NumberedSteps(steps: steps)
        Link(destination: MigaduLinks.adminPanel) {
            Label("Open Migadu admin panel", systemImage: "arrow.up.right.square")
        }
    }
}

struct NumberedSteps: View {
    let steps: [LocalizedStringKey]

    var body: some View {
        ForEach(steps.indices, id: \.self) { index in
            Label {
                Text(steps[index])
            } icon: {
                Image(systemName: "\(index + 1).circle.fill").foregroundStyle(.tint)
            }
            .font(.subheadline)
        }
    }
}
