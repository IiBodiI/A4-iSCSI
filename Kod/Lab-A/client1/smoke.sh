#!/usr/bin/env bash
set -euo pipefail
base=http://192.168.101.5:8080
token="Client1-$(date -u +%Y%m%dT%H%M%S%NZ)"
curl -fsS --noproxy '*' --max-time 15 "$base/health"
echo
curl -fsS --noproxy '*' --max-time 15 -H 'Content-Type: application/json' \
    -d "{\"text\":\"$token\"}" "$base/notes"
echo
notes=$(curl -fsS --noproxy '*' --max-time 15 "$base/notes")
printf '%s\n' "$notes"
[[ $notes == *"$token"* ]]
if timeout 4 bash -c '</dev/tcp/192.168.101.6/22' 2>/dev/null; then
    echo 'FAIL: cross-LAN SSH unexpectedly succeeded' >&2
    exit 1
fi
echo 'PASS: Client1 to Server2 TCP/22 blocked'
curl -4 -fsSI --noproxy '*' --max-time 20 https://ubuntu.com/
