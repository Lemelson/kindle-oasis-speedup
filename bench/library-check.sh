#!/bin/sh
# Mac side: how fast does the Library turn its pages, in the configuration that is installed now? Nothing of it is changed.
#   sh bench/library-check.sh fast [LABEL]   1 x 14 turns forward, back, forward: a quick look, shows differences from about 60 ms
#   sh bench/library-check.sh full [LABEL]   2 x 20 turns: for decisions, from about 30 ms; repeat it interleaved (A B A B)
#   KINDLE=host  KPP_OUT=dir with kinject  KPP_RUNS=dir for results  WAIT_MIN=0 minutes to wait for the lock
#   WAKE=1  leave the screen saver first (presses the power button)   KPP_LOCK_OWNER=name  run under a lock you already hold
# To compare configurations switch them with your own installer in between, then: python3 bench/validate.py RUN_A RUN_B
# Restarts are rationed: kppfast switches itself off at the 5th start of KPPMainApp within 30 min, so this uses three at most, those
# of an installer or a reboot included. Three fast runs in 30 min, or one full; a second full is refused and says for how long.
#
# Wi-Fi is on while this runs (SSH). Without Wi-Fi the Kindle clocks its memory down between turns and the first ones are slower.
# What it does to the Kindle: restarts KPPMainApp once (fast) or twice (full), opens the Library, presses the page keys, keeps
# the screen on meanwhile. It does not touch env, preload.list or any library, and never resets Amazon's crash counter or
# the fail-safe of kppfast: where those forbid a restart it waits or refuses. ab-run.sh does both and is not used here.
# Before every tap and key it makes sure that the Kindle is awake with the right screen; if he takes it, the run ends (exit 4).
# exit 0 valid | 2 usage | 3 KPPMainApp gone | 4 not in the Library, asleep, or he took it | 5 not valid, measure again
#      6 refused, not measured
#      7 the Kindle is out of reach and the run may still be going on: the lock stays | 8 the Kindle was left unhealthy
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
MODE=${1:-}; LABEL=${2:-$MODE}
case "$MODE" in fast|full) ;; *) sed -n 2,9p "$0"; exit 2 ;; esac
case "$LABEL" in *[!A-Za-z0-9._-]*) echo "LABEL: letters, digits, . _ - only"; exit 2 ;; esac
H=${KINDLE:-kindle}; export KINDLE=$H
BIN=${KPP_OUT:-$HERE/../out}; RUNS=${KPP_RUNS:-$HERE/../runs}; ID=$$-$(date +%s)
[ -f "$BIN/kinject" ] || { echo "no $BIN/kinject: run ./build.sh or set KPP_OUT"; exit 2; }
SSHO="-o ConnectTimeout=8 -o ServerAliveInterval=10 -o ServerAliveCountMax=3"      # a dead connection ends within 30 s
on() { ssh $SSHO "$H" "$@"; }
lock() { sh "$HERE/device-lock.sh" "$@"; }

# The scripts of this run lie in a folder of its own on the Kindle and are run from there. Without that folder they do nothing more
# (kpp-bench.sh and dismiss-error.sh look for kinject before every step, wake.sh for itself), whoever runs the next check.
R=/var/local/kpp2/library-check-$ID
OWN=; PUSHED=; RUNNING=; CHILD=; T=$(mktemp -d) || exit 1
bg() { "$@" & CHILD=$!; wait $CHILD; b=$?; CHILD=; return $b; }      # in the background: a signal is handled at once
# The lock may only go when nothing of this run is left on the Kindle: first the folder, so that nothing can start from it any more,
# then every process started from it, found by its command line ([c]: or the search would find itself). One signal for each, not more:
# kpp-bench.sh then puts back the screen saver and, if need be, starts KPPMainApp.
stop_remote() {
  on 'rm -rf '$R'; i=0; k=
      while f=$(grep -l "/library-[c]heck-'$ID'/" /proc/[0-9]*/cmdline 2>/dev/null); [ -n "$f" ]; do [ $i -lt 40 ] || exit 1
        for p in $f; do p=${p%/cmdline}; p=${p##*/}; case "$k " in *" $p "*) ;; *) kill $p 2>/dev/null; k="$k $p" ;; esac; done
        sleep 1; i=$((i+1)); done'
}
leave() {
  rc=$?; trap '' INT TERM HUP
  [ -z "$CHILD" ] || { kill $CHILD 2>/dev/null; wait $CHILD 2>/dev/null; }
  if [ -n "$RUNNING" ]; then
    i=0; until stop_remote; do i=$((i+1))
      [ $i -lt ${STOP_TRIES:-6} ] || { echo "The Kindle does not answer and the run may still be going on: the lock stays."
        [ -z "$OWN" ] || echo "Later: sh $HERE/device-lock.sh release $OWN (45 min from now it expires by itself)"; rm -rf "$T"; exit 7; }
      sleep ${STOP_PAUSE:-10}; done
  fi
  [ -z "$PUSHED" ] || [ -n "$RUNNING" ] || on "rm -rf $R" 2>/dev/null
  rm -rf "$T"
  if [ -n "$OWN" ] && lock refresh "$OWN" >/dev/null; then lock release "$OWN"      # only a lock that is really ours
    case $? in 0) ;; 2) echo "The Kindle is out of reach, its health was not checked" ;;
      *) echo "The Kindle is not healthy after the run, see above (device-health.sh --heal reboots a broken one)"; rc=8 ;; esac
  fi
  exit $rc
}
trap leave EXIT; trap 'exit 130' INT TERM HUP
if [ -n "${KPP_LOCK_OWNER:-}" ]; then
  lock refresh "$KPP_LOCK_OWNER" >/dev/null || { echo "KPP_LOCK_OWNER=$KPP_LOCK_OWNER does not hold the lock"; exit 6; }
else
  OWN=library-check-$ID      # one owner per run: for the same owner "acquire" would only refresh
  bg sh "$HERE/device-lock.sh" acquire "$OWN" "${WAIT_MIN:-0}" || exit 6
fi

PUSHED=1      # first what earlier checks have left; if one still runs (the Kindle was out of reach when it ended here), it is not our turn
bg ssh $SSHO "$H" 'if grep -l "/library-[c]heck-[0-9-]*/" /proc/[0-9]*/cmdline 2>/dev/null; then exit 9; fi
  rm -rf /var/local/kpp2/library-check-*; mkdir -p '$R; r=$?
[ $r != 9 ] || { echo "REFUSED: an earlier check is still running on the Kindle (above). Try again in some minutes"; exit 6; }
[ $r = 0 ] && bg scp -q $SSHO "$BIN/kinject" "$HERE/kpp-bench.sh" "$HERE/dismiss-error.sh" "$HERE/wake.sh" "$H:$R/" &&
  bg ssh $SSHO "$H" "chmod 755 $R/kinject" || { echo "the Kindle cannot be reached"; exit 6; }
RUNNING=1
[ "${WAKE:-0}" != 1 ] || bg ssh $SSHO "$H" "sh $R/wake.sh" || exit 6
bg ssh $SSHO "$H" "KB_BIN=$R sh $R/kpp-bench.sh $LABEL $MODE" > "$T/out"; rc=$?
[ $rc != 255 ] || { echo "the connection was lost"; exit 5; }       # leave() stops what is still running
RUNNING=                              # it has ended by itself: from here on a lost connection keeps nobody from the Kindle
REMOTE=$(tail -1 "$T/out")
case "$REMOTE" in /tmp/kpp-bench/"$LABEL"-*) ;; *) [ $rc != 0 ] || rc=5; exit $rc ;; esac      # refused: no files
D=$RUNS/kpp-bench-${REMOTE##*/}
mkdir -p "$D" && bg scp -q $SSHO "$H:$REMOTE/*" "$D/" || { echo "results not copied, still on the Kindle: $REMOTE"; exit 5; }
on "rm -rf $REMOTE"                   # /tmp is 64 MB of RAM
echo "results: $D"
python3 -B "$HERE/validate.py" "$D" || [ $rc != 0 ] || rc=5
exit $rc
