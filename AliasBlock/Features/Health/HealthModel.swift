import Foundation
import Observation

@MainActor @Observable
final class HealthModel {
    let domains: [SelectedDomain]
    private(set) var checks: [SelectedDomain: [HealthCheck]] = [:]
    private(set) var isChecking = false

    private let names: [DomainNames]
    private let checker: HealthChecker
    private let credentials: any CredentialStore

    init(api: any MigaduAPI, services: AppServices, settings: AppSettings) {
        domains = settings.selectedDomains
        names = settings.selectedDomains.map(settings.names)
        checker = HealthChecker(api: api, reader: services.mailboxReader, resolver: services.dnsResolver)
        credentials = services.credentials
    }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        // Own task, because SwiftUI may cancel a pull-to-refresh early.
        await Task {
            for (domain, names) in zip(domains, names) {
                let login = try? credentials.mailboxLogin(for: domain)
                checks[domain] = await checker.check(domain: domain.name, aliases: names.aliases, login: login)
            }
        }.value
    }
}
