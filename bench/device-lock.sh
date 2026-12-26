#!/bin/sh
# Mac side: exclusive use of the real Kindle between parallel agents (only one may restart KPPMainApp / run benches).
#   device-lock.sh acquire OWNER [WAIT_MIN]   -> waits (default 120 min) for the lock, then holds it; exit 3 and no lock if the
#                                               Kindle is unhealthy or out of reach (DEVICE_LOCK_EMERGENCY=1: to repair it)
#   device-lock.sh release OWNER
#   device-lock.sh status
# Lock = directory (atomic mkdir). A lock older than 45 min without refresh is considered stale and taken over.
# One Kindle, one lock: inside a workspace with emulator/perf every session locks there, so this copy has to look there too, also
# from a worktree of the repository, wherever that lies (with a lock of its own it would not see that somebody is on the Kindle).
shared() { d=$1; while [ -n "$d" ]; do [ -d "$d/emulator/perf" ] && { echo "$d/emulator/perf"; return 0; }; case $d in /*/*) d=${d%/*} ;; *) d= ;; esac; done; return 1; }
B=$(cd "$(dirname "$0")" && pwd)
W=$(shared "$B") || W=$(shared "$(cd "$B" && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .)" && pwd)") || W=$B
L=${KPP_LOCK_DIR:-${DEVICE_LOCK_DIR:-$W/.device-lock}}
cmd=${1:-}; who=${2:-}; wait=${3:-120}
case "$cmd" in acquire|refresh|release)      # OWNER becomes part of a file name and the first word of a line
  case "$who" in ''|*[!A-Za-z0-9._@:+-]*) echo "OWNER: letters, digits and . _ @ : + - only"; exit 2 ;; esac
  case "$wait" in 0) ;; ''|0*|*[!0-9]*|?????*) echo "WAIT_MIN: a number of minutes"; exit 2 ;; esac ;; esac
owner() { o=$(cat "$L/owner" 2>/dev/null); }                      # -> $o, "NAME SECONDS"
stale() {  # $o: nobody has refreshed it for 45 min. Without a readable time the file itself tells
  t=${o##* }; case "$t" in ''|0*|*[!0-9]*|????????????*) [ -n "$(find "$L/owner" -mmin +45 2>/dev/null)" ]; return ;; esac
  [ $(( $(date +%s) - t )) -gt 2700 ]
}
drop() {  # removes the lock that was just found stale ($1 = its owner line), never a new one: only the first in the queue does it, and a rename
  # is done by one process alone. Should the lock have changed hands after all, it is put back
  [ "$first" = "$me" ] && [ "$(cat "$L/owner" 2>/dev/null)" = "$1" ] && mv "$L" "$L.stale-$$" 2>/dev/null || return 0
  if [ "$(cat "$L.stale-$$/owner" 2>/dev/null)" = "$1" ]; then echo "$2"; rm -rf "$L.stale-$$"; elif [ ! -e "$L" ]; then mv "$L.stale-$$" "$L"; fi
}
case "$cmd" in
  acquire)
    end=$(( $(date +%s) + wait * 60 ))
    Q="$L.queue"; mkdir -p "$Q"; :
    me="$(date +%s)-$$-$who"; : > "$Q/$me" || exit 1            # a place of our own, or we would leave with that of somebody else
    GOT=; C=; trap '[ -z "$C" ] || { kill $C 2>/dev/null; wait $C 2>/dev/null; }; [ -z "$GOT" ] || rm -rf "$L"; rm -f "$Q/$me"' EXIT
    trap 'exit 130' INT TERM HUP      # interrupted: nothing goes on, neither lock nor place in the queue stays
    child() { "$@" & C=$!; wait $C; r=$?; C=; return $r; }      # in the background: a signal is handled at once
    pause() { child sleep $1 >/dev/null 2>&1; }
    while :; do
      touch "$Q/$me"; find "$Q" -type f -mmin +2 ! -name "$me" -delete 2>/dev/null   # FIFO; dead waiters drop out after 2 min
      first=$(ls "$Q" | sort | head -1)
      if [ "$first" = "$me" ] && mkdir "$L" 2>/dev/null; then GOT=1; rm -f "$Q/$me"; echo "$who $(date +%s)" > "$L/owner"; echo "locked by $who"
        child sh "$B/device-health.sh" > "$L/health-before.txt" 2>&1; hr=$?
        cat "$L/health-before.txt"
        if [ $hr != 0 ] && [ "${DEVICE_LOCK_EMERGENCY:-}" = 1 ]; then echo "EMERGENCY: health check ended with $hr, lock held anyway for a repair"
        elif [ $hr = 2 ]; then echo "REFUSED: the Kindle is out of reach (Wi-Fi off?), nothing was checked"; exit 3
        elif [ $hr != 0 ]; then echo "REFUSED: the Kindle is UNHEALTHY before your session (see above). Do not experiment; tell the main session."; exit 3; fi
        GOT=; exit 0; fi
      # lock free but somebody else is first in the queue (or the winner has not written its owner file yet): wait.
      # Without this the empty owner looked "stale" and the loop deleted the winner's fresh lock (19.11, lib/reader2).
      owner; now=$(date +%s)
      if [ -z "$o" ]; then pause 3
        [ -n "$(find "$L" -maxdepth 0 -mmin +2 2>/dev/null)" ] && drop "" "lock dir without owner for > 2 min, removing"
        [ $now -lt $end ] || { echo "TIMEOUT: queue"; exit 1; }; continue; fi
      if stale && [ "$first" = "$me" ]; then drop "$o" "stale lock ($o), taking over"; [ -d "$L" ] || continue; fi
      [ "${o%% *}" = "$who" ] && { echo "$who $now" > "$L/owner"; echo "already held by $who (refreshed)"; exit 0; }
      [ $now -lt $end ] || { echo "TIMEOUT: lock held by $o"; exit 1; }
      pause 2
    done ;;
  refresh) owner; [ "${o%% *}" = "$who" ] && echo "$who $(date +%s)" > "$L/owner" && echo refreshed ;;
  release) owner; [ "${o%% *}" = "$who" ] || { echo "not held by $who ($o)"; exit 1; }
    trap 'kill $C 2>/dev/null; rm -rf "$L"; exit 130' INT TERM HUP
    sh "$B/device-health.sh" & C=$!; wait $C; hr=$?
    [ $hr = 1 ] && echo "WARNING: you are leaving the Kindle UNHEALTHY. Fix it (device-health.sh --heal reboots a broken GUI) or report it to the main session NOW."
    rm -rf "$L"; echo released; exit $hr ;;
  status) owner; t=${o##* }
          if [ ! -d "$L" ]; then echo free
          else case "$t" in ''|0*|*[!0-9]*) echo "held: ${o:-(no name yet)}" ;; *) echo "held: $o ($(( $(date +%s) - t )) s ago)" ;; esac; fi
          ls "$L.queue" 2>/dev/null | sort | sed 's/^/waiting: /' ;;
  *) sed -n '2,7p' "$0"; exit 2 ;;
esac
