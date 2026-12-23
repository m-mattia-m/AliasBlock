import Foundation

/// One line on the Health screen.
struct HealthCheck: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable { case dns, aliasDNS(String), catchAll, api, mailLogin }
    enum Result: Hashable, Sendable { case ok, warning, failed, unknown }

    let kind: Kind
    let result: Result
    let detail: String

    var id: Kind { kind }
}

/// Collects the state of one domain. It only reads: nothing is repaired automatically.
struct HealthChecker: Sendable {
    let api: any MigaduAPI
    let reader: any MailboxReader
    let resolver: any DNSResolver

    func check(domain: String, aliases: [String] = [], login: MailboxLogin?) async -> [HealthCheck] {
        async let dns = checkDNS(domain)
        async let aliasDNS = checkAliases(aliases)
        async let catchAll = checkCatchAll(domain)
        async let connection = checkAPI(domain)
        async let mailLogin = checkMailLogin(login)
        return await [dns] + aliasDNS + [catchAll, connection, mailLogin]
    }

    /// Uses Migadu's own diagnostics. Only alias domains need `AliasDNSCheck`.
    private func checkDNS(_ domain: String) async -> HealthCheck {
        do {
            return describe(try await api.diagnostics(for: domain))
        } catch {
            return HealthCheck(kind: .dns, result: .unknown, detail: error.localizedDescription)
        }
    }

    private func checkAliases(_ aliases: [String]) async -> [HealthCheck] {
        var checks: [HealthCheck] = []
        for alias in aliases { checks.append(await AliasDNSCheck(resolver: resolver).check(alias)) }
        return checks
    }

    private func describe(_ report: DiagnosticsReport) -> HealthCheck {
        switch report.passed {
        case true?:
            return HealthCheck(kind: .dns, result: .ok, detail: String(localized: "Migadu reports that all DNS records are fine."))
        case false?:
            let names = report.failedChecks.joined(separator: ", ")
            return HealthCheck(kind: .dns, result: .failed, detail: String(localized: "Migadu reports a problem: \(names)"))
        case nil where !report.unreadable.isEmpty:
            let details = report.unreadable.joined(separator: ", ")
            return HealthCheck(kind: .dns, result: .unknown, detail: String(localized: "The app does not understand part of Migadu's answer (\(details)). Check it in the admin panel."))
        case nil:
            return HealthCheck(kind: .dns, result: .unknown, detail: String(localized: "Migadu answered, but the app could not read the result. Check it in the admin panel."))
        }
    }

    private func checkCatchAll(_ domain: String) async -> HealthCheck {
        do {
            let catchAll = try await BlockingService(api: api).findCatchAll(of: domain)
            if let mailbox = catchAll.mailbox {
                return HealthCheck(kind: .catchAll, result: .ok, detail: String(localized: "Delivers to \(mailbox.description)"))
            }
            return HealthCheck(kind: .catchAll, result: .warning, detail: BlockingError.catchAllNotReady(catchAll).localizedDescription)
        } catch {
            return HealthCheck(kind: .catchAll, result: .unknown, detail: error.localizedDescription)
        }
    }

    private func checkAPI(_ domain: String) async -> HealthCheck {
        do {
            _ = try await api.domain(named: domain)
            return HealthCheck(kind: .api, result: .ok, detail: String(localized: "The API key works."))
        } catch {
            return HealthCheck(kind: .api, result: .failed, detail: error.localizedDescription)
        }
    }

    private func checkMailLogin(_ login: MailboxLogin?) async -> HealthCheck {
        guard let login else {
            return HealthCheck(kind: .mailLogin, result: .warning, detail: String(localized: "No mailbox login. Received addresses can't be found."))
        }
        do {
            try await reader.checkLogin(login)
            return HealthCheck(kind: .mailLogin, result: .ok, detail: String(localized: "Signed in as \(login.username)"))
        } catch {
            return HealthCheck(kind: .mailLogin, result: .failed, detail: error.localizedDescription)
        }
    }
}
