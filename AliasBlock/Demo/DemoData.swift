import Foundation

/// The made-up account behind "Try demo".
enum DemoData {
    static let account = MigaduAccount(email: "demo@example.com", apiKey: Secret("demo"))

    static let domains = [
        MigaduDomain(name: "apps.example.com", catchAllDestinations: ["catchall@apps.example.com"]),
        MigaduDomain(name: "shop.example.org", catchAllDestinations: ["inbox@shop.example.org"]),
        MigaduDomain(name: "old.example.net", catchAllDestinations: []),
    ]

    static let aliasDomains = ["apps.example.com": ["a.example.com"]]

    static func makeAPI() -> DemoMigaduAPI {
        DemoMigaduAPI(
            domains: domains,
            mailboxes: [
                MigaduMailbox(
                    address: EmailAddress(localPart: "catchall", domain: "apps.example.com"),
                    recipientDenylist: [],
                    senderDenylist: ["win@lottery.example"]
                ),
                MigaduMailbox(
                    address: EmailAddress(localPart: "inbox", domain: "shop.example.org"),
                    recipientDenylist: []
                ),
            ],
            aliases: [
                MigaduAlias(address: EmailAddress(localPart: "info", domain: "shop.example.org"), destinations: ["inbox@shop.example.org"]),
                block("freegames", "apps.example.com", catchAll: "catchall"),
                block("old-forum", "apps.example.com", catchAll: "catchall"),
                block("raffle", "shop.example.org", catchAll: "inbox"),
            ]
        )
    }

    private static func block(_ name: String, _ domain: String, catchAll: String) -> MigaduAlias {
        MigaduAlias(address: EmailAddress(localPart: name, domain: domain), destinations: ["\(catchAll)@\(domain)"], isInternal: true)
    }

    static func makeReader(now: Date = .now) -> DemoMailboxReader {
        let received: [(alias: String, domain: String, sender: String, hoursAgo: [Double])] = [
            ("musicstream", "apps.example.com", "Music Stream", [3, 170, 900]),
            ("bookclub", "apps.example.com", "Book Club", [20, 190, 360, 530]),
            ("traintickets", "apps.example.com", "Train Tickets", [50]),
            ("freegames", "apps.example.com", "Free Games Daily", [70, 71, 94, 95, 118, 142, 166]),
            ("quiet-maple-47", "apps.example.com", "Recipe Letter", [400, 1100]),
            ("cloudstorage", "apps.example.com", "Cloud Storage", [2100, 2900]),
            ("officeshop", "shop.example.org", "Office Shop", [8, 220]),
            ("printing", "shop.example.org", "Print Service", [130]),
            ("raffle", "shop.example.org", "Summer Raffle", [1400, 1420]),
        ]
        let subjects = ["Your monthly summary", "News for you", "Your receipt", "We changed our terms", ""]
        let messages = received.flatMap { item in
            item.hoursAgo.map { hours in
                ReceivedMessage(
                    messageID: "\(item.alias)-\(hours)",
                    recipients: [EmailAddress(localPart: item.alias, domain: item.domain)],
                    sender: item.sender,
                    senderAddress: "\(Int(hours).isMultiple(of: 2) ? "news" : "service")@\(item.alias).example",
                    subject: subjects[Int(hours) % subjects.count],
                    date: now.addingTimeInterval(-hours * 3600)
                )
            }
        }
        // Like real mail to an alias domain: "To" has the original address, a delivery header the rewritten one.
        let viaAliasDomain = ReceivedMessage(
            messageID: "coffeebar",
            recipients: [EmailAddress(localPart: "coffeebar", domain: "a.example.com"), EmailAddress(localPart: "coffeebar", domain: "apps.example.com")],
            sender: "Coffee Bar",
            senderAddress: "hello@coffeebar.example",
            subject: "Your loyalty card",
            date: now.addingTimeInterval(-30 * 3600)
        )
        // An alias domain the demo user has not added yet, so the app suggests it.
        let viaUnknownAliasDomain = ReceivedMessage(
            messageID: "taxi",
            recipients: [EmailAddress(localPart: "taxi", domain: "s.example.org")],
            sender: "City Taxi",
            senderAddress: "rides@taxi.example",
            subject: "Your ride receipt",
            date: now.addingTimeInterval(-60 * 3600)
        )
        return DemoMailboxReader(
            messages: messages + [viaAliasDomain, viaUnknownAliasDomain],
            aliasDomains: ["s.example.org": "shop.example.org"]
        )
    }
}
