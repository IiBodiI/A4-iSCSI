#!/usr/bin/env bash
set -euo pipefail
case ${1:-} in
    on)
        tc qdisc replace dev lan1 root netem delay 40ms loss 1%
        if ! tc qdisc replace dev lan2 root netem delay 40ms loss 1%; then
            tc qdisc del dev lan1 root
            exit 1
        fi
        ;;
    off)
        for device in lan1 lan2; do
            if tc qdisc show dev "$device" | grep '^qdisc netem .* root' >/dev/null; then
                tc qdisc del dev "$device" root
            fi
        done
        ;;
    show) ;;
    *) echo 'Usage: sudo lab-netem on|off|show' >&2; exit 2 ;;
esac
tc -s qdisc show dev lan1
tc -s qdisc show dev lan2
