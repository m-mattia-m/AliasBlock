import SwiftUI

/// The same content as docs/privacy-policy.md. Change both together.
struct PrivacyPolicyView: View {
    var body: some View {
        CardList {
            Section {
                Text("The developer of AliasBlock receives no data from you.").bold()
                Text("The app has no server of its own, no ads, no analytics and no tracking.")
            }
            Section("What the app uses") {
                Text("**Your logins:** account email, API key and mailbox logins. They are used only to sign in to your Migadu account. The API key and passwords are stored in this iPhone's Keychain.")
                Text("**Mail headers:** recipient, sender, subject and date of received mail. The app never opens the content of a message. Subjects and message lists are not saved.")
                Text("**Web pages:** if you turn on the Safari extension, it looks for email fields on the websites you allow, and fills in an address when you tap one. It saves nothing and sends nothing to anyone. It knows only your domain names.")
                Text("**Saved on the iPhone:** a list of your addresses with last sender, date and message count, blocked addresses and senders, your settings and the end dates of blocks.")
            }
            Section("Where data goes") {
                Text("**Migadu:** the app talks directly to your Migadu account, over encrypted connections. Migadu's own privacy policy applies there.")
                Text("**DNS:** to check your alias domains, the app looks up their public records with the DNS servers your iPhone uses.")
                Text("**iPhone backup:** settings, account email, mailbox usernames and end dates of blocks can be part of your backup. The API key and passwords are not included in a copy for another iPhone.")
                Text("**iCloud:** if the app offers it and you turn it on, the same settings are saved in your own iCloud, without the API key and passwords.")
                Text("**Apple:** if you share analytics with app developers in the iOS settings, Apple may pass on crash reports.")
            }
            Section("Deleting your data") {
                Text("Sign out in Settings to remove logins, settings and saved addresses from the iPhone. If you turned on iCloud, turn it off first to delete that copy too. Mail and blocks stay in your Migadu account.")
            }
            Section("Questions") {
                Text("Use the support link on the app's App Store page.")
            }
        }
        .navigationTitle("Privacy policy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
