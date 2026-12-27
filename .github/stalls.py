import json, re, subprocess
from pathlib import Path

def tool(*a):
    r = subprocess.run(a, capture_output=True); return r.stdout.decode("utf8", "replace")

def steps(node, into):
    for s in node:
        if s.get("startTime"): into.append((s["startTime"], s.get("title", "")))
        steps(s.get("childActivities", []), into)

def section(dump, name):
    """The part of a spindump about one process."""
    m = re.search(r"^Process: +%s \[.*?(?=^Process: |\Z)" % re.escape(name), dump, re.S | re.M)
    return m[0] if m else ""

def threads(sec): return re.split(r"(?=^  Thread 0x)", sec, flags=re.M)[1:]

for bundle in sorted(Path("r").rglob("*.xcresult")):
    summary = tool("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle))
    print("\n######", bundle)
    try: summary = json.loads(summary)
    except ValueError: print("can't read it"); continue
    failures = summary.get("testFailures", [])
    print("failures:", [(f["testIdentifierString"], f["failureText"][:90]) for f in failures])
    diag = Path("d") / str(bundle).replace("/", "_"); diag.mkdir(parents=True, exist_ok=True)
    tool("xcrun", "xcresulttool", "export", "diagnostics", "--path", str(bundle), "--output-path", str(diag))
    for f in sorted(diag.rglob("*")):
        if f.is_file() and re.search(r"StandardOutput|stdout|stderr", f.name):
            t = f.read_bytes().decode("utf8", "replace"); L = t.splitlines()
            print("  app/test output file:", f.name, "bytes", len(t), "lines", len(L))
            if failures:
                kinds = {}
                for l in L:
                    k = re.sub(r"0x[0-9a-f]+|\d+", "N", l)[:110]; kinds[k] = kinds.get(k, 0) + 1
                for k, c in sorted(kinds.items(), key=lambda x: -x[1])[:12]: print("     ", c, k)
    for f in {f["testIdentifierString"] for f in failures}:
        at = Path("at") / (str(bundle) + f).replace("/", "_"); at.mkdir(parents=True, exist_ok=True)
        tool("xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle), "--test-id", f, "--output-path", str(at))
        acts = []
        try:
            for run in json.loads(tool("xcrun", "xcresulttool", "get", "test-results", "activities", "--path", str(bundle), "--test-id", f)).get("testRuns", []): steps(run.get("activities", []), acts)
        except ValueError: pass
        acts.sort(); print("  ==", f, "last steps before it gave up:")
        cut = next((i for i, a in enumerate(acts) if "Timed out while evaluating" in a[1]), len(acts))
        prev = None
        for a in acts[max(0, cut - 9):cut + 1]:
            print("     ", "+%.1f" % (a[0] - prev) if prev else "", a[1][:110]); prev = a[0]
        try: names = [x for m in json.loads((at / "manifest.json").read_text()) for x in m["attachments"]]
        except OSError: names = []
        dumps = [x for x in names if "pindump" in x["suggestedHumanReadableName"]]
        print("    spindumps:", len(dumps))
        for x in dumps:
            d = (at / x["exportedFileName"]).read_bytes()
            if d[:2] == b"\x1f\x8b":
                import gzip; d = gzip.decompress(d)
            d = d.decode("utf8", "replace")
            print("    taken", re.search(r"^Date/Time: +(.*)", d, re.M)[1], "| app up", (re.search(r"^Time Since Fork: +(\S+)", d, re.M) or [0, "?"])[1])
            app = section(d, "Poopalz"); main = next((t for t in threads(app) if "com.apple.main-thread" in t), "")
            head = main.splitlines()[0].strip() if main else "no main thread"
            print("    main:", head[:200])
            tot = int((re.search(r"(\d+) samples", head) or [0, 0])[1])
            def under(word):
                """Samples in the outermost frames that name `word`, not counting a frame inside another."""
                n, skip = 0, None
                for l in main.splitlines()[1:]:
                    m = re.match(r"( *)\*?(\d+) +(.*)", l)
                    if not m: continue
                    depth = len(m[1])
                    if skip is not None and depth > skip: continue
                    skip = None
                    if word in m[3]: n += int(m[2]); skip = depth
                return n
            for w in ("XCTAutomationSupport", "writev", "spec_write", "lck_mtx_sleep", "OuroUI", "SwiftUI", "Poopalz.debug.dylib", "krwlock", "(running)"):
                print("      %-22s %d of %d" % (w, under(w), tot))
            own = sorted({re.sub(r"\s+", " ", l.strip())[:150] for l in main.splitlines() if "Poopalz.debug.dylib" in l and "$main" not in l and "__debug_main" not in l})
            print("      Poopalz's own frames other than main:", own[:8])
            for t in threads(app):
                if t is main: continue
                if "writev" in t or "Poopalz.debug" in t: print("      other thread:", t.splitlines()[0].strip()[:150], "writev" if "writev" in t else "", [re.sub(r"\s+", " ", l.strip())[:110] for l in t.splitlines() if "Poopalz.debug" in l][:3])
            busy = []
            for sec in re.split(r"(?=^Process: )", d, flags=re.M)[1:]:
                c = re.search(r"^CPU Time: +<?([\d.]+)s", sec, re.M); n = re.match(r"Process: +(.*)", sec)[1]
                if c: busy.append((float(c[1]), n[:44]))
                if n.split(" [")[0] in ("xcodebuild", "testmanagerd", "SimLaunchHost", "SimulatorTrampoline", "logd", "diagnosticd") or n.startswith(("SimLaunch", "PoopalzUITests")):
                    w = [t.splitlines()[0].strip()[:120] for t in threads(sec) if re.search(r"writev|spec_write|spec_read|ttread|\bread \+", t)]
                    if w: print("      waiting on a file or terminal in", n, len(w), w[:3])
            writers = [re.match(r"Process: +(.*)", s)[1] for s in re.split(r"(?=^Process: )", d, flags=re.M)[1:] if "spec_write" in s]
            print("      every process stuck writing to a terminal:", writers[:20])
            print("      busiest:", [("%.2f" % c, n) for c, n in sorted(busy, reverse=True)[:6]])
