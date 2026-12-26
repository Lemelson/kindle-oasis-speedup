#!/bin/sh
# Mac side: everything about the Library check that can be proved without a Kindle. No SSH, no device, nothing outside a temporary folder.
#   sh bench/selftest.sh              about a minute; KPP_JOBS=N parts at a time (default 6)
#   sh bench/selftest.sh --firmware   also with the Kindle's own shell and tools, in a throw-away container (KPP_FIRMWARE_IMAGE); minutes
#   KPP_HISTORY=dir with recorded kpp-bench-* runs (default: ../../mirror/runs, then ../runs)
# Not proved here: that the tap still opens the Library, that the counters behave as in tests/fake-kindle.sh, and any real time.
cd "$(dirname "$0")" || exit 1; HERE=$PWD; export PYTHONDONTWRITEBYTECODE=1
FW=; case "${1:-}" in '') ;; --firmware) FW=${KPP_FIRMWARE_IMAGE:-kindle-emu-rootfs:5.18.2} ;; *) sed -n 2,6p "$0"; exit 2 ;; esac
for v in KB_ROOT KB_BIN DEVICE_LOCK_EMERGENCY KPP_LOCK_OWNER KPP_LOCK_DIR DEVICE_LOCK_DIR WAKE WAIT_MIN KPP_RUNS PRE_RESTART POST_RESTART MAXCRASH KEEP_AWAKE GAP_US QUIET PER IRQ RESTART JOB; do unset $v; done
ASH=$(command -v dash) || ASH=/bin/sh       # the closest thing to the Kindle's shell
if [ -z "${KPP_HISTORY:-}" ]; then for d in ../../mirror/runs ../runs; do ls -d $d/kpp-bench-* >/dev/null 2>&1 && { KPP_HISTORY=$(cd $d && pwd); break; }; done; fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; trap 'kill $(jobs -p) 2>/dev/null; exit 1' INT TERM
for f in *.sh tests/*.sh; do sh -n "$f" && $ASH -n "$f" || { echo "FAIL syntax: $f"; exit 1; }; done
# in the background, at most KPP_JOBS at a time: the parts are independent of each other
started=0; done_() { set -- "$T"/*.rc; [ -e "$1" ] && echo $# || echo 0; }
job() { n=$1; shift; while [ $((started - $(done_))) -ge ${KPP_JOBS:-6} ]; do sleep 0.2; done; started=$((started+1)); ( "$@" > "$T/$n.log" 2>&1; echo $? > "$T/$n.rc" ) & }

job 1-validate python3 tests/validate-cases.py ${KPP_HISTORY:+"$KPP_HISTORY"}
for p in 1 2 3 4; do job 2-mac-$p sh tests/mac-cases.sh $p; done
for p in 1 2 3 4 5 6 7 8 9 10; do job 3-kindle-$p sh tests/device-cases.sh "$ASH" $p; done
wait
if [ -n "${KPP_HISTORY:-}" ]; then
  while read -r stamp end; do for d in "$KPP_HISTORY"/kpp-bench-*-"$stamp"; do job "4-$stamp" sh tests/replay.sh "$ASH" "$d" "$end"; done; done <<X
20261118-231205 r1:back:7
20261118-225626 r2:fwd1
20261119-034640 r1:fwd1
20261119-051937 r1:fwd1:13
20261119-062032 r1:fwd1:17
20261119-053405 none
X
fi
if [ -n "$FW" ]; then   # the files go in through stdin: nothing of the Mac is mounted, and there is no network
  firmware() { tar cf - *.sh *.py tests | docker run --rm -i --network none --tmpfs /tmp:exec "$FW" sh -c "mkdir /tmp/bench && tar xf - -C /tmp/bench && timeout 1500 sh /tmp/bench/tests/device-cases.sh /bin/sh $1"; }
  for p in 1 2 3 4 5 6 7 8 9 10; do job 5-firmware-$p firmware $p; done
fi
wait
bad=0; for f in "$T"/*.log; do cat "$f"; [ "$(cat "${f%.log}.rc")" = 0 ] || bad=$((bad+1)); done
[ $bad = 0 ] && echo "SELFTEST OK" || echo "SELFTEST FAILED ($bad parts)"; [ $bad = 0 ]
