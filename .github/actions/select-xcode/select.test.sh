#!/usr/bin/env bash
# Tests select.sh against made-up Applications folders. Run: bash .github/actions/select-xcode/select.test.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
select="$here/select.sh"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
failed=0

folder() {
  # folder <name> <app>...: a made-up Applications folder holding those apps.
  local dir="$root/$1"
  shift
  mkdir -p "$dir"
  local app
  for app in "$@"; do mkdir -p "$dir/$app"; done
  echo "$dir"
}

expect() {
  # expect <what> <wanted> <got>
  if [[ "$2" == "$3" ]]; then
    echo "ok: $1"
  else
    echo "FAILED: $1: wanted '$2', got '$3'"
    failed=1
  fi
}

duo="$(folder duo Xcode_26.6.app Xcode_27.0.app Xcode_27.1.app Xcode_27.2.app)"
expect "the runner with Xcode 27.1 uses it, not the newest" "$duo/Xcode_27.1.app" "$(bash "$select" pick "$duo")"

patch="$(folder patch Xcode_27.0.app Xcode_27.1.0.app)"
expect "27.1.0 is 27.1" "$patch/Xcode_27.1.0.app" "$(bash "$select" pick "$patch")"

free="$(folder free Xcode_16.4.app Xcode_26.0.app Xcode_26.6.app Xcode_26.10.app)"
expect "without 27.1, the newest by number (26.10 is after 26.6)" "$free/Xcode_26.10.app" "$(bash "$select" pick "$free")"

beta="$(folder beta Xcode_26.6.app Xcode_27.2_beta.app Xcode_27.3_Release_Candidate.app)"
expect "a beta is never picked" "$beta/Xcode_26.6.app" "$(bash "$select" pick "$beta")"

asked="$(folder asked Xcode_27.1.app Xcode_27.2.app)"
expect "another version can be asked for" "$asked/Xcode_27.2.app" "$(bash "$select" pick "$asked" 27.2)"

plain="$(folder plain Xcode.app)"
expect "only Xcode.app" "$plain/Xcode.app" "$(bash "$select" pick "$plain")"

empty="$(folder empty)"
if bash "$select" pick "$empty" >/dev/null 2>&1; then
  echo "FAILED: a folder with no Xcode should fail"
  failed=1
else
  echo "ok: a folder with no Xcode fails"
fi

at_least() {
  if bash "$select" at-least "$1" "$2"; then echo yes; else echo no; fi
}
expect "27.1 is at least 27.1" yes "$(at_least 27.1 27.1)"
expect "27.1.0 is at least 27.1" yes "$(at_least 27.1.0 27.1)"
expect "28.0 is at least 27.1" yes "$(at_least 28.0 27.1)"
expect "27.0 is not at least 27.1" no "$(at_least 27.0 27.1)"
expect "26.6 is not at least 27.1" no "$(at_least 26.6 27.1)"
expect "26.10 is at least 26.6" yes "$(at_least 26.10 26.6)"
expect "26.6 is at least 26.0" yes "$(at_least 26.6 26.0)"

exit "$failed"
