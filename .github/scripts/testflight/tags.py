#!/usr/bin/env python3
"""Adds to this checkout the testflight/<build> tags GitHub refused, so git shows every build that shipped.

GitHub lets a workflow tag a commit behind main only while main's workflow files are the same as that commit's, and
builds often come from such a commit (2026-12-23: build 31 had no tag, so it was about to go out again). So
testflight.yml also leaves a "TestFlight" status naming the build on its commit, and this reads those back.

    tags.py <owner/repo>    needs main's history: actions/checkout with fetch-depth: 0
"""
import json, re, subprocess, sys

QUERY = """query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { ref(qualifiedName: "refs/heads/main") {
  target { ... on Commit { history(first: 100) { nodes { oid status { context(name: "TestFlight") { state description } } } } } } } } }"""


def missing(commits, tags):
    """{tag: sha} for each build a commit's status names that has no tag. commits: GraphQL's nodes."""
    found = {}
    for c in commits:
        status = (c["status"] or {}).get("context") or {}
        # testflight.yml's own words.
        build = re.fullmatch(r"Build (\d+) is on TestFlight", status.get("description") or "")
        if status.get("state") == "SUCCESS" and build and f"testflight/{build[1]}" not in tags: found[f"testflight/{build[1]}"] = c["oid"]
    return found


def run(*args): return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def main():
    owner, name = sys.argv[1].split("/")
    answer = json.loads(run("gh", "api", "graphql", "-f", "query=" + QUERY, "-F", "owner=" + owner, "-F", "name=" + name))
    commits = answer["data"]["repository"]["ref"]["target"]["history"]["nodes"]
    for tag, sha in missing(commits, set(run("git", "tag", "--list", "testflight/*").split())).items():
        run("git", "tag", tag, sha)
        print(f"{tag} is on {sha[:7]}, by its TestFlight status: GitHub has no such tag.")


if __name__ == "__main__": main()
