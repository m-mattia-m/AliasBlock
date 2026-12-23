import Foundation

/// Compares the DNS records of an alias domain with Migadu's instructions.
///
/// Migadu's own diagnostics refuse alias domains, so the app looks these up itself.
struct AliasDNSCheck: Sendable {
    enum Record: String, CaseIterable, Sendable { case mx = "MX", spf = "SPF", dkim = "DKIM" }

    let resolver: any DNSResolver

    func check(_ alias: String) async -> HealthCheck {
        let kind = HealthCheck.Kind.aliasDNS(alias)
        do {
            async let mailServers = resolver.records(of: alias, .mx)
            async let hasSPF = hasSPF(alias)
            async let hasDKIM = hasDKIM(alias)

            let servers = Set(try await mailServers)
            let expected: Set = ["aspmx1.migadu.com", "aspmx2.migadu.com"]
            guard !servers.isDisjoint(with: expected) else {
                return HealthCheck(kind: kind, result: .failed, detail: String(localized: "The MX records don't point to Migadu, so mail to this domain does not arrive there."))
            }
            var different: [Record] = []
            if servers != expected { different.append(.mx) }
            if try await !hasSPF { different.append(.spf) }
            if try await !hasDKIM { different.append(.dkim) }
            guard different.isEmpty else {
                let names = different.map(\.rawValue).joined(separator: ", ")
                return HealthCheck(kind: kind, result: .warning, detail: String(localized: "Mail can arrive, but these records differ from Migadu's instructions: \(names)"))
            }
            return HealthCheck(kind: kind, result: .ok, detail: String(localized: "MX, SPF and DKIM match Migadu's instructions."))
        } catch {
            return HealthCheck(kind: kind, result: .unknown, detail: error.localizedDescription)
        }
    }

    /// A domain with two SPF records is invalid, so there must be exactly one.
    private func hasSPF(_ alias: String) async throws -> Bool {
        let policies = try await resolver.records(of: alias, .txt)
            .map { $0.split(separator: " ") }
            .filter { $0.first == "v=spf1" }
        return policies.count == 1 && policies[0].contains("include:spf.migadu.com")
    }

    private func hasDKIM(_ alias: String) async throws -> Bool {
        for key in ["key1", "key2", "key3"] {
            let target = try await resolver.records(of: "\(key)._domainkey.\(alias)", .cname)
            guard target == ["\(key).\(alias)._domainkey.migadu.com".lowercased()] else { return false }
        }
        return true
    }
}
