#!/usr/bin/env python3
"""Which commit of main goes to TestFlight: the newest one with a green CI run and a green Duo tour.

main's CI run does both on one commit, and leaves out what already ran on the same app (untested.py). So each also counts
for a commit whose app is the same as the one it ran on, and a run that left the phones out says nothing about them.
Every start works the answer out again from GitHub's records, so a missed, cancelled or unfinished run never holds back
a later commit.

The kit wants Ouro Feel on a shut iPhone Duo on the very commit that goes out. main's CI does that too, so among commits with
the same app the one that has it goes, and the build doesn't wait for one more Mac (#460).

    pick.py <owner/repo>    writes publish=, sha= and felt= to $GITHUB_OUTPUT, and why to the run's summary
"""
import json, os, re, subprocess, sys

# A change here makes no new build. The app ships what the server says is being tried, so that does. The pages drawn natively aren't in the iPhone app yet: take both out once they are.
NOT_THE_APP = re.compile(r"^(pages/|Packages/Poopalz(Pages|Log)/|sites/|api/(?!experiments/)|brand/|docs/|scripts/|\.github/|ouro-check\.json$|.*\.md$)")
# Nor can a change here alter what a tour sees.
NOT_ON_SCREEN = re.compile(NOT_THE_APP.pattern + r"|^(PoopalzTests/|distribution/|\.gitignore$)")
# After a failure, only a change here is sure not to be the fix, so anything else gets the phones, or the tour, again. KeptOnThePhoneTests reads on-the-phone.md.
NOT_A_FIX = re.compile(r"^(docs/|(?!pages/on-the-phone\.md$).*\.md$)")
NOT_A_TOUR_FIX = re.compile(NOT_A_FIX.pattern + r"|^(pages/|Packages/Poopalz(Pages|Log)/|sites/|api/|brand/|PoopalzTests/|distribution/|\.gitignore$)")

# Tests never ship. A commit's own run still decides for it, so a new test that fails holds its commit back.
TESTS = re.compile(r"^(PoopalzTests|PoopalzUITests|PoopalzTwoPhones)/")

# ci.yml's names for the job a build most depends on, for the tour, and for the job that only decides what runs.
PHONE, TOUR, ASKS = "App tests (simulator)", "Duo tour", "Is this app untested?"


def choose(commits, last, ci, tours, changed, attempts=lambda sha: 0):
    """(sha or None, why). commits: main's since the last build, newest first. ci and tours: finished runs, newest first,
    each {sha, passed, url}, and again=True while one that finished runs again. A CI run has felt=True when the shut Duo passed in it. changed(a, b): the paths that differ.
    attempts(sha): how many times this commit's publish has got a Mac."""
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
        # Not once it has been tried: a publish that failed may have been fixed since, in a change that isn't the app. And not
        # past a newer note for testers, which goes out from the commit itself.
        if run.get("felt") and not attempts(run["sha"]) and not any(p.startswith("whats-new/") for p in changed(run["sha"], sha)): sha = run["sha"]
        def on(r): return "it" if r["sha"] == sha else f"{r['sha'][:7]}, where the app is the same"
        return sha, f"For {sha[:7]}, [CI]({run['url']}) passed on {on(run)}, and the [Duo tour]({tour['url']}) passed on {on(tour)}."
    return None, f"No build: {', and '.join(stopped)}." if stopped else waiting


def git(*args): return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout.split("\n")[:-1]


def api(path): return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout)


def runs_on_main(repo, workflow, ours):
    """This workflow's runs on main, newest first. A pull request's run never counts, whatever its branch is called."""
    return [r for r in api(f"repos/{repo}/actions/workflows/{workflow}/runs?branch=main&per_page=100")["workflow_runs"]
            if r["event"] in ("push", "workflow_dispatch") and r["head_sha"] in ours]


def settled(jobs):
    """These jobs, without a phone GitHub never gave a Mac when a fresh Mac passed it. GitHub calls the lost one cancelled."""
    fresh = {j["name"].replace(", on a fresh runner", "") for j in jobs if ", on a fresh runner" in j["name"] and j["conclusion"] == "success"}
    return [j for j in jobs if not (j["name"] in fresh and j["conclusion"] == "cancelled" and not j.get("steps"))]


def felt(jobs):
    """Did Ouro Feel pass on a shut Duo here? By the name the kit goes by; the tour's says "on an iPhone Duo"."""
    ends = {j["conclusion"] for j in jobs if " on iPhone Duo" in j["name"]} - {"skipped"}
    return ends == {"success"}


def is_tour(job): return job["name"].split(" / ")[0] == TOUR


def verdict(jobs, tour, done=True):
    """What one CI run's jobs say about the tour, or about everything else: passed, failed, running, or None when it was left out or stopped.
    done: the whole run has finished. Until then GitHub lists only the jobs that could start, so nothing has passed yet."""
    mine = [j for j in jobs if is_tour(j) == tour and j["name"] != ASKS]
    key = [j for j in mine if (tour or j["name"] == PHONE) and j["conclusion"] != "skipped"]
    if not done: return "running" if key or not mine else None
    if not key: return None
    if any(j["status"] != "completed" for j in mine): return "running"
    ends = {j["conclusion"] for j in mine}
    if ends & {"failure", "timed_out"}: return "failed"
    # The tour's scripts passing isn't the tour.
    return "passed" if "cancelled" not in ends and (not tour or any("iPhone Duo" in j["name"] for j in key)) else None


def halves(repo, runs):
    """(ci, tours) as choose() takes them, from CI runs."""
    ci, tours = [], []
    for r in runs:
        # By its attempt: another can start while this reads, and what it hasn't finished isn't this one's answer.
        jobs = lambda n: settled(api(f"repos/{repo}/actions/runs/{r['id']}/attempts/{n}/jobs?per_page=100")["jobs"])
        now, n = jobs(r["run_attempt"]), r["run_attempt"]
        for tour, into in ((False, ci), (True, tours)):
            v = verdict(now, tour, r["status"] == "completed")
            if v == "running" and n == 1: continue
            # What had passed isn't what is running again.
            if v == "running" and verdict(jobs(n - 1), tour) == "passed": v = "passed"
            if v: into.append({"sha": r["head_sha"], "passed": v == "passed", "again": v == "running", "url": r["html_url"], "at": r["created_at"],
                                **({} if tour else {"felt": felt(now)})})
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
    history, ci, tours = set(git("rev-list", "HEAD")), [], []
    for r in runs_on_main(repo, "ci.yml", history):
        since = r["head_sha"] in commits
        # A change that can't alter the screen gets no tour of its own, so the last build's may be the one that counts.
        if not since and any(t["sha"] not in commits for t in tours): continue
        more = halves(repo, [r])
        tours += more[1]
        if since: ci += more[0]
    tours = sorted(tours + by_hand(repo, history), key=lambda t: t["at"], reverse=True)
    sha, why = choose(commits, last, ci, tours,
                      lambda a, b: git("diff", "--name-only", "--no-renames", a, b),
                      # testflight.yml leaves one pending status on the commit each time a publish gets its Mac.
                      lambda sha: sum(x["context"] == "TestFlight" and x["state"] == "pending" for x in api(f"repos/{repo}/commits/{sha}/statuses?per_page=100")))
    with open(os.environ.get("GITHUB_OUTPUT", "/dev/null"), "a") as f: f.write(f"publish={'true' if sha else 'false'}\nsha={sha or ''}\nfelt={'true' if any(r['sha'] == sha and r['felt'] for r in ci) else 'false'}\n")
    with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/null"), "a") as f: f.write(why + "\n")
    print(f"{'Publishing ' + sha if sha else 'No new build'}. {why} Last build: {tag or 'none'}.")
    # The title is what the list of waits goes by: ourostack/.github tools/waiting/waiting.mjs.
    if not sha: print(f"::notice title=Nothing to do::{why}")


if __name__ == "__main__": main()
