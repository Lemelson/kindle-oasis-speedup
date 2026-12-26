"""first-failure.py DIR: the first phase validate.py rejects and why, or "valid" (for comparison with kpp-bench.sh)"""
import os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import validate
r = validate.Run(sys.argv[1])
bad = next((p for p in r.phases.values() if not p.valid), None)
print("; ".join(r.problems) or (re.sub(r" \d+ % of a CPU", "", f"{bad.rep}:{bad.name} {bad.why}") if bad else "valid"))
