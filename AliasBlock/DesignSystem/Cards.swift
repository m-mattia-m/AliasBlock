import SwiftUI

/// A list with the app's page and card colours.
struct CardList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List { Group { content }.listRowBackground(Color(.card)) }.screenBackground()
    }
}

/// A form with the app's page and card colours.
struct CardForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { Group { content }.listRowBackground(Color(.card)) }.screenBackground()
    }
}
