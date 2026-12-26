#!/bin/sh
# kpp-bench.sh from start to end on the stand-in Kindle (fake-kindle.sh). Started by selftest.sh; also runs inside a copy of the
# firmware, where /bin/sh, awk, dd and the rest are the Kindle's own.   device-cases.sh SHELL PART    exit 0 = all as expected
# PART 1-10: independent of each other, to be run side by side
TEST_SH=${1:-/bin/sh}; PART=${2:?part 1-10}; HERE=$(cd "$(dirname "$0")/.." && pwd); PY=$(command -v python3); FAILED=0; N=0
. "$HERE/tests/fake-root.sh"
T=$(mktemp -d); trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT; trap 'exit 1' INT TERM
fail() { echo "FAIL $name: $*"; FAILED=$((FAILED+1)); }

# run NAME EXIT "TEXT EXPECTED IN THE LOG" RESTARTS ARGS...      before: new; set-up of the case
run() {
  name=$1; want=$2; text=$3; restarts=$4; shift 4; N=$((N+1))
  saver0=$(cat "$S/saver")
  PATH=$KB_ROOT/bin:$PATH KB_BIN=$KB_ROOT/bin $TEST_SH "$KB_ROOT/bin/kpp-bench.sh" "$@" > "$KB_ROOT/stdout" 2> "$KB_ROOT/stderr"; rc=$?
  O=$(tail -1 "$KB_ROOT/stdout")
  [ $rc = $want ] || fail "exit $rc, expected $want: $(tail -2 "$KB_ROOT/stderr")"
  grep -q -- "$text" "$KB_ROOT/stderr" || fail "no \"$text\" in: $(tail -3 "$KB_ROOT/stderr")"
  # the protections of the Kindle: untouched, except by the firmware itself
  for f in tmp/kppmainapp_crash_counter.txt tmp/kppfast.fails var/local/kppfast/starts var/local/kppfast/disabled; do
    a=$(cat "$KB_ROOT/$f" 2>/dev/null); b=$(cat "$S/shadow/${f##*/}" 2>/dev/null); [ "$a" = "$b" ] || fail "$f was changed: '$b' -> '$a'"; done
  [ "$(cat "$KB_ROOT/tmp/kppmainapp_crash_counter.txt" 2>/dev/null || echo 0)" -le 1 ] || fail "Amazon's crash counter was driven to $(cat "$KB_ROOT/tmp/kppmainapp_crash_counter.txt")"
  [ -n "$may_disable" ] || [ ! -e "$K/disabled" ] || fail "kppfast was driven into its fail-safe"
  [ -n "$may_change" ] || [ "$(cat "$K/env" "$K/preload.list" "$K/lib/SHA256SUMS")" = "$conf_files" ] || fail "the configuration was changed"
  [ "$(cat "$S/saver")" = "$saver0" ] || fail "preventScreenSaver left at $(cat "$S/saver"), was $saver0"
  [ "$(grep -c '^stop kppmainapp$' "$S/calls")" = "$restarts" ] || fail "$(grep -c '^stop' "$S/calls") restarts, expected $restarts"
  grep -v '^stop kppmainapp$\|^start kppmainapp$\|^com.lab126.powerd preventScreenSaver [01]$' "$S/calls" && fail "touched something else (above)"
  case $rc in 2|6) ;; *) [ -d "$O" ] || fail "the last line is not the result directory: $O" ;; esac
  # the Mac must come to the same verdict from the files alone, without being told the result
  if [ -n "$PY" ] && [ -n "$verdict" ]; then
    rm -rf "$T/files"; cp -R "$O" "$T/files"; grep -v '^result=' "$O/meta.txt" | sed '1s/ mode=[a-z]*/ mode=free/' > "$T/files/meta.txt"
    got=$("$PY" -B "$HERE/tests/first-failure.py" "$T/files"); [ "$got" = "$verdict" ] || fail "validate.py says \"$got\", expected \"$verdict\""
  fi
  verdict=; may_disable=; may_change=
}
ok="r1:fwd1 r1:back r1:fwd2"
event() { echo "$*" >> "$S/events"; }
turns() { grep -c ":$1:" "$S/actions"; }

p1() {
new; verdict=valid; run "fast" 0 "done ->" 1 t fast
[ "$(turns fwd1) $(turns back) $(turns fwd2)" = "14 14 14" ] || fail "not 14 turns per phase"; [ "$(wc -l < "$O/pages.txt" | tr -d ' ')" = 43 ] || fail "pages.txt"
grep -q "mode=fast" "$O/meta.txt" || fail "no mode in meta.txt"; grep -q "gap_us=400000" "$O/meta.txt" || fail "gap"
new; verdict=valid; run "full" 0 "done ->" 2 t full; [ "$(turns back)" = 40 ] || fail "not 2 x 20 turns"
new; event 'r1:*:[1-9]* quick'; verdict=valid; run "pages from the tile cache are not bad turns" 0 "done ->" 1 t fast
new; echo 1 > "$S/saver"; run "the screen saver setting of somebody else stays" 0 "done ->" 1 t fast

}
# phases that cannot count: the run ends there and then
p2() {
new; event 'r1:back:6 dead'; verdict="r1:back 2 bad turns of 7"; run "18.11., 23:13: a window eats the keys from back 6 on" 5 "r1:back:7: 2 bad turns" 1 t full
[ "$(turns back) $(turns fwd2)" = "7 0" ] || fail "went on after the failure: back $(turns back), fwd2 $(turns fwd2) turns"
new; event 'r1:fwd1:4 lost'; event 'r1:back:9 lost'; verdict=valid; run "one lost key in a phase is left out, the next phase still starts on its page" 0 "r1:fwd1:4: no reaction" 1 t fast
[ "$(turns fwd1) $(turns sync-fwd1) $(turns back) $(turns sync-back) $(turns fwd2)" = "14 1 14 1 14" ] || fail "presses: $(cut -d: -f2 "$S/actions" | uniq -c | tr '\n' ' ')"
[ "$(grep -c "no reaction\|did not change" "$O/log.txt")" = 2 ] || fail "more turns than the two lost ones went wrong"
new; event 'r1:fwd1:4 lost'; event 'r1:sync-fwd1:1 lost'; verdict="r1:back not run"; run "the correcting press is lost, too" 5 "sync-fwd1:1: still page 14 instead of 15" 1 t fast; [ "$(turns back)" = 0 ] || fail "went on"
new; event 'r1:fwd1:4 lost'; event 'r1:sync-fwd1:1 late'; verdict=valid; run "the correcting press comes late" 0 "sync-fwd1:1.*it turned later" 1 t fast
}
p8() {
new; event 'r1:fwd1:9 late'; verdict=valid; run "one late turn" 0 "it turned later" 1 t fast
new; event 'r1:fwd1:9 late'; event 'r1:fwd1:12 late'; verdict="r1:fwd1 2 bad turns of 12"; run "two late turns" 5 "2 bad turns in this phase" 1 t fast
new; event 'r1:fwd2:2 timeout'; event 'r1:fwd2:3 weak'; verdict="r1:fwd2 2 bad turns of 3"; run "no end of activity, then a weak one" 5 "too little work" 1 t fast
new; event 'r1:back:5 wrong'; verdict="r1:back wrong page after turn 5"; run "another page than on the way there" 5 "wrong page" 1 t fast; [ "$(turns back)" = 5 ] || fail "went on"
new; event 'r1:fwd1:9 again'; verdict="r1:fwd1 wrong page after turn 9"; run "a page that belongs somewhere else" 5 "seen before in another place" 1 t fast
new; event 'r1:back:3 shift'; verdict="r1:back wrong page after turn 3"; run "a new book shifts the Library" 5 "did the Library change" 1 t fast
}
p3() {
new; event 'r1:fwd1:* busy'; verdict="r1:fwd1 other processes used"; run "other processes busy" 5 "other processes used 10[0-9] %" 1 t fast; [ "$(turns back)" = 0 ] || fail "went on"
new; event 'r2:back:* busy'; run "only the second repetition is bad" 5 "r2:back: other processes" 2 t full
new; event 'r1:fwd1:3 junk'; run "cut record" 5 "no record from the meter" 1 t fast
for x in "main_ticks 1-2" "proc_ticks --5" "proc_ticks 08" "wall_ms 12.abc" "settle_ms 1.5e3" "js_ticks nan" "timeout -" "sys_busy_ticks 99999999999999999999"; do
  new; event "r1:fwd1:3 num $x"; run "record with $x" 5 "r1:fwd1:3: ${x% *} is not a number" 1 t fast; done
}
p9() {
new; event 'r1:fwd1:3 blind'; run "the second look at the page fails" 5 "r1:fwd1:3: the screen cannot be read" 1 t fast
new; event 'r1:fwd1:3 revoke'; run "library-check.sh has left in the middle of a phase" 6 "r1:fwd1:4: stopped" 1 t fast; [ "$(turns fwd1)" = 3 ] || fail "$(turns fwd1) keys"
new; event 'r1:fwd1:3 full'; run "/tmp is full" 5 "cannot be written" 1 t fast
new; event 'r1:fwd1:3 crash'; run "KPPMainApp dies" 3 "is gone" 1 t fast
}
p6() {
# he takes the Kindle after a turn that looks like any other: not one more key
new; event 'r1:fwd1:3 book'; run "he opens a book" 4 "r1:fwd1:4: another app is on screen" 1 t fast; [ "$(turns fwd1)" = 3 ] || fail "$(turns fwd1) keys"
new; event 'r1:fwd1:3 off'; run "he switches it off" 4 "r1:fwd1:4: the Kindle is not awake (powerd: screenSaver)" 1 t fast; [ "$(turns fwd1)" = 3 ] || fail "$(turns fwd1) keys"
new; event 'r1:fwd1:3 tab'; run "he goes to Home" 4 "r1:fwd1:4: not in the Library any more" 1 t fast; [ "$(turns fwd1)" = 3 ] || fail "$(turns fwd1) keys"
new; event 'r1:fwd1:14 book'; run "he opens a book after the last turn of a phase" 4 "another app is on screen" 1 t fast; [ "$(turns back)" = 0 ] || fail "went on"
new; event 'r1:fwd1:4 lost'; event 'r1:fwd1:14 off'; run "nor a correcting one" 4 "not awake" 1 t fast; [ "$(turns sync-fwd1)" = 0 ] || fail "pressed"
new; : > "$S/no_home"; run "neither Home nor Library: no tap" 4 "Home is not on screen, no tap" 1 t fast; [ ! -s "$S/actions" ] || fail "tapped: $(cat "$S/actions")"
new; : > "$S/slow_library"; run "the Library opens late: no second tap" 0 "done ->" 1 t fast; [ "$(turns open)" = 1 ] || fail "$(turns open) taps"
}
p7() {
new; event 'r1:back:3 config'; may_change=1; run "somebody changes the configuration" 5 "configuration was changed" 1 t fast
new; : > "$S/no_library"; run "the Library does not open" 4 "NOT_IN_LIBRARY" 1 t fast
new; : > "$S/no_start"; run "KPPMainApp does not come back" 3 "did not come back" 1 t fast
new; : > "$S/stock"; run "started without the installed libraries" 5 "without the installed" 1 t fast
new; : > "$S/stock"; mkdir -p "$KB_ROOT/mnt/us"; : > "$KB_ROOT/mnt/us/DISABLE_KPPFAST"; run "his kill switch: measured as Amazon's" 0 "done ->" 1 t fast

}
# protections: wait or refuse, never reset
p4() {
new; echo 1 > "$KB_ROOT/tmp/kppmainapp_crash_counter.txt"; keep; run "crash counter 1: waits until the app is 305 s old" 0 "crash counter 1.*waiting" 1 t fast
new; echo 1 > "$KB_ROOT/tmp/kppfast.fails"; echo 130 > "$S/healthy"; keep; run "last start not confirmed yet: waits" 0 "unconfirmed starts 1.*waiting" 1 t fast
new; echo 1 > "$KB_ROOT/tmp/kppfast.fails"; keep; run "last start never confirmed" 6 "REFUSED: the counters" 0 t fast
new; echo "2 starts died" > "$K/disabled"; keep; may_disable=1; run "fail-safe on" 6 "REFUSED: kppfast has switched itself off" 0 t fast
new; echo abc > "$KB_ROOT/tmp/kppmainapp_crash_counter.txt"; keep; run "a damaged crash counter is not zero" 0 "crash counter 99.*waiting" 1 t fast
}
p10() {
# and look again after waiting
waiting() { new; echo 1 > "$KB_ROOT/tmp/kppmainapp_crash_counter.txt"; keep; echo "150 $1" > "$S/at"; }
waiting 'put app com.lab126.booklet.reader'; run "he opens a book meanwhile" 6 "REFUSED: another app" 0 t fast
waiting 'put power screenSaver'; run "he switches it off meanwhile" 6 "REFUSED: the screen is off" 0 t fast
waiting ': > "$S/pid"'; run "KPPMainApp dies meanwhile" 6 "REFUSED: KPPMainApp 100 is gone" 0 t fast; [ "$(cut -d. -f1 "$KB_ROOT/proc/uptime")" -lt 170 ] || fail "waited on for a dead process"
waiting 'rm -f "$KB_ROOT/bin/kinject"'; run "library-check.sh has left: no restart any more" 6 "nobody waits for this run" 0 t fast
new; echo '300 put app com.lab126.booklet.reader' > "$S/at"; run "he opens a book between the repetitions" 4 "rep 2: another app is on screen" 1 t full; [ "$(turns fwd2)" = 20 ] || fail "not between them"
# starts so many seconds ago (a word: a damaged line); the first of the last 30 min, 900 s ago, leaves them 15 min after that, and
# the minutes named must be right for the moment they were worked out: under emulation a case can take longer than a minute
ago() { now=$(date +%s); for x in "$@"; do case $x in *[!0-9]*) echo "$x" ;; *) echo $((now-x)) ;; esac; done > "$K/starts"; keep; }
again() { m=$(sed -n 's/.*Try again in \([0-9]*\) min$/\1/p' "$KB_ROOT/stderr"); late=$(($(date +%s)-now)); [ "${m:-99}" -le 16 ] && [ "$m" -ge $(((900-late)/60+1)) ] || fail "again in '$m' min, $late s after the case began"; }
new; ago 3000 900 600; run "two starts used: one more is allowed" 0 "done ->" 1 t fast
new; ago 900 600; run "two starts used: full needs two more" 6 "REFUSED: 2 starts" 0 t full; again
new; ago 900 600 300; run "three starts used" 6 "REFUSED: 3 starts" 0 t fast; again
new; ago bad-line 900 worse; run "damaged lines count as starts" 6 "REFUSED: 3 starts" 0 t fast; again
new; ago a b c; run "nothing but damaged lines" 6 "REFUSED: 3 starts.*at the 5th.$" 0 t fast
new; echo com.lab126.booklet.reader > "$S/app"; run "he is reading" 6 "REFUSED: another app" 0 t fast
new; echo screenSaver > "$S/power"; run "screen off" 6 "REFUSED: the screen is off" 0 t fast
new; : > "$S/measuring"; run "another measurement" 6 "REFUSED: another measurement" 0 t fast
new; rm -f "$S/pid"; run "no KPPMainApp" 6 "REFUSED: KPPMainApp is not running" 0 t fast
new; run "no other numbers in fast" 2 "fixed repetitions" 0 t fast 30
for v in GAP_US=100000 GAP_US=300000 MAXCRASH=99 PRE_RESTART=/x POST_RESTART=/x QUIET=50 RESTART=0 KEEP_AWAKE=1; do
  new; export "$v"; run "$v" 2 "cannot be changed in fast mode" 0 t fast; unset "${v%%=*}"; done
for x in "0 5" "1 0" "1 08" "00 5" "1 1000" "1 x"; do new; run "REPS TURNS $x" 2 "from 1 to 999" 0 t $x; done
new; run "bad label" 2 "LABEL" 0 'a;b' fast

}
p5() {
# the free form of ab-run.sh: its hooks still work, the judging is the same
hooks() { echo "echo pre >> $S/hook" > "$KB_ROOT/pre"; echo "rm -f $S/dialog; echo post >> $S/hook" > "$KB_ROOT/post"; export PRE_RESTART="$KB_ROOT/pre" POST_RESTART="$KB_ROOT/post"; }
new; hooks; verdict=valid; run "free form with hooks" 0 "done ->" 1 t 1 6; [ "$(cat "$S/hook" | tr '\n' ' ')" = "pre post " ] || fail "hooks: $(cat "$S/hook")"
new; hooks; event 'r1:back:2 dead'; verdict="r1:back 2 bad turns of 3"; run "free form stops as well" 5 "2 bad turns" 1 t 1 6; unset PRE_RESTART POST_RESTART

# stopped from outside
stopped() {
  N=$((N+1)); echo 1 > "$S/saver"
  PATH=$KB_ROOT/bin:$PATH KB_BIN=$KB_ROOT/bin $TEST_SH "$KB_ROOT/bin/kpp-bench.sh" t fast > "$KB_ROOT/stdout" 2>&1 & p=$!
  i=0; while [ ! -e "$S/reached" ] && [ $i -lt 60 ]; do /bin/sleep 1; i=$((i+1)); done; kill $p; wait $p; rc=$?
  [ $rc = 130 ] || fail "exit $rc"; [ "$(cat "$S/saver")" = 1 ] || fail "screen saver not put back"
  [ -s "$S/pid" ] || fail "the Kindle is left without KPPMainApp"
}
new; name="TERM in the middle of a phase"; event 'r1:fwd1:3 sleep'; stopped; [ "$(turns fwd1)" = 3 ] || fail "$(turns fwd1) turns, went on after TERM"
new; name="TERM between stop and start"; : > "$S/slow_stop"; stopped; [ ! -s "$S/actions" ] || fail "went on"
new; name="TERM while waiting for the counter"; echo 1 > "$KB_ROOT/tmp/kppmainapp_crash_counter.txt"; keep; echo '150 : > "$S/reached"; /bin/sleep 1' > "$S/at"; stopped
[ ! -s "$S/actions" ] && ! grep -q '^stop' "$S/calls" || fail "went on"
new; name="TERM while Amazon's window is closed"; : > "$S/slow_dialog"; stopped; /bin/sleep 3; [ "$(grep -c . "$S/taps")" = 1 ] || fail "$(grep -c . "$S/taps") taps: dismiss-error.sh went on alone"
new; name="nobody listens any more"; N=$((N+1)); echo 1 > "$S/saver"; event 'r1:fwd1:2 dead'
{ PATH=$KB_ROOT/bin:$PATH KB_BIN=$KB_ROOT/bin $TEST_SH "$KB_ROOT/bin/kpp-bench.sh" t fast 2>&1; echo $? > "$S/rc"; } | true
i=0; while [ ! -s "$S/rc" ] && [ $i -lt 60 ]; do /bin/sleep 1; i=$((i+1)); done
[ "$(cat "$S/rc" 2>/dev/null)" = 5 ] || fail "exit $(cat "$S/rc")"; [ "$(cat "$S/saver")" = 1 ] || fail "screen saver not put back"

# the script that closes Amazon's window
dismiss() { N=$((N+1)); PATH=$KB_ROOT/bin:$PATH KB_BIN=$KB_ROOT/bin $TEST_SH "$KB_ROOT/bin/dismiss-error.sh" > "$KB_ROOT/stdout" 2>&1; grep -q "$1" "$KB_ROOT/stdout" || fail "$(cat "$KB_ROOT/stdout")"; [ ! -s "$S/calls" ] || fail "$(cat "$S/calls")"; }
dialog() { new; name="dismiss-error.sh: $1"; : > "$S/dialog"; dd if=/dev/zero bs=1280 count=1 2>/dev/null | dd of="$KB_ROOT/dev/fb0" bs=1280 seek=578 conv=notrunc 2>/dev/null; }
dialog "closes it"; dismiss "tapping CLOSE"; [ ! -e "$S/dialog" ] || fail "still open"
dialog "not while asleep"; echo screenSaver > "$S/power"; dismiss "not awake"; [ -e "$S/dialog" ] || fail "tapped"
for a in com.lab126.booklet.reader com.lab126.browser; do dialog "not in $a"; echo $a > "$S/app"; dismiss "$a is open: no tap"; [ -e "$S/dialog" ] || fail "tapped"; done
}
p$PART
echo "kpp-bench.sh under $TEST_SH, part $PART: $N cases, $FAILED failed"; [ $FAILED = 0 ]
