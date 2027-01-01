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
    names="$(sed -nE 's/^ *func (test[A-Za-z0-9_]*)\(.*/\1/p' "$tests")"
    [ -n "$names" ] || { echo "$tests has no tests"; exit 1; }
    for name in $names; do
      # The app counts a start soon after the last as a bad one, and won't open after two, so each test gets a new install.
      xcrun simctl uninstall "$phone" com.poopalz.pages 2> /dev/null || true
      to="build/$look-$page-$name" run="build/$look-$page-$name.xcresult"
      TEST_RUNNER_LOOK="$look" xcodebuild test-without-building -quiet -project Pages.xcodeproj -scheme Pages -destination "id=$phone" -only-testing:"PagesTests/$page/$name" -resultBundlePath "$run" || result=$?
      [ -d "$run" ] || exit "$result"
      xcrun xcresulttool get test-results summary --path "$run" | jq -r --arg run "$look $page $name" '"\($run): \(.passedTests) passed, \(.failedTests) failed", (.testFailures[]? | .failureText)'
      xcrun xcresulttool export attachments --path "$run" --output-path "$to"
      jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' "$to/manifest.json" | while IFS=$'\t' read -r file picture; do
        case "$picture" in *-light*|*-dark*) mv "$to/$file" "pictures/${picture%%_*}.png" ;; esac
      done
    done
  done
done
[ "$result" = 0 ] || exit "$result"
../look.sh seen iphone
