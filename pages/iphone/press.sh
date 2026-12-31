#!/bin/bash
# Builds the app, presses each page on a simulator and keeps the pictures. Needs a Mac with Xcode, XcodeGen and Node.
set -euo pipefail
cd "$(dirname "$0")"
../look.sh iphone
xcodegen generate
phone="$(xcrun simctl list devices available -j | jq -r '[.devices | to_entries[] | select(.key | contains("iOS")) | .value[] | select(.name | startswith("iPhone"))] | last | .udid')"
xcrun simctl bootstatus "$phone" -b > /dev/null
rm -rf build pictures
mkdir pictures
xcodebuild build-for-testing -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone"
result=0
for look in light dark; do
  # A second start soon after the first can count as a bad one, so each look gets a new install.
  xcrun simctl uninstall "$phone" com.poopalz.pages 2> /dev/null || true
  xcrun simctl ui "$phone" appearance "$look"
  run="build/$look.xcresult"
  TEST_RUNNER_LOOK="$look" xcodebuild test-without-building -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone" -resultBundlePath "$run" || result=$?
  [ -d "$run" ] || exit "$result"
  xcrun xcresulttool get test-results summary --path "$run" | jq -r --arg look "$look" '"\($look): \(.passedTests) passed, \(.failedTests) failed", (.testFailures[]? | .failureText)'
  xcrun xcresulttool export attachments --path "$run" --output-path "build/$look"
  jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' "build/$look/manifest.json" | while IFS=$'\t' read -r file name; do
    case "$name" in *-light*|*-dark*) mv "build/$look/$file" "pictures/${name%%_*}.png" ;; esac
  done
done
[ "$result" = 0 ] || exit "$result"
../look.sh seen iphone
