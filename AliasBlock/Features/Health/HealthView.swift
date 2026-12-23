import SwiftUI

/// Shows whether each domain is set up correctly. Problems are fixed in the Migadu admin panel.
struct HealthView: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        let health = workspace.health
        NavigationStack {
            CardList {
                ForEach(health.domains) { domain in
                    Section(domain.name) {
                        if let checks = health.checks[domain] {
                            ForEach(checks) { HealthRow(check: $0) }
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    }
                }
                Section("Set up the catch-all") {
                    GuideSteps(steps: [
                        "In the Migadu admin panel, open the domain and check that a mailbox exists.",
                        "Open the domain's catch-all setting and choose exactly one mailbox.",
                        "Come back here and pull down to check again.",
                    ])
                }
            }
            .navigationTitle("Health")
            .refreshable { await health.check() }
            .task(id: ObjectIdentifier(health)) { await health.check() }
        }
    }
}

private struct HealthRow: View {
    let check: HealthCheck

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(resultText).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                }
                Text(verbatim: check.detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: LocalizedStringKey {
        switch check.kind {
        case .dns: "DNS records"
        case .aliasDNS(let alias): "DNS of \(alias)"
        case .catchAll: "Catch-all"
        case .api: "API access"
        case .mailLogin: "Mailbox login"
        }
    }

    private var resultText: LocalizedStringKey {
        switch check.result {
        case .ok: "OK"
        case .warning: "Attention"
        case .failed: "Problem"
        case .unknown: "Unknown"
        }
    }

    private var symbol: String {
        switch check.result {
        case .ok: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failed: "xmark.octagon.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }

    private var color: Color {
        switch check.result {
        case .ok: Color(.active)
        case .warning: .orange
        case .failed: Color(.blocked)
        case .unknown: .secondary
        }
    }
}
