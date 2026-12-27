import collections, datetime, gzip, json, re, subprocess
from pathlib import Path
def tool(*a): return subprocess.run(a, capture_output=True).stdout.decode("utf8", "replace")
def steps(ns, into):
    for s in ns:
        if s.get("startTime"): into.append((s["startTime"], s.get("title", "")))
        steps(s.get("childActivities", []), into)
hms = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime("%H:%M:%S")
for b in sorted(Path("r").rglob("*.xcresult")):
    print("\n######", b)
    try: s = json.loads(tool("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(b)))
    except ValueError: print("can't read it"); continue
    print(s.get("result"), "passed", s.get("passedTests"), "failed", s.get("failedTests"), "took %.0f s" % ((s.get("finishTime") or 0) - (s.get("startTime") or 0)))
    d = Path("d") / str(b).replace("/", "_"); d.mkdir(parents=True, exist_ok=True)
    tool("xcrun", "xcresulttool", "export", "diagnostics", "--path", str(b), "--output-path", str(d))
    per = collections.Counter(); size = 0
    logs = [f for f in d.rglob("*com.poopalz.app*") if f.is_file()]
    for f in logs:
        now = None
        for l in f.read_bytes().split(b"\n"):
            size += len(l) + 1
            m = re.match(rb"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\.\d+([+-]\d{4})", l)
            if m: now = int(datetime.datetime.strptime((m[1] + m[2]).decode(), "%Y-%m-%d %H:%M:%S%z").timestamp())
            if now: per[now] += len(l) + 1
    print("app output files", len(logs), "MB %.1f" % (size / 1e6))
    if per:
        v = sorted(per.values()); print("KB in a second that printed: median %.0f, 90th %.0f, most %.0f" % (v[len(v)//2]/1e3, v[int(len(v)*.9)]/1e3, v[-1]/1e3))
    for f in {x["testIdentifierString"] for x in s.get("testFailures", [])}:
        acts = []
        for run in json.loads(tool("xcrun", "xcresulttool", "get", "test-results", "activities", "--path", str(b), "--test-id", f)).get("testRuns", []): steps(run.get("activities", []), acts)
        acts.sort(); cut = next((i for i, a in enumerate(acts) if "Timed out while evaluating" in a[1]), None)
        if cut is None: continue
        end = acts[cut][0]; start = max((acts[i][0] for i in range(1, cut + 1) if acts[i][0] - acts[i-1][0] > 30), default=end)
        big = max(range(1, cut + 1), key=lambda i: acts[i][0] - acts[i-1][0]); start = acts[big-1][0]
        print("==", f, "longest wait", hms(start), "to", hms(acts[big][0]), "after:", acts[big-1][1][:70], "| gave up", hms(end))
        t0 = int(start) - 60
        print("   KB printed per 10 s, from a minute before:", " ".join("%s=%.0f" % (hms(t), sum(per[t+i] for i in range(10))/1e3) for t in range(t0, int(end) + 40, 10)))
        at = Path("at") / (str(b) + f).replace("/", "_"); at.mkdir(parents=True, exist_ok=True)
        tool("xcrun", "xcresulttool", "export", "attachments", "--path", str(b), "--test-id", f, "--output-path", str(at))
        try: names = [x for m in json.loads((at / "manifest.json").read_text()) for x in m["attachments"] if "pindump" in x["suggestedHumanReadableName"]]
        except OSError: names = []
        for x in names:
            t = (at / x["exportedFileName"]).read_bytes()
            if t[:2] == b"\x1f\x8b": t = gzip.decompress(t)
            t = t.decode("utf8", "replace")
            print("   DUMP", re.search(r"^Date/Time: +(.*)", t, re.M)[1], (re.search(r"^Duration: +(.*)", t, re.M) or [0, "?"])[1])
            secs = re.split(r"(?=^Process: )", t, flags=re.M)[1:]
            cpu = [(float(c[1]), re.match(r"Process: +(.*)", q)[1][:36]) for q in secs if (c := re.search(r"^CPU Time: +<?([\d.]+)s", q, re.M))]
            print("     cpu total %.2f s; top" % sum(c for c, _ in cpu), sorted(cpu, reverse=True)[:7], "| xcodebuild", [c for c in cpu if c[1].startswith("xcodebuild")])
            for q in secs:
                if not q.startswith("Process:") or not re.match(r"Process: +xcodebuild", q): continue
                for th in re.split(r"(?=^  Thread 0x)", q, flags=re.M)[1:]:
                    L = th.splitlines(); c = collections.Counter()
                    if "main-thread" not in L[0] and "NSFileHandle" not in L[0]: continue
                    prev = []
                    for i, l in enumerate(L[1:], 1):
                        m = re.match(r"( *)\*?(\d+) +(.*)", l)
                        n = re.match(r"( *)\*?(\d+) +", L[i+1]) if i + 1 < len(L) else None
                        if m and (not n or len(n[1]) <= len(m[1])):
                            k = "running" if "(running)" in l else "runnable" if "(runnable)" in l else "blocked"
                            c[k] += int(m[2]); prev.append((k, int(m[2]), re.search(r"\[[^\]]*\] *(.*)$", l)[1] if "[" in l else ""))
                    print("     ", L[0].strip()[:190]); print("       leaves", dict(c), "ranges", prev[:12])
                    print("\n".join("       | " + re.sub(r"\s+\[0x.*", "", l)[:150] for l in L[1:34]))
