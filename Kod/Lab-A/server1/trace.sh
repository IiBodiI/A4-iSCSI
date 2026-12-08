#!/usr/bin/env bash
set -euo pipefail
stage=$(mktemp -d)
tracer=
cleanup() {
    if [[ -n $tracer ]]; then
        kill -INT "$tracer" 2>/dev/null || true
        wait "$tracer" 2>/dev/null || true
    fi
    rm -rf -- "$stage"
}
trap cleanup EXIT
pid=$(systemctl show lab-notes -p MainPID --value)
[[ $pid -gt 1 ]]
strace -f -tt -yy -s 80 -o "$stage/request.log" \
    -e trace=%network,%file,epoll_wait,epoll_pwait,clone,clone3,futex,pread64,pwrite64,fdatasync \
    -p "$pid" 2>"$stage/strace.stderr" &
tracer=$!
for ((attempt=0; attempt<50; attempt++)); do
    if grep -q attached "$stage/strace.stderr"; then break; fi
    kill -0 "$tracer"
    sleep .1
done
grep -q attached "$stage/strace.stderr"
curl -fsS -H 'Content-Type: application/json' \
    -d '{"text":"Kernel trace evidence"}' http://192.168.101.5:8080/notes
echo
kill -INT "$tracer"
wait "$tracer" || true
tracer=
cat "$stage/request.log"
grep -qE 'epoll_(p?wait)\(' "$stage/request.log"
grep -q 'accept4*(' "$stage/request.log"
grep -qE 'clone3?\(' "$stage/request.log"
grep -q 'notes.sqlite' "$stage/request.log"
