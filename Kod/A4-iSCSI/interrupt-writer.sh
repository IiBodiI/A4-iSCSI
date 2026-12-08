#!/usr/bin/env bash
set -euo pipefail
device=/dev/disk/by-path/ip-192.168.101.6:3260-iscsi-iqn.2026-12.edu.beu:bmu024.interrupt-lun-0
test -b "$device"
[[ $(blockdev --getsize64 "$device") == 100663296 ]]
[[ -z $(lsblk -nr -o MOUNTPOINT "$device" | tr -d '[:space:]') ]]
device=$(realpath -e "$device")
exec fio --name=interrupt --filename="$device" --rw=write --bs=64k --size=16m \
    --ioengine=psync --iodepth=1 --direct=1 --time_based=1 --runtime=35 \
    --rate=1m --output-format=normal --eta=never --allow_mounted_write=0
