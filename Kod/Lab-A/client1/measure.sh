#!/usr/bin/env bash
set -euo pipefail
read -r mode extra <<< "${1:-}"
[[ $mode == baseline || $mode == impaired ]]
[[ -z $extra ]]
target=192.168.101.5
base="http://$target:8080"
printf 'client=Client1 profile=%s timestamp=' "$mode"
date -Iseconds
ip route get "$target"
ping -n -c 30 -i 0.2 -W 2 "$target" || true
for run in 1 2 3; do
    printf 'run=%s ' "$run"
    if result=$(curl -fsS --noproxy '*' --max-time 120 -o /dev/null \
        -w '%{http_code} %{size_download} %{time_total} %{speed_download}' "$base/payload"); then
        awk '{printf "http=%s bytes=%s seconds=%s bytes_per_sec=%s Mbps=%.3f\n", $1,$2,$3,$4,$4*8/1000000}' <<< "$result"
    else
        printf 'status=failed metrics=%s\n' "$result"
    fi
done
