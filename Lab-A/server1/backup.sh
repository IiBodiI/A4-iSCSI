#!/usr/bin/env bash
set -euo pipefail
umask 077
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
snapshot="notes-$(date -u +%Y%m%dT%H%M%S%NZ).sqlite"
python3 - "$stage/$snapshot" <<'PY'
import sqlite3
import sys
from contextlib import closing

with closing(sqlite3.connect("file:/var/lib/lab-notes/notes.sqlite?mode=ro", uri=True)) as live:
    with closing(sqlite3.connect(sys.argv[1])) as snapshot:
        live.backup(snapshot)
        if snapshot.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
            raise RuntimeError("Snapshot failed integrity_check")
PY
cd "$stage"
sha256sum "$snapshot" > "$snapshot.sha256"
sftp -F /etc/lab-a/backup-ssh.conf -b - lab-backup <<EOF
put $snapshot $snapshot.partial
put $snapshot.sha256 $snapshot.sha256.partial
rename $snapshot.partial $snapshot
rename $snapshot.sha256.partial $snapshot.sha256
EOF
printf 'Published %s\n' "$snapshot"
