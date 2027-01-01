#!/usr/bin/env python3
"""pick.py's rule, on made-up histories."""
import os, pathlib, subprocess, sys, tempfile
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import pick

# Oldest first: each commit and what it changed. "old" is the last build.
HISTORY = [("old", []), ("a", ["Poopalz/A.swift"]), ("b", ["sites/x.html"]), ("c", ["PoopalzWidgets/W.swift"]), ("d", ["PoopalzTests/T.swift"]), ("e", ["PoopalzUITests/U.swift"])]
names = [n for n, _ in HISTORY]
def changed(x, y):
    i, j = sorted((names.index(x), names.index(y)))
    return [p for _, paths in HISTORY[i + 1:j + 1] for p in paths]
def runs(text): return [{"sha": r.rstrip("!~+"), "felt": r[-1] == "+", "passed": r[-1] not in "!~", "again": r[-1] == "~", "url": "u"} for r in text.split()]
def check(what, want, ci, tours, upto="d", last="old", says="", tried={}):
    """ci and tours: finished runs, newest first; ! is a failure, ~ one running again, + a CI run with Ouro Feel on a shut Duo."""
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
check("a failed CI run is named", None, "a!", "a", upto="a", says="CI run](u) failed on a")
check("so are both when both failed", None, "a!", "a!", upto="a", says="Duo tour](u) failed on a, where the app is as it is now, and the [CI run](u) failed on a")
check("a site change's run that left the phones out counts by the app under it", "b", "a", "a", upto="b")
check("a failed CI run stops its own commit, not the one before it", "a", "b! a", "a", upto="b")
check("only a site changed since the last build: no build", None, "b", "a", upto="b", last="a")
check("of two commits with the same app, the one with Ouro Feel on a shut Duo goes", "a", "a+", "a", upto="b", says="For a")
check("but not once publishing it has failed, as the fix may be in the later one", "b", "a+", "a", upto="b", tried={"a": 1})
check("and never an older app", "c", "c a+", "c a", upto="c")
check("nothing since the last build", None, "d", "d", last="d")

# tags.py: build 10 is out, and GitHub wouldn't let the workflow tag it.
with tempfile.TemporaryDirectory() as tmp:
    def sh(*args, at="origin"): return subprocess.run(args, cwd=pathlib.Path(tmp, at), env=env, check=True, capture_output=True, text=True).stdout.strip()
    env = {**os.environ, "PATH": f"{tmp}:{os.environ['PATH']}", **{f"GIT_{who}_{what}": "a@b.c" for who in ("AUTHOR", "COMMITTER") for what in ("NAME", "EMAIL")}}
    pathlib.Path(tmp, "origin").mkdir()
    sh("git", "init", "-q", "-b", "main")
    for name in ("nine", "ten", "later"): sh("git", "commit", "-q", "--allow-empty", "-m", name)
    sh("git", "tag", "testflight/9", "main~2")
    ten = sh("git", "rev-parse", "main~1")
    gh = pathlib.Path(tmp, "gh")
    gh.write_text(f"#!/bin/sh\necho {ten} testflight/10\necho {ten} something else\n")
    gh.chmod(0o755)
    for at, depth in (("shallow", ["--depth", "1"]), ("full", [])): sh("git", "clone", "-q", *depth, f"file://{tmp}/origin", at, at=".")
    def tags(at, *wanted): return sh(sys.executable, here / "tags.py", "o/r", *wanted, at=at)
    assert tags("shallow", "newest") == "testflight/10" and sh("git", "log", "-1", "--format=%s", "testflight/10", at="shallow") == "ten"
    assert tags("shallow", "testflight/9") == "testflight/9"
    tags("full")
    assert sh("git", "describe", "--tags", "--abbrev=0", at="full") == "testflight/10" and sh("git", "rev-list", "--count", "main", at="full") == "3"
workflows = {p.name: p.read_text() for p in (here / "../../workflows").glob("*.yml")}
alone = [name for name, text in workflows.items() if "ls-remote --tags" in text or "tags:testflight/" in text]
assert not alone, f"GitHub's tags leave builds out, so go by tags.py: {alone}"
print("ok   a build GitHub wouldn't tag is found, and is the newest")
