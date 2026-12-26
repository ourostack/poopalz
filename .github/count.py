import collections, datetime, json, re, subprocess, sys
R, archives = sys.argv[1], sys.argv[2:]
def x(*a): return json.loads(subprocess.run(["xcrun", "xcresulttool", "get", "test-results", *a, "--path", R], capture_output=True, text=True).stdout)
cases = []
def walk(n):
    if n.get("nodeType") == "Test Case": cases.append((n["nodeIdentifier"], n.get("result")))
    for c in n.get("children", []): walk(c)
for n in x("tests")["testNodes"]: walk(n)
spans, asked = [], []
for ident, result in cases:
    if "UITests" not in ident and not re.search(r"UI|Feel|Phones", ident): continue
    try: acts = x("activities", "--test-id", ident)
    except Exception: continue
    for run in acts.get("testRuns", []):
        flat = []
        def dig(a, above=""):
            if a.get("startTime"): flat.append(a["startTime"])
            title = a.get("title", "")
            if title.startswith("Synthesize event"): asked.append((a["startTime"], re.split(r"[ '\"]", above)[0]))
            for c in a.get("childActivities", []): dig(c, above if title.startswith(("Wait", "Synth")) else title)
        for a in run.get("activities", []): dig(a)
        if flat: spans.append((min(flat), max(flat) + 1, ident, result))
spans.sort(); asked.sort()
print(collections.Counter(v for _, v in asked).most_common(12))
print(len(cases), "tests,", len(spans), "with times,", sum(s[3] == "Failed" for s in spans), "failed")
table, examples = collections.Counter(), collections.defaultdict(list)
for a in archives:
    out = subprocess.run(["/usr/bin/log", "show", "--archive", a, "--info", "--debug", "--style", "compact", "--predicate", 'process == "backboardd" AND category == "TouchEvents"'], capture_output=True, text=True, env={"TZ": "UTC", "PATH": "/usr/bin:/bin"}).stdout
    kinds = collections.Counter()
    taps, state = collections.OrderedDict(), {}
    last = None
    for line in out.splitlines():
        m = re.match(r"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+) ", line)
        if not m: continue
        t = datetime.datetime.strptime(m[1], "%Y-%m-%d %H:%M:%S.%f").replace(tzinfo=datetime.timezone.utc).timestamp()
        body = line.split("TouchEvents]", 1)[-1].strip()
        kinds[re.sub(r"0x[0-9a-fA-F]+|\d+", "#", body)[:46]] += 1
        s = re.search(r"sender(?:ID:)? ?:?(?:0x)?([0-9A-F]{8,})", body) or re.search(r"name: id:0x([0-9a-f]+)", body)
        if s:
            last = s[1].upper(); tap = taps.setdefault(last, dict(t=t, inits=0, unknown=0, down=0, up=0, touchingGone=0, emptyGone=0, skipped=0, cancel=0))
        if last is None: continue
        tap = taps[last]
        if body.startswith("init:"): tap["inits"] += 1
        if "unknown digitizer" in body: tap["unknown"] += 1
        if "presence: touching" in body: tap["down"] += 1
        if "presence: none" in body: tap["up"] += 1
        if "skipping event" in body: tap["skipped"] += 1
        if "digitizer did disappear" in body: tap["touchingGone" if "touching" in body else "emptyGone"] += 1
        if body.startswith("canceling paths") and "touching" in body: tap["cancel"] += 1
    print("archive", a.split("/")[-1], len(out.splitlines()), "lines,", len(taps), "digitizers")
    if a == archives[0]:
        for k, n in kinds.most_common(25): print("  ", n, k)
    for sender, tap in taps.items():
        where = next(((i, r) for lo, hi, i, r in spans if lo <= tap["t"] <= hi), ("-", "no test"))
        verb = next((v for t, v in reversed(asked) if t <= tap["t"] + 0.05), "?")
        key = (verb, where[1]) + tuple(f"{k}={min(v, 3)}" for k, v in tap.items() if k != "t" and v)
        table[key] += 1
        if len(examples[key]) < 4: examples[key].append((datetime.datetime.fromtimestamp(tap["t"], datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3], where[0][-60:]))
for key, n in table.most_common(): print(n, " ".join(key), examples[key] if n < 40 else "")
