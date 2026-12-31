#!/bin/bash
# Builds the app, presses the reaction on a simulator and keeps the pictures. Needs a Mac with Xcode and XcodeGen.
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate
phone="$(xcrun simctl list devices available -j | jq -r '[.devices | to_entries[] | select(.key | contains("iOS")) | .value[] | select(.name | startswith("iPhone"))] | last | .udid')"
xcrun simctl bootstatus "$phone" -b > /dev/null
rm -rf build pictures
result=0
xcodebuild test -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone" -resultBundlePath build/Pages.xcresult || result=$?
[ -d build/Pages.xcresult ] || exit "$result"
xcrun xcresulttool get test-results summary --path build/Pages.xcresult | jq -r '"\(.passedTests) passed, \(.failedTests) failed", (.testFailures[]? | .failureText)'
xcrun xcresulttool export attachments --path build/Pages.xcresult --output-path pictures
jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' pictures/manifest.json | while IFS=$'\t' read -r file name; do
  case "$name" in toilet-*) mv "pictures/$file" "pictures/${name%%_*}.png" ;; esac
done
exit "$result"
