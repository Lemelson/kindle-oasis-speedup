#!/bin/sh
# replay.sh SHELL RUN FIRST-FAILURE: a recorded run goes through kpp-bench.sh again, turn by turn; it must stop where the phase
# stops counting (FIRST-FAILURE = "r1:back:7", or "none"). Started by selftest.sh.
TEST_SH=$1; RUN=$2; WANT=$3; HERE=$(cd "$(dirname "$0")/.." && pwd); . "$HERE/tests/fake-root.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; trap 'exit 1' INT TERM
[ -s "$RUN/turns.jsonl" ] || { echo "FAIL replay: no $RUN"; exit 1; }
new; echo "$RUN" > "$S/replay"; set -- $(head -1 "$RUN/meta.txt" | tr ' ' '\n' | sed -n 's/^reps=//p; s/^turns=//p')
echo "rm -f $S/dialog" > "$KB_ROOT/post"
PATH=$KB_ROOT/bin:$PATH KB_BIN=$KB_ROOT/bin POST_RESTART=$KB_ROOT/post $TEST_SH "$KB_ROOT/bin/kpp-bench.sh" replay "$1" "$2" > "$KB_ROOT/stdout" 2> "$KB_ROOT/stderr"; rc=$?
O=$(tail -1 "$KB_ROOT/stdout"); got=$(sed -n 's/^result=[1-9][0-9]* \(r[0-9]*:[a-z0-9]*\(:[0-9][0-9]*\)\{0,1\}\).*/\1/p' "$O/meta.txt"); n=$(grep -c . "$O/turns.jsonl"); all=$(grep -c . "$RUN/turns.jsonl")
stamp=$(echo "$RUN" | sed 's/.*-\(2026[0-9]*-[0-9]*\)$/\1/')
[ "${got:-none}" = "$WANT" ] && { [ "$WANT" != none ] || [ $rc = 0 ]; } || { echo "FAIL replay $stamp: ended at ${got:-none} (exit $rc), expected $WANT: $(tail -2 "$KB_ROOT/stderr")"; exit 1; }
echo "replay $stamp: ended at ${got:-the end}, $n of $all actions: $(sed -n 's/^result=[0-9]* //p' "$O/meta.txt" | sed 's/ ->.*//')"
