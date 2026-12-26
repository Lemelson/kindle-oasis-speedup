#!/bin/sh
# On-device Library page-turn benchmark for KPPMainApp (Kindle Oasis 3, FW 5.18.2). Runs ON the Kindle.
#   sh kpp-bench.sh LABEL fast             1 repetition x 14 turns   } fixed conditions, the installed configuration as it
#   sh kpp-bench.sh LABEL full             2 repetitions x 20 turns  } is; started from the Mac by library-check.sh
#   sh kpp-bench.sh LABEL [REPS] [TURNS]   free form for ab-run.sh; hooks and env overrides work only here
# Protocol per repetition r=1..REPS:
#   restart KPPMainApp (upstart job), wait until idle, tap the Library tab (recorded as "open"),
#   fwd1: TURNS forward turns from page 1 (pages never shown by this process = "cold" in memory;
#         the on-disk cover cache /mnt/kfxcache/kpp is left as it is, so this is NOT a disk-cold run),
#   back: TURNS back turns (revisits), fwd2: TURNS forward turns again (revisits, "forward warm").
# Right before every tap, key and restart: KPPMainApp still the same process, Kindle awake, KPPMainApp on screen, and the
# tab underlined that the input is meant for. Otherwise nothing is sent and the run ends.
# Every turn is judged as soon as it is measured and every phase when it ends; the first phase that cannot count ends
# the run. validate.py holds the same rules, the reasons for the limits, and judges the files again on the Mac.
# If one key was lost, one more press (label rN:sync-PHASE:1, in no statistics) puts the next phase on its page.
# "Settled" = the CPU of the app is idle. The e-ink panel is still refreshing then: that is what GAP_US waits for.
# One JSON line per action -> $OUT/turns.jsonl (fields: see kinject.c). Writes only under /tmp. Last line of stdout: $OUT.
# exit 0 every phase valid | 2 usage | 3 KPPMainApp gone | 4 not in the Library, or asleep | 5 a phase is not valid | 6 refused
MIN_MAIN=5; MIN_JS=3; MAX_BAD=1; MAX_BUSY=60; GAP_MIN=400000      # see validate.py
usage() { echo "$*" >&2; sed -n 3,5p "$0" >&2; exit 2; }
LABEL=${1:-run}; REPS=${2:-3}; TURNS=${3:-20}; MODE=
case "$LABEL" in *[!A-Za-z0-9._-]*) usage "LABEL: letters, digits, . _ - only" ;; esac
case "$REPS" in fast) MODE=fast; REPS=1; TURNS=14 ;; full) MODE=full; REPS=2; TURNS=20 ;; esac
for v in "$REPS" "$TURNS"; do case "$v" in 0*|*[!0-9]*|????*) usage "REPS and TURNS are numbers from 1 to 999" ;; esac; done
if [ -n "$MODE" ]; then
  [ $# -le 2 ] || usage "$MODE has fixed repetitions and turns"
  for v in PRE_RESTART POST_RESTART MAXCRASH KEEP_AWAKE GAP_US QUIET PER IRQ RESTART JOB; do
    eval "x=\${$v+set}"; [ -z "$x" ] || usage "$v cannot be changed in $MODE mode: its numbers and its safety depend on it"
  done
fi
RT=${KB_ROOT:-}                                      # only selftest.sh sets it: a stand-in for / of the Kindle
B=${KB_BIN:-/var/local/kpp2}; export KB_BIN=$B; KI=$B/kinject; FB=$RT/dev/fb0
KEYDEV=${KEYDEV:-/dev/input/event3}; TOUCHDEV=${TOUCHDEV:-/dev/input/event8}
KEY_FWD=${KEY_FWD:-104}; KEY_BACK=${KEY_BACK:-109}
LIB_X=${LIB_X:-575}; LIB_Y=${LIB_Y:-283}            # "From Your Library >" on Home (the bottom Library tab ignores injected taps)
JOB=${JOB:-kppmainapp}; IRQ=${IRQ:-}                 # IRQ: substring of a /proc/interrupts line (EPDC), optional
QUIET=${QUIET:-150}; PER=${PER:-5}; GAP_US=${GAP_US:-$GAP_MIN}  # pause between turns after settle
RESTART=${RESTART:-1}
KF=$RT/var/local/kppfast; CC=$RT/tmp/kppmainapp_crash_counter.txt; OUT=
log() { if [ -n "$OUT" ]; then echo "$(date +%T) $*" | tee -a $OUT/log.txt >&2; else echo "$*" >&2; fi; }
finish() { log "$2"; echo "result=$1 $2" >> $OUT/meta.txt; echo $OUT; exit $1; }   # whatever the ending, the files can be fetched
kpid() { for p in $(pidof KPPMainApp); do [ "$(cat $RT/proc/$p/comm 2>/dev/null)" = KPPMainApp ] && { echo $p; return; }; done; }
xpid() { pidof X 2>/dev/null || pidof Xorg 2>/dev/null; }
ticks() { read l 2>/dev/null < $RT/proc/$1/stat || { echo -1; return; }; set -- ${l##*) }; echo $(( ${12} + ${13} )); }
age() { read up _ < $RT/proc/uptime; read l 2>/dev/null < $RT/proc/$1/stat || { echo 0; return; }; set -- ${l##*) }; echo $(( ${up%.*} - ${20}/100 )); }
count() { x=$(cat $1 2>/dev/null); case $x in '') x=0 ;; *[!0-9]*|????*) x=99 ;; esac; echo $x; }      # damaged: not taken for "no crashes"
wait_idle() {  # $1 pid, $2 quiet seconds, $3 timeout seconds: whole-process ticks unchanged for $2 s
  t=0; q=0; last=$(ticks $1)
  while [ $t -lt $3 ]; do usleep 500000; t=$((t+1)); c=$(ticks $1); [ "$c" = -1 ] && return 2
    if [ $((c-last)) -le 1 ]; then q=$((q+1)); else q=0; fi; last=$c; [ $q -ge $(($2*2)) ] && return 0; done; return 1; }
sys_ticks() { read _ a b c _ _ f g _ < $RT/proc/stat; echo $((a+b+c+f+g)); }
wait_calm() {  # the whole system below 20 % of one CPU for 3 s (idle: about 6 %, the meter included), at most 60 s
  t=0; q=0; last=$(sys_ticks)
  while [ $t -lt 60 ]; do usleep 1000000; t=$((t+1)); c=$(sys_ticks); if [ $((c-last)) -lt 20 ]; then q=$((q+1)); else q=0; fi
    last=$c; [ $q -ge 3 ] && return 0; done; return 1; }
alive() { [ -n "$KP" ] && [ "$(kpid)" = "$KP" ]; }
awake() { st=$(lipc-get-prop com.lab126.powerd state 2>/dev/null); [ "$st" = active ]; }
on_screen() { [ "$(lipc-get-prop com.lab126.appmgrd activeApp 2>/dev/null)" = com.lab126.KPPMainApp ]; }
# The open bottom tab is underlined: fb row 1652, 86 dark pixels, Home x 253..339, Library 924..1010 (screen shots of 18/19.11.2026).
# -> $u, the longest dark run in the window; a window that is dark all over (120) is a black screen, not an underline
tab() {
  u=$(dd if=$FB bs=1280 skip=1652 count=1 2>/dev/null | od -An -v -tu1 | awk -v a=$1 -v b=$2 '
    { for (i = 1; i <= NF; i++) if (++n > a && n <= b) { if ($i < 80) { if (++c > m) m = c } else c = 0 } } END { print m + 0 }')
  [ $u -gt 50 ] && [ $u -lt 110 ]
}
home() { tab 240 360; }
library() { tab 910 1030; }
page() { dd if=$FB bs=1280 skip=300 count=220 2>/dev/null | md5sum | cut -c1-12; }     # fb rows 300..519: the first cover row
config() { { cat $KF/env $KF/preload.list $KF/lib/SHA256SUMS; ls -d $KF/disabled $RT/mnt/us/DISABLE_KPPFAST; } 2>/dev/null | md5sum | cut -c1-12; }

refuse() { log "REFUSED: $*"; exit 6; }
wanted() { [ -x $KI ] || { log "REFUSED: $KI was removed, nobody waits for this run any more"; return 1; }; }     # as library-check.sh leaves
ready() {  # right before every input and restart, ends the run if it would land somewhere else. $1 label
  wanted || finish 6 "$1: stopped"
  alive || finish 3 "$1: KPPMainApp $KP is gone"
  awake || finish 4 "$1: the Kindle is not awake (powerd: $st)"
  on_screen || finish 4 "$1: another app is on screen"
}
# --- fast and full only: may KPPMainApp be restarted $1 times now? The counters behind these answers belong to Amazon and to
# kppfast (launch.sh); they are read here and never written, so a check can never hide that something is wrong.
allowed() {
  [ ! -e $KF/disabled ] || { log "REFUSED: kppfast has switched itself off: $(cat $KF/disabled). Look into that first"; return 1; }
  now=$(date +%s); n=$(awk -v t=$((now-1800)) '$1 >= t' $KF/starts 2>/dev/null | wc -l); n=$((n))
  # launch.sh turns kppfast off at the 5th start within 30 min: use up to three, one stays for real life
  [ $((n+$1)) -le 3 ] && return 0
  # (a damaged line counts as a start, there as here, but says nothing about when)
  old=$(awk -v t=$((now-1800)) '$1 ~ /^[0-9]+$/ && length($1) < 12 && $1 >= t { print $1 }' $KF/starts | sort -n | sed -n "$((n+$1-3))p")
  log "REFUSED: $n starts of KPPMainApp in the last 30 min and $1 more needed; kppfast switches itself off at the 5th.${old:+ Try again in $(( (old+1800-now)/60 + 1 )) min}"; return 1
}
wait_harmless() {  # until a restart is not taken for a crash: the last start confirmed (fails=0) and the counter empty or about to be
  w=0; while [ $(count $RT/tmp/kppfast.fails) -gt 0 ] || { [ $(count $CC) -gt 0 ] && [ $(age $KP) -lt 305 ]; }; do
    [ $w -lt 330 ] || { log "REFUSED: the counters do not come to rest (crash counter $(count $CC), failed starts $(count $RT/tmp/kppfast.fails))"; return 1; }
    alive || { log "REFUSED: KPPMainApp $KP is gone"; return 1; }
    wanted || return 1
    [ $((w % 60)) = 0 ] && log "crash counter $(count $CC), unconfirmed starts $(count $RT/tmp/kppfast.fails), KPPMainApp $(age $KP) s old: waiting"
    usleep 5000000; w=$((w+5)); done
}
fit() {  # is this a moment to take the Kindle over?
  KP=$(kpid); [ -n "$KP" ] || refuse "KPPMainApp is not running"
  awake || refuse "the screen is off (powerd: $st). Press the button or use WAKE=1"
  on_screen || refuse "another app is on screen, probably a book. Go to Home first"
}
if [ -n "$MODE" ]; then
  wanted || exit 6; fit; exec 9> $RT/tmp/offline.lock; flock -n 9 && ! pidof kinject rdprobe rdprobe4 >/dev/null || refuse "another measurement is running"
  allowed $REPS || exit 6
fi

# from here on whatever ends this puts back what was changed
saver=$(lipc-get-prop com.lab126.powerd preventScreenSaver 2>/dev/null); [ -n "$MODE" ] && [ "$saver" = 1 ] || saver=0
cleanup() { trap '' INT TERM HUP; [ "${KEEP_AWAKE:-0}" = 1 ] || lipc-set-prop com.lab126.powerd preventScreenSaver $saver 2>/dev/null; }
DOWN=      # set between stop and start: whatever ends the script there, the Kindle gets its app back
C=         # the script that runs for this one just now; it must not go on pressing alone
child() { "$@" >> $OUT/log.txt 2>&1 9>&- & C=$!; wait $C; C=; }      # in the background: a signal is handled at once
trap cleanup EXIT
trap 'trap "" INT TERM HUP; log "stopped"; [ -z "$C" ] || kill $C 2>/dev/null; [ -z "$DOWN" ] || start $JOB >/dev/null 2>&1; exit 130' INT TERM HUP
trap '' PIPE      # the connection may be gone when the last line is printed; cleanup has to run all the same
lipc-set-prop com.lab126.powerd preventScreenSaver 1
if [ -n "$MODE" ]; then wait_harmless || exit 6; fit; fi      # that may have taken minutes: is he reading by now?

TS=$(date +%Y%m%d-%H%M%S); OUT=$RT/tmp/kpp-bench/$LABEL-$TS; mkdir -p $OUT || exit 1
CONF=$(config)

{ echo "label=$LABEL reps=$REPS turns=$TURNS key_fwd=$KEY_FWD key_back=$KEY_BACK lib=$LIB_X,$LIB_Y quiet=$QUIET per=$PER gap_us=$GAP_US restart=$RESTART precheck=1 mode=${MODE:-free} config=$CONF"
  uname -a; cat $RT/etc/prettyversion.txt 2>/dev/null; cat $RT/proc/uptime; grep -E "MemFree|MemAvailable|Cached|SwapFree" $RT/proc/meminfo
  cat $RT/sys/class/power_supply/*/capacity 2>/dev/null | head -1 | sed 's/^/battery=/'
  cat $RT/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null | sed 's/^/governor=/'
  cat $RT/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null | sed 's/^/cur_freq=/'
} > $OUT/meta.txt 2>&1

turn() {  # $1 label, rest = action; the record also stays in $J
  l=$1; shift
  J=$($KI turn -p $KP ${XP:+-x $XP} ${IRQ:+-I $IRQ} -q $QUIET -i $PER -l "$l" -- "$@")
  printf '%s\n' "$J" >> $OUT/turns.jsonl || finish 5 "$l: the record cannot be written"
  case "$J" in "{\"label\":\"$l\","*"}}") ;; *) finish 5 "$l: no record from the meter" ;; esac
}
num() {  # $1 field -> $v, its whole part. Only what the meter writes, -12 or 12.3: the arithmetic below ends the shell at an "08"
  v=${J#*\"$1\":}; v=${v%%,*}; a=${v#-}; b=${a#*.}; [ "$b" != "$a" ] || b=0; a=${a%%.*}
  case $a in ''|*[!0-9]*|0?*|?????????*) finish 5 "$l: $1 is not a number in the record" ;; esac
  case $b in ''|*[!0-9]*) finish 5 "$l: $1 is not a number in the record" ;; esac; v=${v%%.*}
}
look() { P=$(page); [ ${#P} = 12 ] || finish 5 "$l: the screen cannot be read"; }      # -> $P, never compared when it is empty
nth() { shift $1; echo $1; }
judge() {  # after a turn: $1 step (+1 forward, -1 back). -> $BAD, $LOAD, $POS, $KNOWN; ends the run if the phase cannot count any more
  look; h=$P; why=; h2=
  num x_ticks; x=$v; [ $x -ge 0 ] || x=0; num proc_ticks; x=$((x+v)); num sys_busy_ticks; x=$((v-x)); num wall_ms; LOAD="$LOAD $((x*1000/(v>0?v:1)))"
  num main_ticks; m=$v; num js_ticks; j=$v; num settle_ms; s=$v; num timeout
  if [ $v != 0 ]; then why="still working after the time limit"; elif [ $s -lt 0 ]; then why="no reaction"
  elif [ $m -lt $MIN_MAIN ] || [ $j -lt $MIN_JS ]; then why="too little work for a page turn (main $m, JS $j ticks)"
  elif [ $h = $H ]; then why="the page did not change"; fi
  if [ -n "$why" ]; then   # did the page turn after "settled", or not at all?
    usleep 1500000; look; h2=$P; [ $h = $H ] && [ $h2 != $H ] && why="$why, it turned later"
    BAD=$((BAD+1)); log "$l: $why"; fi
  printf '%s\n' "$l $h${h2:+ $h2}" >> $OUT/pages.txt || finish 5 "$l: the page cannot be written"
  h=${h2:-$h}; [ -z "$why" ] || ready "$l"
  if [ $h != $H ]; then
    H=$h; POS=$((POS+$1)); set -- $KNOWN
    [ $POS -ge 0 ] || finish 5 "$l: wrong page, before the first one"
    if [ $POS -ge $# ]; then case " $KNOWN " in *" $h "*) ready "$l"; finish 5 "$l: wrong page, seen before in another place" ;; esac; KNOWN="$KNOWN $h"
    elif [ $(nth $((POS+1)) $KNOWN) != $h ]; then ready "$l"; finish 5 "$l: wrong page, not the one seen here before (did the Library change?)"; fi
  fi
  [ $BAD -le $MAX_BAD ] || finish 5 "$l: $BAD bad turns in this phase, it cannot count"
}
press() {  # $1 label, $2 key, $3 step: one page turn, judged
  usleep $GAP_US; ready "$1"; library || finish 4 "$1: not in the Library any more (underline=$u)"
  usleep 100000                             # what the check itself used of the CPU must not count for the turn
  turn "$1" key $KEYDEV $2; judge $3
}
in_library() { library; w=$?; echo "rep=$r library_underline$1=$u" >> $OUT/meta.txt; return $w; }

r=1
while [ $r -le $REPS ]; do
  if [ "$RESTART" = 1 ]; then
    # Amazon's KPPMainAppCrashRecovery (post-stop) counts every exit after 0.1..300 s of uptime as a crash
    # (/tmp/kppmainapp_crash_counter.txt) and opens a recovery screen when the count exceeds 5. Never let it
    # pass 3: if it is already >= MAXCRASH, wait until the running KPPMainApp is >= 305 s old (that exit resets it).
    if [ -n "$MODE" ]; then { allowed $((REPS-r+1)) && wait_harmless; } || finish 6 "rep $r: no further restart now"; ready "rep $r"
    else KP=$(kpid)
      if [ -n "$KP" ] && [ $(count $CC) -ge ${MAXCRASH:-2} ]; then
        while a=$(age $KP); [ $a -lt 305 ] && alive; do log "crash counter=$(count $CC), KPPMainApp age ${a}s: waiting for 305 s"; usleep 15000000; done
      fi
    fi
    wanted || finish 6 "rep $r: not restarted"
    log "rep $r: restart $JOB (crash counter before: $(count $CC))"
    [ -n "${PRE_RESTART:-}" ] && sh "$PRE_RESTART"   # ab-run.sh only: script that resets counters of deliberate restarts
    DOWN=1; stop $JOB >/dev/null 2>&1; usleep 1500000; start $JOB >/dev/null 2>&1; DOWN=
    echo "rep=$r crash_counter_after_restart=$(cat $CC 2>/dev/null || echo none)" >> $OUT/meta.txt
    i=0; KP=; while [ -z "$KP" ] && [ $i -lt 60 ]; do usleep 500000; KP=$(kpid); i=$((i+1)); done
    [ -z "$KP" ] && finish 3 "KPPMainApp did not come back"
    usleep 5000000; wait_idle $KP 3 90 || log "warning: KPPMainApp not idle after start"
    # closes Amazon's "Application Error" window of a deliberate restart, and nothing else
    [ -z "$MODE" ] || child sh $B/dismiss-error.sh
    [ -z "${POST_RESTART:-}" ] || child sh "$POST_RESTART"
    i=0; until on_screen; do [ $i -lt 40 ] || finish 4 "rep $r: KPPMainApp is not on screen after the restart"; usleep 1000000; i=$((i+1)); done
    if [ -n "$MODE" ]; then
      wait_calm || log "warning: the system is still busy a minute after the start"
      [ ! -e $KF/disabled ] || finish 6 "rep $r: kppfast has switched itself off: $(cat $KF/disabled)"
      ready "rep $r"
      if [ ! -e $RT/mnt/us/DISABLE_KPPFAST ] && grep -q '^/' $KF/preload.list 2>/dev/null; then
        tr '\0' '\n' < $RT/proc/$KP/environ | grep -q '^LD_PRELOAD=.' || finish 5 "rep $r: started without the installed kppfast libraries"; fi
    fi
  else KP=$(kpid); fi
  ready "rep $r"; XP=$(xpid)
  echo "rep=$r kpp=$KP x=$XP env: $(tr '\0' '\n' < $RT/proc/$KP/environ | grep -E '^(LD_PRELOAD|DISPLAY|KPP)' | tr '\n' ' ')" >> $OUT/meta.txt
  log "rep $r: kpp=$KP x=$XP, open Library"
  # The tap is meant for "From Your Library >" on Home; in the Library the same spot is among the books. So it is sent only while
  # Home is underlined. A late dialog (crash report) may eat it: clear that and try once more.
  n=0
  until in_library "_$n"; do
    [ $n -lt 2 ] || finish 4 "rep $r: NOT_IN_LIBRARY (underline=$u)"
    if [ $n = 1 ]; then
      log "rep $r: not in Library (underline=$u), clearing dialogs and retrying"; ready "rep $r"
      [ -z "$MODE" ] || child sh $B/dismiss-error.sh
      [ -z "${POST_RESTART:-}" ] || child sh "$POST_RESTART"
      wait_idle $KP 2 30
    fi
    ready "r$r:open:$n"
    if home; then turn "r$r:open:$n" tap $TOUCHDEV $LIB_X $LIB_Y 150; wait_idle $KP 2 30; usleep 1000000
    else log "r$r:open:$n: Home is not on screen, no tap"; fi      # or the Library is only just opening
    n=$((n+1))
  done
  dd if=$FB bs=1280 count=1680 2>/dev/null | md5sum | sed "s/ .*/ fb rep$r page1 (stride 1280, since 19.11; older md5s used bs=1264)/" >> $OUT/meta.txt
  l="r$r:open:0"; look; H=$P; KNOWN=$H; POS=0      # KNOWN: page 1, 2, ... as first seen; POS: where we are, from 0
  echo "r$r:open:0 $H" >> $OUT/pages.txt || finish 5 "rep $r: the page cannot be written"
  for ph in fwd1 back fwd2; do
    case $ph in back) K=$KEY_BACK; D=-1 ;; *) K=$KEY_FWD; D=1 ;; esac
    BAD=0; LOAD=; i=1
    while [ $i -le $TURNS ]; do press "r$r:$ph:$i" $K $D; i=$((i+1)); done
    ready "r$r:$ph"; load=$(echo $LOAD | tr ' ' '\n' | sort -n | awk '{ a[NR] = $1 } END { print int((a[int((NR+1)/2)] + a[int(NR/2)+1]) / 2) }')
    echo "phase=r$r:$ph bad=$BAD other_cpu=$load" >> $OUT/meta.txt
    in_library "_$ph" || finish 4 "r$r:$ph: not in the Library any more (underline=$u)"
    [ $load -le $MAX_BUSY ] || finish 5 "r$r:$ph: other processes used $load % of a CPU, the times are too long"
    log "rep $r: $ph done (bad turns $BAD, other processes $load % of a CPU)"
    case $ph in fwd1) want=$TURNS ;; back) want=0 ;; *) want=$POS ;; esac      # where the next phase starts
    if [ $POS != $want ]; then BAD=0; press "r$r:sync-$ph:1" $K $D
      [ $POS = $want ] || finish 5 "r$r:sync-$ph:1: still page $((POS+1)) instead of $((want+1)), the next phase cannot start there"; fi
  done
  grep -E "VmRSS|VmHWM" $RT/proc/$KP/status | tr -s ' \t' ' ' | sed "s/^/rep=$r /" >> $OUT/meta.txt
  r=$((r+1))
done
grep -E "MemFree|SwapFree" $RT/proc/meminfo >> $OUT/meta.txt; cat $RT/proc/uptime >> $OUT/meta.txt
[ "$(config)" = "$CONF" ] || finish 5 "the kppfast configuration was changed during the run"
finish 0 "done -> $OUT"
