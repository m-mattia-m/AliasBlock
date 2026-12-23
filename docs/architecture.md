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
| `BlockingService` | Changes the denylist safely |
| `AddressScanner` | Turns received messages into a list of addresses |
| `HealthChecker` | Collects the state of a domain |
| `AliasDNSCheck` | Looks up the DNS records of alias domains, because Migadu's diagnostics refuse them |
| `MigaduClient` | Sends requests to the Migadu API |
| `IMAPMailboxReader` | Reads mail headers. The only file that uses SwiftMail |

## How blocking works

Migadu can only replace the whole denylist, so a mistake could delete existing blocks. Every change therefore:

1. finds the domain's catch-all mailbox,
2. reads its current denylist, and stops if that fails or the field is missing,
3. changes one address (in all its spellings, see below) and keeps all other entries exactly as they are,
4. sends the list and reads it again to confirm.

Changes run one after another. Migadu offers no protection against two devices writing at the same moment, so a change made in the admin panel between steps 2 and 4 could be lost.

## Blocked senders

Blocking a sender keeps the address active. It uses the mailbox's `sender_denylist` with the same steps as above.

- The list belongs to the mailbox, so it applies to every address of the domain.
- Migadu does not document whether it compares the visible "From" address or the technical envelope sender, nor whether it bounces such mail or files it as spam.
- Sender blocks have no end date.

## Timed blocks

Migadu's denylist has no end dates. `BlockTimer` remembers them in the app, and `AddressBook` unblocks expired addresses on a refresh.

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
- Blocking writes every spelling, because Migadu does not document which one it compares with the denylist.

## Address suggestions outside the app

Two extensions suggest addresses while the user signs up somewhere. They share `Shared/` with the app: `EmailAddress`, `AddressGenerator`, `ServiceName` ("www.netflix.com" becomes `netflix`) and `SharedDomains`.

- **Data:** `Workspace` writes only the domain names to the App Group. The extensions never see logins, addresses or mail, and demo data is not shared.
- **Safari:** `content.js` shows a button at email fields. After a tap it asks `background.js`, which asks `SafariExtensionHandler`. The list lives in a closed shadow root, so the website can't read the user's domains. `popup.html` offers the same list from Safari's page menu, for pages where the button does not appear.
- **AutoFill:** `AutoFillViewController` inserts text into any app. For ordinary text fields, iOS does not tell it which app or website is open, so the user types the service name. For login fields iOS passes the website, so the name can be suggested. That path is not tested yet.

## Rules worth keeping

- Migadu decides what is blocked. The saved list is only a cache.
- Only the catch-all mailbox's `recipient_denylist` and `sender_denylist` are ever written.
- Subjects are shown but never saved, because they can contain login codes.
- Mail bodies are never read, and messages are never marked as read.
- `Secret` hides keys and passwords from logs. `reveal()` belongs only in the code that signs in.

## The mail library

The app uses [SwiftMail](https://github.com/Cocoanetics/SwiftMail). MailCore 2 was the first choice but failed a trial in December 2026: Xcode 27.3 rejects its package ("defaultLocalization not set"), and each fresh checkout downloads more than 6 GB of dependencies.

To replace SwiftMail, write another `MailboxReader` and use it in `AppServices.live`.
