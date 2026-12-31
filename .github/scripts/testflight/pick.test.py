#!/usr/bin/env python3
"""pick.py's rule, on made-up histories."""
import json, pathlib, sys
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import pick, tags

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

# tags.py: a shipped build is recorded even when GitHub refuses its tag.
def deployment(sha, build, state):
    return {"description": build, "commit": {"oid": sha}, "latestStatus": {"state": state}}

history = [deployment("e", "Build 88", "FAILURE"), deployment("d", "Build 87", "INACTIVE"),
           deployment("c", "Build 86", "SUCCESS"), deployment("b", "Not a build", "SUCCESS")]
assert tags.missing(history, {"testflight/86"}) == {"testflight/87": "d"}, tags.missing(history, {"testflight/86"})

pages = [{"nodes": [{"description": "Build 87"}], "pageInfo": {"hasNextPage": True, "endCursor": "next"}},
         {"nodes": [{"description": "Build 86"}], "pageInfo": {"hasNextPage": False, "endCursor": None}}]
requests = []
def page(*args):
    requests.append(args)
    return json.dumps({"data": {"repository": {"deployments": pages[len(requests) - 1]}}})
tags.run, original_run = page, tags.run
assert [d["description"] for d in tags.shipped("ourostack", "poopalz")] == ["Build 87", "Build 86"]
assert "cursor=next" in requests[1]
tags.run = original_run

legacy = [{"oid": "d", "status": {"context": {"state": "SUCCESS", "description": "Build 87 is on TestFlight"}}},
          {"oid": "c", "status": {"context": {"state": "SUCCESS", "description": "Build 86 is on TestFlight"}}},
          {"oid": "e", "status": {"context": {"state": "FAILURE", "description": "Build 88 is on TestFlight"}}}]
assert tags.legacy(legacy) == [{"description": "Build 86", "oid": "c"}, {"description": "Build 87", "oid": "d"}], tags.legacy(legacy)
assert tags.missing(tags.include_legacy([], legacy), set()) == {"testflight/86": "c", "testflight/87": "d"}

testflight = (here / "../../workflows/testflight.yml").read_text()
assert 'environment:"testflight-builds"' in testflight and "deployments: write" in testflight
assert "tags.py \"$GITHUB_REPOSITORY\" --migrate" in testflight
released_app = (here / "../../workflows/released-app.yml").read_text()
assert "python3 -I .github/scripts/testflight/tags.py" in released_app
assert "git ls-remote --tags origin" not in released_app
assert "statuses: read" in released_app
assert "GH_TOKEN: ${{ github.token }}" in released_app
see_it_working = (here / "../../workflows/see-it-working.yml").read_text()
assert "deployments:testflight-builds" in see_it_working
assert "deployments: read" in see_it_working
print("ok   shipped deployments recover missing tags and feed both readers")
