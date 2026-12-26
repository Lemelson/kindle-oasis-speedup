#!/bin/sh
# Tests and before/after measurements of the start: install/launch.sh (check of preload.list) and libkppcc.so (initial_sync).
#   tests/startup/selftest.sh [all|test|bench]        exit status 0 = everything passed
# Needs Docker and two LOCAL images (nothing is pulled): KPP_IMAGE, the ARM compiler of ../../docker, and KPP_ROOTFS, the root file system of
# your own Kindle (its busybox and glibc run the tests). Every container is a throwaway without network, sees the repository read-only and
# works on copies in tmpfs, with the Kindle's 2 cores and 512 MB at most; only those started here are ever stopped. "before" = the reference copies in tests/startup/before.
# JOBS (4) containers at a time; N (9) rounds of each measurement; REAL = a directory with your own cache files for cctest6 (optional).
# Results: out/startup/log. QEMU times are not the Kindle's: compare them with each other, or use the stage times (touch
# /var/local/kppfast/timing on the device, restart KPPMainApp, read /tmp/kppfast.timing).
R=$(cd "$(dirname "$0")/../.." && pwd); O=$R/out/startup; LOG=$O/log
CC=${KPP_IMAGE:-kindle-emu-armcc:latest}; FW=${KPP_ROOTFS:-kindle-emu-rootfs:5.18.2}; RUN=${KF_RUN:-$$}; export KF_RUN=$RUN
box() { n=$1; shift; docker run --rm --init --pull never --network none --cpus 2 --memory 512m --memory-swap 512m --name "kf-startup-$RUN-$n" --label "kf-startup=$RUN" --tmpfs /tmp:exec,size=400m -v "$R":/src:ro "$@"; }
cc() { n=$1 m=$2; shift 2; box "$n" --tmpfs /mnt:size=$m -v "$O":/o:ro -v "$O":/out:ro "$@"; }
fw() { n=$1; shift; box "$n" --tmpfs /mnt:size=200m --tmpfs /var/local:size=60m -v "$O":/o:ro -e N=${N:-9} $FW timeout 900 /bin/sh /src/tests/startup/launch-test.sh "$@"; }
sync() { cc "$1" "$2" $CC timeout 900 sh /src/tests/startup/sync-test.sh "$1"; }

if [ "$1" = one ]; then   # one container, called through xargs below
  case $2 in launch) l=launch-$3-$4 ;; *) l=$2 ;; esac
  case $2 in launch) fw "$l" "$3" "$4" ;; small) sync small 37m ;; cctest6) cc cctest6 200m ${REAL:+-v "$REAL":/real:ro} $CC timeout 900 sh /src/src/kppcc/cctest6.sh /out/after/libkppcc.so ;; *) sync "$2" 200m ;; esac > "$LOG/$l.log" 2>&1
  rc=$?; grep -q '^== FAILS: 0' "$LOG/$l.log" || rc=1; [ $rc = 0 ] && echo "ok      $l: $(grep -c '^PASS' "$LOG/$l.log") checks" || { echo "FAILED  $l (exit $rc, $LOG/$l.log)"; grep -A 8 '^FAIL' "$LOG/$l.log" | head -n 30; }
  exit $rc
fi

WHAT=${1:-all}; case $WHAT in all|test|bench) ;; *) sed -n '2,11p' "$0"; exit 2 ;; esac
trap 'docker ps -q --filter "label=kf-startup=$RUN" | xargs docker kill >/dev/null 2>&1; exit 130' INT TERM
for i in "$CC" "$FW"; do docker image inspect "$i" >/dev/null 2>&1 || { echo "no local image $i"; exit 1; }; done
rm -rf "$O/log" "$O/before" "$O/after" "$O/trap" "$O/test"; mkdir -p "$O/klibs" "$LOG"; rc=0
box klibs "$FW" /bin/sh -c 'cd /lib && tar -chf - libc.so.6 libpthread.so.0 libdl.so.2' | tar -xf - -C "$O/klibs" || exit 1
box build -v "$O":/o "$CC" timeout 600 sh /src/tests/startup/build.sh > "$LOG/build.log" 2>&1 || { cat "$LOG/build.log"; echo "build failed"; exit 1; }
cat "$LOG/build.log"

if [ $WHAT != bench ]; then
  printf '%s\n' "launch tools before" "launch list1 before" "launch list2 before" errors odd same "launch tools after" cctest6 "launch list1 after" "launch list2 after" "launch chain after" "launch state after" "launch starts after" limits sizes meta calls small | xargs -P ${JOBS:-4} -L 1 sh "$0" one || rc=1
  # against the reference copy: nothing that it refused may start with libraries now; the only new refusals are the ones listed here
  for p in list1 list2 tools; do for v in before after; do sed -n "s/^ROW \(.*\) | \([a-z]*\)[: ].*/\1|\2/p" "$LOG/launch-$p-$v.log"; done > "$LOG/rows-$p"; cat "$LOG/rows-$p"; done | awk -F'|' '
    !($1 in a) { a[$1] = $2; next } { n++; if (a[$1] == $2) next
      if (a[$1] == "stock") { bad = 1; print "FAILED  weaker than before: " $1 } else if ($1 ~ /^(path with \.\.|path into a subdirectory|path with a colon|list cut in the last line|fail counter .*)$/) s = s "; " $1
      else { bad = 1; print "FAILED  new refusal: " $1 } }
    END { if (n < 35) { bad = 1; print "FAILED  only " n " cases compared" } else print "ok      preload.list: " n " cases compared with the reference, stricter in: " substr(s, 3); exit bad }' || rc=1
  grep -h '^CALLS' "$LOG/calls.log"; sed -n '/^[0-9.]* launch/p; /^[0-9.]* kppcc/p' "$LOG/launch-chain-after.log"
fi
if [ $WHAT != test ]; then   # one after the other: they would disturb each other
  fw bench-launch bench after 2>&1 | tee "$LOG/bench-launch.log"
  DEV=$(docker run --rm --pull never --network none --label "kf-startup=$RUN" -v /disk "$CC" awk '$2 == "/disk" { print $1 }' /proc/mounts | sed 's/p\{0,1\}[0-9]*$//'); set -- --device-read-bps "$DEV:60mb" --device-read-iops "$DEV:3000"
  cc bench-probe 10m "$@" "$CC" true 2>/dev/null || { set --; echo "(disk not slowed down: $DEV)"; }
  cc bench-sync 200m -v /disk "$@" -e N=${N:-9} "$CC" timeout 900 sh /src/tests/startup/sync-test.sh bench 2>&1 | tee "$LOG/bench-sync.log"
  grep -q '^== FAILS: 0' "$LOG/bench-launch.log" && grep -q '^== FAILS: 0' "$LOG/bench-sync.log" || rc=1
fi
[ $rc = 0 ] && echo "RESULT: OK" || echo "RESULT: FAILED"; exit $rc
