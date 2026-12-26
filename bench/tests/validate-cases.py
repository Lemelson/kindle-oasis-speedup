"""validate.py on made-up runs and, where they exist, on the recorded ones.   validate-cases.py [DIR WITH kpp-bench-* RUNS]
The recorded runs are private and not part of the repository; only their dates and what is wrong with them are listed here."""
import contextlib, glob, io, json, os, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, ".."))
import validate as V

failed = n = 0
def check(name, got, want):
    global failed, n; n += 1
    if got != want: failed += 1; print(f"FAIL {name}: {got!r}, expected {want!r}")

def row(label, settle=415, main=19, js=12, other=30, timeout=0):
    wall = max(settle, 0) + 151
    return dict(label=label, settle_ms=settle, wall_ms=wall, main_ticks=main, js_ticks=js, proc_ticks=main + js, x_ticks=0,
                sys_busy_ticks=main + js + -(-other * wall // 1000), timeout=timeout)

def make(d, mode="fast", change=None, meta="", pages=True, result="result=0 done", drop=(), gap=400000):
    """a complete run; change: {label: {field: value}}"""
    reps, turns = V.MODES.get(mode, (1, 20)); os.makedirs(d, exist_ok=True); rows, pg = [], []
    for r in range(1, reps + 1):
        pos = 0; pg.append(f"r{r}:open:0 p0")
        for ph in V.PHASES:
            for i in range(1, turns + 1):
                pos += -1 if ph == "back" else 1; l = f"r{r}:{ph}:{i}"
                bad = {"settle", "main", "js", "timeout"} & set((change or {}).get(l, {})) and (change[l].get("timeout") or change[l].get("main", 9) < 5 or change[l].get("settle", 0) < 0)
                rows.append(row(l, **{"settle": 250 if i < 5 else 400 + i, **(change or {}).get(l, {})})); pg.append(f"{l} p{pos}" + f" p{pos}" * bool(bad))
    with open(os.path.join(d, "turns.jsonl"), "w") as f: f.writelines(json.dumps(x) + "\n" for x in rows if x["label"] not in drop)
    if pages:
        with open(os.path.join(d, "pages.txt"), "w") as f: f.write("\n".join(pg) + "\n")
    with open(os.path.join(d, "meta.txt"), "w") as f: f.write(f"label=t reps={reps} turns={turns} gap_us={gap} mode={mode} config=abc {meta}\n{result}\n")
    return d

def out(*dirs):
    b = io.StringIO()
    with contextlib.redirect_stdout(b): code = V.main(list(dirs))
    return code, b.getvalue()

with tempfile.TemporaryDirectory() as T:
    p = lambda x: os.path.join(T, x)
    good = make(p("good")); r = V.Run(good)
    check("good run", (r.valid, V.brief(good), out(good)[0]), (True, "", 0))
    check("window 5-14", r.values("fwd1", 5, 14), [405 + i for i in range(10)])
    check("turns 1-4 are not mixed in", r.values("back", 1, 4), [250] * 4)
    r = V.Run(make(p("one"), change={"r1:back:7": dict(settle=66, main=0, js=1)}))
    check("one bad turn", (r.valid, r.phases["r1", "back"].bad), (True, {7: "too little work for a page turn"}))
    check("left out with the turn after it", r.values("back", 5, 14), [405, 406, 409, 410, 411, 412, 413, 414])
    check("and said so", "left out with the turn after it: too little work for a page turn: turn 7" in out(p("one"))[1], True)
    r = V.Run(make(p("18nov"), "full", {f"r1:back:{i}": dict(settle=-1, main=0, js=0) for i in range(7, 21)}, result=""))
    check("14 of 20 back turns dead", (r.valid, r.phases["r1", "back"].why, r.phases["r2", "back"].valid), (False, "14 bad turns of 20", True))
    check("they are not in any median", (len(r.values("back", 1, 20)), out(p("18nov"))[0]), (20, 5))
    check("cached pages are fast, not bad", V.Run(make(p("quick"), change={f"r1:back:{i}": dict(settle=256, main=5, js=5) for i in range(1, 15)})).valid, True)
    check("limit of other load", [V.Run(make(p(f"busy{x}"), change={f"r1:fwd1:{i}": dict(other=x) for i in range(1, 15)})).valid for x in (55, 70)], [True, False])
    for name, kw, text in (("shorter pause", dict(gap=100000), "pause between turns 100 ms"), ("no pages", dict(pages=False), "no page hashes"),
                           ("cut off", dict(result=""), "the run was cut off"), ("stopped", dict(result="result=4 r1:fwd1: gone"), "stopped on the Kindle: r1:fwd1: gone"),
                           ("lost lines", dict(drop=("r1:fwd2:3",)), "r1 fwd2: 1 of 14 turns missing")):
        check(name, (V.Run(make(p(name), **kw)).valid, text in V.brief(p(name))), (False, True))
    d = make(p("cut")); s = open(p("cut/turns.jsonl")).read(); open(p("cut/turns.jsonl"), "w").write(s[:-40])
    check("half a record", V.brief(d), "NOT VALID: 1 damaged record; r1 fwd2: 1 of 14 turns missing")
    d = make(p("wrong")); s = open(p("wrong/pages.txt")).read(); open(p("wrong/pages.txt"), "w").write(s.replace("r1:back:5 p9", "r1:back:5 x"))
    check("another page on the way back", V.brief(d), "NOT VALID: r1 back: wrong page after turn 5; r1 fwd2: after r1:back")
    d = make(p("same")); s = open(p("same/pages.txt")).read(); open(p("same/pages.txt"), "w").write(s.replace("r1:fwd1:12 p12", "r1:fwd1:12 p11 p12"))
    check("the page turned late although the app worked", (V.Run(d).valid, V.Run(d).phases["r1", "fwd1"].bad), (True, {12: "the page did not change"}))
    d = make(p("end")); s = open(p("end/pages.txt")).read(); open(p("end/pages.txt"), "w").write(re.sub(r"(r1:fwd1:1[234]) p\d+", r"\1 p11 p11", s))
    check("the end of the list", V.Run(d).phases["r1", "fwd1"].why, "3 bad turns of 14")
    slow = make(p("slow"), change={f"r1:{ph}:{i}": dict(settle=500 + i) for ph in V.PHASES for i in range(5, 15)})
    check("comparison", "+100 ms" in out(good, slow)[1] and "differ by 60 ms" in out(good, slow)[1], True)
    check("no comparison with an invalid run", "not compared: a run is not valid" in out(good, p("cut"))[1], True)
    check("no comparison of fast and full", "not compared: different numbers" in out(good, make(p("full"), "full"))[1], True)
    check("the panel is not claimed", "until the CPU is idle" in out(good)[1], True)
    check("no comparison note when both checked the screen, or neither did", "checked the screen" in out(good, slow)[1], False)
    check("note when only one did", "only one of them checked" in out(good, make(p("pre"), meta="precheck=1"))[1], True)
    a = make(p("fullA"), "full"); b = make(p("fullB"), "full", {f"r{r}:{ph}:{i}": dict(settle=600) for r in (1, 2) for ph in V.PHASES for i in range(12, 21)})
    check("full is compared over turns 5-20", ("turns 5-20" in out(a, b)[1], "+0 ms" in out(a, b)[1], "differ by 30 ms" in out(a, b)[1]), (True, False, True))
    os.makedirs(p("empty")); check("nothing there", (out(p("empty"))[0], out(p("nowhere"))[0]), (2, 2))
    d = make(p("norecords")); os.remove(p("norecords/turns.jsonl")); code, text = out(d)
    check("no records at all: said so, no crash", (code, V.brief(d)), (5, "NOT VALID: r1 fwd1: not run; r1 back: not run; r1 fwd2: not run"))
    d = make(p("stopped early"), result="result=4 rep 1: NOT_IN_LIBRARY"); os.remove(d + "/turns.jsonl"); os.remove(d + "/pages.txt")
    check("the reason comes from meta.txt", (out(d)[0], "stopped on the Kindle: rep 1: NOT_IN_LIBRARY" in out(d)[1]), (5, True))
    d = make(p("nopage")); open(d + "/pages.txt", "w").close()
    check("empty pages.txt", (V.Run(d).valid, V.Run(d).phases["r1", "fwd1"].why), (False, "14 of 14 turns missing"))
    d = make(p("nofirst")); s = open(d + "/pages.txt").read(); open(d + "/pages.txt", "w").write(s.replace("r1:open:0 p0\n", ""))
    check("the first page is missing", V.Run(d).phases["r1", "fwd1"].why, "the first page was not recorded")
    d = make(p("full nofirst"), "full"); s = open(d + "/pages.txt").read(); open(d + "/pages.txt", "w").write(s.replace("r2:open:0 p0\n", ""))
    check("the same in the second repetition", (V.Run(d).phases["r1", "fwd2"].valid, V.Run(d).phases["r2", "fwd1"].why), (True, "the first page was not recorded"))

    # numbers nobody can have measured: damaged, never a crash, never an ordinary turn
    for k, v in (("wall_ms", "NaN"), ("wall_ms", "Infinity"), ("wall_ms", "1e999"), ("wall_ms", "9" * 400), ("wall_ms", 0), ("wall_ms", -5), ("wall_ms", 9e5), ("wall_ms", 100),
                 ("settle_ms", "NaN"), ("settle_ms", "-Infinity"), ("settle_ms", -7), ("settle_ms", '"415"'), ("settle_ms", "null"), ("settle_ms", "true"), ("main_ticks", 5000),
                 ("main_ticks", -3), ("js_ticks", 500), ("proc_ticks", 0), ("proc_ticks", 400), ("x_ticks", -9), ("sys_busy_ticks", 0), ("sys_busy_ticks", 9000), ("timeout", 7),
                 ("main_ns", "NaN"), ("last_irq_ms", '"x"')):
        d = make(p(f"odd {k} {str(v)[:9]}")); s = open(d + "/turns.jsonl").read().splitlines(); x = json.loads(s[7]); x[k] = "@"
        s[7] = json.dumps(x).replace('"@"', str(v)); open(d + "/turns.jsonl", "w").write("\n".join(s) + "\n")
        check(f"{k} = {str(v)[:9]}", (out(d)[0], V.brief(d)), (5, "NOT VALID: 1 damaged record; r1 fwd1: 1 of 14 turns missing; r1 back: after r1:fwd1; r1 fwd2: after r1:fwd1"))
    d = make(p("one thread on two cores"), change={"r1:fwd1:7": dict(main=90, js=2)})
    check("one thread on two cores", V.brief(d)[:29], "NOT VALID: 1 damaged record; ")
    for k, v in (("gap_us", "x"), ("gap_us", "-1"), ("gap_us", "9" * 30), ("gap_us", ""), ("gap_us", "0"), ("gap_us", "0400000")):
        d = make(p(f"meta {k} {v[:3]}")); s = open(d + "/meta.txt").read(); open(d + "/meta.txt", "w").write(s.replace(f"{k}=400000", f"{k}={v}"))
        check(f"meta.txt {k}={v[:3]}", (out(d)[0], V.brief(d)), (5, f"NOT VALID: meta.txt is damaged ({k})"))

    def meta(name, change, mode="fast", lines=(), pages=True):
        d = make(p(name), mode); s = open(d + "/meta.txt").read(); t = change(s); assert s != t; open(d + "/meta.txt", "w").write(t); return out(d)[0], V.brief(d)
    for m in ("fast", "full", "free"):
        check(f"{m} without gap_us", meta(f"nogap {m}", lambda s: s.replace(" gap_us=400000", ""), m), (5, "NOT VALID: meta.txt is damaged (gap_us)"))
    check("a run from before mode= may lack it", meta("nogap old", lambda s: s.replace(" gap_us=400000", "").replace(" mode=free", ""), "free"), (0, ""))
    for k, v in (("reps", "0"), ("turns", "0"), ("turns", ""), ("reps", "01")):
        code, text = meta(f"{k} {v}", lambda s: re.sub(rf" {k}=\d+", f" {k}={v}", s), "free"); check(f"free, {k}={v}", (code, f"meta.txt is damaged ({k})" in text), (5, True))
    check("fast with two repetitions", meta("fast 2", lambda s: s.replace("reps=1", "reps=2")), (5, "NOT VALID: meta.txt is damaged (2 x 14 turns in mode fast)"))
    for l in ("r1:fwd1:0", "r1:fwd2:15", "r2:back:3", "r0:fwd1:1", "x:fwd1:1"):
        d = make(p("extra " + l.replace(":", " ")))
        with open(d + "/turns.jsonl", "a") as f: f.write(json.dumps(row(l)) + "\n")
        check(f"a record too many, {l}", (out(d)[0], V.brief(d)), (5, f"NOT VALID: 1 record of turns this run does not have ({l})"))

    # pages: what a run of the old kind (no second look, no mode=) and one of today must not get away with
    def pages(name, change, old, mode="free"):
        d = make(p(name), mode); s = [l.split() for l in open(d + "/pages.txt").read().splitlines()]
        open(d + "/pages.txt", "w").write("".join(" ".join(change(i, w)) + "\n" for i, w in enumerate(s)))
        if old: m = open(d + "/meta.txt").read(); open(d + "/meta.txt", "w").write(m.replace(" mode=free", "").replace("result=0 done\n", ""))
        return V.Run(d).valid, next((f"{x.name} {x.why}" for x in V.Run(d).phases.values() if x.why), "")
    for old in (True, False):
        k = "old" if old else "new"
        check(f"{k}: untouched", pages(f"{k} same", lambda i, w: w, old), (True, ""))
        check(f"{k}: every hash the same", pages(f"{k} equal", lambda i, w: [w[0], "0123456789af"], old), (False, "fwd1 20 bad turns of 20"))
        check(f"{k}: two hashes in turn", pages(f"{k} two", lambda i, w: [w[0], f"h{i % 2}"], old), (False, "fwd1 wrong page after turn 2"))
        check(f"{k}: two pages stand still", pages(f"{k} still", lambda i, w: [w[0], {"p7": "p6", "p12": "p11"}.get(w[1], w[1])] if "fwd1" in w[0] else w, old), (False, "fwd1 2 bad turns of 20"))
        check(f"{k}: every page new", pages(f"{k} new", lambda i, w: [w[0], f"h{i}"], old), (False, "back wrong page after turn 1"))
    # one late page: an old run did not look again, so for a while there are two possible places, but not any place
    late = lambda i, w: [w[0], "p6"] if w[0] == "r1:fwd1:7" else w
    check("old: one page late", pages("late", late, True), (True, ""))
    check("new: without a second look it does not count", pages("late new", late, False), (False, "fwd1 1 of 20 turns missing"))
    check("old: one page late, later a wrong one", pages("late wrong", lambda i, w: [w[0], "p3"] if w[0] == "r1:back:4" else late(i, w), True), (False, "back wrong page after turn 4"))
    for i in range(1, 21):      # wherever a stranger turns up on the way back; at back:13 it takes the place of p7, which came too late to be recorded
        check(f"old: one page late, a stranger at back:{i}", pages(f"late zz{i}", lambda n, w: [w[0], "zz"] if w[0] == f"r1:back:{i}" else late(n, w), True),
              (False, "fwd2 wrong page after turn 7") if i == 13 else (False, f"back wrong page after turn {i}"))
    check("old: one page late, then a stranger where the place is certain again", pages("late strange", lambda i, w: [w[0], "zz"] if w[0] == "r1:back:17" else late(i, w), True), (False, "back wrong page after turn 17"))

    # one key lost in fwd1: 13 pages forward, a press that corrects it, 14 back
    def lost(name, sync="ok"):
        d = make(p(name), change={"r1:fwd1:4": dict(settle=-1, main=0, js=0)}); pg = ["r1:open:0 p0"]; pos = 0
        for ph in V.PHASES:
            for i in range(1, 15):
                if (ph, i) == ("fwd1", 4): pg.append(f"r1:fwd1:4 p{pos} p{pos}"); continue
                pos += -1 if ph == "back" else 1; pg.append(f"r1:{ph}:{i} p{pos}")
            if ph == "fwd1" and sync: pos += sync == "ok"; pg.append(f"r1:sync-fwd1:1 p{pos}")
        open(d + "/pages.txt", "w").write("\n".join(pg) + "\n")
        with open(d + "/turns.jsonl", "a") as f: f.write(json.dumps(row("r1:sync-fwd1:1")) + "\n")
        return d
    check("corrected", (V.brief(lost("sync"), ), len(V.Run(p("sync")).values("back", 1, 14))), ("", 14))
    check("not corrected", V.Run(lost("nosync", "")).phases["r1", "back"].why, "started on the wrong page")
    check("the correction was lost, too", V.Run(lost("badsync", "lost")).phases["r1", "back"].why, "started on the wrong page")

    # the other two readers survive what a full /tmp leaves behind
    d = make(p("torn")); s = open(d + "/turns.jsonl").read().splitlines(); s[3] = s[3][:50]; s[9] = '{"label":"r1"}'; s[11] = "[1]"; open(d + "/turns.jsonl", "w").write("\n".join(s))
    for script in ("summarize.py", "compare.py"):      # an empty folder like the recorded kpp-bench-NOT_IN_LIBRARY, and none at all
        for case, want in (("empty", (0, "", True)), ("nowhere", (2, "", False))):
            x = subprocess.run([sys.executable, "-B", os.path.join(HERE, "..", script), p(case)], capture_output=True, text=True)
            check(f"{script} {case}", (x.returncode, x.stderr, "NOT VALID: not a run" in x.stdout), want)
        for case in ("torn", "norecords", "good", "sync"):
            x = subprocess.run([sys.executable, "-B", os.path.join(HERE, "..", script), p(case)], capture_output=True, text=True)
            check(f"{script} {case}", (x.returncode, x.stderr, "NOT VALID" in x.stdout), (0, "", case not in ("good", "sync")))

# the same limits on the Kindle and here
sh = open(os.path.join(HERE, "..", "kpp-bench.sh")).read()
for k in ("MIN_MAIN", "MIN_JS", "MAX_BAD", "MAX_BUSY", "GAP_MIN"): check(k, int(re.search(rf"\b{k}=(\d+)", sh)[1]), getattr(V, k))
for m, (reps, turns) in V.MODES.items(): check(m, f"{m}) MODE={m}; REPS={reps}; TURNS={turns} ;;" in sh, True)

# recorded runs of 18/19.11.2026: first phase that cannot count
KNOWN = {"20261118-124607": "r1:fwd1 3 bad turns of 3", "20261118-171337": "r1:fwd1 2 bad turns of 20", "20261118-172055": "r1:fwd1 7 of 20 turns missing",
         "20261118-213511": "r1:fwd2 other processes used", "20261118-213613": "r1:fwd1 not run", "20261118-213901": "r1:back other processes used",
         "20261118-214008": "r1:fwd1 3 of 20 turns missing", "20261118-215903": "r1:fwd1 other processes used", "20261118-220634": "1 damaged record",
         "20261118-221002": "r1:fwd1 not run", "20261118-223303": "r1:back other processes used", "20261118-223422": "r1:fwd1 2 of 3 turns missing",
         "20261118-225626": "r2:fwd1 other processes used", "20261118-230250": "r1:fwd2 other processes used", "20261118-230400": "r1:fwd1 other processes used",
         "20261118-231205": "r1:back 15 bad turns of 20", "20261119-005525": "r1:back other processes used", "20261119-034640": "r1:fwd1 other processes used",
         "20261119-035202": "r1:fwd1 2 bad turns of 20", "20261119-040817": "r1:fwd1 other processes used", "20261119-042626": "r1:fwd1 2 bad turns of 20",
         "20261119-043833": "r1:fwd1 3 of 20 turns missing", "20261119-051937": "r1:fwd1 2 bad turns of 20", "20261119-052356": "r1:fwd1 1 of 20 turns missing",
         "20261119-062032": "r1:fwd1 3 bad turns of 20", "20261119-062454": "1 damaged record"}
runs = sorted(d for d in glob.glob(os.path.join(sys.argv[1], "kpp-bench-*-202611*")) if os.path.exists(os.path.join(d, "turns.jsonl"))) if len(sys.argv) > 1 else []
old = 0
for d in runs:
    r = V.Run(d); bad = next((x for x in r.phases.values() if not x.valid), None); stamp = d[-15:]
    check("recorded " + stamp, "; ".join(r.problems) or (re.sub(r" \d+ % of a CPU", "", f"{bad.rep}:{bad.name} {bad.why}") if bad else ""), KNOWN.get(stamp, ""))
    rows = [json.loads(l) for l in open(os.path.join(d, "turns.jsonl")) if l.startswith("{") and l.endswith("}}\n") and l.count('"label"') == 1]
    old += not r.valid and 2 * sum(x["main_ticks"] == 0 for x in rows) < len(rows)
# copies of the sound recorded runs with page hashes, spoiled (04:12 review: with one hash for every page a run still passed)
spoiled = 0
with tempfile.TemporaryDirectory() as T:
    for d in runs:
        r = V.Run(d)
        if not r.valid or not r.pages: continue
        turns_, pages_ = open(d + "/turns.jsonl").read(), open(d + "/pages.txt").read(); spoiled += 1
        for name, a, b in (("one hash for all", turns_, re.sub(r"(?m) .*$", " 0123456789af", pages_)), ("no hashes", turns_, ""), ("first page missing", turns_, re.sub(r"(?m)^r1:open:0 .*\n", "", pages_)),
                           ("hashes of two turns swapped", turns_, re.sub(r"(r1:back:7) (\w+)\n(r1:back:8) (\w+)", r"\1 \4\n\3 \2", pages_)),
                           ("NaN", re.sub(r'"wall_ms":[\d.]+', '"wall_ms":NaN', turns_, count=1), pages_), ("Infinity", re.sub(r'"wall_ms":[\d.]+', '"wall_ms":Infinity', turns_, count=1), pages_)):
            c = os.path.join(T, f"{spoiled}-{name}"); os.makedirs(c)
            for f, x in (("turns.jsonl", a), ("pages.txt", b), ("meta.txt", open(d + "/meta.txt").read())): open(os.path.join(c, f), "w").write(x)
            check(f"recorded {d[-15:]}, {name}", out(c)[0], 5)
if runs: print(f"recorded runs: {len(runs)}, not valid {sum(not V.Run(d).valid for d in runs)}; the check ab-run.sh had before let {old} of those pass; {spoiled} sound ones with page hashes also spoiled in six ways")
else: print("SKIPPED: no recorded runs here (KPP_HISTORY), only made-up ones were judged")
print(f"validate.py: {n} checks, {failed} failed"); sys.exit(failed > 0)
