#!/bin/sh
# kppfast launch wrapper for Amazon's KPPMainApp (Kindle Oasis 3, FW 5.18.2). Installed as
# /var/local/kppfast/launch.sh and exec'd by the "script" section of /etc/upstart/kppmainapp.conf in place of
# "exec /app/bin/KPPMainApp". It always ends in "exec /app/bin/KPPMainApp" (same pid for upstart), with or without
# LD_PRELOAD. No "set -e": every failure path falls through to the stock launch.
#
# Stock launch (no LD_PRELOAD) when any of these holds:
#   /mnt/us/DISABLE_KPPFAST exists (kill switch, reachable over USB)  |  /var/local/kppfast/disabled exists
#   fails >= 2 (two preloaded starts did not reach 60 s of uptime)     |  >= 4 preloaded starts within 30 min
#   preload.list empty / a listed library missing or not matching lib/SHA256SUMS (any doubt in that check counts as a mismatch)
# Fail counter (/tmp/kppfast.fails, per boot): fails+1 is written BEFORE exec; a background watcher resets it to 0 once the same process has
# been alive 60 s with its LIPC service up (no LIPC after 180 s = hang -> kill -9 = failure). Amazon's crash-loop detector (KPPMainAppCrashRecovery) only shows its recovery UI after the
# 6th exit within 300 s of a start, so the fallback to stock (3rd start) always comes first.
D=/var/local/kppfast
LOG=$D/launch.log
F=/tmp/kppfast.fails   # tmpfs: per boot (a quick reboot is not a failure); cross-boot loops: the starts rate limit
APP=/app/bin/KPPMainApp
log() { echo "$(date '+%F %T') [launch $$] $*" >> $LOG 2>/dev/null; }
# stage times for tests, off unless $D/timing exists: "<seconds since boot> launch <pid> <stage>", no process started; libkppcc.so adds its own
T=; [ -e $D/timing ] && T=/tmp/kppfast.timing
mark() { [ -z "$T" ] || { read -r up _ < /proc/uptime && echo "$up launch $$ $*" >> $T; } 2>/dev/null; }
mark start
RA=/tmp/kppfast.ra       # stock read-ahead values of this boot, written before the first change
X=/tmp/kppfast.extras    # pid of the newest launch: extras of an older one stop, whatever they were waiting for
tool() { # tool NAME -> true if bin/NAME matches bin/SHA256SUMS
  want=$(awk -v f="$1" '$2 == f { print $1 }' $D/bin/SHA256SUMS 2>/dev/null)
  have=$(sha256sum $D/bin/$1 2>/dev/null | awk '{ print $1 }')
  [ -n "$want" ] && [ "$want" = "$have" ] || { log "$1: missing or SHA-256 mismatch, skipped"; return 1; }
}
# Extras (switches KPPWAKE, KPPROTFIX, KPPRA in env) run beside the launch: a missing, altered, failing or hanging one cannot hold it up.
# A switch that is off, or a stock launch, puts the firmware's state back. Every step runs under one lock and only for the newest launch.
newest() { flock 7; [ "$(cat $X 2>/dev/null)" = $$ ]; }
extras() {
  (
    newest || exit 0
    # KPPRA=128: read-ahead in KB (the Linux default) where the firmware has 4: cold code, fonts and jars load in fewer, larger reads
    [ -s $RA ] && { while read -r q v; do echo "$v" > $q; done < $RA; rm -f $RA; }
    case "$KPPRA" in [1-9][0-9]|[1-9][0-9][0-9])
      for q in /sys/block/mmcblk*/queue/read_ahead_kb /sys/block/loop*/queue/read_ahead_kb; do
        v=$(cat $q 2>/dev/null); [ "$v" -lt "$KPPRA" ] 2>/dev/null || continue
        echo "$q $v" >> $RA; echo "$KPPRA" > $q
      done ;;
    esac
    # kppwake: wakes the memory bus at the first touch or key (521 instead of 24 MHz with Wi-Fi off); ends after KPPMainApp
    [ "$KPPWAKE" = 1 ] && tool kppwake && { $D/bin/kppwake $$ 7>&- & }
  ) 7> $X.lock
  # xrotfix: turning the Kindle over during a touch no longer crashes Xorg (which froze the whole screen); changes the running Xorg only
  [ -f $D/bin/xrotfix ] && tool xrotfix || return
  to=off; [ "$KPPROTFIX" = 1 ] && to=on
  i=0; until r=$( ( newest || { echo "left to a newer launch"; exit 0; }; timeout 10 $D/bin/xrotfix $to 2>&1 7>&-; exit $? ) 7> $X.lock ); do   # 7>&-: busybox timeout leaves a watcher behind
    i=$((i + 1)); [ $i -ge 10 ] && break; sleep 3
  done
  log "xrotfix $to: $r"
}
start_extras() { echo $$ > $X; ( ( extras ) < /dev/null > /dev/null 2>&1 & ); }   # double fork: not a child of KPPMainApp
stock() { log "STOCK launch: $*"; KPPWAKE= KPPROTFIX= KPPRA=; start_extras; unset LD_PRELOAD KPPWAKE KPPROTFIX KPPRA; mark stock; exec $APP; }

# keep the log small (ext3 /var/local)
[ -f $LOG ] && [ "$(wc -c < $LOG 2>/dev/null)" -gt 65536 ] 2>/dev/null && { tail -n 200 $LOG > $LOG.tmp && mv -f $LOG.tmp $LOG; }

# helper of the previous start; a stock launch must not keep it
for p in $(pidof kppwake); do kill $p 2>/dev/null; done

[ -e /mnt/us/DISABLE_KPPFAST ] && stock "kill switch /mnt/us/DISABLE_KPPFAST"
[ -e $D/disabled ] && stock "disabled: $(head -c 200 $D/disabled 2>/dev/null)"

# Numbers from files are looked at before any arithmetic: $((08 + 1)) is an error that ends this script before exec, and a number of 20 digits
# compares as small. So: digits only, no leading zero, a sane length.
fails=$(cat $F 2>/dev/null); case "$fails" in ''|*[!0-9]*) fails=0 ;; 0?*|????*) log "fail counter '$fails' is damaged: taken as used up"; fails=2 ;; esac
if [ "$fails" -ge 2 ]; then
  echo "$(date '+%F %T') $fails preloaded starts in a row died before 60 s" > $D/disabled; sync
  stock "fail-safe: fails=$fails -> wrote $D/disabled"
fi

mark gates
# library list: absolute paths of files directly in $D/lib, one per line, '#' comments; each must match its only line in lib/SHA256SUMS.
# verify FILE...: prints "ok", or the first file that does not match. One sha256sum and one awk for the whole list (starting three
# processes per library took most of the time); "ok" needs every file, in this order, and both tools to end well.
verify() {
  { sha256sum "$@" 2>/dev/null || echo failed; } | awk -v list="$*" '
    BEGIN { n = split(list, file, " ") }
    !have { sub(/^\.\//, "", $2); want[$2] = $1; lines[$2]++; next }
    { name = file[++k]; sub(/.*\//, "", name)
      if (k > n || $2 != file[k] || lines[name] != 1 || (want[name] "") != ($1 "")) { bad = 1; print file[k]; exit } }
    END { if (!bad) print (n > 0 && k == n) ? "ok" : file[k + 1] }' $D/lib/SHA256SUMS have=1 - 2>/dev/null
}
PRE=""; set --
if [ -f $D/preload.list ]; then
  while read -r L _ || [ -n "$L" ]; do   # -n: a last line without its newline (a cut file) is checked like the others, not dropped
    case "$L" in ''|'#'*) continue ;; esac
    # plain names only: they are split at spaces above and at ':' by the loader
    case "$L" in $D/lib/*.so) N=${L#$D/lib/} ;; *) N=/ ;; esac
    case "$N" in *[!A-Za-z0-9._+-]*) stock "rejected preload entry '$L' (must be $D/lib/*.so)" ;; esac
    [ -f "$L" ] || stock "missing library $L"
    set -- "$@" "$L"; PRE="${PRE:+$PRE:}$L"
  done < $D/preload.list
fi
[ -n "$PRE" ] || stock "empty preload.list"
V=$(verify "$@") || V=; [ "$V" = ok ] || stock "SHA-256 mismatch for ${V:-preload.list (check failed)}"
mark "libraries checked: $#"

# rate limit: preloaded starts in the last 30 min (late crashes reset 'fails' but still show up here)
now=$(date +%s); read -r up _ < /proc/uptime; up=${up%.*}; read -r boot < /proc/sys/kernel/random/boot_id
# "starts" is counted by the wall clock. A clock set back keeps old starts inside the 30 min for longer, one set forward lets them out early:
# counting stays as it is (never fewer), a changed clock is only reported. The fail counter above does not depend on the clock.
clock="" t=""   # lines: <time> <uptime> <boot id>, or only <time> from an older launch.sh
[ -f $D/starts ] && while read -r t u b; do
  case "$t" in ''|0?*|*[!0-9]*|???????????*) continue ;; esac   # at most 10 digits
  [ "$t" -gt $((now + 60)) ] && clock="set back: a start is recorded $((t - now)) s ahead of now and still counts"
  case "$u" in ''|0?*|*[!0-9]*|???????????*) continue ;; esac
  [ -n "$b" ] && [ "$b" = "$boot" ] || continue
  j=$(((now - t) - (up - u))); { [ $j -gt 60 ] || [ $j -lt -60 ]; } && clock="moved by $j s since a start of this boot"
done < $D/starts
cut=$t   # "read" leaves a last line without a newline here
[ -n "$clock" ] && log "WARNING: system clock $clock; the limit of 4 starts in 30 min is unreliable until those starts are old"
n=$(awk -v t=$((now - 1800)) '$1 >= t' $D/starts 2>/dev/null | wc -l)
if [ "$n" -ge 4 ]; then
  echo "$(date '+%F %T') $n preloaded starts within 30 min${clock:+ (system clock $clock)}" > $D/disabled; sync
  stock "fail-safe: $n preloaded starts within 30 min -> wrote $D/disabled"
fi
# the last 9 lines stay as they are, also the odd ones that count above; a cut last line gets its newline, or it would swallow this start
{ tail -n 9 $D/starts 2>/dev/null; [ -z "$cut" ] || echo; echo "$now $up $boot"; } > $D/starts.tmp && mv -f $D/starts.tmp $D/starts

# env switches: only KPP*=<safe chars> lines are exported (the file is never sourced)
ENVS=""
if [ -f $D/env ]; then
  while read -r L; do
    case "$L" in ''|'#'*) continue ;; esac
    k=${L%%=*}; v=${L#*=}; ok=1
    case "$L" in KPP*=*) ;; *) ok=0 ;; esac
    case "$k" in *[!A-Z0-9_]*) ok=0 ;; esac          # a name the shell refuses would end this script before exec
    case "$v" in *[!A-Za-z0-9_./:-]*) ok=0 ;; esac
    [ $ok = 1 ] || { log "ignored env line '$L'"; continue; }
    export "$k=$v"; ENVS="$ENVS $k=$v"
  done < $D/env
  # "read" leaves a last line without its line end in L: it may be cut anywhere ("...MB=1" of 16), so it is not applied, but it is reported
  case "$L" in ''|'#'*) ;; *) log "ignored env line '$L': no line end (file cut or edited by hand); add one to apply it" ;; esac
fi

echo $((fails + 1)) > $F.tmp && mv -f $F.tmp $F
P=$$
# watcher: healthy = the same process is alive after 60 s AND its LIPC service com.lab126.KPPMainApp answers
# -> fails=0. Still no LIPC answer after READY_S (default 180 s; a hang in a library constructor) -> kill -9, so a
# hang counts as a failed start like a crash (upstart respawns; 2 failures -> stock).
RS=$(cat $D/ready_timeout 2>/dev/null); case "$RS" in ''|0*|*[!0-9]*|?????*) RS=180 ;; esac
( alive() { [ -d /proc/$P ] && [ "$(awk '{ print $3 }' /proc/$P/stat 2>/dev/null)" != Z ] &&
            tr '\0' ' ' < /proc/$P/cmdline 2>/dev/null | grep -q '/app/bin/KPPMainApp'; }
  probe() { if command -v timeout >/dev/null 2>&1; then timeout 10 lipc-probe com.lab126.KPPMainApp; else lipc-probe com.lab126.KPPMainApp; fi; }
  t=0; ready=0
  while [ $t -lt $RS ]; do
    sleep 10; t=$((t + 10)); alive || exit 0
    [ $ready = 0 ] && probe >/dev/null 2>&1 && { ready=1; log "pid $P: LIPC ready after ~${t} s"; }
    if [ $ready = 1 ] && [ $t -ge 60 ]; then
      echo 0 > $F.tmp && mv -f $F.tmp $F
      log "healthy: pid $P alive for $t s with LIPC up, fails reset"; exit 0
    fi
  done
  alive && { log "pid $P: no LIPC answer after $RS s -> kill -9 (counts as a failed start)"; kill -9 $P; }
) < /dev/null > /dev/null 2>&1 &
start_extras
[ -n "$T" ] && export KPPTIMING=$T
log "PRELOAD launch (fails now $((fails + 1))): LD_PRELOAD=$PRE$ENVS"
mark exec
export LD_PRELOAD="$PRE"
exec $APP
