#!/usr/bin/env python3
"""TestFlight's What to Test, from the notes in whats-new/ (its README says how to write one).

    notes.py check                      a pull request's merge commit: a change to the app brings a note, and every note reads well
    notes.py write [<last build's sha>] prints What to Test for the commit checked out here (needs its whole history)
"""
import os, re, subprocess, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pick import NOT_THE_APP, TESTS

NOTHING = "Nothing to see."
LONGEST = 200
# In the app, but nothing a person sees comes from a change to these alone. Ouro UI's own updates change only project.yml.
UNSEEN = re.compile(r"^(Packages/[^/]+/Tests/|distribution/|walks/|project\.yml$|ouro-check\.json$|\.gitignore$)|(^|/)Package\.(swift|resolved)$")
NOT_FOR_TESTERS = [
    (re.compile(r"#\d"), "a pull request or issue number"),
    (re.compile(r"\bv?\d+\.\d+"), "a version number"),
    (re.compile(r"\b(Ouro UI|CI|API|SDK|pull request|refactor\w*|workflow|commit|unit test\w*)\b"), "a word about our own tools"),
    (re.compile(r"https?://|\]\(|[`*_<>]|^[#-]"), "a link or Markdown, which TestFlight shows as typed"),
    (re.compile("[\u2600-\u27bf\ufe0f\U0001f000-\U0001faff]"), "an emoji, which App Store Connect takes out. Say it in words"),
]


def problems(name, text):
    """What stops this note from being read at a glance by somebody who only uses the app."""
    text = text.strip()
    if text == NOTHING: return []
    found = [f"{name}: has {what}." for pattern, what in NOT_FOR_TESTERS if pattern.search(text)]
    if "\n" in text: found.append(f"{name}: is more than one line.")
    if len(text) > LONGEST: found.append(f"{name}: is {len(text)} characters. Keep it to {LONGEST}.")
    if len(re.findall(r"[.!?](?=\s|$)", text)) < 2: found.append(f"{name}: needs two sentences: what's new, then where to find it.")
    return found


def seen(paths):
    """The changed files a person using the app might notice."""
    return [p for p in paths if not (NOT_THE_APP.match(p) or TESTS.match(p) or UNSEEN.search(p))]


def compose(new, lately):
    """new: notes added since the last build. lately: older ones, for people who missed a build. Both newest first."""
    lines = ["New to try:", *(f"• {n}" for n in new)] if new else ["Nothing new to try in this build."]
    if lately: lines += ["", "Also new lately:", *(f"• {n}" for n in lately)]
    # App Store Connect takes 4,000 characters.
    while len("\n".join(lines)) > 3900: lines.pop()
    return "\n".join(lines) + "\n"


def git(*args): return subprocess.run(["git", "-c", "core.quotePath=false", *args], check=True, capture_output=True, text=True).stdout


def is_note(path): return re.fullmatch(r"whats-new/[^/]+\.md", path) and path != "whats-new/README.md"


def read(path):
    with open(path, encoding="utf-8") as f: return f.read().strip()


def write(last):
    now = [p for p in git("ls-files", "whats-new").splitlines() if is_note(p)]
    before = set(git("ls-tree", "-r", "--name-only", last, "whats-new").splitlines()) if last else set()
    # When each note arrived, newest first.
    added, when = {}, 0
    for line in git("log", "--first-parent", "--diff-filter=A", "--no-renames", "--name-only", "--format=@%ct", "--", "whats-new").splitlines():
        if line.startswith("@"): when = int(line[1:])
        elif line: added.setdefault(line, when)
    notes = [p for p in sorted(now, key=lambda p: -added.get(p, 0)) if read(p) != NOTHING]
    recent = time.time() - 14 * 86400
    return compose([read(p) for p in notes if p not in before], [read(p) for p in notes if p in before and added.get(p, 0) > recent][:3])


def check():
    changed = git("diff", "--name-only", "--no-renames", "HEAD^1", "HEAD").splitlines()
    new = [p for p in git("diff", "--name-only", "--no-renames", "--diff-filter=A", "HEAD^1", "HEAD").splitlines() if is_note(p)]
    found = [x for p in git("ls-files", "whats-new").splitlines() if is_note(p) for x in problems(p, read(p))]
    app = seen(changed)
    if app and not new:
        found.append(f"This changes the app ({app[0]}{f' and {len(app) - 1} more' if len(app) > 1 else ''}) and tells testers nothing. "
                     f"Add whats-new/<what-changed>.md: one line saying what's new and where to find it, or \"{NOTHING}\" if nobody could notice. whats-new/README.md has examples.")
    for x in found: print(f"::error::{x}")
    if not found: print("Testers' notes are fine.")
    return not found


if __name__ == "__main__":
    if sys.argv[1:] == ["check"]: sys.exit(0 if check() else 1)
    if sys.argv[1:2] == ["write"]: sys.stdout.write(write(sys.argv[2] if len(sys.argv) > 2 else ""))
    else: sys.exit(__doc__)
