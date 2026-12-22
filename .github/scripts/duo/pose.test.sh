#!/usr/bin/env bash
# Tests pose.sh's plan: which Device Hub buttons each pose presses. Run: bash .github/scripts/duo/pose.test.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
pose="$here/pose.sh"
failed=0

expect() {
  # expect <what> <wanted, steps joined by " > "> <pose> <turns>
  local got
  got="$(bash "$pose" plan "$3" "$4" | paste -sd'>' - | sed 's/>/ > /g')"
  if [[ "$got" == "$2" ]]; then
    echo "ok: $1"
  else
    echo "FAILED: $1: wanted '$2', got '$got'"
    failed=1
  fi
}

expect "a new Duo opens wide with no turn" "Open > turns 0" open-wide 0
expect "closed is shut from wide" "Open > Closed > turns 0" closed 0
expect "a book held half open stays wide" "Open > Partially Open > turns 0" book-half 0
expect "tall is one quarter turn from wide" "Open > Rotate Right > turns 1" open-tall 0
expect "tabletop is tall, then half open" "Open > Rotate Right > Partially Open > turns 1" tabletop 0
expect "tall to tabletop turns nothing" "Open > Partially Open > turns 1" tabletop 1
expect "tall back to wide is three more quarter turns" "Open > Rotate Right > Rotate Right > Rotate Right > turns 0" open-wide 1
expect "closing from tall turns it wide first, so the cover is upright" "Open > Rotate Right > Rotate Right > Rotate Right > Closed > turns 0" closed 1
expect "upside down to tall is three quarter turns" "Open > Rotate Right > Rotate Right > Rotate Right > turns 1" open-tall 2

if bash "$pose" plan sideways 0 >/dev/null 2>&1; then
  echo "FAILED: an unknown pose should fail"
  failed=1
else
  echo "ok: an unknown pose fails"
fi

exit "$failed"
