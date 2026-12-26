#!/bin/sh
# Mac side: push kinject + kpp-bench.sh to the Kindle, run the benchmark, fetch results, summarise.
#   sh bench/run-bench.sh LABEL [REPS] [TURNS]      (env passed through: KEY_FWD KEY_BACK LIB_X LIB_Y IRQ QUIET RESTART)
# The part of ab-run.sh. For a check of the installed configuration: library-check.sh. exit: as kpp-bench.sh, 5 = not valid
set -eu
LABEL=${1:?label}; REPS=${2:-3}; TURNS=${3:-20}
H=${KINDLE:-kindle}; K2=$(cd "$(dirname "$0")/.." && pwd); BIN=${KPP_OUT:-$K2/out}; RUNS=${KPP_RUNS:-$K2/runs}
ssh $H 'mkdir -p /mnt/us/kpp2 /var/local/kpp2'
scp -q "$BIN/kinject" "$K2/bench/kpp-bench.sh" "$K2/bench/dismiss-error.sh" "$K2/bench/wake.sh" $H:/mnt/us/kpp2/
ssh $H 'cp /mnt/us/kpp2/kinject /mnt/us/kpp2/kpp-bench.sh /mnt/us/kpp2/dismiss-error.sh /mnt/us/kpp2/wake.sh /var/local/kpp2/ && chmod 755 /var/local/kpp2/kinject'
ENV=""; for v in KEY_FWD KEY_BACK LIB_X LIB_Y IRQ QUIET PER RESTART GAP_US JOB MAXCRASH PRE_RESTART POST_RESTART KEEP_AWAKE; do eval "x=\${$v:-}"; [ -n "$x" ] && ENV="$ENV $v=$x"; done
T=$(mktemp); trap 'rm -f "$T"' EXIT; rc=0
ssh $H "env $ENV sh /var/local/kpp2/kpp-bench.sh $LABEL $REPS $TURNS" > "$T" || rc=$?
REMOTE=$(tail -1 "$T"); case "$REMOTE" in /tmp/kpp-bench/*) ;; *) echo "no results (exit $rc)"; [ $rc != 0 ] || rc=5; exit $rc ;; esac
D="$RUNS/kpp-bench-$(basename "$REMOTE")"; mkdir -p "$D"
scp -q "$H:$REMOTE/*" "$D/"
echo "results: $D"
python3 -B "$K2/bench/summarize.py" "$D" || echo "summarize.py could not read everything"
python3 -B "$K2/bench/validate.py" "$D" || [ $rc != 0 ] || rc=5
exit $rc
