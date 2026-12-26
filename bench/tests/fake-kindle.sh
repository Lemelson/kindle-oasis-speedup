#!/bin/sh
# A stand-in for the Kindle's commands, for selftest.sh only. One script, called through links named after the commands;
# everything it knows is in $KB_ROOT, which also plays the Kindle's file system. Time passes only in usleep and sleep.
# state/events: "LABEL-PATTERN WHAT" per line, first match counts; WHAT:
#   lost dead weak late slow quick busy timeout wrong again shift junk full crash book off tab config sick sleep revoke blind num   (see "turn" below)
# state/at: "SECOND COMMAND", one line: what happens at that second of the uptime, whatever the script is doing
# state/replay: a recorded run; its numbers are given back by label, its pages too if it has them
S=$KB_ROOT/state; me=${0##*/}
get() { v=; [ ! -e "$S/$1" ] || read -r v < "$S/$1"; }        # -> $v; builtins only, a run calls this some thousand times
put() { echo "$2" > "$S/$1"; }
row() { awk -v n="$2" -v c="$3" 'BEGIN { for (i = 0; i < n; i++) printf "%s", c }' | dd of="$KB_ROOT/dev/fb0" bs=1280 seek="$1" conv=notrunc 2>/dev/null; }   # row, bytes, character
# the bottom tabs, one underlined, as on real screen shots: 86 dark pixels from x 253 (Home) or 924 (Library)
tabs() { awk -v x="$1" 'BEGIN { for (i = 0; i < 1280; i++) printf "%s", (x && i >= x && i < x + 86) ? " " : "z" }' | dd of="$KB_ROOT/dev/fb0" bs=1280 seek=1652 conv=notrunc 2>/dev/null; }
draw() { printf '%-64s' "page $1" | dd of="$KB_ROOT/dev/fb0" bs=1280 seek=300 conv=notrunc 2>/dev/null; }
tick() {  # microseconds go by
  get us; u=$((v + $1)); put us $u; echo "$((u/1000000)).00 0.00" > "$KB_ROOT/proc/uptime"
  if [ -s "$S/at" ]; then read -r when what < "$S/at"; [ $((u/1000000)) -lt "$when" ] || { rm -f "$S/at"; eval "$what"; }; fi
  [ ! -s "$S/late" ] || { get late; draw "$v"; rm -f "$S/late"; }
  # launch.sh: a start that has lived 60 s is confirmed
  get healthy; [ -z "$v" ] || [ $((u/1000000)) -lt "$v" ] || { intact; echo 0 > "$KB_ROOT/tmp/kppfast.fails"; rm -f "$S/healthy"; shadow; }
}
COUNTERS="tmp/kppmainapp_crash_counter.txt tmp/kppfast.fails var/local/kppfast/starts var/local/kppfast/disabled"
# state/shadow: what the counters must be if only the firmware and launch.sh write them. Compared before each of their own changes
intact() { for f in $COUNTERS; do [ ! -e "$KB_ROOT/$f" ] && [ ! -e "$S/shadow/${f##*/}" ] || cmp -s "$KB_ROOT/$f" "$S/shadow/${f##*/}" || echo "tampered with $f" >> "$S/calls"; done; }
shadow() { for f in $COUNTERS; do cp "$KB_ROOT/$f" "$S/shadow/" 2>/dev/null || rm -f "$S/shadow/${f##*/}"; done; }
# the processes that really run from the folder of library-check.sh, in the /proc of this Kindle; again and again while the check asks for them
procs() {
  # Keep the search string out of argv so that ps cannot find this awk itself.
  now=$(ps -axo pid=,command= | MOCK_PREFIX="$KB_ROOT/var/local/kpp2/library-check-" awk 'index($0, ENVIRON["MOCK_PREFIX"])')
  echo "$now" | while read -r p x; do [ -n "$p" ] || continue; mkdir -p "$KB_ROOT/proc/$p"; : > "$KB_ROOT/proc/$p/real"; printf '%s' "$x" > "$KB_ROOT/proc/$p/cmdline"; done
  for d in "$KB_ROOT"/proc/*/real; do p=${d%/real}; p=${p##*/}; echo "$now" | grep -q "^ *$p " || rm -rf "$KB_ROOT/proc/$p"; done
}
record() {  # LABEL SETTLE MAIN JS OTHER TIMEOUT
  w=$(( ($2 > 0 ? $2 : 1500) + 151 )); p=$(($3+$4+4))
  echo "{\"label\":\"$1\",\"t0_ms\":1.0,\"inject_ms\":61.0,\"settle_ms\":$2.0,\"first_act_ms\":66.0,\"wall_ms\":$w.4,\"main_ticks\":$3,\"js_ticks\":$4,\"proc_ticks\":$p,\"x_ticks\":4,\"sys_busy_ticks\":$((p+4+w*$5/1000)),\"main_ns\":-1,\"js_ns\":-1,\"have_ns\":0,\"samples\":100,\"active\":30,\"timeout\":$6,\"irq_count\":0,\"last_irq_ms\":-1.0,\"quiet_ms\":150,\"period_ms\":5,\"min_active_us\":300,\"threads\":{\"MAIN\":$3}}"
}
case $me in
usleep) tick "$1" ;;
sleep) tick $(($1*1000000)) ;;
pidof) for n in "$@"; do case $n in KPPMainApp) get pid; [ -z "$v" ] || { echo $v; exit 0; } ;; X) echo 7420; exit 0 ;; esac; done; exit 1 ;;
flock) [ ! -e "$S/measuring" ] ;;
lipc-get-prop) [ ! -e "$S/slow_start" ] || { rm -f "$S/slow_start"; : > "$S/reached"; /bin/sleep 3; }
  case "$2" in activeApp) get app ;; state) get power ;; preventScreenSaver) get saver ;; *) exit 1 ;; esac; echo $v ;;
lipc-set-prop) echo "$*" >> "$S/calls"; [ "$2" = preventScreenSaver ] && put saver "$3" ;;
stop) echo "stop $*" >> "$S/calls"; [ "$1" = kppmainapp ] || exit 1; intact
  # the firmware's KPPMainAppCrashRecovery at its strictest: every exit within 300 s counts
  c=$KB_ROOT/tmp/kppmainapp_crash_counter.txt; get us; a=$((v/1000000)); get born; a=$((a-v))
  if [ $a -lt 300 ]; then echo $(( $(cat "$c" 2>/dev/null || echo 0) + 1 )) > "$c"; else rm -f "$c"; fi
  get pid; rm -rf "$KB_ROOT/proc/${v:-none}" "$S/pid" "$S/healthy"; shadow
  [ ! -e "$S/slow_stop" ] || { : > "$S/reached"; /bin/sleep 1; } ;;
start) echo "start $*" >> "$S/calls"; [ "$1" = kppmainapp ] && [ ! -e "$S/no_start" ] || exit 1; intact
  get last; p=$((v+1)); put last $p; put pid $p; get us; us=$v; put born $((us/1000000)); mkdir -p "$KB_ROOT/proc/$p"; echo KPPMainApp > "$KB_ROOT/proc/$p/comm"
  echo "$p (KPPMainApp) S 1 1 1 0 -1 0 0 0 0 0 100 50 0 0 20 0 80 0 $((us/10000)) 0 0" > "$KB_ROOT/proc/$p/stat"; echo "VmRSS: 70000 kB" > "$KB_ROOT/proc/$p/status"
  # launch.sh: refuses to preload after two unconfirmed starts or at the fifth start in 30 min
  D=$KB_ROOT/var/local/kppfast; F=$KB_ROOT/tmp/kppfast.fails; now=$(date +%s); f=$(cat "$F" 2>/dev/null || echo 0); n=$(awk -v t=$((now-1800)) '$1 >= t' "$D/starts" 2>/dev/null | wc -l)
  [ "$f" -lt 2 ] && [ $((n)) -lt 4 ] || echo "too many starts" > "$D/disabled"
  if [ -e "$D/disabled" ] || [ -e "$S/stock" ]; then printf 'DISPLAY=:0.0\0' > "$KB_ROOT/proc/$p/environ"
  else echo $now >> "$D/starts"; echo $((f+1)) > "$F"; put healthy $((us/1000000 + 60)); printf 'DISPLAY=:0.0\0LD_PRELOAD=/var/local/kppfast/lib/libkppfs.so\0' > "$KB_ROOT/proc/$p/environ"; fi
  put pos 0; [ -e "$S/no_home" ] || tabs 253; row 578 1280 ' '; echo 1 > "$S/dialog"; draw home; shadow ;;       # Home, under Amazon's "Application Error" (blank = 32 = dark)
powerd_test) echo press >> "$S/presses"; [ ! -e "$S/slow_wake" ] || { : > "$S/reached"; /bin/sleep 2; exit 0; }; put power active ;;
kinject)
  if [ "$1" = tap ]; then get power; [ "$v" = active ] || echo "tap while $v" >> "$S/calls"; echo tap >> "$S/taps"; [ ! -e "$S/slow_dialog" ] || { : > "$S/reached"; /bin/sleep 2; exit 0; }; [ "$3 $4" = "988 996" ] && [ -e "$S/dialog" ] && { rm -f "$S/dialog"; row 578 1280 z; }; exit 0; fi
  while [ $# -gt 0 ]; do case $1 in -l) l=$2; shift ;; --) shift; break ;; esac; shift; done
  tick 1000000; echo "$l $*" >> "$S/actions"
  # nothing may be pressed blind: with the Kindle asleep, in a book, or a key anywhere but in the Library (the script must have seen it)
  get power; [ "$v" = active ] || echo "$l while $v" >> "$S/calls"; get app; [ "$v" = com.lab126.KPPMainApp ] || echo "$l into $v" >> "$S/calls"
  lib=$(dd if="$KB_ROOT/dev/fb0" bs=1 skip=$((1652*1280+950)) count=1 2>/dev/null)      # " " = underlined
  if [ "$1" = tap ]; then      # in the Library the same spot is a book
    [ "$lib" != " " ] || { echo "$l among the books" >> "$S/calls"; put app com.lab126.booklet.reader; }
    if [ -e "$S/slow_library" ]; then get us; echo "$((v/1000000+4)) rm -f $S/slow_library; tabs 924; put pos 0; draw 0" > "$S/at"
    elif [ ! -e "$S/dialog" ] && [ ! -e "$S/no_library" ]; then tabs 924; put pos 0; get shift; draw "${v}0"; fi
    get replay; [ -z "$v" ] || [ ! -e "$v/pages.txt" ] || draw "$(awk -v l="${l%:*}:0" '$1 == l { print $2; exit }' "$v/pages.txt")"
    record "$l" 1250 42 30 30 0; exit 0
  fi
  [ "$lib" = " " ] || echo "$l outside the Library" >> "$S/calls"
  case "$3" in 104) d=1 ;; *) d=-1 ;; esac
  turnpage() { get pos; q=$((v+d)); put pos $q; get shift; draw "$v$q"; }
  what=; while read -r pat ev; do case $l in $pat) what=$ev; break ;; esac; done < "$S/events"
  [ ! -e "$S/dead" ] || what=lost
  if [ -s "$S/replay" ]; then
    get replay; P=$v; J=$(grep "^{\"label\":\"$l\"," "$P/turns.jsonl"); [ -n "$J" ] || exit 1; echo "$J"
    if [ -e "$P/pages.txt" ]; then draw "$(awk -v l="$l" '$1 == l { print $2 }' "$P/pages.txt")"
    else m=${J#*\"main_ticks\":}; j=${J#*\"js_ticks\":}; [ "${m%%,*}" -lt 5 ] || [ "${j%%,*}" -lt 3 ] || turnpage; fi; exit 0
  fi
  case "$what" in lost|dead|weak|late|wrong|junk) ;; *) turnpage ;; esac
  case "$what" in
  lost) record "$l" -1 0 0 5 0 ;;                    # the key did nothing
  dead) : > "$S/dead"; record "$l" 279 6 0 5 0 ;;    # a window opened and eats every key from now on (18.11.2026, 23:13)
  weak) record "$l" 279 6 0 5 0 ;;
  late) get pos; put pos $((v+d)); put late $((v+d)); record "$l" 66 0 1 10 0 ;;     # idle for 150 ms before it turned
  slow) record "$l" 900 40 14 30 0 ;;
  quick) record "$l" 256 6 6 25 0 ;;                 # a page from the tile cache: normal
  busy) record "$l" 620 25 12 105 0 ;;
  timeout) record "$l" 8000 300 80 40 1 ;;
  wrong) draw elsewhere; record "$l" 415 19 12 30 0 ;;
  again) draw 3; record "$l" 415 19 12 30 0 ;;       # page 4 once more
  shift) get pos; put shift new-; draw "new-$v"; record "$l" 415 19 12 30 0 ;;        # a new book moved every cover by one
  junk) echo "{\"label\":\"$l\",\"t0_ms\":47" ;;
  full) o=$(ls -d "$KB_ROOT"/tmp/kpp-bench/*/turns.jsonl); rm -f "$o"; mkdir "$o"; record "$l" 415 19 12 30 0 ;;     # the log cannot be written
  crash) get pid; rm -rf "$KB_ROOT/proc/${v:-none}" "$S/pid"; record "$l" -1 0 0 30 0 ;;
  book) put app com.lab126.booklet.reader; tabs 0; record "$l" 415 10 5 30 0 ;;       # looks like any other turn
  off) put power screenSaver; record "$l" 415 10 5 30 0 ;;
  tab) tabs 253; record "$l" 415 10 5 30 0 ;;        # he went to Home: the same app
  config) echo KPPNEW=1 >> "$KB_ROOT/var/local/kppfast/env"; record "$l" 415 19 12 30 0 ;;
  revoke) rm -f "$0"; record "$l" 415 19 12 30 0 ;;                                       # library-check.sh has left
  blind) get us; echo "$((v/1000000+1)) : > $S/blind" > "$S/at"; record "$l" -1 0 0 5 0 ;;        # the second look at the page fails
  num*) set -- $what; record "$l" 415 19 12 30 0 | sed "s/\"$2\":[^,]*/\"$2\":$3/" ;;          # num FIELD VALUE
  sick) : > "$S/unhealthy"; record "$l" 415 19 12 30 0 ;;
  sleep) : > "$S/reached"; /bin/sleep 1; record "$l" 415 19 12 30 0 ;;        # real time, to be interrupted
  *) record "$l" 415 19 12 30 0 ;;
  esac ;;
ssh)
  while [ "$1" = -o ]; do shift 2; done; echo "$1" >> "$S/hosts"; shift; c="$*"; echo "$c" | head -1 >> "$S/ssh"
  [ ! -e "$S/down" ] || exit 255; look=; watching=$S/watch.$$
  stop_monitor() {
    [ -n "$look" ] || return 0
    rm -f "$watching"
    wait "$look" 2>/dev/null
    look=
    for marker in "$KB_ROOT"/proc/*/real; do
      [ ! -f "$marker" ] || rm -rf "${marker%/real}"
    done
  }
  case "$c" in
  *"for j in lab126_gui"*)
    # Parse the actual SSH argument. Checking the host file alone misses lost quotes inside it.
    sh -n -c "$c" || exit 2
    [ ! -e "$S/slow_health" ] || { : > "$S/reached"; /bin/sleep 3; }; [ ! -e "$S/down_after_health" ] || : > "$S/down"
    [ ! -e "$S/unhealthy" ] || { echo "JOB pillow: pillow stop/waiting"; exit 1; }; echo "battery=80% charging=0"; exit 0 ;;
  *"/library-[c]heck-"*)
    procs
    # library-check ignores TERM during cleanup. Its children inherit that, so
    # a signal alone cannot end this loop. Also stop if the SSH wrapper dies.
    : > "$watching" || exit 1
    ( while /bin/sleep 0.3 && [ -f "$watching" ] && kill -0 "$$" 2>/dev/null; do procs; done ) >/dev/null 2>&1 & look=$! ;;
  *"scp"*|*"chmod"*|*"mkdir"*) ;;
  *kpp-bench.sh*) [ ! -e "$S/lost_line" ] || { : > "$S/down"; exit 255; } ;;
  esac
  case "$c" in *"kill \$p"*) ;; *) PATH=$KB_ROOT/bin:$PATH ;; esac
  # Ctrl-C ends ssh at once but does not reach the Kindle: a process group of its own there
  o=$(mktemp); trap 'stop_monitor; rm -f "$o"; exit 255' INT TERM; perl -e 'setpgrp(0, 0); exec @ARGV' sh -c "$(printf '%s\n' "$c" | sed "s#/tmp/#$KB_ROOT/tmp/#g; s#/var/local/#$KB_ROOT/var/local/#g; s#/mnt/us/#$KB_ROOT/mnt/us/#g; s#/proc/#$KB_ROOT/proc/#g")" > "$o" & wait $!; r=$?
  stop_monitor
  case "$c" in *kpp-bench.sh*) [ ! -e "$S/down_after_run" ] || : > "$S/down" ;; esac
  sed "s#$KB_ROOT##g" "$o"; rm -f "$o"; exit $r ;;
scp)
  [ ! -e "$S/down" ] || exit 255
  while :; do case $1 in -q) shift ;; -o) shift 2 ;; *) break ;; esac; done; for a; do last=$a; done; n=$#; i=0; for a; do i=$((i+1)); [ $i -lt $n ] || break; case $a in *:*) cp $KB_ROOT${a#*:} "$last" ;; *) cp "$a" "$KB_ROOT${last#*:}" ;; esac || exit 1; done ;;
*) echo "fake-kindle: $me?" >&2; exit 127 ;;
esac
