#!/usr/bin/env python3
"""CI only: which failed tests lost a tap to the simulator? Prints each as Class/test, one to a line.

  python3 -I scripts/ci-lost-taps.py <result bundle>

XCUITest makes a pretend touch screen for each touch. Sometimes the simulator sets up two of them for one finger, and the
tap never reaches the app, though XCUITest reports it as made (#532). The phone's own log, in the bundle, shows it:
- cancelled: a finger went down and never came up, and its touch screen was taken away with it still touching;
- never landed: a touch screen came and went with no finger on it. Typing looks the same, so the test's steps are matched
  to the touch screens in order, and only when there are as many of one as of the other: the two clocks can be 0.2 s apart.
A bundle with no readable phone log names no test, so the failure stays the app's."""
import datetime
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

TOUCHES = ("Tap", "Double", "Two", "Press", "Swipe", "Drag", "Long")


def tool(*args):
    return subprocess.run(args, capture_output=True, text=True, timeout=900, check=True).stdout


def results(bundle, *what):
    return json.loads(tool("xcrun", "xcresulttool", "get", "test-results", *what, "--path", bundle))


def times(activities):
    """Each go at a test: when it began and ended, and the words of each step that sent an event, in order."""
    for run in activities.get("testRuns", []):
        at, sent = [], []

        def read(steps, above):
            for step in steps:
                title, start = step.get("title", ""), step.get("startTime")
                if start:
                    at.append(start)
                    if title.startswith("Synthesize event"):
                        sent.append((start, above))
                read(step.get("childActivities", []), above if title.startswith("Synthesize") else title)

        read(run.get("activities", []), "")
        if at:
            yield min(at) - 1, max(at) + 2, [words for _, words in sorted(sent)]


def fingers(log):
    """Every pretend touch screen in the phone's log: when it came, and whether its finger landed and was cancelled."""
    screens = {}
    for line in log.splitlines():
        when = re.match(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+", line)
        sender = re.search(r"sender(?:ID:)? ?(?:0x)?([0-9A-Fa-f]{8,})", line)
        if sender and when:
            began = datetime.datetime.strptime(when[0], "%Y-%m-%d %H:%M:%S.%f").replace(tzinfo=datetime.timezone.utc)
            screen = screens.setdefault(sender[1].upper(), {"at": began.timestamp(), "landed": False, "cancelled": False})
            if "did disappear" in line and re.search(r"contacts: \[pathIndex.*touching", line):
                screen["cancelled"] = True
        elif screens and "presence: touching" in line:
            # The line names no touch screen. A test has one finger down at a time, so it's the newest one's.
            screens[next(reversed(screens))]["landed"] = True
    return list(screens.values())


def lost(began, ended, steps, screens):
    mine = [screen for screen in screens if began <= screen["at"] <= ended]
    if any(screen["cancelled"] for screen in mine):
        return True
    return len(steps) == len(mine) and any(step.startswith(TOUCHES) and not screen["landed"] for step, screen in zip(steps, mine))


def main(bundle):
    failed = {f["testIdentifierString"] for f in results(bundle, "summary").get("testFailures", [])}
    with tempfile.TemporaryDirectory() as folder:
        tool("xcrun", "xcresulttool", "export", "diagnostics", "--path", bundle, "--output-path", folder)
        screens = []
        for archive in Path(folder).rglob("*.logarchive"):
            screens += fingers(tool("env", "TZ=UTC", "log", "show", "--archive", str(archive), "--style", "compact", "--predicate",
                                    'process == "backboardd" AND category == "TouchEvents"'))
    for test in sorted(failed):
        if any(lost(*go, screens) for go in times(results(bundle, "activities", "--test-id", test))):
            print(test.removesuffix("()"))


if __name__ == "__main__":
    main(sys.argv[1])
