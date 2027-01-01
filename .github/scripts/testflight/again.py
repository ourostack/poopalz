#!/usr/bin/env python3
"""After a CI run on main: gives a Duo tour that its Mac spoiled another go, and files an issue when a build is stuck (#264).

Everything gets one more go, whatever stopped it, and is listed. After that a tour goes again for as long as its Mac is to blame. A tour that
found a fault, five unexplained tries in a row, or app tests that failed twice, wait for somebody, and the issue is how that
somebody hears. None of it happens once a newer commit is getting a run of its own.

    again.py <owner/repo> <run id> <attempt>    needs main's history and tags: actions/checkout with fetch-depth: 0
    again.py <owner/repo> out                   closes that issue once a build has every commit it names
    again.py <owner/repo> ahead                 stops a run that has failed, when a newer commit waits behind it
"""
import pathlib, re, subprocess, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python3 -I leaves this folder out.
import pick, untested

STUCK, UNEXPLAINED = "App changes are waiting for TestFlight", "Tests on main that failed and nobody knows why"
LISTED = "It gets another go by itself, unless a newer commit is being tested. This list is so that somebody looks for the cause, even if that one passes."
# ci-broken-runner.sh's words, in ourostack/ouro-ui-apple.
MACHINE = re.compile(r"##\[error\](.*?)\.? The runner failed, not the app")
FAILED = re.compile(r": error: -\[([^\]]+)\] : (.*)")
# Device Hub presses the hinge's buttons from outside the app.
HINGE = re.compile(r'The posture driver (did not answer|could not do) "[^"]+"')
# main()'s words for the commit that a stuck build stopped on.
STOPPED_ON = re.compile(r"^(?:The Duo tour has failed \d+ times?|CI failed again) on ([0-9a-f]{7})\b", re.M)
QUERY = "Timed out while evaluating UI query"


def cause(log, limit):
    """(who's to blame: "mac", "unknown" or "app", and why) for a tour that didn't pass.
    limit: None if its job ended by itself, else whether the job's time limit is what stopped it."""
    if limit is not None:
        # A hung app could do this too.
        return ("unknown", "it ran into the job's time limit") if limit else ("stopped", "somebody stopped it")
    machine = MACHINE.search(log)
    if machine: return "unknown" if QUERY in machine[1] else "mac", machine[1].strip()
    # Once the hinge has failed the phone may not have moved, so what the same test says afterwards doesn't count.
    first = {}
    for test, says in FAILED.findall(log): first.setdefault(test, says)
    if first and all(HINGE.search(says) for says in first.values()): return "mac", HINGE.search(next(iter(first.values())))[0]
    return "app", next((says for says in first.values() if not HINGE.search(says)), "it failed after its tests")


def decide(tries, newer):
    """(go again?, tell somebody?) for a tour whose failed tries, oldest first, are to blame on these."""
    if newer or not tries or tries[-1] == "stopped": return False, False
    again = len(tries) == 1 or (tries[-1] != "app" and tries[-5:] != ["unknown"] * 5)
    return again, not again or len(tries) >= 3


def gh(*args, text=None): return subprocess.run(["gh", *args], check=True, capture_output=True, text=True, input=text).stdout


def limit(repo, job):
    """None if this job ended by itself, else whether its time limit stopped it. GitHub calls that "cancelled" too."""
    if job["conclusion"] not in ("cancelled", "timed_out"): return None
    return any("exceeded the maximum execution time" in a["message"] for a in pick.api(f"repos/{repo}/check-runs/{job['id']}/annotations"))


def tour_tries(repo, id, upto):
    """Every failed go at this run's tour up to this attempt, oldest first: {attempt, who, why, url, id}."""
    tries, seen = [], set()
    for n in range(1, upto + 1):
        for job in pick.api(f"repos/{repo}/actions/runs/{id}/attempts/{n}/jobs?per_page=100")["jobs"]:
            if not pick.is_tour(job) or job["conclusion"] not in ("failure", "cancelled", "timed_out") or not job["steps"]: continue
            # A later attempt also lists the jobs it didn't run again, as its own but with the time they really started.
            if (job["name"], job["started_at"]) in seen: continue
            seen.add((job["name"], job["started_at"]))
            log = subprocess.run(["gh", "api", "--allow-escape-sequences", f"repos/{repo}/actions/jobs/{job['id']}/logs"], capture_output=True, text=True).stdout
            who, why = cause(log, limit(repo, job))
            tries.append({"attempt": n, "who": who, "why": why, "url": job["html_url"], "id": job["id"]})
    return tries


def open_issue(repo, title):
    """Our open issue with this title and all we said in it, or (None, "")."""
    said = next((i for i in pick.api(f"repos/{repo}/issues?state=open&creator=github-actions[bot]&per_page=100") if i["title"] == title), None)
    if not said: return None, ""
    comments = pick.api(f"repos/{repo}/issues/{said['number']}/comments?per_page=100")
    return said, "\n".join([said["body"], *(c["body"] for c in comments if c["user"]["login"] == "github-actions[bot]")])


def tell(repo, title, body, once):
    """Adds to this repository's open issue with this title, or opens one. once: words that are in it only if this was said already."""
    said, all_of_it = open_issue(repo, title)
    if not said: print(gh("issue", "create", "-R", repo, "--title", title, "--body-file", "-", text=body)); return
    if once not in all_of_it: print(gh("issue", "comment", str(said["number"]), "-R", repo, "--body-file", "-", text=body))


def waiting(sha):
    """The app changes since the last build, oldest first, as a list for an issue."""
    tag = subprocess.run(["git", "describe", "--tags", "--abbrev=0", "--match", "testflight/*", sha], capture_output=True, text=True).stdout.strip()
    rows = []
    for c in pick.git("rev-list", "--first-parent", "--reverse", f"{tag}..{sha}" if tag else sha, "-n", "100"):
        if any(not (pick.NOT_THE_APP.match(p) or pick.TESTS.match(p)) for p in pick.git("diff", "--name-only", "--no-renames", c + "^", c)):
            when, what = pick.git("log", "-1", "--format=%cd%x09%s", "--date=format-local:%Y-%m-%d %H:%M UTC", c)[0].split("\t")
            rows.append(f"- {what}, merged {when}")
    return "\n".join(rows)


def out(repo):
    """Closes the issue about a stuck build once builds have every commit it names. Left open, the next one would only be a comment on it."""
    said, all_of_it = open_issue(repo, STUCK)
    if not said: return
    builds = [subprocess.run(["git", "tag", "--list", "testflight/*", "--contains", sha, "--sort=v:refname"], capture_output=True, text=True).stdout.split()
              for sha in set(STOPPED_ON.findall(all_of_it))]
    if not builds or not all(builds): print(f"#{said['number']} still waits for a build."); return
    first = max((b[0] for b in builds), key=lambda tag: int(tag.split("/")[1]))
    print(gh("issue", "close", str(said["number"]), "-R", repo, "--comment", f"These changes are out: `{first}` was the first build with all of them."))


def newer(repo, sha, half):
    """Does the newest commit on main get this half of CI for itself, now that it hasn't passed on sha?"""
    subprocess.run(["git", "fetch", "-q", "origin", "main"], check=True)
    runs = pick.runs_on_main(repo, "ci.yml", set(pick.git("rev-list", f"{sha}..origin/main")))
    changed = lambda there: pick.git("diff", "--name-only", "--no-renames", there, runs[0]["head_sha"])
    return bool(runs) and untested.needed([{"sha": sha, "passed": False, "again": False, "url": ""}], changed, half)[0] == "yes"


def holds_up(jobs, newer):
    """Can this unfinished run no longer lead to a build, while a newer commit waits for it to end? newer(half): does that
    commit get this half of CI for itself? A tour that passed here still counts once the run is stopped (pick.halves), so one
    that has its Mac may finish. Anything else at work can't change the answer, and took main up to two more hours."""
    if any(pick.is_tour(j) and j["status"] == "in_progress" for j in jobs) or all(j["status"] == "completed" for j in jobs): return False
    if not any(j["name"] == pick.PHONE and j["conclusion"] != "skipped" for j in jobs): return False
    if not any(j["conclusion"] in ("failure", "timed_out") for j in jobs if not pick.is_tour(j) and j["name"] != pick.ASKS): return False
    toured = any(pick.is_tour(j) and j["conclusion"] != "skipped" for j in jobs)
    return newer(untested.PHONES) and (not toured or pick.verdict(jobs, True) == "passed" or newer(untested.TOUR))


def ahead(repo):
    """main's runs go one at a time, so one that failed early kept the next waiting for hours, for Macs it had no use for (#568)."""
    runs = pick.runs_on_main(repo, "ci.yml", set(pick.git("rev-list", "origin/main")))
    # A run that goes again queues apart, so it holds nothing up. One started by hand is for its pictures.
    for r in runs[1:] if runs and runs[0]["status"] == "pending" else []:
        if r["status"] not in ("queued", "in_progress") or r["run_attempt"] > 1 or r["event"] != "push": continue
        jobs = pick.api(f"repos/{repo}/actions/runs/{r['id']}/jobs?per_page=100")["jobs"]
        if holds_up(jobs, lambda half: newer(repo, r["head_sha"], half)):
            print(gh("run", "cancel", str(r["id"]), "-R", repo) or f"Stopped {r['html_url']}: it had failed, and {runs[0]['head_sha'][:7]} was waiting for it."); return
    print("No failed run holds up a newer one.")


def main():
    if sys.argv[2:] == ["out"]: out(sys.argv[1]); return
    if sys.argv[2:] == ["ahead"]: ahead(sys.argv[1]); return
    repo, id, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
    run = pick.api(f"repos/{repo}/actions/runs/{id}/attempts/{n}")
    sha, url = run["head_sha"], run["html_url"].split("/attempts/")[0]
    jobs = pick.api(f"repos/{repo}/actions/runs/{id}/attempts/{n}/jobs?per_page=100")["jobs"]

    tries = tour_tries(repo, id, n) if pick.verdict(jobs, True) != "passed" else []
    for t in tries:
        print(f"Tour, try {t['attempt']}: {t['who']}, {t['why']}")
        if t["who"] == "unknown":
            tell(repo, UNEXPLAINED, f"[Try {t['attempt']}]({t['url']}) of the Duo tour on {sha[:7]}: {t['why']}. A slow Mac can cause this, and so can an app that hangs.\n\n{LISTED}", t["url"])
    tour_again, say = decide([t["who"] for t in tries], newer(repo, sha, untested.TOUR))
    held = []
    if say: held.append(f"The Duo tour has failed {len(tries)} time{'s' if len(tries) > 1 else ''} on {sha[:7]}:\n\n" + "\n".join(f"- [try {t['attempt']}]({t['url']}): {t['why']}" for t in tries)
                        + ("\n\nThat's its Mac's doing, as far as the log shows, so it's trying again by itself." if tour_again else "\n\nNothing shows that its Mac is to blame, so it won't run again by itself."))

    # With the phones left out, what failed says nothing about the app.
    phones = any(j["name"] == pick.PHONE and j["conclusion"] != "skipped" for j in jobs)
    bad = [j for j in jobs if phones and not pick.is_tour(j) and j["name"] != pick.ASKS and (j["conclusion"] == "failure" or limit(repo, j))]
    phones_again = bool(bad) and n == 1 and not newer(repo, sha, untested.PHONES)
    if bad:
        which = "\n".join(f"- [{j['name']}]({j['html_url']})" for j in bad)
        if n == 1: tell(repo, UNEXPLAINED, f"CI failed on {sha[:7]}, first try:\n\n{which}\n\n{LISTED}", bad[0]["html_url"])
        elif not newer(repo, sha, untested.PHONES): held.append(f"CI failed again on {sha[:7]}, so it won't run again by itself:\n\n{which}")

    changes = waiting(sha) if held else ""
    this = f"{url}/attempts/{n}"
    if changes: tell(repo, STUCK, "\n\n".join(held) + f"\n\n**Waiting for TestFlight:**\n{changes}\n\nFrom [attempt {n}]({this}).", this + ")")

    # Asked again, because reading the logs takes a while.
    if tour_again and newer(repo, sha, untested.TOUR): tour_again = False
    if not (tour_again or phones_again): print("Nothing to run again."); return
    # One job at a time, or every failed one, or, as GitHub doesn't count a job stopped by its limit as failed, all of them.
    which = ["--job", str(tries[-1]["id"])] if not phones_again else ["--failed"] if all(j["conclusion"] != "cancelled" for j in jobs) else []
    moved = lambda: pick.api(f"repos/{repo}/actions/runs/{id}")["run_attempt"] > n
    # The shared red-main reporter (auto-revert.yml) also runs a first failure again, and either of us can be first.
    if not moved():
        try: gh("run", "rerun", *([] if "--job" in which else [id]), *which, "-R", repo); print("Running it again."); return
        except subprocess.CalledProcessError as e:
            if not moved(): sys.exit(f"Couldn't run it again: {e.stderr}")
    print("It's already running again.")


if __name__ == "__main__": main()
