#!/usr/bin/env python3
"""Does this push to main need the phones, and the Duo tour? Not when the same app has already had them (#236).

It compares with the newest commit whose tests really ran, never with the push before: that one's run may have been
skipped, or replaced in the queue.

    untested.py <owner/repo> <sha>    writes phones= and tour=, each yes or no, to $GITHUB_OUTPUT

A pull request goes by what it changes, because main is tested on its own (#299).

    untested.py    in a checkout of a pull request merged with main, writes phones= and walk=
"""
import os, re, sys
import pick


# For each half: what can't change its result, and what can't be the fix once it has failed.
PHONES, TOUR = (pick.NOT_THE_APP, pick.NOT_A_FIX), (pick.NOT_ON_SCREEN, pick.NOT_A_TOUR_FIX)

# None of this is the app, but a pull request that changes it can change what the phones find, so it gets them. Everything else
# under scripts/ and .github/ is left out by name: no phone job runs or reads it, and what decides whether they run has its
# own tests (pick.test.py, again.test.py). A phone job that starts to read another file adds it here.
CHECKS = re.compile(r"^(\.github/(actions/|workflows/ci\.yml$)|api/test/log-vectors\.json$|pages/saved/|pages/on-the-phone\.md$)")
# The two-phone walk runs against the API too, through a script of its own (two-phones.yml).
WALK = re.compile(r"^(api/(?!.*\.md$)|scripts/walk-api\.mjs$|\.github/workflows/two-phones\.yml$)")


def needed(tested, changed, half):
    """(yes or no, why). tested: runs that weren't left out or stopped, newest first. changed(sha): paths that differ from here."""
    if not tested: return "yes", "nothing recent was tested"
    there = tested[0]
    paths = [p for p in changed(there["sha"]) if not half[0 if there["passed"] else 1].match(p)]
    if paths: return "yes", f"{paths[0]}{f' and {len(paths) - 1} more' if len(paths) > 1 else ''} changed since {there['sha'][:7]}, the last commit tested"
    how = "are running again" if there["again"] else "passed" if there["passed"] else "failed"
    return "no", f"nothing that matters to them changed since {there['sha'][:7]}, where they [{how}]({there['url']})"


def proposed(paths, more=()):
    """(yes or no, why) for a pull request that changes these paths. more: what matters besides the app and the checks."""
    if not paths: return "yes", "no change was found"
    paths = [p for p in paths if not pick.NOT_THE_APP.match(p) or any(r.match(p) for r in (CHECKS, *more))]
    return ("yes", f"it changes {paths[0]}{f' and {len(paths) - 1} more' if len(paths) > 1 else ''}") if paths else ("no", "nothing it changes matters to them")


def write(answers):
    for name, answer in answers.items():
        print(f"{name}: {answer[0]}, because {answer[1]}.")
        with open(os.environ.get("GITHUB_OUTPUT", "/dev/null"), "a") as f: f.write(f"{name}={answer[0]}\n")
        with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/null"), "a") as f: f.write(f"- **{name}: {answer[0]}**, because {answer[1]}.\n")


def main():
    if len(sys.argv) == 1:
        # Only a merge has a second parent. Without one this stops with an error, and everything runs.
        pick.git("rev-parse", "--verify", "HEAD^2")
        paths = pick.git("diff", "--name-only", "--no-renames", "HEAD^1", "HEAD")
        return write({"phones": proposed(paths), "walk": proposed(paths, [WALK])})
    repo, here = sys.argv[1:]
    runs = [r for r in pick.runs_on_main(repo, "ci.yml", set(pick.git("rev-list", here))) if r["head_sha"] != here]
    changed = lambda sha: pick.git("diff", "--name-only", "--no-renames", sha, here)
    ci, tours = [], []
    for r in runs[:40]:
        if ci and tours: break
        more = pick.halves(repo, [r])
        ci += more[0]; tours += more[1]
    write({"phones": needed(ci, changed, PHONES), "tour": needed(tours, changed, TOUR)})


if __name__ == "__main__": main()
