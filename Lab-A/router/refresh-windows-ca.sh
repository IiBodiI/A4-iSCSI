#!/usr/bin/env bash
set -euo pipefail

# Issuer and revocation endpoints in the ubuntu.com certificate chain.
hosts=(yr1.c.lencr.org yr1.i.lencr.org yr.c.lencr.org yr.i.lencr.org x1.c.lencr.org x1.i.lencr.org)
addresses=$(
    for endpoint in "${hosts[@]}"; do
        getent ahostsv4 "$endpoint" || true
    done | awk '{print $1}' | sort -u | paste -sd,
)

if [[ -z $addresses ]]; then
    echo 'Could not resolve any Windows certificate endpoints' >&2
    exit 1
fi

nft -f - <<EOF
flush set inet lab_filter windows_ca_ipv4
add element inet lab_filter windows_ca_ipv4 { $addresses }
EOF
