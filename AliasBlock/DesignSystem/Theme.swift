import SwiftUI

extension View {
    /// The app's page background, also behind lists and forms.
    func screenBackground() -> some View {
        scrollContentBackground(.hidden).background(Color(.page).ignoresSafeArea())
    }
}

/// Migadu's admin panel, linked from guides and the Health screen.
enum MigaduLinks {
    static let adminPanel = URL(string: "https://admin.migadu.com")!
}
