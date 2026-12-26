#!/bin/sh
# library-check.sh, run-bench.sh and device-lock.sh against the stand-in Kindle behind a stand-in ssh. Started by selftest.sh.
#   mac-cases.sh PART      1-4, independent of each other, to be run side by side
# The real Kindle is out of reach here: ssh and scp are the ones of fake-kindle.sh, the host does not exist, the lock is a temporary one.
PART=${1:?part 1-4}; HERE=$(cd "$(dirname "$0")/.." && pwd); FAILED=0; N=0
. "$HERE/tests/fake-root.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; trap 'exit 1' INT TERM
fail() { echo "FAIL $name: $*"; FAILED=$((FAILED+1)); }
new; mkdir -p "$T/mac" "$T/out"; for c in ssh scp; do ln -s "$T/fake" "$T/mac/$c"; done; cp "$T/fake" "$T/out/kinject"
export PATH="$T/mac:$PATH" KINDLE=kindle.invalid KPP_LOCK_DIR="$T/lock" KPP_OUT="$T/out" STOP_TRIES=2 STOP_PAUSE=0
[ "$(command -v ssh)" = "$T/mac/ssh" ] && [ "$(command -v scp)" = "$T/mac/scp" ] || { echo "FAIL: the stand-in ssh is not in use, nothing was run"; exit 1; }
event() { echo "$*" >> "$S/events"; }
begin() { name=$1; N=$((N+1)); new; rm -rf "$T/lock" "$T/lock.queue" "$T/runs"; export KPP_RUNS="$T/runs"; }
check() { # EXIT TEXT ARGS...
  want=$1; text=$2; shift 2; sh "$HERE/library-check.sh" "$@" > "$T/log" 2>&1; rc=$?
  [ $rc = $want ] || fail "exit $rc, expected $want: $(tail -3 "$T/log")"; grep -q -- "$text" "$T/log" || fail "no \"$text\" in: $(tail -3 "$T/log")"
}
free() { [ ! -d "$T/lock" ] || fail "the lock was left behind: $(cat "$T/lock/owner")"; }
running() { ps -axo command= | grep "$KB_ROOT/var/local/kpp2/library-check-[0-9-]*/"; }      # on the stand-in Kindle, from the folder of a check
clean() { ls -d "$KB_ROOT"/var/local/kpp2/library-check-* 2>/dev/null && fail "scripts left on the Kindle"; [ -z "$(ls "$KB_ROOT/tmp/kpp-bench" 2>/dev/null)" ] || fail "left in /tmp: $(ls "$KB_ROOT/tmp/kpp-bench")"; }
held() { [ "$(cut -d' ' -f1 "$T/lock/owner" 2>/dev/null)" = "$1" ] || fail "the lock of $1 is gone"; }
hold() { mkdir -p "$T/lock"; echo "$1 $(date +%s)" > "$T/lock/owner"; }

p1() {
begin "fast"; check 0 "   VALID" fast; free; clean; [ -s "$T"/runs/kpp-bench-fast-*/turns.jsonl ] || fail "no results"; grep -q "1 x 14 turns, configuration" "$T/log" || fail "no heading"
begin "not valid: results are there, exit 5"; event 'r1:back:6 dead'; check 5 "NOT VALID: 2 bad turns of 7" fast; free; clean; [ -s "$T"/runs/kpp-bench-fast-*/turns.jsonl ] || fail "no results"
begin "he is reading"; echo com.lab126.booklet.reader > "$S/app"; check 6 "REFUSED: another app" fast; free; clean; [ ! -d "$T/runs" ] || fail "results of nothing"
begin "somebody else holds the lock"; hold speed; check 6 "TIMEOUT: lock held by speed" fast; held speed; [ ! -s "$S/ssh" ] || fail "went to the Kindle: $(cat "$S/ssh")"
begin "under the caller's lock"; hold speed; KPP_LOCK_OWNER=speed; export KPP_LOCK_OWNER; check 0 "   VALID" fast; held speed; clean
begin "under a lock the caller does not hold"; hold other; check 6 "does not hold the lock" fast; held other; [ ! -s "$S/ssh" ] || fail "went to the Kindle"; unset KPP_LOCK_OWNER
begin "unhealthy before"; : > "$S/unhealthy"; check 6 "REFUSED: the Kindle is UNHEALTHY" fast; free; [ ! -s "$S/calls" ] || fail "touched: $(cat "$S/calls")"
begin "unhealthy after"; event 'r1:fwd2:14 sick'; check 8 "not healthy after the run" fast; free
begin "asleep, WAKE=1"; echo screenSaver > "$S/power"; export WAKE=1; check 0 "   VALID" fast; free; unset WAKE
}
p4() {
begin "connection lost, no answer any more"; : > "$S/lost_line"; check 7 "the lock stays" fast; [ -d "$T/lock" ] || fail "the lock was given away while the run may go on"
begin "out of reach from the start"; : > "$S/down"; check 6 "REFUSED: the Kindle is out of reach" fast; free; [ ! -s "$S/calls" ] || fail "touched: $(cat "$S/calls")"
begin "out of reach right after the health check"; : > "$S/down_after_health"; check 6 "cannot be reached" fast; free; [ ! -s "$S/calls" ] || fail "touched: $(cat "$S/calls")"
begin "out of reach as soon as it is over: the lock is not kept for that"; : > "$S/down_after_run"; check 5 "results not copied" fast; free
begin "an earlier check still runs on the Kindle"; D=$KB_ROOT/var/local/kpp2/library-check-1-2; mkdir -p "$D"; echo '/bin/sleep 30; :' > "$D/kpp-bench.sh"; sh "$D/kpp-bench.sh" & p=$!
check 6 "REFUSED: an earlier check is still running" fast; free; [ -d "$D" ] && kill -0 $p || fail "it was disturbed"; [ ! -s "$S/calls" ] || fail "touched: $(cat "$S/calls")"; kill $p; wait $p 2>/dev/null
name="its folder is all that is left"; N=$((N+1)); check 0 "   VALID" fast; free; clean
begin "every check has a folder of its own"; check 0 "   VALID" fast; check 0 "   VALID" fast; [ "$(grep -o 'library-check-[0-9-]*/kpp-bench' "$S/ssh" | sort -u | wc -l | tr -d ' ')" = 2 ] || fail "$(grep -o 'library-check-[0-9-]*/kpp-bench' "$S/ssh" | tr '\n' ' ')"
begin "usage"; check 2 "library-check.sh fast" quick; [ ! -s "$S/ssh" ] || fail "went to the Kindle"

}
# signalled SIGNAL one|group PATTERN COMMAND...: sends it (group: as Ctrl-C does) once a file PATTERN exists; the answer has to come soon
signalled() { python3 -I - "$@" > "$T/log" 2>&1 <<'PY'
import glob, os, signal, subprocess, sys, time
sig, whom, pattern = getattr(signal, sys.argv[1]), sys.argv[2], sys.argv[3]
p = subprocess.Popen(sys.argv[4:], start_new_session=True, stdin=subprocess.DEVNULL,
                     preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))      # selftest.sh runs this in the background, where Ctrl-C is ignored
end = time.time() + 60
while not glob.glob(pattern) and time.time() < end: time.sleep(0.1)
t = time.time(); (os.killpg if whom == "group" else os.kill)(p.pid, sig); rc = p.wait()
print(f"ended {time.time() - t:.0f} s after the signal"); sys.exit(rc if time.time() - t < 20 else 99)
PY
rc=$?; [ $rc = 130 ] || fail "exit $rc: $(tail -3 "$T/log")"; }
stopped() { free; [ "$(grep -c ':fwd1:' "$S/actions")" -le 4 ] || fail "$(grep -c ':fwd1:' "$S/actions") turns: went on"; [ "$(cat "$S/saver")" = 1 ] || fail "screen saver not put back"; gone; }
gone() {
  free
  running && fail "still running on the Kindle"
  ls -d "$KB_ROOT"/var/local/kpp2/library-check-* 2>/dev/null && fail "it could still start something"
  # A simulated SSH monitor must be gone before the next case removes its temporary device.
  if ps -axo command= | MOCK_SSH="$T/mac/ssh " awk 'index($0, ENVIRON["MOCK_SSH"]) { found=1 } END { exit !found }'; then
    fail "a simulated SSH process is still running"
  fi
}
p2() {
begin "Ctrl-C in the middle: stopped on the Kindle first, then the lock"; event 'r1:fwd1:3 sleep'; echo 1 > "$S/saver"; signalled SIGINT group "$S/reached" sh "$HERE/library-check.sh" fast; stopped
begin "TERM for library-check.sh alone"; event 'r1:fwd1:3 sleep'; echo 1 > "$S/saver"; signalled SIGTERM one "$S/reached" sh "$HERE/library-check.sh" fast; stopped
begin "TERM in the first moment, nothing was done yet"; : > "$S/slow_start"; signalled SIGTERM one "$S/reached" sh "$HERE/library-check.sh" fast; gone; /bin/sleep 3; [ ! -s "$S/calls" ] || fail "went on: $(cat "$S/calls")"
begin "TERM while wake.sh presses the button"; : > "$S/slow_wake"; echo screenSaver > "$S/power"; WAKE=1; export WAKE; signalled SIGTERM one "$S/reached" sh "$HERE/library-check.sh" fast; unset WAKE; gone; /bin/sleep 3
[ "$(grep -c . "$S/presses")" = 1 ] || fail "$(grep -c . "$S/presses") presses"
begin "TERM while Amazon's window is closed"; : > "$S/slow_dialog"; signalled SIGTERM one "$S/reached" sh "$HERE/library-check.sh" fast; gone; /bin/sleep 3; [ "$(grep -c . "$S/taps")" = 1 ] || fail "$(grep -c . "$S/taps") taps"; [ -s "$S/pid" ] || fail "no KPPMainApp"
begin "TERM while it waits for the lock of somebody else"; hold speed; WAIT_MIN=1; export WAIT_MIN; signalled SIGTERM one "$T/lock.queue/*library-check*" sh "$HERE/library-check.sh" fast; unset WAIT_MIN
held speed; [ -z "$(ls "$T/lock.queue")" ] || fail "still in the queue"; [ ! -s "$S/ssh" ] || fail "went to the Kindle"
begin "TERM during the health check"; : > "$S/slow_health"; signalled SIGTERM one "$S/reached" sh "$HERE/library-check.sh" fast; free; [ ! -s "$S/calls" ] || fail "touched: $(cat "$S/calls")"
begin "device-lock.sh acquire interrupted"; : > "$S/slow_health"; signalled SIGINT group "$S/reached" sh "$HERE/device-lock.sh" acquire me 0; free; [ -z "$(ls "$T/lock.queue")" ] || fail "still in the queue"
ps -axo command= | grep "[k]indle.invalid.*lab126_gui" && fail "its ssh goes on"

}
p3() {
begin "device-lock.sh: the queue of the others"; mkdir -p "$T/lock.queue"; hold speed; for o in 1798254000-agent-1 1798254001-speed 1798254002-7-sp.ed; do : > "$T/lock.queue/$o"; done
for o in 1 sp.ed speed-2 d; do sh "$HERE/device-lock.sh" acquire $o 0 > "$T/log" 2>&1 && fail "$o got it"; done; [ "$(ls "$T/lock.queue" | wc -l | tr -d ' ')" = 3 ] || fail "left: $(ls "$T/lock.queue" | tr '\n' ' ')"; held speed
begin "device-lock.sh: a stale lock goes to the first in the queue only"; hold speed; echo "speed $(($(date +%s)-3000))" > "$T/lock/owner"; mkdir -p "$T/lock.queue"; : > "$T/lock.queue/1000-first"
sh "$HERE/device-lock.sh" acquire second 0 > "$T/log" 2>&1 && fail "taken by the second"; held speed; rm "$T/lock.queue/1000-first"; sh "$HERE/device-lock.sh" acquire second 0 > "$T/log" 2>&1 || fail "not taken: $(cat "$T/log")"; held second
ls -d "$T"/lock.stale* 2>/dev/null && fail "leftovers"
begin "device-lock.sh: twelve at once for a stale lock: one gets it"; hold speed; echo "speed $(($(date +%s)-3000))" > "$T/lock/owner"; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do ( sh "$HERE/device-lock.sh" acquire "w$i" 0 > /dev/null 2>&1 && echo "w$i" >> "$S/won" ) & done; wait
[ "$(grep -c . "$S/won")" = 1 ] || fail "won: $(tr '\n' ' ' < "$S/won")"; held "$(cat "$S/won")"
begin "device-lock.sh: damaged numbers"; for w in abc 08 -1 ''; do sh "$HERE/device-lock.sh" acquire me "$w" > "$T/log" 2>&1; rc=$?; [ -z "$w" ] && continue; [ $rc = 2 ] || fail "WAIT_MIN=$w: exit $rc"; done; rm -rf "$T/lock"; mkdir "$T/lock"; for o in "speed 08" "speed abc" "speed"; do echo "$o" > "$T/lock/owner"
sh "$HERE/device-lock.sh" status > "$T/log" 2>&1; grep -q "^held: $o\$" "$T/log" || fail "status: $(cat "$T/log")"; sh "$HERE/device-lock.sh" acquire me 0 > "$T/log" 2>&1 && fail "a fresh lock with \"$o\" was taken away"; held speed; done
for o in 'a b' a/b '' '*'; do sh "$HERE/device-lock.sh" acquire "$o" 0 > /dev/null 2>&1; [ $? = 2 ] || fail "owner \"$o\""; done
name="device-health.sh: crash counter"; N=$((N+1)); line=$(sed -n 's/^cc=[^;]*; \(case .*\)/\1/p' "$HERE/device-health.sh"); [ -n "$line" ] || fail "no such line"; for x in :0 0:0 1:0 2:1 7:1 abc:1 08:1; do cc=${x%:*}; bad=0; eval "$line" > /dev/null; [ $bad = ${x#*:} ] || fail "\"$cc\" -> $bad"; done

begin "device-lock.sh: whose lock it is"; hold speed; for o in sp.ed spee 'speed.*'; do sh "$HERE/device-lock.sh" refresh "$o" > /dev/null && fail "$o passes for speed"; done; sh "$HERE/device-lock.sh" refresh speed > /dev/null || fail "not for speed"
KPP_LOCK_OWNER=sp.ed; export KPP_LOCK_OWNER; check 6 "does not hold the lock" fast; unset KPP_LOCK_OWNER; held speed
rm "$T/lock/owner"; [ "$(sh "$HERE/device-lock.sh" status 2>&1)" = "held: (no name yet)" ] || fail "status without a name: $(sh "$HERE/device-lock.sh" status 2>&1)"
begin "device-lock.sh: a broken Kindle only for a repair"; : > "$S/unhealthy"; DEVICE_LOCK_EMERGENCY=1 sh "$HERE/device-lock.sh" acquire repair 0 > "$T/log" 2>&1 || fail "refused: $(cat "$T/log")"; held repair
sh "$HERE/device-lock.sh" release repair > "$T/log" 2>&1; free

begin "run-bench.sh (ab-run.sh): a dead phase is an error"; event 'r1:back:2 dead'; export KB_BIN="$KB_ROOT/bin" POST_RESTART=/tmp/post; echo "rm -f $S/dialog" > "$KB_ROOT/tmp/post"
sh "$HERE/run-bench.sh" t 1 6 > "$T/log" 2>&1; rc=$?; [ $rc = 5 ] || fail "exit $rc: $(tail -3 "$T/log")"; grep -q "NOT VALID: 2 bad turns of 3" "$T/log" || fail "$(tail -5 "$T/log")"
begin "run-bench.sh: stopped before the first record"; : > "$S/no_start"; export KB_BIN="$KB_ROOT/bin" POST_RESTART=/tmp/post; echo : > "$KB_ROOT/tmp/post"
sh "$HERE/run-bench.sh" t 1 6 > "$T/log" 2>&1; rc=$?; [ $rc = 3 ] || fail "exit $rc: $(tail -3 "$T/log")"; grep -q "stopped on the Kindle: KPPMainApp did not come back" "$T/log" || fail "$(tail -5 "$T/log")"; grep -q Traceback "$T/log" && fail "$(tail -5 "$T/log")"; unset KB_BIN POST_RESTART

name="ab-run.sh: one noisy run is reported, two in a row or anything worse end it"; N=$((N+1)); A=$T/ab; mkdir -p "$A/bin"; cp "$HERE/ab-run.sh" "$A/"
for c in ssh scp; do printf '#!/bin/sh\nexit 0\n' > "$A/bin/$c"; chmod 755 "$A/bin/$c"; done; echo 'echo baseline; [ ! -e base ] || exit 3' > "$A/device-baseline.sh"; : > "$A/keepawake.sh"
echo 'echo "$1" >> ran; read -r x < codes; sed 1d codes > c2; mv c2 codes; exit $x' > "$A/run-bench.sh"
ab() { printf '%s\n' $1 > "$A/codes"; : > "$A/ran"; PATH=$A/bin:$PATH MODES="m1 m2 m3 m4" sh "$A/ab-run.sh" > "$T/log" 2>&1; [ "$(tr '\n' ' ' < "$A/ran")" = "$2" ] || fail "codes $1: ran $(tr '\n' ' ' < "$A/ran")"; }
ab "0 5 0 5" "m1 m2 m3 m4 "; ab "0 5 5 0" "m1 m2 m3 "; grep -q "ABORT: two runs in a row" "$T/log" || fail "no reason given"; ab "4 0 0 0" "m1 "
grep -q "^config reset to baseline" "$T/log" || fail "baseline: $(tail -2 "$T/log")"; : > "$A/base"; ab "4 0 0 0" "m1 "; grep -q "^NOT RESET: device-baseline.sh ended with 3" "$T/log" && ! grep -q "^config reset" "$T/log" || fail "baseline: $(tail -2 "$T/log")"; rm "$A/base"
echo 4 > "$A/codes"; : > "$A/ran"; ( cd "$T" && PATH=$A/bin:$PATH MODES=m1 sh ab/ab-run.sh > "$T/log" 2>&1 ); grep -q "^baseline: baseline" "$T/log" || fail "called by a relative path: $(tail -2 "$T/log")"

name="one lock for the whole workspace"; N=$((N+1)); unset KPP_LOCK_DIR; W=$T/ws; mkdir -p "$W/emulator/perf/.device-lock" "$W/speedup/bench" "$T/alone/bench"
echo "speed $(date +%s)" > "$W/emulator/perf/.device-lock/owner"; cp "$HERE/device-lock.sh" "$W/speedup/bench/"; cp "$HERE/device-lock.sh" "$T/alone/bench/"
sees() { sh "$1/bench/device-lock.sh" status | grep -q "^held: speed" || fail "the lock of emulator/perf is not seen from $1"; }
sees "$W/speedup"; mkdir -p "$W/speedup/.claude/worktrees/x"; cp -R "$W/speedup/bench" "$W/speedup/.claude/worktrees/x/"; sees "$W/speedup/.claude/worktrees/x"
( cd "$W/speedup" && git init -q . && git add bench && git -c user.name=t -c user.email=t@localhost -c commit.gpgsign=false commit -qm t && git worktree add -q "$T/elsewhere" ) > "$T/log" 2>&1 || fail "git: $(tail -2 "$T/log")"; sees "$T/elsewhere"
[ "$(sh "$T/alone/bench/device-lock.sh" status)" = free ] || fail "alone"
}
p$PART
grep -v '^kindle.invalid$' "$S/hosts" 2>/dev/null && fail "another host was asked"
echo "Mac side, part $PART: $N cases, $FAILED failed"; [ $FAILED = 0 ]
