# <img src="docs/images/icon.png" width="40" alt=""> AliasBlock

![iOS 26+](https://img.shields.io/badge/iOS-26%2B-0043CE) ![Swift 6](https://img.shields.io/badge/Swift-6-F05138)

AliasBlock is an iPhone app for [Migadu](https://www.migadu.com) catch-all domains. Make up an address for every
service, see which ones receive mail and block the ones you no longer want. No own backend, no tracking.

## Why

I use Migadu myself and wanted a "hide my email" feature with my own domain. AliasBlock adds it.

- **Stay private:** give every service its own alias instead of your real address.
- **More anonymous:** use a pseudonymous domain and accounts that don't point to you.
- **Leaked? Block it:** if a service leaks your alias, block it and shady mail to it gets rejected. All others keep working.

<p>
  <img src="docs/images/addresses.png" width="19%" alt="List of all addresses with their status">
  <img src="docs/images/messages.png" width="19%" alt="Messages an address received">
  <img src="docs/images/blocked.png" width="19%" alt="Address blocked for one month">
  <img src="docs/images/generator.png" width="19%" alt="Suggested random address">
  <img src="docs/images/health.png" width="19%" alt="Health of each domain">
</p>

## Features

- **Addresses:** every address that received mail, with last sender, date and count. Search, filter, sort.
- **Block:** Migadu refuses mail to an address, for a day, week, month, year or forever.
- **Block senders:** keep the address, block a single sender for the whole domain.
- **Messages:** subject, sender and date. Headers only, never the content.
- **Generator:** random addresses like `quiet-maple-47@apps.example.com`, ready to use.
- **Safari extension:** tap the email field on a website to fill in `netflix@apps.example.com`.
- **Domains:** several domains and domain aliases in one account.
- **Health:** DNS, catch-all, API and mailbox login at a glance.
- **Privacy:** API key and passwords stay in the iPhone's Keychain. Optional Face ID lock.
- **Languages:** English, Deutsch and Español.

### Planned

- **iCloud:** restore settings on a new iPhone. Built, but needs a paid Apple developer account.
- **AutoFill:** address suggestions in every app. Built, needs the same paid account.
- **App Store:** public release.

## Demonstration

Tap **Try demo** on the first screen. Made-up data, no Migadu account needed.

## How it works

One mailbox collects the mail of a whole domain. Forwarding it to your main inbox is optional.

```mermaid
flowchart LR
    A["Service, e.g. OpenTable"] -->|"opentable@s.example.com"| B["Migadu<br>s.example.com is a domain alias"]
    B -->|"becomes opentable@services.example.com"| C["Catch-all of services.example.com"]
    C --> D["Catch-all mailbox"]
    D -.->|"optional forwarding"| E["Your main inbox"]
    F["AliasBlock"] -->|"reads headers over IMAP"| D
    F -->|"creates and deletes blocks over the API"| B
```

Blocking creates an **internal alias** with the same name. It takes the address away from the catch-all and accepts no
mail from outside, so nothing is left to forward.

```mermaid
flowchart LR
    A["Mail to opentable@s.example.com"] --> B["Migadu rewrites the domain alias:<br>opentable@services.example.com"]
    B --> C{"Does an internal alias<br>with this name exist?"}
    C -->|"yes: blocked"| D["Mail is refused"]
    D --> E["Sender gets an error"]
    C -->|"no: active"| F["Catch-all mailbox"]
    F -.->|"optional"| G["Forwarded to your main inbox"]
```

## Quick start

1. Open `AliasBlock.xcodeproj` in Xcode 27
2. Choose a simulator, or your iPhone and your team under *Signing & Capabilities*
3. Press Run (⌘R)
4. Tap **Connect Migadu** and enter your account email and API key

Needs a domain with exactly one catch-all mailbox.

## Good to know

- **End of a block:** timed blocks end the next time you open the app.
- **Source of truth:** Migadu. Changes in the admin panel show up in the app.
- **Your aliases are safe:** the app only deletes internal aliases that point to nothing but the catch-all mailbox.
- **Early version:** the refusal follows Migadu's documentation and is not confirmed with real mail yet. Test it with a throwaway address first.
- **Blocked senders:** still use the mailbox's denylist, which may not stop forwarded mail.

## Docs

- [Architecture](docs/architecture.md)
- [Development](docs/development.md)
- [Privacy policy](docs/privacy-policy.md)

## License

AliasBlock is licensed under the [GNU AGPLv3](LICENSE).

---

Independent app, not affiliated with Migadu.
