#!/usr/bin/env bash
set -euo pipefail
source_dir=/mnt/bmu024-iscsi
nfs_dir=/mnt/bmu024-nfs
backup_dir=/mnt/bmu024-backup
if [[ $EUID == 0 ]]; then
    for role in linux backup; do
        device="/dev/disk/by-path/ip-192.168.101.6:3260-iscsi-iqn.2026-12.edu.beu:bmu024.$role-lun-0"
        if [[ ! -b $device ]]; then /usr/local/sbin/bmu024-connect "$role"; fi
        case $role in
            linux) directory=$source_dir; label=BMU024LINUX ;;
            backup) directory=$backup_dir; label=BMU024BACKUP ;;
        esac
        [[ $(blkid -s LABEL -o value "$device") == "$label" ]]
        install -d "$directory"
        if ! findmnt --mountpoint "$directory" >/dev/null; then mount "$device" "$directory"; fi
    done
    install -d "$nfs_dir"
    if ! findmnt --mountpoint "$nfs_dir" >/dev/null; then
        mount -t nfs4 192.168.101.6:/srv/bmu024-nfs "$nfs_dir"
    fi
    exec runuser -u labadmin -- "$0" "$@"
fi
[[ $(findmnt -n -o LABEL --mountpoint "$source_dir") == BMU024LINUX ]]
[[ $(findmnt -n -o LABEL --mountpoint "$backup_dir") == BMU024BACKUP ]]
[[ $(findmnt -n -o SOURCE --mountpoint "$nfs_dir") == 192.168.101.6:/srv/bmu024-nfs ]]
snapshot=$(mktemp -p "$backup_dir" .bmu024.XXXXXX)
stage=$(mktemp -d)
cleanup() {
    rm -f -- "$snapshot"
    if [[ -d $stage/restored ]]; then
        find "$stage/restored" -depth -delete
    fi
    rmdir -- "$stage"
}
trap cleanup EXIT
tar -C /mnt -cf "$snapshot" --exclude=bmu024-iscsi/lost+found bmu024-iscsi bmu024-nfs
tar -tf "$snapshot" >/dev/null
if [[ ${1:-} == --verify ]]; then
    mkdir "$stage/restored"
    tar -xf "$snapshot" -C "$stage/restored"
    for directory in "$source_dir" "$nfs_dir"; do
        restored="$stage/restored/${directory##*/}"
        diff -qr --exclude=lost+found "$directory" "$restored"
        printf 'PASS restore tree %s, files=%s\n' "$directory" "$(find "$restored" -type f -printf . | wc -c)"
    done
    echo 'PASS backup and restore'
fi
sync -f "$snapshot"
mv -f "$snapshot" "$backup_dir/latest.tar"
sync -f "$backup_dir"
