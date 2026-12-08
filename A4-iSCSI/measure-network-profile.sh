#!/usr/bin/env bash
set -euo pipefail
directory=/mnt/bmu024-iscsi
[[ $(findmnt -n -o FSTYPE --mountpoint "$directory") == ext4 ]]
payload=$(mktemp -p "$directory" netem.XXXXXX)
trap 'rm -f -- "$payload"' EXIT
date -Is
ip route get 192.168.101.6
fio --name=network-profile --filename="$payload" --rw=write --bs=64k --size=2m \
    --direct=1 --ioengine=psync --iodepth=1 --end_fsync=1 --eta=never --output-format=json |
    python3 -c '
import json, sys
job = json.load(sys.stdin)["jobs"][0]
if job["error"]:
    raise SystemExit("fio write failed")
result = job["write"]
print("bytes={} mib_per_second={:.6f} mean_completion_ms={:.6f}".format(
    result["io_bytes"], result["bw_bytes"] / 2**20, result["clat_ns"]["mean"] / 1e6))
'
