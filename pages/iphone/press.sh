#!/bin/bash
# Builds the app, presses each page on a simulator and keeps the pictures. Needs a Mac with Xcode, XcodeGen and Node.
set -euo pipefail
cd "$(dirname "$0")"
../look.sh iphone
node ../lists.mjs iphone
xcodegen generate
phone="$(xcrun simctl list devices available -j | jq -r '[.devices | to_entries[] | select(.key | contains("iOS")) | .value[] | select(.name | startswith("iPhone"))] | last | .udid')"
xcrun simctl bootstatus "$phone" -b > /dev/null
rm -rf build pictures
mkdir pictures
xcodebuild build-for-testing -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone"
result=0
for look in light dark; do
  xcrun simctl ui "$phone" appearance "$look"
  for tests in Tests/*.swift; do
    page="$(basename "$tests" .swift)"
    # The app counts a start soon after the last as a bad one, and won't open after two, so each page gets a new install.
    xcrun simctl uninstall "$phone" com.poopalz.pages 2> /dev/null || true
    run="build/$look-$page.xcresult"
    TEST_RUNNER_LOOK="$look" xcodebuild test-without-building -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone" -only-testing:"PagesTests/$page" -resultBundlePath "$run" || result=$?
    [ -d "$run" ] || exit "$result"
    xcrun xcresulttool get test-results summary --path "$run" | jq -r --arg run "$look $page" '"\($run): \(.passedTests) passed, \(.failedTests) failed", (.testFailures[]? | .failureText)'
    xcrun xcresulttool export attachments --path "$run" --output-path "build/$look-$page"
    jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' "build/$look-$page/manifest.json" | while IFS=$'\t' read -r file name; do
      case "$name" in *-light*|*-dark*) mv "build/$look-$page/$file" "pictures/${name%%_*}.png" ;; esac
    done
  done
done
[ "$result" = 0 ] || exit "$result"
../look.sh seen iphone
