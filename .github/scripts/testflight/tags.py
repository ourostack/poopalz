#!/usr/bin/env python3
"""Which builds are on TestFlight, and from which commit: the one answer for every workflow that needs it.

GitHub lets a workflow tag a commit behind main only while main's workflow files are the same as that commit's, and
builds often come from such a commit (2026-12-23: build 31 had no tag, so it was about to go out again). So
testflight.yml also records each build as a deployment to "testflight-builds", and this reads both.

    tags.py <owner/repo>                  adds to this checkout every testflight/<build> tag it lacks
    tags.py <owner/repo> newest           adds only the newest build's, and prints its name. A shallow checkout will do
    tags.py <owner/repo> testflight/87    the same for that build
"""
import re, subprocess, sys


def run(*args): return subprocess.run(args, check=True, stdout=subprocess.PIPE, text=True).stdout


def shipped(repo):
    """{tag: sha} of every build."""
    lines = run("gh", "api", "--paginate", f"repos/{repo}/deployments?environment=testflight-builds&per_page=100", "--jq", '.[] | "\\(.sha) \\(.description)"')
    lines += run("git", "ls-remote", "--tags", "origin", "testflight/*").replace("refs/tags/", "")
    return {tag: sha for sha, tag in re.findall(r"^(\w{40})\s(testflight/\d+)$", lines, re.M)}


def add(builds):
    # Fetching with a depth would cut a full checkout's history short.
    depth = ["--depth", "1"] if run("git", "rev-parse", "--is-shallow-repository").strip() == "true" else []
    for tag, sha in builds.items():
        run("git", "fetch", "-q", "--no-tags", *depth, "origin", sha)
        run("git", "tag", "-f", tag, sha)


def main():
    repo, *wanted = sys.argv[1:]
    builds = shipped(repo)
    if wanted:
        tag = max(builds, key=lambda t: int(t.split("/")[1])) if wanted == ["newest"] else wanted[0]
        if tag not in builds: sys.exit(f"{tag} isn't a build on TestFlight.")
        add({tag: builds[tag]})
        return print(tag)
    here = run("git", "tag", "--list", "testflight/*").split()
    refused = {tag: sha for tag, sha in builds.items() if tag not in here}
    add(refused)
    for tag, sha in refused.items(): print(f"{tag} is on {sha[:7]}, by its deployment: GitHub has no such tag.")


if __name__ == "__main__": main()
