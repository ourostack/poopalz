#!/bin/bash
# Builds the app, presses each page on a simulator and keeps the pictures. Needs a Mac with Xcode, XcodeGen and Node.
#   press.sh          both, on the iPhone in $UDID, or else the last one this Mac has
#   press.sh build    only builds, so the iPhone can start up meanwhile
#   press.sh press    only presses what was built. With PART=2/3, the second of three parts (part.mjs).
set -euo pipefail
cd "$(dirname "$0")"
phone="${UDID:-$(xcrun simctl list devices available -j | jq -r '[.devices | to_entries[] | select(.key | contains("iOS")) | .value[] | select(.name | startswith("iPhone"))] | last | .udid')}"

if [ "${1:-build}" = build ]; then
  ../look.sh iphone
  node ../lists.mjs iphone
  xcodegen generate
  rm -rf build
  xcodebuild build-for-testing -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone" -derivedDataPath build/made
fi
[ "${1:-press}" = press ] || exit 0

xcrun simctl bootstatus "$phone" -b > /dev/null
rm -rf pictures
mkdir pictures
# With this file Xcode needn't open the project, and look for its packages, for every test.
made="$(ls "$PWD"/build/made/Build/Products/*.xctestrun)"
result=0
# press <look> <test>..., in one run of Xcode. The pictures' names say the look.
press() {
  local look="$1" run test only=()
  shift
  run="build/$look-${1//\//-}"
  for test in "$@"; do only+=(-only-testing:"PagesTests/$test"); done
  # Each test starts the app as new by itself (Tests/Fresh.swift). Only a new install makes iOS ask about notifications again.
  xcrun simctl uninstall "$phone" com.poopalz.pages 2> /dev/null || true
  TEST_RUNNER_LOOK="$look" xcodebuild test-without-building -quiet -xctestrun "$made" -destination "id=$phone" "${only[@]}" -resultBundlePath "$run.xcresult" || result=$?
  [ -d "$run.xcresult" ] || { echo "$look $* left no result." >&2; exit 1; }
  xcrun xcresulttool get test-results summary --path "$run.xcresult" > "$run.json"
  jq -r --arg run "$look $*" '"\($run): \(.passedTests) passed, \(.failedTests) failed", (.testFailures[]? | "\(.testName): \(.failureText)")' "$run.json"
  # Xcode is also content when it found no such test, or skipped it.
  jq -e --argjson all $# '.passedTests == $all and .failedTests == 0' "$run.json" > /dev/null || result=1
  xcrun xcresulttool export attachments --path "$run.xcresult" --output-path "$run"
  # A test that was skipped, or has no pictures, may leave no list of them.
  [ -f "$run/manifest.json" ] || return 0
  jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' "$run/manifest.json" | while IFS=$'\t' read -r file picture; do
    case "$picture" in *-light*|*-dark*) mv "$run/$file" "pictures/${picture%%_*}.png" ;; esac
  done
}
# still-light is with Reduce Motion, which only something that moves by itself needs.
motion() { xcrun simctl spawn "$phone" defaults write com.apple.Accessibility ReduceMotionEnabled -bool "$1"; }
presses="$(node part.mjs "${PART:-1/1}")"
now=
while read -r look tests <&3; do
  if [ "$look" != "$now" ]; then
    xcrun simctl ui "$phone" appearance "${look#still-}"
    if [ "$look" = still-light ]; then motion true; fi
    now="$look"
  fi
  # shellcheck disable=SC2086 # names of tests, without spaces
  press "$look" $tests
done 3<<< "$presses"
if [ "$now" = still-light ]; then motion false; fi
[ "$result" = 0 ] || exit "$result"
# A part may not have the pictures this reads, so the-toilet.yml reads them once all the parts are in.
[ -n "${PART:-}" ] || ../look.sh seen iphone
