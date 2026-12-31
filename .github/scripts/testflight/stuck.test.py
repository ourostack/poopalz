#!/usr/bin/env python3
"""untested.py, again.py and pick.py together, on small real histories, with GitHub's answers made up. In each, an app change must
still reach TestFlight, or somebody must hear."""
import contextlib, io, os, pathlib, subprocess, sys, tempfile
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import again, pick, untested

os.environ.pop("GITHUB_OUTPUT", None); os.environ.pop("GITHUB_STEP_SUMMARY", None)
A, T, DUO = "Poopalz/A.swift", "Duo tour / Duo tour / Poopalz on an iPhone Duo", "Ouro Feel, shut Duo / Poopalz Duo on iPhone Duo"


def sh(*args): return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args], check=True, capture_output=True, text=True).stdout.strip()


class History:
    """push(path) makes a commit and a CI run that does what untested.py says. Jobs named in fails fail."""
    def __init__(self):
        os.chdir(tempfile.mkdtemp()); sh("init", "-q", "-b", "main"); sh("remote", "add", "origin", ".")
        self.runs, self.jobs, self.before, self.rerun, self.told = [], {}, {}, [], []
        self.push(A); sh("tag", "testflight/1")
        pick.api, again.gh, again.tell = self.api, lambda *a, **k: self.rerun.append(a), lambda repo, title, body, once: self.told.append(title)
        again.limit = lambda repo, job: True if job["conclusion"] == "cancelled" else None

    def api(self, path):
        if "/workflows/" in path: return {"workflow_runs": self.runs[::-1] if "ci.yml" in path else []}
        if "/statuses" in path: return []
        run = next(r for r in self.runs if f"/runs/{r['id']}" in path)
        if "/jobs" not in path: return run
        # GitHub's plain address has the newest attempt's jobs. Under an attempt, that attempt's.
        if "/attempts/" not in path or f"/attempts/{run['run_attempt']}/" in path: return {"jobs": self.jobs[run["id"]]}
        return {"jobs": self.before[run["id"]]}

    def goes_again(self, run, name):
        """This job starts again, in a new attempt."""
        self.before[run] = self.jobs[run]
        self.jobs[run] = [{**j, "status": "queued", "conclusion": None} if j["name"] == name else j for j in self.jobs[run]]
        self.runs[run - 1] = {**self.runs[run - 1], "status": "in_progress", "run_attempt": 2}

    def say(self, script, *args):
        out, was = io.StringIO(), sys.argv
        sys.argv = ["x", "o/r", *args]
        with contextlib.redirect_stdout(out): script.main()
        sys.argv = was
        return out.getvalue()

    def push(self, path, fails=(), limit=()):
        p = pathlib.Path(path); p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("a") as f: f.write("x\n")
        sh("add", "-A"); sh("commit", "-qm", path); sh("update-ref", "refs/remotes/origin/main", "HEAD")
        sha, n = sh("rev-parse", "HEAD"), len(self.runs) + 1
        pick.api = self.api
        asked = self.say(untested, sha)
        def job(name, runs): return {"id": n, "name": name, "status": "completed", "html_url": "u", "steps": [1], "started_at": str(n), "run_attempt": 1,
                                     "conclusion": "skipped" if not runs else "failure" if name in fails else "cancelled" if name in limit else "success"}
        phones, tour = "phones: yes" in asked, "tour: yes" in asked
        self.jobs[n] = [job(pick.ASKS, True), job(pick.PHONE, phones), job(DUO, phones), job("Sites", True), job(T if tour else pick.TOUR, tour)]
        self.runs.append({"id": n, "head_sha": sha, "event": "push", "status": "completed", "run_attempt": 1, "html_url": "u", "created_at": f"{n:03}"})
        return n

    def after(self, run, attempt=1):
        self.runs[run - 1]["run_attempt"] = attempt
        self.say(again, str(run), str(attempt))
    def ships(self): return self.say(pick).startswith("Publishing")
    def felt(self):
        """Whether TestFlight can go without running Ouro Feel on a shut Duo itself."""
        with tempfile.NamedTemporaryFile("r") as f:
            os.environ["GITHUB_OUTPUT"] = f.name
            try: self.say(pick)
            finally: del os.environ["GITHUB_OUTPUT"]
            return "felt=true" in f.read()


def check(what, ok): assert ok, what; print("ok  ", what)


h = History(); h.push("distribution/x")
check("a change only to distribution/ ships on the last build's tour", h.ships())
h = History(); a = h.push("Poopalz/B.swift", fails=[T]); h.push("distribution/x"); h.after(a)
check("and doesn't take a spoiled tour's next try away", h.rerun)
h = History(); a = h.push("Poopalz/B.swift", fails=["Sites"])
check("a site that fails holds the app", not h.ships())
h.push("sites/x.html")
check("and its fix lets it go", h.ships())
h = History(); a = h.push("Poopalz/B.swift", fails=[T]); h.push(".github/scripts/duo/pose.sh"); h.after(a)
check("a fix to the tour's scripts gets a tour of its own, not another try of the old one", h.ships() and not h.rerun)
h = History(); a = h.push("Poopalz/B.swift", fails=[pick.PHONE, T]); h.after(a)
check("app tests and a tour that fail together go again together", h.rerun == [("run", "rerun", str(a), "--failed", "-R", "o/r")])
h = History(); a = h.push("Poopalz/B.swift", fails=[T])
def refused(*args, **k):
    h.runs[a - 1]["run_attempt"] = 2
    raise subprocess.CalledProcessError(1, args, stderr="already running")
again.gh = refused; h.after(a)
check("when something else started it first, that's fine", h.runs[a - 1]["run_attempt"] == 2)
h = History(); a = h.push("Poopalz/B.swift", fails=[T]); listed = h.runs[::-1]
h.goes_again(a, T)
check("a tour that goes again hasn't passed yet", not h.ships())
def stale(path): return {"workflow_runs": listed if "ci.yml" in path else []} if "/workflows/" in path else h.api(path)
pick.api = stale
check("nor when it starts again just after pick.py listed the runs", not h.ships())
pick.api = h.api; n = h.push("sites/x.html")
check("and a site change meanwhile takes no Mac for the phones", h.jobs[n][1]["conclusion"] == "skipped")
h = History(); h.push("Poopalz/B.swift"); h.push("sites/x.html")
check("a build takes CI's Ouro Feel on a shut Duo, though a site changed since", h.ships() and h.felt())
h = History(); h.push("Poopalz/B.swift"); h.push("whats-new/b.md")
check("but a newer note for testers goes with the build, and TestFlight runs it", h.ships() and not h.felt())
h = History(); a = h.push("Poopalz/B.swift", fails=[DUO])
check("and a shut Duo that fails holds the app", not h.ships())
h = History(); a = h.push("Poopalz/B.swift"); h.jobs[a] = [j for j in h.jobs[a] if j["name"] != DUO]
check("without one in CI, TestFlight runs it, and the tour doesn't stand in for it", h.ships() and not h.felt())
h = History(); h.push("Poopalz/B.swift", fails=[pick.ASKS])
check("when the job that decides what runs fails, the tests still count", h.ships())
h = History(); a = h.push("Poopalz/B.swift", limit=[pick.PHONE]); h.after(a)
check("app tests that hit their time limit go again, and are listed", h.rerun and h.told == [again.UNEXPLAINED] and not h.ships())
h.rerun.clear(); h.told.clear(); h.after(a, attempt=2)
check("the second time they don't, and somebody hears", not h.rerun and h.told == [again.STUCK])
h.push("sites/x.html")
check("and the next push tests the app again", h.ships())

def closes(tagged, *comments):
    """What `again.py out` closes when the issue is about the second commit, and the commits after it as many as `tagged` says are in a build."""
    h = History(); h.push("Poopalz/B.swift"); h.push("Poopalz/C.swift")
    second, third = (r["head_sha"][:7] for r in h.runs[-2:])
    for n in range(tagged): sh("tag", f"testflight/{n + 9}", (second, third)[n])
    said = [{"body": c.format(third=third), "user": {"login": who}} for who, c in comments]
    pick.api = lambda path: said if "/comments" in path else [{"number": 7, "title": again.STUCK, "body": f"CI failed again on {second}, so it won't run again by itself:"}]
    h.say(again, "out")
    return h.rerun

BOT, AGAIN = "github-actions[bot]", "The Duo tour has failed 5 times on {third}:"
check("a stuck build's issue stays open while no build has its commit", not closes(0))
closed = closes(2)
check("and closes once one has, naming the first", closed and closed[0][:3] == ("issue", "close", "7") and "`testflight/9`" in closed[0][-1])
check("it waits for a commit added to it later too", not closes(1, (BOT, AGAIN)))
closed = closes(2, (BOT, AGAIN))
check("and then names the build that has both", closed and "`testflight/10`" in closed[0][-1])
check("somebody else's comment doesn't hold it", closes(1, ("somebody", AGAIN)))
runs = subprocess.run([sys.executable, "-I", str(here / "again.py"), "o/r", "out"], capture_output=True, text=True, env={"PATH": "/nowhere"}).stderr
check("and testflight.yml's own command gets as far as asking GitHub", "in open_issue" in runs)
