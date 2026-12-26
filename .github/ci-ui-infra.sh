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
# - a tap the simulator lost (#532), read from the phone's log in the bundle by scripts/ci-lost-taps.py. Every test that
#   failed for anything else must have lost one of its own taps.
# `aftermath` is XCUITest tripping over a request the machine left hanging in an earlier test. It is no cause by itself.
set -u
log="$1"; bundle="${2:-}"
runner='Lost connection to testmanagerd|never finished bootstrapping|Test runner exited before starting test execution|Simulator device failed to launch [^ ]+\.xctrunner|-Runner \([0-9]+\) encountered an error \(The test runner crashed while preparing to run tests|Failed to establish communication with the test runner|Unable to find a device matching the provided destination specifier|Failed to get list of active applications|Timed out (waiting for AX loaded notification|while loading Accessibility)|xcodebuild (wrote nothing for|was still running after) [0-9]+ s|: error: -\[[^]]+\] : failed(: caught error: "| - )The Mac stalled: a [0-9]+ s wait took [0-9]+ s'
unanswered=': error: -\[[^]]+\] : Failed to (.*: Timed out (while [A-Za-z ]+|waiting for confirmation of orientation change|attempting to launch app)|terminate [^ ]+: Failed to terminate|get background assertion for target app|get launch progress for)|: error: -\[[^]]+\] : Application [^ ]+ does not have a process ID'
aftermath=': error: -\[[^]]+\] : Invalid usage accessing unfinished future result from nested run loop'
others="$(grep ': error: -\[' "$log" | grep -vE "$runner|$unanswered|$aftermath")"
if [ -n "$others" ]; then
  [ -d "$bundle" ] || exit 1
  taps="$(python3 -I "$(dirname "$0")/ci-lost-taps.py" "$bundle" 2>/dev/null)" && [ -n "$taps" ] || exit 1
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
