# Architecture

```
Features (screens)  →  Core (rules)  →  Services (Migadu, mail, Keychain)
                                             ↑
                                        Demo (made-up versions)
```

Screens never talk to a server directly. `Core` only knows protocols such as `MigaduAPI` and `MailboxReader`, so demo mode and tests can replace the real services. `App/AppServices.swift` is the one place that chooses between them.

## Who does what

| Type | Job |
| --- | --- |
| `AppState` | Decides between setup and main screens |
| `Workspace` | The connected account and its settings |
| `AddressBook` | The address list: refresh, search, block, unblock |
| `BlockingService` | Blocks and unblocks addresses and senders safely |
| `AddressScanner` | Turns received messages into a list of addresses |
| `HealthChecker` | Collects the state of a domain |
| `AliasDNSCheck` | Looks up the DNS records of alias domains, because Migadu's diagnostics refuse them |
| `MigaduClient` | Sends requests to the Migadu API |
| `IMAPMailboxReader` | Reads mail headers. The only file that uses SwiftMail |

## How blocking works

A blocked address is an **internal alias** with the same name on the main domain. Its only destination is the catch-all mailbox. The [README](../README.md#how-it-works) shows the flow as a chart.

- **Why an alias:** an address that exists should take priority over the catch-all, and Migadu's [API guide](https://www.migadu.com/api) says about internal aliases that "no external messages would be accepted". The mail is therefore refused before any mailbox or forwarding. This is not confirmed with real mail yet.
- **Why not the recipient denylist:** earlier versions used it. The admin panel says it compares the "To" header and drops mail silently, without a bounce. In December 2026, mail to a blocked address still arrived through the mailbox's forwarding.
- **Limit:** internal aliases still accept mail sent through Migadu's own servers, so another Migadu customer may get through.

Blocking runs these steps:

1. Find the domain's catch-all mailbox and read its settings and all aliases. Stop if anything fails.
2. Refuse if the address is a real mailbox, identity or normal alias.
3. Create the internal alias.
4. Read the aliases again. If Migadu did not make it internal, delete it, because it would deliver mail.

`MigaduAlias.isBlock` decides what counts as a block: internal, with the catch-all mailbox as the only destination. Only such aliases are ever deleted. An alias like that made in the admin panel counts as a block too.

### Blocks from earlier versions

`moveOldBlocks` runs on a refresh. It replaces each address on the recipient denylist with an internal alias, and removes the entry only after Migadu confirmed the alias. Patterns such as `spam-*` and addresses in use stay on the denylist.

## Blocked senders

Blocking a sender keeps the address active. It uses the mailbox's `sender_denylist`. Migadu can only replace the whole list, so every change reads it, changes one entry, sends it back and reads it again. A change made in the admin panel at the same moment could be lost.

- The list belongs to the mailbox, so it applies to every address of the domain.
- It may not stop mail that the mailbox forwards, like the recipient denylist.
- Migadu's documentation does not say whether it compares the visible "From" address or the technical envelope sender.
- Sender blocks have no end date.

## Timed blocks

`BlockTimer` remembers end dates in the app, and `AddressBook` unblocks expired addresses on a refresh.

- There is no background work, so a block ends the next time the app is opened after its time is over.
- Blocked addresses without a timer never end. That includes every block made in the admin panel.
- When an address was unblocked elsewhere, its timer is forgotten, so it can't end a later block.

## Changing the iPhone

`SetupCopy` holds everything needed to set the app up again, but never the API key or a password. `Workspace` saves it after every change, always locally (part of the iPhone backup) and also in iCloud when the user turned that on. The setup offers the newest copy it finds. The iCloud part is switched off until the app is signed by a paid team, see [Development](development.md).

This is a copy for restoring, not a sync: two iPhones do not exchange changes while both are in use.

## Alias domains

Migadu can give a domain more names. It [rewrites](https://migadu.com/guides/domain_aliasing/) mail for `taxi@s.example.com` to `taxi@services.example.com` before delivery, so both are one address with two spellings. `DomainNames` holds this rule.

- Migadu's API does not list alias domains, so the user adds them under Settings → the domain. `AddressScanner` suggests sibling domains it finds in the mail.
- The list shows the spelling the mail was sent to.
- Blocking creates one alias on the main domain. Because of the rewriting it should cover every spelling.

## Address suggestions outside the app

Two extensions suggest addresses while the user signs up somewhere. They share `Shared/` with the app: `EmailAddress`, `AddressGenerator`, `ServiceName` ("www.netflix.com" becomes `netflix`) and `SharedDomains`.

- **Data:** `Workspace` writes only the domain names to the App Group. The extensions never see logins, addresses or mail, and demo data is not shared.
- **Safari:** `content.js` shows a button at email fields. After a tap it asks `background.js`, which asks `SafariExtensionHandler`. The list lives in a closed shadow root, so the website can't read the user's domains. `popup.html` offers the same list from Safari's page menu, for pages where the button does not appear.
- **AutoFill:** `AutoFillViewController` inserts text into any app. For ordinary text fields, iOS does not tell it which app or website is open, so the user types the service name. For login fields iOS passes the website, so the name can be suggested. That path is not tested yet.

## Rules worth keeping

- Migadu decides what is blocked. The saved list is only a cache.
- The app writes only blocking aliases and the catch-all mailbox's two denylists. It never changes other aliases, mailboxes or forwardings.
- Subjects are shown but never saved, because they can contain login codes.
- Mail bodies are never read, and messages are never marked as read.
- `Secret` hides keys and passwords from logs. `reveal()` belongs only in the code that signs in.

## The mail library

The app uses [SwiftMail](https://github.com/Cocoanetics/SwiftMail). MailCore 2 was the first choice but failed a trial in December 2026: Xcode 27.3 rejects its package ("defaultLocalization not set"), and each fresh checkout downloads more than 6 GB of dependencies.

To replace SwiftMail, write another `MailboxReader` and use it in `AppServices.live`.
