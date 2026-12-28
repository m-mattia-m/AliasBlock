#!/usr/bin/env python3
"""Checks how the real Migadu service behaves. Needs only Python 3, no packages.

  python3 scripts/check_migadu.py inspect   apps.example.com   reads settings, changes nothing
  python3 scripts/check_migadu.py headers   apps.example.com   reads mail headers, changes nothing
  python3 scripts/check_migadu.py blocking  apps.example.com   blocks a throwaway address, then unblocks it

Passwords and keys are typed in hidden, used only in memory, and never printed or saved.
"""
import argparse
import base64
import getpass
import imaplib
import json
import secrets
import sys
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.migadu.com/v1"
DELIVERY_HEADERS = ["Delivered-To", "X-Original-To", "X-Envelope-To", "Envelope-To"]


class Migadu:
    def __init__(self):
        email = input("Migadu account email: ").strip()
        key = getpass.getpass("API key (hidden): ").strip()
        self._login = "Basic " + base64.b64encode(f"{email}:{key}".encode()).decode()

    def request(self, method, *path, body=None):
        url = API + "/" + "/".join(urllib.parse.quote(part, safe="") for part in path)
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, method=method, headers={
            "Authorization": self._login, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.loads(response.read() or b"null")
        except urllib.error.HTTPError as error:
            sys.exit(f"{method} {'/'.join(path)} failed with code {error.code}")
        except urllib.error.URLError as error:
            sys.exit(f"Migadu can't be reached: {error.reason}")

    def catch_all_mailbox(self, domain):
        destinations = as_list(self.request("GET", "domains", domain)["catchall_destinations"])
        if len(destinations) != 1:
            sys.exit(f"Expected exactly one catch-all destination, found {len(destinations)}.")
        address = destinations[0] if "@" in destinations[0] else f"{destinations[0]}@{domain}"
        local_part, mailbox_domain = address.split("@")
        return mailbox_domain, local_part

    def denylist(self, mailbox):
        domain, local_part = mailbox
        # A missing field raises KeyError on purpose: it must never be treated as an empty list.
        return as_list(self.request("GET", "domains", domain, "mailboxes", local_part)["recipient_denylist"])


def as_list(value):
    """Migadu documents lists as "Array or CSV String"."""
    items = value.split(",") if isinstance(value, str) else value
    return [item.strip() for item in items if item.strip()]


def shape(value):
    """Describes a response without showing its content."""
    if isinstance(value, dict):
        return {key: shape(item) for key, item in value.items()}
    if isinstance(value, list):
        return [shape(value[0]), f"... {len(value)} items"] if value else []
    return type(value).__name__


def inspect(domain):
    migadu = Migadu()
    print("\nFormat of the domain list:", json.dumps(shape(migadu.request("GET", "domains")))[:400])
    print("\nFormat of the mailbox list:", json.dumps(shape(migadu.request("GET", "domains", domain, "mailboxes")))[:400])
    print("\nFormat of the alias list:", json.dumps(shape(migadu.request("GET", "domains", domain, "aliases")))[:400])
    print("\nDNS diagnostics:")
    print(json.dumps(migadu.request("GET", "domains", domain, "diagnostics"), indent=2))
    mailbox = migadu.catch_all_mailbox(domain)
    print(f"\nCatch-all mailbox: {mailbox[1]}@{mailbox[0]}")
    print(f"Addresses on its recipient denylist: {len(migadu.denylist(mailbox))}")


def blocking(domain):
    migadu = Migadu()
    mailbox_domain, mailbox = migadu.catch_all_mailbox(domain)
    name = f"aliasblock-test-{secrets.token_hex(3)}"
    print(f"\nThis creates the internal alias {name}@{domain} and deletes it at the end.")
    if input("Type yes to continue: ").strip().lower() != "yes":
        return
    migadu.request("POST", "domains", domain, "aliases", body={
        "local_part": name, "destinations": f"{mailbox}@{mailbox_domain}", "is_internal": "true"})
    try:
        alias = migadu.request("GET", "domains", domain, "aliases", name)
        print("\nMigadu made the alias internal:", "yes" if alias.get("is_internal") is True else "NO")
        print(f"\nNow send an email to {name}@{domain} from another provider, for example Gmail.")
        print("Expected: an error message to the sender, and nothing in the catch-all mailbox or your main inbox.")
        input("Press Return when you have seen the result. The alias is then deleted. ")
    finally:
        migadu.request("DELETE", "domains", domain, "aliases", name)
        print("Test alias deleted.")


def headers(domain):
    username = input(f"Mailbox login for {domain}: ").strip()
    password = getpass.getpass("Password (hidden): ")
    with imaplib.IMAP4_SSL("imap.migadu.com", 993, timeout=30) as mail:
        try:
            mail.login(username, password)
        except imaplib.IMAP4.error:
            sys.exit("The login was not accepted.")
        print("\nFolders:")
        for line in mail.list()[1]:
            print("  ", line.decode(errors="replace"))
        _, data = mail.select("INBOX", readonly=True)
        count = int(data[0])
        names = " ".join(["To"] + DELIVERY_HEADERS)
        print("\nRecipient headers of the newest messages:")
        for number in range(count, max(count - 5, 0), -1):
            _, parts = mail.fetch(str(number), f"(BODY.PEEK[HEADER.FIELDS ({names})])")
            print(f"--- message {number}\n{parts[0][1].decode(errors='replace').strip()}")
    print("\nThe app finds BCC and newsletter mail only if one of these headers shows the real address:")
    print("  ", ", ".join(DELIVERY_HEADERS))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("check", choices=["inspect", "headers", "blocking"])
    parser.add_argument("domain")
    arguments = parser.parse_args()
    {"inspect": inspect, "headers": headers, "blocking": blocking}[arguments.check](arguments.domain.lower())
