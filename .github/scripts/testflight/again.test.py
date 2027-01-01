#!/usr/bin/env python3
"""again.py's rule, replayed on the tours that failed on main from 25 to 26 December 2026 (#264), in their logs' own words."""
import pathlib, sys
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import again, pick, untested

T = "/x/DuoUITests.swift:325: error: -[PoopalzUITests.DuoUITests testARealDuoThroughEveryPose] : "
def machine(why): return f"{T}{why}\n##[error]Poopalz on an iPhone Duo: {why} The runner failed, not the app; rerun it on a fresh runner (#74).\n"
def silent(what): return f'{T}failed - The posture driver did not answer "{what}" within 90 seconds.\n{T}failed: caught error: "The posture driver did not answer "{what}" within 90 seconds."\n'
QUERY = machine("Failed to get matching snapshots: Timed out while evaluating UI query.")
PRESS = (f'{T}XCTAssertEqual failed: ("failed: could not press Open") is not equal to ("ok") - The posture driver could not do "Open".\n'
         f"{T}XCTAssertTrue failed - open wide, the Duo should be a book\n{T}Failed to get matching snapshots: Timed out while evaluating UI query.\n")
LIMIT = ("", True)
def failed(log): return log, None

# Each run's failed tries, oldest first. All but the last two went on to pass, or were never tried again.
REPLAY = {
    51839168514: ([failed(silent("Open")), failed(PRESS)], ["mac", "mac"]),
    51903223415: ([failed(machine("Failed to get background assertion for target app with pid 13752: Timed out while acquiring background assertion."))], ["mac"]),
    51937590434: ([failed(silent("Partially Open"))], ["mac"]),
    51956843396: ([failed(QUERY), LIMIT], ["unknown", "unknown"]),
    52012411194: ([failed(silent("Partially Open"))], ["mac"]),
    51895136189: ([failed(QUERY)], ["unknown"]),
    52004867344: ([failed(machine("Failed to launch com.poopalz.app: Timed out attempting to launch app.")),
                   failed("##[error]Device Hub could not stand the Duo in the pose: closed\n##[error]Poopalz on an iPhone Duo: never finished bootstrapping. The runner failed, not the app; rerun it on a fresh runner (#74).\n")], ["mac", "mac"]),
}
for run, (tries, want) in REPLAY.items():
    got = [again.cause(*t)[0] for t in tries]
    assert got == want, (run, got)
    for n in range(1, len(got) + 1): assert again.decide(got[:n], newer=False) == (True, False), (run, n)
    print("ok   goes again after each failed try:", run)

def check(what, want, got): assert got == want, f"{what}: wanted {want}, got {got}"; print("ok  ", what)
fault = f"{T}XCTAssertTrue failed - the wheel should keep your pick\n"
check("a failed assertion is the app's", "app", again.cause(*failed(fault))[0])
check("so is a hang, even if the hinge failed after it", "app", again.cause(*failed(f"{T}process main thread busy for 30.0s\n" + silent("Open")))[0])
check("another test's failure beside the hinge's still counts", "app", again.cause(*failed(silent("Open") + fault.replace("testAReal", "testB")))[0])
check("a failure with no words of its own is the app's", "app", again.cause(*failed(""))[0])
check("a tour somebody stopped", "stopped", again.cause("", False)[0])
check("the first failure gets one free go, whatever it was", (True, False), again.decide(["app"], False))
check("a fault found twice stops, and somebody hears", (False, True), again.decide(["app", "app"], False))
check("a fault after the Mac's own failure stops too", (False, True), again.decide(["mac", "app"], False))
check("after three somebody hears, and it keeps trying", (True, True), again.decide(["mac", "unknown", "mac"], False))
check("a try that somebody can explain starts the count again", (True, True), again.decide(["unknown"] * 4 + ["mac"], False))
check("five unexplained in a row stop: the app may hang", (False, True), again.decide(["unknown"] * 5, False))
check("a newer app gets the tour instead", (False, False), again.decide(["mac", "mac", "mac"], True))
check("a stopped tour stays stopped", (False, False), again.decide(["stopped"], False))

# pick.verdict: what one CI run says.
def job(name, conclusion, status="completed"): return {"name": name, "conclusion": conclusion, "status": status}
def run_of(app="success", tour="success", site="success"):
    return [job(pick.PHONE, app), job("Sites", site), job("Duo tour / Duo tour scripts", tour), job("Duo tour / Duo tour / Poopalz on an iPhone Duo", tour)]
both = lambda jobs, done=True: (pick.verdict(jobs, False, done), pick.verdict(jobs, True, done))
check("both passed", ("passed", "passed"), both(run_of()))
check("a tour that failed says nothing against the app tests", ("passed", "failed"), both(run_of(tour="failure")))
check("a run that left the phones out has tested nothing", (None, None), both([job(pick.PHONE, "skipped"), job("Sites", "success"), job("Duo tour", "skipped")]))
check("nor has one that was replaced in the queue", (None, None), both([]))
check("nor one that was stopped", (None, None), both(run_of(app="cancelled", tour="cancelled")))
check("a site that fails still counts against its CI run", ("failed", "passed"), both(run_of(site="failure")))
check("a tour that is running again", ("running", "running"), both([job(pick.PHONE, "success"), job("Duo tour / x", None, "in_progress")], done=False))
check("nothing has passed until the whole run has: GitHub may not list the next job yet", ("running", "running"), both([job(pick.PHONE, "success"), job("Duo tour / Duo tour scripts", "success")], done=False))
check("a running run that left the phones out still says nothing about them", None, pick.verdict([job(pick.PHONE, "skipped")], False, False))
check("the tour's scripts aren't the tour", None, pick.verdict([job("Duo tour / Duo tour scripts", "success")], True))
check("but when they fail, there is no tour", "failed", pick.verdict([job("Duo tour / Duo tour scripts", "failure"), job("Duo tour / Duo tour", "skipped")], True))
check("the job that decides what runs isn't one of the tests", ("passed", "passed"), both(run_of() + [job(pick.ASKS, "failure")]))

# pick.settled: a phone GitHub never gave a Mac, and the fresh Mac that took its place.
duo = "Ouro Feel, shut Duo / Poopalz Duo on iPhone Duo"
def with_duo(first, fresh, steps=()): return pick.settled(run_of() + [{**job(duo, first), "steps": list(steps)}, job(duo + ", on a fresh runner", fresh)])
says = lambda jobs: (pick.verdict(jobs, False), pick.felt(jobs))
check("a phone that never got a Mac and passed on a fresh one has passed", ("passed", True), says(with_duo("cancelled", "success")))
check("one that failed on the fresh Mac has failed", ("failed", False), says(with_duo("cancelled", "failure")))
check("and one the fresh Mac never tested hasn't passed", (None, False), says(with_duo("cancelled", "skipped")))
check("nor has one that was stopped while it ran", (None, False), says(with_duo("cancelled", "success", steps=[{}])))

# again.holds_up: the run of f2598151 on 31 December 2026, which had failed and kept main's next run waiting for two hours (#568).
FEEL = "Ouro Feel / Poopalz on iPhone 17"
def holds(jobs, newer=(untested.PHONES, untested.TOUR)): return again.holds_up(jobs, lambda half: half in newer)
def waits(**ends): return run_of(**ends) + [job(FEEL, None, "queued")]
check("a run that failed and only waits for Macs stops for a newer one", True, holds(waits(site="failure", app="failure")))
# af11a191 on 1 January 2027: PoopalzCore failed at 06:02 UTC, and the app tests kept the next run waiting until 07:36.
check("so does one whose app tests are still at work", True, holds([job("PoopalzCore", "failure"), job(pick.PHONE, None, "in_progress"), job("Duo tour", "skipped")]))
check("one that hasn't failed doesn't", False, holds(waits()))
check("nor one whose tour failed: its app tests can still count", False, holds(waits(tour="failure")))
check("nor one whose tour has its Mac", False, holds(waits(site="failure") + [job("Duo tour / Duo tour / x", None, "in_progress")]))
check("nor one that has finished", False, holds(run_of(site="failure")))
check("nor when the newer commit leaves the phones to it", False, holds(waits(site="failure"), [untested.TOUR]))
half_done = [job(pick.PHONE, None, "queued"), job("Sites", "failure"), job("Duo tour / Duo tour / Poopalz on an iPhone Duo", None, "queued")]
check("nor when it leaves the tour to it", False, holds(half_done, [untested.PHONES]))
check("but a tour that has passed isn't lost", True, holds(waits(site="failure"), [untested.PHONES]))
check("and one that was left out has nothing to lose", True, holds(waits(site="failure", tour="skipped"), [untested.PHONES]))
check("a run without the phones is left alone", False, holds([job(pick.PHONE, "skipped"), job("Sites", "failure"), job("Workers", None, "queued")]))

# again.ahead: which run it stops.
def stops(**was):
    old = {"id": 1, "head_sha": "a" * 40, "status": "queued", "run_attempt": 1, "event": "push", "html_url": "u", **was}
    real, said = (pick.runs_on_main, pick.git, pick.api, again.gh, again.newer), []
    pick.runs_on_main = lambda *_: [{**old, "id": 2, "status": "pending", "event": "push", "run_attempt": 1}, old]
    pick.git, pick.api, again.newer = lambda *_: [], lambda _: {"jobs": waits(site="failure")}, lambda *_: True
    again.gh = lambda *args: said.append(args[:3]) or "stopped"
    try: again.ahead("o/r")
    finally: pick.runs_on_main, pick.git, pick.api, again.gh, again.newer = real
    return said
check("the failed run ahead is stopped, by its own number", [("run", "cancel", "1")], stops())
check("one started by hand isn't", [], stops(event="workflow_dispatch"))
check("nor one that is going again, which queues apart", [], stops(run_attempt=2))

# untested.py: which pushes to main need the phones.
def ran(*shas): return [{"sha": s.rstrip("!"), "passed": s[-1] != "!", "again": False, "url": "u"} for s in shas]
def ask(tested, half=untested.PHONES, **changed): return untested.needed(ran(*tested), lambda sha: changed[sha], half)[0]
check("a site change on a tested app takes no Mac", "no", ask(["a"], a=["sites/com/index.html", ".github/ouro-hx-installed.json"]))
check("nor when the app failed: running it again is again.py's to say", "no", ask(["a!"], a=["README.md"]))
check("after a failure, a change that could be its fix does", "yes", ask(["a!"], a=["sites/com/index.html"]))
check("and so does one to the list a test reads, though it's a .md", "yes", ask(["a!"], a=["pages/on-the-phone.md"]))
check("which can't fix the tour", "no", ask(["a!"], untested.TOUR, a=["pages/on-the-phone.md"]))
check("and so does one to the tour's own scripts, for the tour", "yes", ask(["a!"], untested.TOUR, a=[".github/scripts/duo/pose.sh"]))
check("which a site can't fix", "no", ask(["a!"], untested.TOUR, a=["sites/com/index.html", "distribution/x.json"]))
check("nor can the pages the iPhone app doesn't draw yet", "no", ask(["a!"], untested.TOUR, a=["pages/look.sh", "Packages/PoopalzPages/Package.swift"]))
check("but the rules those pages share with it can", "yes", ask(["a!"], untested.TOUR, a=["pages/look.sh", "Packages/PoopalzCore/Sources/PoopalzRules/Feed.swift"]))
check("a site change on an app nobody tested does", "yes", ask(["a"], a=["Poopalz/B.swift", "sites/com/index.html"]))
check("an app change does", "yes", ask(["a"], a=["Poopalz/B.swift"]))
check("a changed test does", "yes", ask(["a"], a=["PoopalzUITests/U.swift"]))
check("with nothing tested yet it does", "yes", ask([]))
check("only the newest tested app counts", "yes", ask(["b", "a"], b=["Poopalz/B.swift"], a=[]))

# untested.py on pull requests: (the phones, the two-phone walk).
def pr(*paths): return untested.proposed(paths)[0], untested.proposed(paths, [untested.WALK])[0]
check("a pull request that changes only a site, or Ouro UI's record, takes no Mac", ("no", "no"), pr("sites/com/index.html", ".github/ouro-hx-installed.json", "api/README.md"))
for path in (".github/workflows/deploy-workers.yml", ".github/workflows/server-and-sites.yml", ".github/workflows/phones.yml", ".github/scripts/testflight/untested.py", ".github/scripts/sites/large-text.mjs",
             "scripts/how-its-going.mjs", "scripts/canary.mjs", "ouro-check.json"):
    check(f"one that changes {path}, which no phone job reads, takes no Mac", ("no", "no"), pr(path))
check("nor does one to the pages the iPhone app doesn't draw yet", ("no", "no"), pr("pages/look.sh", "Packages/PoopalzPages/Package.swift"))
for path in ("api/src/index.ts", "scripts/walk-api.mjs", ".github/workflows/two-phones.yml"):
    check(f"one that changes {path} gets only the walk", ("no", "yes"), pr("api/README.md", path))
for what, path in {"the app": "Poopalz/A.swift", "a test": "PoopalzTwoPhones/T.swift", "a folder nobody listed": "New/a", "the workflow they run in": ".github/workflows/ci.yml",
                   "an action they use": ".github/actions/select-xcode/select.sh",
                   "the log vectors PoopalzCore's tests read": "api/test/log-vectors.json",
                   "what a released app kept on a phone": "pages/saved/86/long-log/there.json",
                   "the list of what the app keeps": "pages/on-the-phone.md"}.items():
    check(f"one that changes {what} gets both", ("yes", "yes"), pr("README.md", path))
check("one whose change can't be read gets both", ("yes", "yes"), pr())

names = (here / "../../workflows/ci.yml").read_text()
assert f"name: {pick.PHONE}\n" in names and f"name: {pick.TOUR}\n" in names and f"name: {pick.ASKS}\n" in names, "ci.yml's job names and pick.py's must be the same"
