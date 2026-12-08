#!/usr/bin/env bash
set -euo pipefail
iscsi_dir=/mnt/bmu024-iscsi
nfs_dir=/mnt/bmu024-nfs
[[ $(findmnt -n -o FSTYPE --mountpoint "$iscsi_dir") == ext4 ]]
[[ $(findmnt -n -o FSTYPE --mountpoint "$nfs_dir") == nfs4 ]]
base=$(mktemp -d "$iscsi_dir/fio.XXXXXX")
share=$(mktemp -d "$nfs_dir/fio.XXXXXX")
trap 'rm -f -- "$base/payload" "$share/payload"; rmdir -- "$base" "$share"' EXIT
printf 'protocol,run,mib_per_second,mean_completion_ms\n'
for run in {1..5}; do
    for protocol in iscsi nfs; do
        directory=$base
        [[ $protocol == iscsi ]] || directory=$share
        fio --name=lab --filename="$directory/payload" --rw=write --bs=64k --size=8m \
            --direct=1 --ioengine=psync --iodepth=1 --numjobs=1 --end_fsync=1 \
            --output-format=json --eta=never |
            python3 -c '
import json
import sys

job = json.load(sys.stdin)["jobs"][0]
if job["error"] or not job["write"]["io_bytes"]:
    raise SystemExit("fio did not finish the write workload")
result = job["write"]
print(f"{sys.argv[1]},{sys.argv[2]},{result['"'"'bw_bytes'"'"']/2**20:.6f},{result['"'"'clat_ns'"'"']['"'"'mean'"'"']/1e6:.6f}")
' "$protocol" "$run"
    done
done
