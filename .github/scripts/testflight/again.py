#!/usr/bin/env python3
"""After a CI run on main: gives a Duo tour that its Mac spoiled another go, and files an issue when a build is stuck (#264).

Every tour gets one more go, whatever stopped it. After that it goes again for as long as its Mac is to blame. A tour that
found a fault, or app tests that failed, wait for somebody, and the issue is how that somebody hears. None of it happens
once a newer app is on its way, because that one gets a tour of its own.

    again.py <owner/repo> <run id>    needs main's history and tags: actions/checkout with fetch-depth: 0
"""
import datetime, re, subprocess, sys
import pick

STUCK, UNEXPLAINED = "App changes are waiting for TestFlight", "Duo tours that failed and nobody knows why"
# ci-broken-runner.sh's words, in ourostack/ouro-ui-apple.
MACHINE = re.compile(r"##\[error\](.*?)\.? The runner failed, not the app")
FAILED = re.compile(r": error: -\[([^\]]+)\] : (.*)")
# Device Hub presses the hinge's buttons from outside the app.
HINGE = re.compile(r'The posture driver (did not answer|could not do) "[^"]+"')
QUERY = "Timed out while evaluating UI query"


def cause(log, minutes, ended):
    """(who's to blame: "mac", "unknown" or "app", and why) for a tour that didn't pass. ended: its job's conclusion."""
    if ended in ("cancelled", "timed_out"):
        # A hung app could do this too.
        return ("unknown", "it ran into the job's time limit") if minutes >= 55 else ("stopped", "somebody stopped it")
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
    again = len(tries) == 1 or tries[-1] != "app"
    return again, not again or len(tries) >= 3


def gh(*args, text=None): return subprocess.run(["gh", *args], check=True, capture_output=True, text=True, input=text).stdout


def minutes(job):
    began, ended = (datetime.datetime.fromisoformat(job[k].replace("Z", "+00:00")) for k in ("started_at", "completed_at"))
    return (ended - began).total_seconds() / 60


def tour_tries(repo, run):
    """Every failed go at this run's tour, oldest first: {attempt, who, why, url, id}."""
    tries = []
    for n in range(1, run["run_attempt"] + 1):
        for job in pick.api(f"repos/{repo}/actions/runs/{run['id']}/attempts/{n}/jobs?per_page=100")["jobs"]:
            # A later attempt also lists the jobs it didn't run again.
            if not pick.is_tour(job) or job["run_attempt"] != n or job["conclusion"] not in ("failure", "cancelled", "timed_out"): continue
            if not job["steps"]: continue
            log = subprocess.run(["gh", "api", "--allow-escape-sequences", f"repos/{repo}/actions/jobs/{job['id']}/logs"], capture_output=True, text=True).stdout
            who, why = cause(log, minutes(job), job["conclusion"])
            tries.append({"attempt": n, "who": who, "why": why, "url": job["html_url"], "id": job["id"]})
    return tries


def tell(repo, title, body, once):
    """Adds to this repository's open issue with this title, or opens one. once: words that are in it only if this was said already."""
    said = next((i for i in pick.api(f"repos/{repo}/issues?state=open&creator=github-actions[bot]&per_page=100") if i["title"] == title), None)
    if not said: print(gh("issue", "create", "-R", repo, "--title", title, "--body-file", "-", text=body)); return
    all_of_it = said["body"] + "".join(c["body"] for c in pick.api(f"repos/{repo}/issues/{said['number']}/comments?per_page=100"))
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


def main():
    repo, run = sys.argv[1], pick.api(f"repos/{sys.argv[1]}/actions/runs/{sys.argv[2]}")
    if run["status"] != "completed": print("It's running again."); return
    sha, url = run["head_sha"], run["html_url"]
    jobs = pick.api(f"repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")["jobs"]
    other = [r["head_sha"] for r in pick.runs_on_main(repo, "ci.yml", set(pick.git("rev-list", f"{sha}..origin/main")))]
    newer = any(not (pick.NOT_THE_APP.match(p) or pick.TESTS.match(p)) for c in other for p in pick.git("diff", "--name-only", "--no-renames", sha, c))

    tries = tour_tries(repo, run) if pick.verdict(jobs, True) != "passed" else []
    for t in tries: print(f"Tour, try {t['attempt']}: {t['who']}, {t['why']}")
    for t in tries:
        if t["who"] == "unknown":
            tell(repo, UNEXPLAINED, f"[Try {t['attempt']}]({t['url']}) of the Duo tour on {sha[:7]}: {t['why']}. A slow Mac can cause this, and so can an app that hangs.\n\n"
                 "It gets another go by itself. This list is so that somebody looks for the cause.", t["url"])
    again, say = decide([t["who"] for t in tries], newer)
    if newer: print("A newer app is on its way, so it gets the tour.")
    held = []
    if say: held.append(f"The Duo tour has failed {len(tries)} time{'s' if len(tries) > 1 else ''} on {sha[:7]}:\n\n" + "\n".join(f"- [try {t['attempt']}]({t['url']}): {t['why']}" for t in tries)
                        + ("\n\nThat's its Mac's doing, as far as the log shows, so it's trying again by itself." if again else "\n\nThe last one isn't its Mac's doing, so it won't run again by itself."))
    if pick.verdict(jobs, False) == "failed" and not newer:
        bad = [j for j in jobs if not pick.is_tour(j) and j["conclusion"] in ("failure", "timed_out")]
        held.append(f"CI failed on {sha[:7]}, and nothing runs it again by itself:\n\n" + "\n".join(f"- [{j['name']}]({j['html_url']})" for j in bad))
    changes = waiting(sha) if held else ""
    this = f"{url}/attempts/{run['run_attempt']}"
    if changes: tell(repo, STUCK, "\n\n".join(held) + f"\n\n**Waiting for TestFlight:**\n{changes}\n\nFrom [attempt {run['run_attempt']}]({this}).", this + ")")
    if again: gh("run", "rerun", str(run["id"]), "--job", str(tries[-1]["id"]), "-R", repo); print("The tour is running again.")


if __name__ == "__main__": main()
