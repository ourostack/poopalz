#!/usr/bin/env python3
"""Does this push to main need the phones, and the Duo tour? Not when the same app has already had them (#236).

It compares with the newest commit whose tests really ran, never with the push before: that one's run may have been
skipped, or replaced in the queue.

    untested.py <owner/repo> <sha>    writes phones= and tour=, each yes or no, to $GITHUB_OUTPUT
"""
import os, sys
import pick


def needed(tested, changed, harmless):
    """(yes or no, why). tested: runs that weren't left out or stopped, newest first. changed(sha): paths that differ from here."""
    if not tested: return "yes", "nothing recent was tested"
    there = tested[0]
    paths = [p for p in changed(there["sha"]) if not harmless.match(p)]
    if paths: return "yes", f"{paths[0]}{f' and {len(paths) - 1} more' if len(paths) > 1 else ''} changed since {there['sha'][:7]}, the last commit tested"
    how = "are running again" if there["again"] else "passed" if there["passed"] else "failed"
    return "no", f"the app and its tests are the same as on {there['sha'][:7]}, where they [{how}]({there['url']})"


def main():
    repo, here = sys.argv[1:]
    runs = [r for r in pick.runs_on_main(repo, "ci.yml", set(pick.git("rev-list", here))) if r["head_sha"] != here]
    changed = lambda sha: pick.git("diff", "--name-only", "--no-renames", sha, here)
    ci, tours = [], []
    for r in runs[:40]:
        if ci and tours: break
        more = pick.halves(repo, [r])
        ci += more[0]; tours += more[1]
    for name, answer in (("phones", needed(ci, changed, pick.NOT_THE_APP)), ("tour", needed(tours, changed, pick.NOT_ON_SCREEN))):
        print(f"{name}: {answer[0]}, because {answer[1]}.")
        with open(os.environ.get("GITHUB_OUTPUT", "/dev/null"), "a") as f: f.write(f"{name}={answer[0]}\n")
        with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/null"), "a") as f: f.write(f"- **{name}: {answer[0]}**, because {answer[1]}.\n")


if __name__ == "__main__": main()
