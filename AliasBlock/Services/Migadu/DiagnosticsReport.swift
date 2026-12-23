import Foundation

/// The result of Migadu's own DNS diagnostics.
///
/// Migadu does not document the format. Seen on the real API in November 2026:
/// `{"status": "ok", "checks": {"verify": "ok", "nameservers": "ok", "spf": "ok", "mx": "ok", "dkim": "ok"}}`
/// How a failed check looks is not known. Anything this cannot read counts as `nil` ("unknown"),
/// so the app never claims that DNS is fine by mistake.
struct DiagnosticsReport: Equatable, Sendable {
    /// `true` passed, `false` failed, `nil` not understood.
    let results: [String: Bool?]
    /// What Migadu sent for the checks that were not understood, such as "mx: pending".
    let unreadable: [String]

    var passed: Bool? {
        if results.values.contains(false) { return false }
        guard !results.isEmpty, !results.values.contains(nil) else { return nil }
        return true
    }

    var failedChecks: [String] {
        results.filter { $0.value == false }.keys.sorted()
    }

    init(results: [String: Bool?], unreadable: [String] = []) {
        self.results = results
        self.unreadable = unreadable
    }

    init(data: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            self.init(results: [:])
            return
        }
        // The overall "status" stays in the results, so a failure there is never missed.
        var checks = object
        if let nested = checks.removeValue(forKey: "checks") as? [String: Any] {
            guard !nested.isEmpty else {
                self.init(results: [:])
                return
            }
            checks.merge(nested) { _, check in check }
        }
        let ignoredKeys: Set = ["domain_name", "domain", "name", "checked_at"]
        var results: [String: Bool?] = [:]
        var unreadable: [String] = []
        for (name, value) in checks where !ignoredKeys.contains(name) {
            let outcome = Self.outcome(of: value)
            results.updateValue(outcome, forKey: name)
            if outcome == nil { unreadable.append("\(name): \(String(describing: value).prefix(60))") }
        }
        self.init(results: results, unreadable: unreadable.sorted())
    }

    private static func outcome(of value: Any) -> Bool? {
        switch value {
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID():
            return number.boolValue
        case let text as String:
            switch text.lowercased() {
            case "ok", "pass", "passed", "passing", "valid", "success": return true
            case "fail", "failed", "failing", "invalid", "error", "missing": return false
            default: return nil
            }
        case let details as [String: Any]:
            for key in ["ok", "passed", "valid", "status", "state", "result"] {
                if let nested = details[key] { return outcome(of: nested) }
            }
            return nil
        default:
            return nil
        }
    }
}
