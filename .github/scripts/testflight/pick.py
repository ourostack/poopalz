#!/usr/bin/env python3
"""Which commit of main goes to TestFlight: the newest one with a green CI run and a green Duo tour.

main's CI run does both on one commit, and leaves out what already ran on the same app (untested.py). So each also counts
for a commit whose app is the same as the one it ran on, and a run that left the phones out says nothing about them.
Every start works the answer out again from GitHub's records, so a missed, cancelled or unfinished run never holds back
a later commit.

    pick.py <owner/repo>    writes publish= and sha= to $GITHUB_OUTPUT, and why to the run's summary
"""
import json, os, re, subprocess, sys

# A change here makes no new build.
NOT_THE_APP = re.compile(r"^(sites/|api/|brand/|docs/|scripts/|\.github/|.*\.md$)")
# Nor can a change here alter what a tour sees.
NOT_ON_SCREEN = re.compile(NOT_THE_APP.pattern + r"|^(PoopalzTests/|distribution/|\.gitignore$)")

# Tests never ship. A commit's own run still decides for it, so a new test that fails holds its commit back.
TESTS = re.compile(r"^(PoopalzTests|PoopalzUITests|PoopalzTwoPhones)/")

# ci.yml's names for the job a build most depends on, and for the tour.
PHONE, TOUR = "App tests (simulator)", "Duo tour"


def choose(commits, last, ci, tours, changed, attempts=lambda sha: 0):
    """(sha or None, why). commits: main's since the last build, newest first. ci and tours: finished runs, newest first,
    each {sha, passed, url}, and again=True while one that finished runs again. changed(a, b): the paths that differ.
    attempts(sha): how many times this commit's publish has started."""
    def app(a, b): return [p for p in changed(a, b) if not (NOT_THE_APP.match(p) or TESTS.match(p))]
    def screen(a, b): return [p for p in changed(a, b) if not (NOT_ON_SCREEN.match(p) or TESTS.match(p))]
    if not commits or (last and not app(last, commits[0])):
        return None, "Nothing in the app changed since the last build."
    waiting, stopped = "The app changed, but no commit since the last build has both a finished CI run and a finished Duo tour yet.", []
    for n, sha in enumerate(commits):
        if last and not app(last, sha): break
        # The newest tour of this app decides, so an old pass never hides a newer failure.
        tour = next((t for t in tours if t["sha"] == sha or not screen(t["sha"], sha)), None)
        # The commit's own CI run decides; when that was skipped, the newest one of the same app does.
        run = next((r for r in ci if r["sha"] == sha), None) or next((r for r in ci if not app(r["sha"], sha)), None)
        if n == 0:
            for what, r in (("Duo tour", tour), ("CI run", run)):
                if r and not r["passed"]: stopped.append(f"the [{what}]({r['url']}) {'is running again' if r.get('again') else 'failed'} on {r['sha'][:7]}, where the app is as it is now")
        if not (tour and tour["passed"] and run and run["passed"]): continue
        # A publish that keeps failing would otherwise take a Mac at every check, with a new upload each time.
        if attempts(sha) >= 2: return None, f"No build: publishing {sha[:7]} has already been tried twice. Start TestFlight by hand to try again."
        def on(r): return "it" if r["sha"] == sha else f"{r['sha'][:7]}, where the app is the same"
        return sha, f"For {sha[:7]}, [CI]({run['url']}) passed on {on(run)}, and the [Duo tour]({tour['url']}) passed on {on(tour)}."
    return None, f"No build: {', and '.join(stopped)}." if stopped else waiting


def git(*args): return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout.split("\n")[:-1]


def api(path): return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout)


def runs_on_main(repo, workflow, ours):
    """This workflow's runs on main, newest first. A pull request's run never counts, whatever its branch is called."""
    return [r for r in api(f"repos/{repo}/actions/workflows/{workflow}/runs?branch=main&per_page=100")["workflow_runs"]
            if r["event"] in ("push", "workflow_dispatch") and r["head_sha"] in ours]


def is_tour(job): return job["name"].split(" / ")[0] == TOUR


def verdict(jobs, tour):
    """What one CI run's jobs say about the tour, or about everything else: passed, failed, running, or None when it was left out or stopped."""
    mine = [j for j in jobs if is_tour(j) == tour]
    key = mine if tour else [j for j in mine if j["name"] == PHONE]
    if not key or all(j["conclusion"] == "skipped" for j in key): return None
    ends = {j["conclusion"] for j in mine}
    if ends & {"failure", "timed_out"}: return "failed"
    if any(j["status"] != "completed" for j in mine): return "running"
    return None if "cancelled" in ends else "passed"


def halves(repo, runs):
    """(ci, tours) as choose() takes them, from CI runs."""
    ci, tours = [], []
    for r in runs:
        jobs = api(f"repos/{repo}/actions/runs/{r['id']}/jobs?per_page=100")["jobs"]
        for tour, into in ((False, ci), (True, tours)):
            v = verdict(jobs, tour)
            if v == "running" and r["run_attempt"] == 1: continue
            if v: into.append({"sha": r["head_sha"], "passed": v == "passed", "again": v == "running", "url": r["html_url"], "at": r["created_at"]})
    return ci, tours


def by_hand(repo, ours):
    """Finished tours that duo-tour.yml ran on main by itself."""
    again = lambda r: r["status"] != "completed" and r["run_attempt"] > 1
    return [{"sha": r["head_sha"], "passed": r["conclusion"] == "success", "again": again(r), "url": r["html_url"], "at": r["created_at"]}
            for r in runs_on_main(repo, "duo-tour.yml", ours) if again(r) or r["conclusion"] in ("success", "failure", "timed_out")]


def main():
    repo = sys.argv[1]
    tag = subprocess.run(["git", "describe", "--tags", "--abbrev=0", "--match", "testflight/*", "HEAD"], capture_output=True, text=True).stdout.strip()
    last = git("rev-parse", tag + "^{commit}")[0] if tag else None
    commits = git("rev-list", "--first-parent", *([f"{last}..HEAD"] if last else ["-n", "100", "HEAD"]))
    ci, tours = halves(repo, runs_on_main(repo, "ci.yml", set(commits)))
    tours = sorted(tours + by_hand(repo, set(git("rev-list", "HEAD"))), key=lambda t: t["at"], reverse=True)
    sha, why = choose(commits, last, ci, tours,
                      lambda a, b: git("diff", "--name-only", "--no-renames", a, b),
                      # testflight.yml leaves one pending status on the commit each time it starts a publish.
                      lambda sha: sum(x["context"] == "TestFlight" and x["state"] == "pending" for x in api(f"repos/{repo}/commits/{sha}/statuses?per_page=100")))
    with open(os.environ.get("GITHUB_OUTPUT", "/dev/null"), "a") as f: f.write(f"publish={'true' if sha else 'false'}\nsha={sha or ''}\n")
    with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/null"), "a") as f: f.write(why + "\n")
    print(f"{'Publishing ' + sha if sha else 'No new build'}. {why} Last build: {tag or 'none'}.")


if __name__ == "__main__": main()
