#!/bin/sh
# CI only: did a UI test run fail because of the machine rather than the app?
#
#   sh scripts/ci-ui-infra.sh <xcodebuild log> [result bundle]
#
# Prints the cause and exits 0 when the run earns another go, on a fresh runner; exits 1 otherwise. A test failure that
# isn't the machine's, such as a failed assertion, always exits 1, whatever the machine did beside it (#393). Machine
# failures:
# - `runner`: the test runner or its simulator went away (#42, #84) or never started (#289, #420), or scripts/ci-quiet-watch.sh
#   stopped xcodebuild, because its log went quiet (#164) or it ran too long (#199, #299), or the whole Mac stopped for
#   a while, so a wait of the test's own overran (`OuroDuoHinge`, #425);
# - `unanswered`: XCUITest asked the simulator for something and got no answer: a screenshot (#43), a launch (#267), a
#   process for the app it launched, an end to one, a turn, a read of the screen, a key press (#385). A read times out this way
#   only when the app did answer and a slow Mac took over a minute to finish it. An app that hangs for 30 s fails with
#   "process main thread busy" instead, which always exits 1 (#393).
# - a tap the simulator lost (#532), read from the phone's log in the bundle by `lost_taps` below. Every test that
#   failed for anything else must have lost one of its own taps.
# `aftermath` is XCUITest tripping over a request the machine left hanging in an earlier test. It is no cause by itself.
set -u
log="$1"; bundle="${2:-}"
runner='Lost connection to testmanagerd|never finished bootstrapping|Test runner exited before starting test execution|Simulator device failed to launch [^ ]+\.xctrunner|-Runner \([0-9]+\) encountered an error \(The test runner crashed while preparing to run tests|Failed to establish communication with the test runner|Unable to find a device matching the provided destination specifier|Failed to get list of active applications|Timed out (waiting for AX loaded notification|while loading Accessibility)|xcodebuild (wrote nothing for|was still running after) [0-9]+ s|: error: -\[[^]]+\] : failed(: caught error: "| - )The Mac stalled: a [0-9]+ s wait took [0-9]+ s'
unanswered=': error: -\[[^]]+\] : Failed to (.*: Timed out (while [A-Za-z ]+|waiting for confirmation of orientation change|attempting to launch app)|terminate [^ ]+: Failed to terminate|get background assertion for target app|get launch progress for)|: error: -\[[^]]+\] : Application [^ ]+ does not have a process ID'
aftermath=': error: -\[[^]]+\] : Invalid usage accessing unfinished future result from nested run loop'
# Prints each failed test that lost a tap to the simulator, as Class/test. XCUITest makes a pretend touch screen for each
# touch. Sometimes the simulator sets up two for one finger, and the tap never reaches the app, though XCUITest reports it as
# made. The phone's log shows it:
# - cancelled: a finger went down and never came up, and its touch screen was taken away with it still touching;
# - never landed: a touch screen came and went with no finger on it. Typing looks the same, so the test's steps are matched to
#   the touch screens in order, and only when there are as many of one as of the other: the two clocks can be 0.2 s apart.
# A bundle with no readable phone log names no test, so the failure stays the app's.
lost_taps() {
  python3 -I - "$1" <<'PY'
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


main(sys.argv[1])
PY
}
others="$(grep ': error: -\[' "$log" | grep -vE "$runner|$unanswered|$aftermath")"
if [ -n "$others" ]; then
  [ -d "$bundle" ] || exit 1
  taps="$(lost_taps "$bundle" 2>/dev/null)" && [ -n "$taps" ] || exit 1
  # `-[Target.Class test]` in xcodebuild's own words, `-[Class/test()]` in the results'.
  echo "$others" | sed -E 's/.*: error: -\[([^].]+\.)?([^] ./]+)[ /]([^]()]+)(\(\))?\].*/\2\/\3/' | sort -u |
    while IFS= read -r test; do echo "$taps" | grep -qxF "$test" || exit 1; done || exit 1
  echo "The simulator lost a tap in $(echo "$taps" | tr '\n' ' ' | sed 's/ $//')"
  exit 0
fi
cause="$({ cat "$log"; test -n "$bundle" && xcrun xcresulttool get test-results summary --path "$bundle" 2>/dev/null; } |
  grep -m1 -oE "$runner|$unanswered" | head -1)"
[ -n "$cause" ] || exit 1
echo "${cause#: error: }"
