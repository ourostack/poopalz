#!/usr/bin/env python3
"""Which commit of main goes to TestFlight: the newest one with a green CI run and a green Duo tour.

CI and the tour are separate runs that each skip commits when pushes come fast, so they often finish on different ones.
Each therefore also counts for a commit whose app is the same as the one it ran on. Every start works the answer
out again from GitHub's records, so a missed, cancelled or unfinished run never holds back a later commit.

    pick.py <owner/repo>    writes publish= and sha= to $GITHUB_OUTPUT, and why to the run's summary
"""
import json, os, re, subprocess, sys

# A change here makes no new build.
NOT_THE_APP = re.compile(r"^(sites/|api/|brand/|docs/|scripts/|\.github/|.*\.md$)")
# Nor can a change here alter what a tour sees. duo-tour.yml's push paths say the same; pick.test.py compares them.
NOT_ON_SCREEN = re.compile(NOT_THE_APP.pattern + r"|^(PoopalzTests/|distribution/|\.gitignore$)")

# Tests never ship. A commit's own run still decides for it, so a new test that fails holds its commit back.
TESTS = re.compile(r"^(PoopalzTests|PoopalzUITests|PoopalzTwoPhones)/")


def choose(commits, last, ci, tours, changed, attempts=lambda sha: 0):
    """(sha or None, why). commits: main's since the last build, newest first. ci and tours: finished runs, newest first,
    each {sha, passed, url}, and again=True while one that finished runs again. changed(a, b): the paths that differ.
    attempts(sha): how many times this commit's publish has started."""
    def app(a, b): return [p for p in changed(a, b) if not (NOT_THE_APP.match(p) or TESTS.match(p))]
    def screen(a, b): return [p for p in changed(a, b) if not (NOT_ON_SCREEN.match(p) or TESTS.match(p))]
    if not commits or (last and not app(last, commits[0])):
        return None, "Nothing in the app changed since the last build."
    waiting = "The app changed, but no commit since the last build has both a finished CI run and a finished Duo tour yet."
    for n, sha in enumerate(commits):
        if last and not app(last, sha): break
        # The newest tour of this app decides, so an old pass never hides a newer failure.
        tour = next((t for t in tours if t["sha"] == sha or not screen(t["sha"], sha)), None)
        if tour and not tour["passed"] and n == 0: waiting = f"No build: the [Duo tour]({tour['url']}) {'is running again' if tour.get('again') else 'failed'} on {tour['sha'][:7]}, where the app looks as it does now."
        # The commit's own CI run decides; when that was skipped, the newest one of the same app does.
        run = next((r for r in ci if r["sha"] == sha), None) or next((r for r in ci if not app(r["sha"], sha)), None)
        if not (tour and tour["passed"] and run and run["passed"]): continue
        # A publish that keeps failing would otherwise take a Mac at every check, with a new upload each time.
        if attempts(sha) >= 2: return None, f"No build: publishing {sha[:7]} has already been tried twice. Start TestFlight by hand to try again."
        def on(r): return "it" if r["sha"] == sha else f"{r['sha'][:7]}, where the app is the same"
        return sha, f"For {sha[:7]}, [CI]({run['url']}) passed on {on(run)}, and the [Duo tour]({tour['url']}) passed on {on(tour)}."
    return None, waiting


def git(*args): return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout.split("\n")[:-1]


def api(path): return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout)


def finished(repo, workflow, ours):
    """This workflow's finished runs on main, newest first. A pull request's run never counts, whatever its branch is called."""
    runs = [r for r in api(f"repos/{repo}/actions/workflows/{workflow}/runs?branch=main&per_page=100")["workflow_runs"]
            if r["event"] in ("push", "workflow_dispatch") and r["head_sha"] in ours]
    again = lambda r: r["status"] != "completed" and r["run_attempt"] > 1
    return [{"sha": r["head_sha"], "passed": r["conclusion"] == "success", "again": again(r), "url": r["html_url"]} for r in runs
            if again(r) or r["conclusion"] in ("success", "failure", "timed_out")]


def main():
    repo = sys.argv[1]
    tag = subprocess.run(["git", "describe", "--tags", "--abbrev=0", "--match", "testflight/*", "HEAD"], capture_output=True, text=True).stdout.strip()
    last = git("rev-parse", tag + "^{commit}")[0] if tag else None
    commits = git("rev-list", "--first-parent", *([f"{last}..HEAD"] if last else ["-n", "100", "HEAD"]))
    ours = set(git("rev-list", "HEAD"))
    sha, why = choose(commits, last, finished(repo, "ci.yml", ours), finished(repo, "duo-tour.yml", ours),
                      lambda a, b: git("diff", "--name-only", "--no-renames", a, b),
                      # testflight.yml leaves one pending status on the commit each time it starts a publish.
                      lambda sha: sum(x["context"] == "TestFlight" and x["state"] == "pending" for x in api(f"repos/{repo}/commits/{sha}/statuses?per_page=100")))
    with open(os.environ.get("GITHUB_OUTPUT", "/dev/null"), "a") as f: f.write(f"publish={'true' if sha else 'false'}\nsha={sha or ''}\n")
    with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/null"), "a") as f: f.write(why + "\n")
    print(f"{'Publishing ' + sha if sha else 'No new build'}. {why} Last build: {tag or 'none'}.")


if __name__ == "__main__": main()
