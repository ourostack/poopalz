#!/usr/bin/env python3
"""Stops a pull request that changes what we keep, or what the privacy pages say, until it says whether people are told in the app.

python3 -I .github/scripts/privacy/promise.py    # HEAD is the pull request merged with main, so HEAD^1 is main
"""
import datetime, html, re, subprocess, sys

PAGES = ["sites/org/public/privacy/index.html", "sites/org/public/health-privacy/index.html"]
APPLE = "Poopalz/Support/PrivacyInfo.xcprivacy"
DATE = re.compile(r"Effective ([A-Z][a-z]+ \d{1,2}, \d{4})")
NOTE = re.compile(r"(Asked in the app|Told in the app|Nobody needs telling): \S.{14,}")
# A pull request can be up for a day or two before it lands, and GitHub's clock is hours ahead of Seattle's.
DAYS = 2


def words(page):
    """What somebody reads on the page, without its date."""
    main = re.search(r"<main\b.*?</main>", page, re.S)
    return DATE.sub("", " ".join(html.unescape(re.sub(r"<[^>]+>", " ", main[0] if main else page)).split()))


def promise(page): return " ".join(re.findall(r"We'll tell you in the app[^.]*\.", words(page)))


def stale(page, today):
    found = DATE.search(page)
    if not found: return "has no \"Effective\" date"
    then = datetime.datetime.strptime(found[1], "%B %d, %Y").date()
    return None if abs((today - then).days) <= DAYS else f"still says {found[0]}"


def keeps_more(sql): return bool(re.search(r"\b(CREATE\s+TABLE|ADD\s+COLUMN)\b", re.sub(r"--.*", "", sql), re.I))


def git(*args): return subprocess.run(["git", "-c", "core.quotePath=false", *args], check=True, capture_output=True, text=True).stdout


def at(ref, path):
    return git("show", f"{ref}:{path}") if git("ls-tree", "--name-only", ref, "--", path) else ""


def check(today):
    changed = git("diff", "--name-only", "--no-renames", "HEAD^1", "HEAD").splitlines()
    why, found = [], []
    for page in PAGES:
        if page not in changed: continue
        now = at("HEAD", page)
        if words(now) == words(at("HEAD^1", page)): continue
        why.append(f"changes what {page} says")
        if now and (wrong := stale(now, today)):
            found.append(f"{page} has new words but {wrong}. Put the day it goes out.")
    why += [f"adds something we keep ({p})" for p in changed if re.fullmatch(r"api/migrations/.+\.sql", p) and keeps_more(at("HEAD", p))]
    if APPLE in changed: why.append(f"changes what we tell Apple we collect ({APPLE})")

    notes = [p for p in changed if re.fullmatch(r"privacy-changes/[^/]+\.md", p) and p != "privacy-changes/README.md" and at("HEAD", p)]
    found += [f"{p} should be one line that starts \"Asked in the app: \" or \"Told in the app: \" and says where, or \"Nobody needs telling: \" and says why."
              for p in notes if not NOTE.fullmatch(at("HEAD", p).strip())]
    if why and not notes:
        promises = " ".join(f"{page.split('/')[-2]} promises: \"{promise(at('HEAD^1', page))}\"" for page in PAGES if at("HEAD^1", page))
        found.append(f"This {why[0]}, and doesn't say whether people are told. {promises} "
                     "If this does what a promise covers, keep the promise first. Either way, add privacy-changes/<what-changed>.md. privacy-changes/README.md says how.")
    for x in found: print(f"::error::{x}")
    if not found: print("The privacy promise is kept.")
    return not found


if __name__ == "__main__": sys.exit(0 if check(datetime.datetime.now(datetime.timezone.utc).date()) else 1)
