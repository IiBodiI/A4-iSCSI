#!/usr/bin/env bash
set -euo pipefail
device=/dev/disk/by-path/ip-192.168.101.6:3260-iscsi-iqn.2026-12.edu.beu:bmu024.shared-scratch-lun-0
directory=/mnt/bmu024-shared-scratch
test -b "$device"
[[ $(blockdev --getsize64 "$device") == 67108864 ]]

case ${1:-} in
    initialize)
        if blkid "$device"; then echo 'Already formatted. Use a fresh 64 MiB scratch LUN.' >&2; exit 2; fi
        mkfs.ext4 -q -L BMU024SCRATCH -E lazy_itable_init=0,lazy_journal_init=0 "$device"
        ;;
    attach)
        [[ $(blkid -s LABEL -o value "$device") == BMU024SCRATCH ]]
        install -d "$directory"
        mount "$device" "$directory"
        findmnt --mountpoint "$directory"
        ls -la "$directory"
        ;;
    write)
        [[ $(findmnt -n -o LABEL --mountpoint "$directory") == BMU024SCRATCH ]]
        for index in {1..16}; do
            dd if=/dev/zero of="$directory/$(hostname)-$index.bin" bs=4K count=32 status=none
        done
        sync -f "$directory"
        ;;
    list)
        find "$directory" -maxdepth 1 -name '*.bin' -printf '%f\n' | sort
        ;;
    detach) umount "$directory" ;;
    check)
        if findmnt --mountpoint "$directory"; then exit 2; fi
        e2fsck -fn "$device"
        ;;
    *) echo 'Usage: shared-ext4.sh initialize|attach|write|list|detach|check' >&2; exit 2 ;;
esac
