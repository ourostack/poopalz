#!/usr/bin/env python3
"""pick.py's rule, on made-up histories; and that every change a tour could see starts one."""
import pathlib, re, subprocess, sys
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import pick, tags

# Oldest first: each commit and what it changed. "old" is the last build.
HISTORY = [("old", []), ("a", ["Poopalz/A.swift"]), ("b", ["sites/x.html"]), ("c", ["PoopalzWidgets/W.swift"]), ("d", ["PoopalzTests/T.swift"]), ("e", ["PoopalzUITests/U.swift"])]
names = [n for n, _ in HISTORY]
def changed(x, y):
    i, j = sorted((names.index(x), names.index(y)))
    return [p for _, paths in HISTORY[i + 1:j + 1] for p in paths]
def runs(text): return [{"sha": r.rstrip("!~"), "passed": r[-1] not in "!~", "again": r[-1] == "~", "url": "u"} for r in text.split()]
def check(what, want, ci, tours, upto="d", last="old", says="", tried={}):
    """ci and tours: finished runs, newest first; ! is a failure, ~ one running again."""
    commits = names[names.index(last) + 1:names.index(upto) + 1][::-1]
    got, why = pick.choose(commits, last, runs(ci), runs(tours), changed, lambda sha: tried.get(sha, 0))
    assert got == want and says in why, f"{what}: wanted {want} ({says}), got {got} ({why})"
    print("ok  ", what)

check("both passed on the newest commit", "d", "d", "d")
check("CI passed, no tour yet: wait", None, "a", "", upto="a")
check("the tour passed, no CI yet: wait", None, "", "a", upto="a")
check("the tour ran before a site change, CI after it: same app", "b", "b", "a", upto="b")
check("the tour ran after a site change, CI before it: same app", "b", "a", "b", upto="b")
check("a widget change needs its own tour, and the commit before it still goes", "b", "d c a", "a")
check("an unfinished tour doesn't block a later commit", "c", "c a", "c", upto="c")
check("a tour of the last build says nothing about a new one", None, "a", "old", upto="a")
check("a unit test change needs no tour of its own", "d", "d", "c")
check("CI passed before a UI test change, the tour after it: same app", "e", "d", "e", upto="e")
check("a changed test that fails stops its own commit, not the one before it", "d", "e! d", "d", upto="e")
check("and a tour it fails stops the app it ran on", None, "e d", "e! d", upto="e", says="failed on e")
check("only tests changed since the last build: no build", None, "e", "e", upto="e", last="c")
check("a failed tour stops the build and is named", None, "a", "a!", upto="a", says="failed on a")
check("an old pass doesn't hide a newer failure of the same app", None, "b a", "b! a", upto="b", says="failed on b")
check("a newer pass clears an old failure of the same app", "b", "b", "b a!", upto="b")
check("a tour that failed and is running again: wait, whatever an older one said", None, "b a", "b~ a", upto="b", says="running again on b")
check("a publish that failed once is tried again", "a", "a", "a", upto="a", tried={"a": 1})
check("and after the second time it waits", None, "a", "a", upto="a", tried={"a": 2}, says="twice")
check("for a later commit, which starts afresh", "b", "b a", "b", upto="b", tried={"a": 2})
check("a failed CI run stops its own commit, not the one before it", "a", "b! a", "a", upto="b")
check("only a site changed since the last build: no build", None, "b", "a", upto="b", last="a")
check("nothing since the last build", None, "d", "d", last="d")

# tags.py: a build GitHub wouldn't let the workflow tag.
def commit(sha, state=None, text=""): return {"oid": sha, "status": state and {"context": {"state": state, "description": text}}}
history = [commit("e", "PENDING", "Publishing to TestFlight"), commit("d", "SUCCESS", "Build 33 is on TestFlight"), commit("c"),
           commit("b", "FAILURE", "Publishing to TestFlight: failure"), commit("a", "SUCCESS", "Build 32 is on TestFlight"), {"oid": "z", "status": {"context": None}}]
assert tags.missing(history, {"testflight/32"}) == {"testflight/33": "d"}, tags.missing(history, {"testflight/32"})
words = (here / "../../workflows/testflight.yml").read_text()
assert 'Build $BUILD is on TestFlight' in words, "testflight.yml's status and tags.py must use the same words"
print("ok   a build with no tag is found by its status, and only that one")

# duo-tour.yml's push paths against NOT_ON_SCREEN, for every file here. In a path list the last pattern that matches wins.
workflow = (here / "../../workflows/duo-tour.yml").read_text()
paths = re.findall(r"^      - ['\"]?([^'\"\n]+)", workflow.split("  push:")[1].split("\npermissions:")[0], re.M)
def rx(p): return re.compile("^" + re.escape(p).replace(r"\*\*/", "(.*/)?").replace(r"\*\*", ".*").replace(r"\*", "[^/]*") + "$")
def tours(f):
    on = False
    for p in paths:
        if rx(p.lstrip("!")).match(f): on = not p.startswith("!")
    return on
files = subprocess.run(["git", "ls-files"], capture_output=True, text=True, check=True, cwd=here / "../../..").stdout.split("\n")[:-1]
missed = [f for f in files if not pick.NOT_ON_SCREEN.match(f) and not tours(f)]
extra = [f for f in files if pick.NOT_ON_SCREEN.match(f) and tours(f) and not f.startswith(".github/")]
assert files and not missed and not extra, f"no tour starts for {missed[:5]}; a tour starts for nothing on {extra[:5]}"
print("ok   every file that can change the screen starts a tour, of", len(files))
