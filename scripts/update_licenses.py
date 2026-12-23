#!/usr/bin/env python3
"""Collects the licenses of the libraries inside the app into AliasBlock/Resources/Licenses.json.

Run it after updating a package:
    python3 scripts/update_licenses.py <folder with the package checkouts>
In Xcode's build folder the checkouts are in SourcePackages/checkouts.
"""
import json
import re
import sys
from pathlib import Path

# Only packages that end up in the app. Others are needed for building or not used at all.
PACKAGES = {
    "SwiftMail": "https://github.com/Cocoanetics/SwiftMail",
    "SwiftCross": "https://github.com/Cocoanetics/SwiftCross",
    "swift-atomics": "https://github.com/apple/swift-atomics",
    "swift-collections": "https://github.com/apple/swift-collections",
    "swift-log": "https://github.com/apple/swift-log",
    "swift-nio": "https://github.com/apple/swift-nio",
    "swift-nio-imap": "https://github.com/apple/swift-nio-imap",
    "swift-nio-ssl": "https://github.com/apple/swift-nio-ssl",
}


def text_of(folder, pattern):
    return "\n\n".join(path.read_text().strip("\n") for path in sorted(folder.glob(pattern)))


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    checkouts = Path(sys.argv[1])
    licenses = []
    for name, url in PACKAGES.items():
        text = text_of(checkouts / name, "LICENSE*")
        if not text:
            sys.exit(f"No license found for {name}")
        notice = text_of(checkouts / name, "NOTICE*")
        licenses.append({"name": name, "url": url, "text": f"{notice}\n\n{text}" if notice else text})

    # BoringSSL is copied into swift-nio-ssl without its own license file. Its files name the
    # copyright holders and the Apache License, which is the same text as the one of swift-nio-ssl.
    holders = set()
    for path in (checkouts / "swift-nio-ssl/Sources/CNIOBoringSSL").rglob("*"):
        if path.is_file():
            for line in re.findall(r"Copyright .*", path.read_text(errors="ignore")):
                holders.add(line.removesuffix("*/").strip())
    apache = text_of(checkouts / "swift-nio-ssl", "LICENSE*")
    licenses.append({
        "name": "BoringSSL", "url": "https://boringssl.googlesource.com/boringssl/",
        "text": "\n".join(sorted(holders)) + "\n\n" + apache,
    })

    licenses.sort(key=lambda item: item["name"].lower())
    target = Path(__file__).parent.parent / "AliasBlock/Resources/Licenses.json"
    target.write_text(json.dumps(licenses, ensure_ascii=False, indent=2) + "\n")
    print(f"Saved {len(licenses)} licenses")


main()
