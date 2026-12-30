# Development

## Tests

Press ⌘U in Xcode. Use a simulator with iOS 27: Xcode 27.3 hangs when it starts tests on iOS 26.0, although the app itself runs fine there.

## Folders

| Folder | What is in it |
| --- | --- |
| `AliasBlock/App` | Start of the app, tabs, and the state shared between screens |
| `AliasBlock/Features` | One folder per screen: Setup, Addresses, Health, Settings, Lock |
| `AliasBlock/Core` | The rules, without any UI: blocking, finding addresses, health, generator |
| `AliasBlock/Services` | The outside world: Migadu API, mail server, Keychain, Face ID |
| `AliasBlock/Demo` | Made-up data for demo mode and tests |
| `AliasBlock/DesignSystem` | Shared UI parts |
| `AliasBlock/Resources` | Colours, icon, and texts in English, German and Spanish |
| `Shared` | Code used by the app and its extensions |
| `SafariExtension` | Suggests addresses on websites |
| `AutoFillExtension` | Suggests addresses in all apps |
| `Config` | Entitlements and Info.plist files |
| `AliasBlockTests` | Automated tests |
| `scripts` | Checks against the real Migadu service |

[Architecture](architecture.md) explains how the parts work together.

## Check the real service

The tests use made-up data. These scripts show how Migadu really behaves:

```bash
python3 scripts/check_migadu.py inspect apps.example.com
python3 scripts/check_migadu.py headers apps.example.com
python3 scripts/check_migadu.py blocking apps.example.com
```

`inspect` and `headers` only read. `blocking` adds a throwaway address to the domain's recipient denylist, waits while you send it an email, and removes it again.

## Update the licenses

After updating a package, collect the license texts shown in Settings again. The checkouts are in Xcode's build folder under `SourcePackages/checkouts`:

```bash
python3 scripts/update_licenses.py path/to/SourcePackages/checkouts
```

If a new library ends up in the app, add it to the list in the script first.

## Turn on iCloud

The option to keep settings in iCloud is finished but switched off, because Apple allows iCloud only with the paid Developer Program. Once your team is a member:

1. In the AliasBlock target, add *iCloud* under *Signing & Capabilities* and turn on *Key-value storage*.
2. In `AliasBlock/App/AppServices.swift`, set `isSignedForCloud` to `true`.

## Turn on AutoFill

The AutoFill extension works in the simulator but is left out of iPhone builds, because Apple allows it only with the paid Developer Program. Once your team is a member, delete these *Build Settings* for *Any iOS SDK*:

1. In the AliasBlock target, *Excluded Source File Names* (`AutoFillExtension.appex`).
2. In the AutoFillExtension target, *Code Signing Allowed* (`No`).

Then set *Code Signing Entitlements* of the AliasBlock target to `Config/AliasBlock-AutoFill.entitlements` for every SDK. iOS lists AliasBlock under *AutoFill & Passwords* only if the app itself has this entitlement too. If you turned on iCloud, add its keys to that file as well.
