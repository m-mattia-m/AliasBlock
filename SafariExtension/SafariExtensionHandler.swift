import SafariServices

/// Answers the extension's JavaScript with suggestions for the current website.
final class SafariExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let reply = NSExtensionItem()
        reply.userInfo = [SFExtensionMessageKey: suggestions(host: message["host"] as? String, domain: message["domain"] as? String)]
        context.completeRequest(returningItems: [reply])
    }

    /// Empty when no domain is set up in the app.
    private func suggestions(host: String?, domain: String?) -> [String: Any] {
        guard let shared = AppGroupDomainsStore().load() else { return [:] }
        let selected = domain.flatMap { shared.names.contains($0) ? $0 : nil } ?? shared.defaultName
        let named = host.flatMap(ServiceName.from).map { EmailAddress(localPart: $0, domain: selected) }
        let addresses = [named, AddressGenerator.suggest(domain: selected)].compactMap(\.self)
        return ["domains": shared.names, "domain": selected, "addresses": addresses.map(\.description)]
    }
}
