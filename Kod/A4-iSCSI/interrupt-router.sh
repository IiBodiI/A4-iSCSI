#!/usr/bin/env bash
set -euo pipefail
table=bmu024_interruption
if nft list table inet "$table" >/dev/null 2>&1; then
    echo "Interruption table already exists" >&2
    exit 1
fi
nft -f - <<'EOF'
table inet bmu024_interruption {
    chain test {
        type filter hook forward priority -5; policy accept;
        ip saddr 192.168.102.5 ip daddr 192.168.101.6 tcp dport 3260 counter drop
        ip saddr 192.168.101.6 ip daddr 192.168.102.5 tcp sport 3260 counter drop
    }
}
EOF
trap 'nft delete table inet "$table"' EXIT
printf 'Interruption started at %s\n' "$(date -Is)"
sleep 24
nft list table inet "$table"
printf 'Interruption ended at %s\n' "$(date -Is)"
