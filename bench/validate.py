#!/usr/bin/env python3
"""Judge kpp-bench runs phase by phase and give the medians of the phases that count.
   python3 validate.py DIR [DIR...]    two runs of the same mode are also compared
   exit 0 = every phase of every run is valid, 5 = at least one is not, 2 = no such run

One bad turn hides easily: in a run of 18.11.2026 the Library ignored 14 of 20 back turns (a 15th only closed something), and
the median over both repetitions still looked normal. So nothing is averaged before each phase has been judged on its own.
The limits come from the 97 runs of 18/19.11.2026; kpp-bench.sh applies the same ones on the Kindle (selftest.sh compares both):
  MIN_MAIN, MIN_JS  every one of 993 turns whose page hash changed cost the main thread and the JS thread at least 5 ticks each (from
                    the tile cache the main thread needs only 5-7). The 5 turns that left the page as it was: 1-3 JS ticks, and
                    0 main ticks in four of them. A limit at half the usual work would throw away every cached turn.
  MAX_BAD           a single late turn happens (7 of 319 phases of 20 turns). It is left out, with the turn after it, which also does
                    the late work. A second one means that the state is not what the label says.
  MAX_BUSY          CPU of all other processes, median of the phase, % of one CPU: 6-60, usually 40. The nine phases above were
                    7-93 % slower than the same configuration otherwise: Amazon's crash dump, the indexer after a restart.
  GAP_MIN           pause after "settled", us. Every run so far used 400 ms, so nothing is known about a shorter one.
Missing records are real, too: a crash dump had filled /tmp in the middle of a run and the lines were lost without a word.
After a lost key kpp-bench.sh presses once more (sync-PHASE:1, in no statistics), so that the next phase starts on its page.
"Settled" is the end of the app's CPU work. The e-ink panel finishes later; nothing here measures that."""
import json, math, os, re, statistics, sys

MIN_MAIN, MIN_JS, MAX_BAD, MAX_BUSY, GAP_MIN = 5, 3, 1, 60, 400000
PHASES = ("fwd1", "back", "fwd2")
NAMES = {"fwd1": "forward, first visit", "back": "back", "fwd2": "forward again"}
MODES = {"fast": (1, 14), "full": (2, 20)}
FIRST, LAST = 5, 14     # turns 1-4 after a change of direction come from memory (0.6 of the usual time) and are shown apart
# ms: 95 % of the pairs of valid recorded runs of one configuration differ by less. One repetition, turns 5-14: 57 (952 pairs, half of
# them by less than 14, the worst by 176); two repetitions, turns 5-20: 25 (78 pairs, the worst 33)
SCATTER = {"fast": 60, "full": 30}
FIELDS = ("settle_ms", "wall_ms", "main_ticks", "js_ticks", "proc_ticks", "x_ticks", "sys_busy_ticks", "timeout")


def possible(r):
    """Can kinject have measured this? Times in ms, CPU in ticks of 10 ms on two cores. Its time limit is 8 s; in 7000 recorded turns no
    thread came nearer to its maximum than 17 ticks, and the sums were off by 2 at most, so the margins below are wide."""
    if not all(type(v) in (int, float) and math.isfinite(v) for k, v in r.items() if k not in ("label", "threads")): return False
    settle, wall, main, js, proc, x, system, timeout = (r[k] for k in FIELDS); most = wall / 10 + 5      # ticks of one thread
    return (0 < wall <= 20000 and (settle == -1 or 0 <= settle <= wall) and timeout in (0, 1) and 0 <= main <= most and 0 <= js <= most
            and x >= -1 and main + js <= proc + 5 and proc + max(x, 0) <= system + 5 and system <= 2 * most)


def records(path):
    """(the sound records of a run by (repetition, phase, turn), number of damaged lines); a run may have been cut off anywhere"""
    rows, broken = {}, 0
    if not os.path.isdir(path): raise FileNotFoundError(f"no such run: {path}")
    p = os.path.join(path, "turns.jsonl")
    for line in open(p, errors="replace") if os.path.exists(p) else ():
        if not line.strip(): continue
        try:
            r = json.loads(line); rep, name, i = r["label"].split(":")
            if (rep, name, int(i)) in rows or not possible(r): raise ValueError
            rows[rep, name, int(i)] = r
        except (ValueError, KeyError, TypeError, AttributeError, OverflowError, RecursionError): broken += 1
    return rows, broken


class Phase:
    def __init__(self, rep, name):
        self.rep, self.name, self.turns, self.bad, self.why, self.busy = rep, name, {}, {}, "", None

    @property
    def valid(self):
        return not self.why

    def values(self, first, last, key="settle_ms"):
        out = set(self.bad) | {i + 1 for i in self.bad}
        return [r[key] for i, r in sorted(self.turns.items()) if first <= i <= last and i not in out]


class Run:
    """phases[(rep, name)] in the order of the run; problems: what concerns the whole run"""
    def __init__(self, path):
        self.path, self.name = path, os.path.basename(os.path.abspath(path)).replace("kpp-bench-", "", 1)
        self.phases, self.problems, self.precheck, self.twice, meta, lines = {}, [], False, False, {}, []
        m = os.path.join(path, "meta.txt")
        if os.path.exists(m):
            lines = open(m, errors="replace").read().splitlines()
            meta = dict(w.split("=", 1) for w in (lines or [""])[0].split() if "=" in w)
            self.twice = "mode" in meta             # since then kpp-bench.sh looks at the page again after a bad turn
            self.precheck = "precheck" in meta      # was the screen checked before every key?
            for line in lines:
                if line.startswith("result=") and not line.startswith("result=0 "):
                    self.problems.append("stopped on the Kindle: " + line.split(" ", 1)[-1])
            if meta.get("mode") in MODES and not any(x.startswith("result=") for x in lines):
                self.problems.append("the run was cut off")
        self.mode, self.config = meta.get("mode", "free"), meta.get("config", "")
        rows, broken = records(path)
        if not lines and not rows and not broken: raise FileNotFoundError(f"not a run: {path}")
        if broken: self.problems.append(f"{broken} damaged record{'s' * (broken > 1)}")
        def number(key, default):      # only runs from before "mode=" may lack one
            v = meta.get(key, None if self.twice else str(default))
            if v and re.fullmatch(r"[1-9][0-9]{0,6}", v): return int(v)
            self.problems.append(f"meta.txt is damaged ({key})"); return default
        reps = number("reps", max((int(k[0][1:]) for k in rows if k[0][1:].isdecimal()), default=1))
        turns, gap = number("turns", max((k[2] for k in rows), default=1)), number("gap_us", GAP_MIN)
        self.reps, self.turns = MODES.get(self.mode, (min(reps, 999), min(turns, 999)))
        if (reps, turns) != (self.reps, self.turns): self.problems.append(f"meta.txt is damaged ({reps} x {turns} turns in mode {self.mode})")
        strange = [":".join(map(str, k)) for k in rows if k[1] in PHASES and not (k[0] in {f"r{n}" for n in range(1, self.reps + 1)} and 1 <= k[2] <= self.turns)]
        if strange: self.problems.append(f"{len(strange)} record{'s' * (len(strange) > 1)} of turns this run does not have ({strange[0]})")
        if gap < GAP_MIN:
            self.problems.append(f"pause between turns {gap // 1000} ms: below {GAP_MIN // 1000} ms the e-ink refresh of the page before may still be running")
        self.pages, p = None, os.path.join(path, "pages.txt")    # label -> hash when settled [, hash 1.5 s later: bad turns only]; None: before 19.11.
        if os.path.exists(p):
            self.pages = {w[0]: w[1:] for w in (l.split() for l in open(p, errors="replace")) if len(w) > 1}
        elif self.mode in MODES: self.problems.append("no page hashes")
        for rep in (f"r{n}" for n in range(1, self.reps + 1)): self.judge(rep, rows)
        self.valid = not self.problems and bool(self.phases) and all(p.valid for p in self.phases.values())

    def judge(self, rep, rows):
        pages = self.pages or {}; last, failed = (pages.get(f"{rep}:open:0") or [None])[-1], ""
        # places: [(where we can be, what was seen where)], 0 = the page first opened. More than one after a bad turn without a second look
        first, places = last, [(0, {0: last})] if last else []
        def turned(page, step):     # -> does this page not belong here? (another one was seen in this place, or this one in another)
            nonlocal places
            before, places = places, [(p + step, {**seen, p + step: page}) for p, seen in places
                                      if p + step >= 0 and (seen[p + step] == page if p + step in seen else page not in seen.values())]
            return bool(before) and not places
        for name in PHASES:
            ph = self.phases[rep, name] = Phase(rep, name)
            ph.turns = {i: r for (a, b, i), r in rows.items() if (a, b) == (rep, name)}
            missing = [i for i in range(1, self.turns + 1) if i not in ph.turns or self.pages is not None and f"{rep}:{name}:{i}" not in pages]
            wrong, step = "", -1 if name == "back" else 1
            start = places and (self.turns if name == "back" else 0) not in [p for p, _ in places]      # the phase before ended on another page
            for i, r in sorted(ph.turns.items()):
                page = pages.get(f"{rep}:{name}:{i}"); why = ""
                if r["timeout"]: why = "still working after the time limit"
                elif r["settle_ms"] < 0: why = "no reaction"
                elif r["main_ticks"] < MIN_MAIN or r["js_ticks"] < MIN_JS: why = "too little work for a page turn"
                elif page and page[0] == last: why = "the page did not change"
                if why: ph.bad[i] = why
                if not page: last, places = None, []; continue
                if why and len(page) < 2:
                    if self.twice: missing.append(i)
                    elif len(ph.bad) > MAX_BAD: places = []      # this phase cannot count any more, nor what follows
                    elif page[0] == last: places += [(p + step, seen) for p, seen in places if p + step >= 0]; continue      # it may still have turned, later
                if page[-1] != last and turned(page[-1], step): wrong = wrong or f"wrong page after turn {i}"
                last = page[-1]
            sync = pages.get(f"{rep}:sync-{name}:1")
            if sync and sync[-1] != last:
                if turned(sync[-1], step): wrong = wrong or "wrong page after the press that should correct it"
                last = sync[-1]
            if ph.turns:
                v = [int((r["sys_busy_ticks"] - r["proc_ticks"] - max(r["x_ticks"], 0)) * 1000 / max(int(r["wall_ms"]), 1)) for r in ph.turns.values()]
                ph.busy = int(statistics.median(v))
            if failed: ph.why = f"after {failed}" if ph.turns else "not run"
            elif not ph.turns: ph.why = "not run"
            elif start: ph.why = "started on the wrong page"
            elif len(ph.bad) > MAX_BAD: ph.why = f"{len(ph.bad)} bad turns of {len(ph.turns)}"
            elif wrong and not any(i < max(ph.turns) for i in missing): ph.why = wrong      # after a lost line every page looks wrong
            elif missing: ph.why = f"{len(missing)} of {self.turns} turns missing"
            elif self.pages is not None and not first: ph.why = "the first page was not recorded"
            elif ph.busy > MAX_BUSY: ph.why = f"other processes used {ph.busy} % of a CPU"
            if ph.why and not failed: failed = f"{rep}:{name}"      # what follows started from an unknown state

    def values(self, name, first, last, key="settle_ms"):
        return [v for (_, n), p in self.phases.items() if n == name and p.valid for v in p.values(first, last, key)]


def turns(bad):
    """{7: 'no reaction', 8: 'no reaction'} -> 'no reaction: 7-8'"""
    out = {}
    for i, why in sorted(bad.items()):
        runs = out.setdefault(why, [])
        if runs and runs[-1][1] == i - 1: runs[-1][1] = i
        else: runs.append([i, i])
    return "; ".join(f"{why}: turn " + ", ".join(f"{a}-{b}" if b > a else f"{a}" for a, b in runs) for why, runs in out.items())


def brief(path):
    """one line for compare.py and summarize.py: '' if everything counts"""
    try: r = Run(path)
    except OSError as e: return f"NOT VALID: {e}"
    bad = [f"{p.rep} {p.name}: {p.why}" for p in r.phases.values() if not p.valid]
    return "" if r.valid else "NOT VALID: " + "; ".join(r.problems + bad)


def cell(v):
    return f"{statistics.median(v):5.0f} n{len(v):<3}" if v else f"{'-':>5}     "


def show(r):
    print(f"\n== {r.name}   {r.mode}, {r.reps} x {r.turns} turns" + (f", configuration {r.config}" if r.config else ""))
    print(f"   {'median ms until the CPU is idle':34}{'turns 1-4':>11} {'turns 5-14':>11} " + (f"{'turns 15-':>11} " if r.turns > LAST else "") + "  main/JS ticks")
    for p in r.phases.values():
        head = f"   {p.rep} {p.name:5} {NAMES[p.name]:24} "
        if p.valid:
            print(head + f"{cell(p.values(1, FIRST - 1))}  {cell(p.values(FIRST, LAST))}  " + (f"{cell(p.values(LAST + 1, 10**6))}  " if r.turns > LAST else "")
                  + "  " + "/".join(f"{statistics.median(v):.0f}" if v else "-" for v in (p.values(FIRST, LAST, k) for k in ("main_ticks", "js_ticks"))))
        else: print(head + f"NOT VALID: {p.why}")
        if p.bad: print(f"{'':12}{'left out with the turn after it: ' if p.valid else ''}{turns(p.bad)}")
    if r.pages is None: print("   the pages were not recorded: whether each turn showed the right one is not known")
    for x in r.problems: print("   PROBLEM: " + x)
    print("   " + ("VALID" if r.valid else "NOT VALID: do not use these numbers, measure again"))


def compare(a, b):
    last = LAST if a.mode == "fast" else max(LAST, a.turns)      # more turns, less scatter
    print(f"\n== {b.name} against {a.name}, turns {FIRST}-{last}")
    if not (a.valid and b.valid): print("   not compared: a run is not valid"); return
    if (a.mode, a.turns, a.reps) != (b.mode, b.turns, b.reps): print("   not compared: different numbers of turns lead to different pages"); return
    for name in PHASES:
        x, y = (statistics.median(r.values(name, FIRST, last) or [0]) for r in (a, b))
        if x and y: print(f"   {NAMES[name]:24} {x:5.0f} -> {y:5.0f} ms   {y - x:+5.0f} ms ({100 * (y - x) / x:+.0f} %)")
    if a.precheck != b.precheck: print("   only one of them checked the screen before every key (kpp-bench.sh since 26.12.2026): that alone may shift the times")
    if a.mode in SCATTER: print(f"   two {a.mode} runs of one configuration easily differ by {SCATTER[a.mode]} ms; less than that says nothing" + (", use full" if a.mode == "fast" else ""))


def main(dirs):
    if not dirs or dirs[0].startswith("-"): print(__doc__); return 2
    try: runs = [Run(d) for d in dirs]
    except OSError as e: print(f"cannot read: {e}"); return 2
    for r in runs: show(r)
    if len(runs) == 2: compare(*runs)
    return 0 if all(r.valid for r in runs) else 5


if __name__ == "__main__": sys.exit(main(sys.argv[1:]))
