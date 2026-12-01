"""Move old, unflagged mail from the posteo.de INBOX into Archive.

Zero-inbox migration for aforemny@posteo.de: every INBOX message received
before the cutoff that is not flagged is moved (IMAP UID MOVE, no copy, so
no quota spike) into the Archive folder. Recent and flagged mail stays.
"""

import argparse
import datetime
import imaplib
import os
import subprocess
import sys

HOST = "posteo.de"
USER = "aforemny@posteo.de"
CRED = "~/.secrets/aforemny@posteo.de.cred"
ARCHIVE = "Archive"
CHUNK = 500


def parse_date(s):
    return datetime.datetime.strptime(s, "%Y-%m-%d").date()


def main():
    default_before = datetime.date.today() - datetime.timedelta(days=30)
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument(
        "--before",
        type=parse_date,
        default=default_before,
        metavar="YYYY-MM-DD",
        help="archive messages received before this date "
        "(default: 30 days ago, %(default)s)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="only count the messages that would be moved; change nothing",
    )
    args = parser.parse_args()

    password = subprocess.check_output(
        ["systemd-creds", "--user", "decrypt", os.path.expanduser(CRED), "-"]
    ).decode().strip()

    imap = imaplib.IMAP4_SSL(HOST)
    imap.login(USER, password)
    if "MOVE" not in imap.capabilities:
        sys.exit(f"{HOST} does not support IMAP MOVE")
    imap.select("INBOX", readonly=args.dry_run)

    # IMAP dates are DD-Mon-YYYY with English month names.
    before = args.before.strftime("%d-") + [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ][args.before.month - 1] + args.before.strftime("-%Y")
    typ, data = imap.uid("SEARCH", None, f"BEFORE {before} UNFLAGGED")
    if typ != "OK":
        sys.exit(f"SEARCH failed: {data}")
    uids = data[0].split()

    if args.dry_run:
        print(f"{len(uids)} messages before {args.before} would be moved "
              f"to {ARCHIVE}")
        imap.logout()
        return

    imap.create(ARCHIVE)  # NO if it exists already; harmless
    imap.subscribe(ARCHIVE)
    for i in range(0, len(uids), CHUNK):
        chunk = b",".join(uids[i:i + CHUNK]).decode()
        typ, data = imap.uid("MOVE", chunk, ARCHIVE)
        if typ != "OK":
            sys.exit(f"MOVE failed after {i} messages: {data}")
        print(f"moved {min(i + CHUNK, len(uids))}/{len(uids)}")
    imap.logout()


if __name__ == "__main__":
    main()
