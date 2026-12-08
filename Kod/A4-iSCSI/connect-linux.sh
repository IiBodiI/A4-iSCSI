#!/usr/bin/env bash
set -euo pipefail
case ${1:-} in
    linux|interrupt|shared-scratch|backup) target="iqn.2026-12.edu.beu:bmu024.$1" ;;
    *) echo 'Usage: connect-linux.sh linux|interrupt|shared-scratch|backup' >&2; exit 2 ;;
esac
portal=192.168.101.6:3260
if ! iscsiadm -m node -T "$target" -p "$portal" >/dev/null 2>&1; then
    iscsiadm -m node -o new -T "$target" -p "$portal"
fi
if [[ $1 == interrupt ]]; then
    iscsiadm -m node -T "$target" -p "$portal" -o update -n node.session.timeo.replacement_timeout -v 5
    iscsiadm -m node -T "$target" -p "$portal" -o update -n node.conn[0].timeo.noop_out_interval -v 2
    iscsiadm -m node -T "$target" -p "$portal" -o update -n node.conn[0].timeo.noop_out_timeout -v 2
fi
iscsiadm -m node -T "$target" -p "$portal" --login
device="/dev/disk/by-path/ip-$portal-iscsi-$target-lun-0"
udevadm settle --timeout=20 --exit-if-exists="$device"
test -b "$device"
lsblk -o NAME,PATH,SIZE,TYPE,FSTYPE,TRAN "$device"
