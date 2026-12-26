import collections, datetime, json, re, statistics, subprocess, sys
R, archives = sys.argv[1], sys.argv[2:]
def x(*a): return json.loads(subprocess.run(["xcrun", "xcresulttool", "get", "test-results", *a, "--path", R], capture_output=True, text=True).stdout)
cases = []
def walk(n):
    if n.get("nodeType") == "Test Case": cases.append((n["nodeIdentifier"], n.get("result")))
    for c in n.get("children", []): walk(c)
for n in x("tests")["testNodes"]: walk(n)
goes = []
for ident, result in cases:
    if not re.search(r"UI|Feel|Phones", ident): continue
    try: acts = x("activities", "--test-id", ident)
    except Exception: continue
    for run in acts.get("testRuns", []):
        at, sent = [], []
        def dig(a, above=""):
            title = a.get("title", "")
            if a.get("startTime"):
                at.append(a["startTime"])
                if title.startswith("Synthesize event"): sent.append((a["startTime"], above[:60]))
            for c in a.get("childActivities", []): dig(c, above if title.startswith(("Wait", "Synth")) else title)
        for a in run.get("activities", []): dig(a)
        if at: goes.append((min(at), max(at) + 1, ident, result, sorted(sent)))
goes.sort()
screens = collections.OrderedDict()
for a in archives:
    out = subprocess.run(["/usr/bin/log", "show", "--archive", a, "--info", "--debug", "--style", "compact", "--predicate", 'process == "backboardd" AND category == "TouchEvents"'], capture_output=True, text=True, env={"TZ": "UTC", "PATH": "/usr/bin:/bin"}).stdout
    print("pair log lines", len(out.splitlines()))
    for line in out.splitlines():
        w = re.match(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+", line)
        s = re.search(r"sender(?:ID:)? ?(?:0x)?([0-9A-Fa-f]{8,})", line)
        if s and w:
            t = datetime.datetime.strptime(w[0], "%Y-%m-%d %H:%M:%S.%f").replace(tzinfo=datetime.timezone.utc).timestamp()
            c = screens.setdefault(s[1].upper(), dict(t=t, landed=False, cancelled=False))
            if "did disappear" in line and re.search(r"contacts: \[pathIndex.*touching", line): c["cancelled"] = True
        elif screens and "presence: touching" in line: screens[next(reversed(screens))]["landed"] = True
table, same, differ, offs = collections.Counter(), 0, [], []
for lo, hi, ident, result, sent in goes:
    mine = [c for c in screens.values() if lo - 1 <= c["t"] <= hi + 1]
    if not sent and not mine: continue
    if len(sent) != len(mine): differ.append((ident[-45:], result, len(sent), len(mine))); continue
    same += 1
    for (t, words), c in zip(sent, mine):
        offs.append(c["t"] - t)
        kind = "cancelled" if c["cancelled"] else "landed" if c["landed"] else "empty"
        verb = re.split(r"[ '\"]", words)[0]
        table[(verb, kind, result)] += 1
        if (kind != "landed") != (verb == "Type"): print("pair odd", kind, result, ident[-45:], "|", words, "| off %.2f" % (c["t"] - t))
print("pair goes with equal counts", same, "different", differ)
if offs: print("pair offsets min/median/max %.2f %.2f %.2f" % (min(offs), statistics.median(offs), max(offs)))
for k, n in table.most_common(): print("pair", n, *k)
