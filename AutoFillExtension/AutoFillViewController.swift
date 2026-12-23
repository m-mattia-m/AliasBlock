import AuthenticationServices
import SwiftUI

/// Opened by iOS when the user chooses AutoFill in a text field and then AliasBlock.
/// It only fills in addresses. Passwords stay with the user's password manager.
///
/// Its Info.plist still says that it provides passwords, so that iOS offers it in login fields too
/// and tells it the website.
final class AutoFillViewController: ASCredentialProviderViewController {
    /// For any text field. iOS does not tell which app or website it belongs to.
    override func prepareInterfaceForUserChoosingTextToInsert() {
        show(service: "") { [weak self] address in
            self?.extensionContext.completeRequest(withTextToInsert: address.description)
        }
    }

    /// For the fields of a login. Fills in the address as the user name and leaves the password empty.
    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        let website = serviceIdentifiers.first.map { $0.type == .URL ? URL(string: $0.identifier)?.host() ?? "" : $0.identifier }
        show(service: website.flatMap(ServiceName.from) ?? "") { [weak self] address in
            self?.extensionContext.completeRequest(withSelectedCredential: ASPasswordCredential(user: address.description, password: ""))
        }
    }

    private func show(service: String, onChoose: @escaping (EmailAddress) -> Void) {
        let view = SuggestionView(domains: AppGroupDomainsStore().load(), service: service, onChoose: onChoose) { [weak self] in
            self?.extensionContext.cancelRequest(withError: ASExtensionError(.userCanceled))
        }
        let content = UIHostingController(rootView: view)
        addChild(content)
        content.view.frame = self.view.bounds
        content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(content.view)
        content.didMove(toParent: self)
    }
}
