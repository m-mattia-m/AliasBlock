import SwiftUI

struct MainTabView: View {
    var body: some View {
        TabView {
            Tab("Addresses", systemImage: "at") { AddressListView() }
            Tab("Health", systemImage: "heart.text.square") { HealthView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
    }
}
