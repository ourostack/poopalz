#!/usr/bin/env python3
"""Stops a pull request that changes what we keep, or what the privacy pages say, until it says whether people are told in the app.

python3 -I .github/scripts/privacy/promise.py    # HEAD is the pull request merged with main, so HEAD^1 is main
"""
import collections, datetime, html, re, subprocess, sys, zoneinfo

# Each page, and where it was before the sites moved to Astro.
PAGES = {f"sites/org/src/pages/{name}.astro": f"sites/org/public/{name}/index.html" for name in ("privacy", "health-privacy")}
# Words some of those pages share with the other site's.
SHARED = "sites/shared/lib/strangers.ts"
APPLE = "Poopalz/Support/PrivacyInfo.xcprivacy"
DATE = re.compile(r"[Ee]ffective ([A-Z][a-z]+ \d{1,2}, \d{4})")
NOTE = re.compile(r"(Asked in the app|Told in the app|Nobody needs telling): \S.{4,}")
# Somewhere new to keep things, or a new thing the phone can tell us.
MORE = {
    r"api/migrations/.+\.sql": re.compile(r"\bCREATE\s+(?:VIRTUAL\s+)?TABLE\b|\bALTER\s+TABLE\s+\S+\s+ADD\b", re.I),
    r"(api|sites/\w+)/wrangler\.toml": re.compile(r"^\[\[(?!migrations|rules|ratelimits|send_email)[\w.]+\]\]|^\s*invocation_logs\s*=\s*true", re.M),
    r"project\.yml|.+\.(plist|entitlements)": re.compile(r"NS\w+UsageDescription|com\.apple\.developer\.[\w.-]+"),
}
# A pull request can be up for a day or two before it lands.
DAYS = 2


def words(page):
    """What somebody reads on the page, without its date."""
    main = re.search(r"<(main|Site)\b.*</\1>", page, re.S)
    text = re.sub(r"</?(a|b|strong|em|i|span)\b[^>]*>", "", main[0] if main else page)
    return " ".join(DATE.sub("", html.unescape(re.sub(r"<[^>]+>", " ", text))).split())


def promise(page): return " ".join(re.findall(r"We'll tell you in the app[^.]*\.", words(page)))


def stale(page, before, today):
    found, old = DATE.search(page), DATE.search(before)
    if not found: return "has no \"Effective\" date"
    then = datetime.datetime.strptime(found[1], "%B %d, %Y").date()
    fine = then == today if old and old[1] == found[1] else abs((today - then).days) <= DAYS
    return None if fine else f"still says {found[1]}"


def keeps_more(pattern, now, before):
    counts = [collections.Counter(pattern.findall(re.sub(r"(--|#).*", "", text))) for text in (now, before)]
    return bool(counts[0] - counts[1])


def shared(ref): return re.findall(r'"([^"]*)"', at(ref, SHARED))


def git(*args): return subprocess.run(["git", "-c", "core.quotePath=false", *args], check=True, capture_output=True, text=True).stdout


def at(ref, path):
    return git("show", f"{ref}:{path}") if git("ls-tree", "--name-only", ref, "--", path) else ""


def before(page): return at("HEAD^1", page) or at("HEAD^1", PAGES[page])


def check(today):
    changed = git("diff", "--name-only", "--no-renames", "HEAD^1", "HEAD").splitlines()
    why, found = [], []
    reworded = at("HEAD^1", SHARED) and shared("HEAD") != shared("HEAD^1")
    for page in PAGES:
        now = at("HEAD", page)
        if words(now) == words(before(page)) and not (reworded and "@/lib/strangers" in now): continue
        why.append(f"changes what {page} says")
        if now and (wrong := stale(now, before(page), today)):
            found.append(f"{page} has new words but {wrong}. Put the day it goes out.")
    why += [f"adds something we can keep or see ({p})" for p in changed for path, pattern in MORE.items()
            if re.fullmatch(path, p) and keeps_more(pattern, at("HEAD", p), at("HEAD^1", p))]
    if APPLE in changed: why.append(f"changes what we tell Apple we collect ({APPLE})")

    notes = [p for p in changed if re.fullmatch(r"privacy-changes/[^/]+\.md", p) and p != "privacy-changes/README.md" and at("HEAD", p)]
    found += [f"{p} should be one line that starts \"Asked in the app: \" or \"Told in the app: \" and says where, or \"Nobody needs telling: \" and says why."
              for p in notes if not NOTE.fullmatch(at("HEAD", p).strip())]
    if why and not notes:
        promises = " ".join(f"{page.split('/')[-1].removesuffix('.astro')} promises: \"{promise(before(page))}\"" for page in PAGES if before(page))
        found.append(f"This {', '.join(why)}, and doesn't say whether people are told. {promises} "
                     "If this does what a promise covers, keep the promise first. Either way, add privacy-changes/<what-changed>.md. privacy-changes/README.md says how.")
    for x in found: print(f"::error::{x}")
    if not found: print("The privacy promise is kept.")
    return not found


if __name__ == "__main__": sys.exit(0 if check(datetime.datetime.now(zoneinfo.ZoneInfo("America/Los_Angeles")).date()) else 1)
