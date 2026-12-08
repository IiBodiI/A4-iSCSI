#!/usr/bin/env bash
set -euo pipefail
umask 077
if [[ $EUID != 0 || ! ${1:-} =~ ^notes-[0-9]{8}T[0-9]{15}Z\.sqlite$ || $# -gt 2 ]]; then
    echo 'Usage: sudo lab-notes-restore notes-YYYYMMDDTHHMMSSnnnnnnnnnZ.sqlite [--apply]' >&2
    exit 2
fi
snapshot=$1
mode=${2:---verify}
[[ $mode == --verify || $mode == --apply ]] || exit 2
stage=$(mktemp -d)
probe_pid=
cleanup() {
    if [[ -n $probe_pid ]]; then
        kill "$probe_pid" 2>/dev/null || true
        wait "$probe_pid" 2>/dev/null || true
    fi
    rm -rf -- "$stage"
}
trap cleanup EXIT
cd "$stage"
sftp -F /etc/lab-a/backup-ssh.conf -b - lab-backup <<EOF
get $snapshot
get $snapshot.sha256
EOF
read -r digest listed < "$snapshot.sha256"
[[ $digest =~ ^[a-f0-9]{64}$ && $listed == "$snapshot" ]]
printf '%s  %s\n' "$digest" "$snapshot" | sha256sum -c
python3 - "$snapshot" <<'PY'
import sqlite3
import sys
from contextlib import closing

with closing(sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)) as db:
    if db.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
        raise RuntimeError("Restored snapshot failed integrity_check")
    notes = db.execute("SELECT count(id), count(text) FROM notes").fetchone()
    print(f"Restored snapshot contains {notes[0]} notes")
PY
if [[ $mode == --verify ]]; then
    python3 /opt/lab-a/notes.py --listen 127.0.0.1 --port 0 --database "$stage/$snapshot" > app.log 2>&1 &
    probe_pid=$!
    for ((attempt=0; attempt<50; attempt++)); do
        if grep -q '^Listening ' app.log; then break; fi
        kill -0 "$probe_pid"
        sleep .1
    done
    port=$(sed -nE 's/^Listening on .* ([0-9]+)\)$/\1/p' app.log)
    [[ $port =~ ^[0-9]+$ ]]
    curl -fsS --max-time 10 --noproxy '*' "http://127.0.0.1:$port/notes"
    printf '\nRestored service GET /notes succeeded\n'
else
    db=/var/lib/lab-notes/notes.sqlite
    pending=$(mktemp /var/lib/lab-notes/.restore.XXXXXXXX)
    install -o lab-notes -g lab-notes -m 0640 "$snapshot" "$pending"
    systemctl stop lab-notes
    previous="$db.pre-restore.$(date -u +%Y%m%dT%H%M%S%NZ)"
    if ! cp --preserve=mode,ownership -- "$db" "$previous" || ! mv -- "$pending" "$db"; then
        rm -f -- "$pending"
        systemctl start lab-notes
        exit 1
    fi
    if ! systemctl start lab-notes || ! curl -fsS --retry 5 --retry-connrefused http://192.168.101.5:8080/health; then
        systemctl stop lab-notes
        mv -- "$previous" "$db"
        systemctl start lab-notes
        exit 1
    fi
    printf '\nPrevious database retained at %s\n' "$previous"
fi
