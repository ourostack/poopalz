#!/usr/bin/env python3
"""Adds missing local tags from deployments and legacy TestFlight statuses.

    tags.py <owner/repo> [--migrate]
"""
import json, re, subprocess, sys

QUERY = """query($owner: String!, $name: String!, $cursor: String) { repository(owner: $owner, name: $name) {
  deployments(environments: ["testflight-builds"], first: 100, after: $cursor, orderBy: {field: CREATED_AT, direction: DESC}) {
    pageInfo { hasNextPage endCursor }
    nodes { id description commit { oid } latestStatus { state } }
  }
} }"""
LEGACY_QUERY = """query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { ref(qualifiedName: "refs/heads/main") {
  target { ... on Commit { history(first: 100) { nodes { oid status { context(name: "TestFlight") { state description } } } } } } } } }"""


def missing(deployments, tags):
    """{tag: sha} for each shipped deployment that has no tag."""
    found = {}
    for deployment in deployments:
        state = (deployment.get("latestStatus") or {}).get("state")
        build = re.fullmatch(r"Build (\d+)", deployment.get("description") or "")
        sha = (deployment.get("commit") or {}).get("oid")
        if state in {"SUCCESS", "INACTIVE"} and build and sha and f"testflight/{build[1]}" not in tags:
            found[f"testflight/{build[1]}"] = sha
    return found


def legacy(commits):
    """Builds recorded by the TestFlight status before deployments became authoritative."""
    found = {}
    for commit in commits:
        status = (commit.get("status") or {}).get("context") or {}
        build = re.fullmatch(r"Build (\d+) is on TestFlight", status.get("description") or "")
        if status.get("state") == "SUCCESS" and build:
            found.setdefault(f"Build {build[1]}", commit["oid"])
    return sorted(({"description": description, "oid": oid} for description, oid in found.items()),
                  key=lambda old: int(old["description"].split()[1]))


def include_legacy(deployments, commits):
    """Keep pre-deployment builds visible while the TestFlight workflow migrates their records."""
    known = {deployment.get("description") for deployment in deployments}
    deployments.extend({"description": old["description"], "commit": {"oid": old["oid"]}, "latestStatus": {"state": "SUCCESS"}}
                       for old in legacy(commits) if old["description"] not in known)
    return deployments


def run(*args, **kwargs): return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs).stdout


def old_statuses(owner, name):
    answer = json.loads(run("gh", "api", "graphql", "-f", "query=" + LEGACY_QUERY, "-F", "owner=" + owner, "-F", "name=" + name))
    return answer["data"]["repository"]["ref"]["target"]["history"]["nodes"]


def shipped(owner, name):
    deployments, cursor = [], None
    while True:
        args = ["gh", "api", "graphql", "-f", "query=" + QUERY, "-F", "owner=" + owner, "-F", "name=" + name]
        if cursor: args += ["-F", "cursor=" + cursor]
        page = json.loads(run(*args))["data"]["repository"]["deployments"]
        deployments.extend(page["nodes"])
        if not page["pageInfo"]["hasNextPage"]: return deployments
        cursor = page["pageInfo"]["endCursor"]


def migrate(owner, name, deployments, commits):
    records = {deployment.get("description"): deployment for deployment in deployments}
    for old in legacy(commits):
        deployment = records.get(old["description"])
        state = (deployment or {}).get("latestStatus") or {}
        if state.get("state") in {"SUCCESS", "INACTIVE"}:
            continue
        if not deployment:
            body = json.dumps({"ref": old["oid"], "environment": "testflight-builds", "description": old["description"],
                               "auto_merge": False, "required_contexts": []})
            deployment = json.loads(run("gh", "api", "--method", "POST", f"repos/{owner}/{name}/deployments",
                                        "--input", "-", input=body))
            deployments.append(deployment)
            records[old["description"]] = deployment
        run("gh", "api", "--method", "POST", f"repos/{owner}/{name}/deployments/{deployment['id']}/statuses",
            "-f", "state=success", "-f", f"description={old['description']} is on TestFlight")
        deployment.update(description=old["description"], commit={"oid": old["oid"]}, latestStatus={"state": "SUCCESS"})


def main():
    owner, name = sys.argv[1].split("/")
    deployments = shipped(owner, name)
    commits = old_statuses(owner, name)
    if sys.argv[2:] == ["--migrate"]:
        migrate(owner, name, deployments, commits)
    else:
        include_legacy(deployments, commits)
    for tag, sha in missing(deployments, set(run("git", "tag", "--list", "testflight/*").split())).items():
        run("git", "tag", tag, sha)
        print(f"{tag} is on {sha[:7]}, by its TestFlight deployment: GitHub has no such tag.")


if __name__ == "__main__": main()
