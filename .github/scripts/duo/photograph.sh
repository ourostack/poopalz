#!/usr/bin/env bash
# Photographs Poopalz on a booted iPhone Duo simulator in every pose.
#   photograph.sh <udid> <out-dir>
# Needs DUO_HUB and DUO_STATE (see pose.sh). The app must be installed. It runs against the in-memory stand-in for
# the API, signed in, with pals, a feed and a few weeks of log.
#
# For each pose it opens the four main screens and saves what the lit display shows (the cover screen when shut, the inner screen otherwise), as
# <pose>-<screen>-display<N>.png, plus one picture of Device Hub itself (<pose>-devicehub.png), which shows how the
# phone is held. Then the wide book and the cover again in dark mode and at the largest text size.
# It writes each picture's size to the job summary and fails when a pose produced no picture.
set -uo pipefail

udid="${1:?usage: photograph.sh <udid> <out-dir>}"
out="${2:?usage: photograph.sh <udid> <out-dir>}"
here="$(cd "$(dirname "$0")" && pwd)"
bundle="com.poopalz.app"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
failed=0
mkdir -p "$out"

launch() {
  # launch <tab>: the app, fresh, on that tab. It starts from nothing each time (-PoopalzReset), as the UI tests do:
  # without it the second launch found the last one's account and showed sign-in or the wrong tab. Right after Device Hub turns or folds the phone, the simulator can
  # refuse a launch, so it is tried three times.
  local try
  for try in 1 2 3; do
    if xcrun simctl launch --terminate-running-process "$udid" "$bundle" \
      -PoopalzFakeAPI YES -PoopalzReset YES -PoopalzSkipOnboarding YES -PoopalzSeedPals YES -PoopalzSeedLog YES -PoopalzTab "$1" >/dev/null 2>&1; then
      sleep 8
      return 0
    fi
    sleep 10
  done
  echo "::warning::The simulator refused to launch Poopalz on the $1 tab three times."
  return 1
}

shoot() {
  # shoot <name> <pose>: the display that is lit. Display 1 is the cover screen (1398x2034) and display 3 the inner
  # screen (2007x2853). Asking for a display that is off can hang (the first tour spent a minute on each), so each
  # picture gets 30 seconds.
  local display=3
  [[ "$2" == "closed" ]] && display=1
  perl -e 'alarm shift; exec @ARGV' 30 xcrun simctl io "$udid" screenshot --display="$display" "$out/$1-display$display.png" >/dev/null 2>&1 \
    || rm -f "$out/$1-display$display.png"
}

tour() {
  # tour <pose> <label> <tab>...: stand the phone in the pose, then photograph each tab.
  local pose="$1" label="$2" tab count
  shift 2
  if ! bash "$here/pose.sh" "$pose"; then
    echo "::error::Device Hub could not stand the Duo in the pose: $pose"
    failed=1
    return
  fi
  screencapture -x "$out/$label-devicehub.png" 2>/dev/null || true
  # The first launch after a fold or a turn can still be on the launch screen when the picture is taken (the third
  # tour's first cover picture was), so the first tab is opened once before any picture.
  launch "$1" || true
  for tab in "$@"; do
    launch "$tab" || failed=1
    shoot "$label-$tab" "$pose"
  done
  count="$(find "$out" -name "$label-*-display*.png" | wc -l | tr -d ' ')"
  if [[ "$count" == "0" ]]; then
    echo "::error::No picture of the app was taken in the pose: $label"
    failed=1
  fi
}

xcrun simctl io "$udid" enumerate || true
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true

for pose in open-wide book-half open-tall tabletop closed; do
  tour "$pose" "$pose" wheel feed pals me
done

xcrun simctl ui "$udid" appearance dark
tour closed closed-dark wheel feed
tour open-wide open-wide-dark wheel me
xcrun simctl ui "$udid" appearance light

xcrun simctl ui "$udid" content_size accessibility-extra-extra-extra-large
tour open-wide open-wide-largest-text wheel feed me
tour tabletop tabletop-largest-text wheel
tour closed closed-largest-text wheel
xcrun simctl ui "$udid" content_size large

# The App Store's iPhone Duo set (APP_IPHONE_DUO), in the order the store shows it: every way the Duo is held. The
# inner screen is 2007x2853 (2853x2007 held wide) and the cover 1398x2034. A picture of any other size, or a blank
# one, is left out and fails the tour: the store would refuse the first and show the second. So does a picture the
# set already has: open tall or stood on a table, the feed is always above the fold, so asking for the feed there
# gives the wheel's picture again, and the lower page is what differs (the wheel, Pals, Me). Upload the folder with
#   node scripts/app-store.mjs screenshots <folder> APP_IPHONE_DUO
store="$out/app-store-duo"
mkdir -p "$store"
number=0
seen=""
for picture in open-tall-wheel-display3 closed-wheel-display1 tabletop-pals-display3 open-wide-wheel-display3 \
  closed-feed-display1 open-wide-me-display3 book-half-pals-display3 open-tall-me-display3; do
  number=$(( number + 1 ))
  if [[ ! -e "$out/$picture.png" ]]; then
    echo "::error::The App Store set is missing a picture: $picture"
    failed=1
    continue
  fi
  # A screen that was off comes out as one flat colour, which is a small file: 106,123 bytes for the inner screen in
  # tour 51184924089, where Device Hub had left the phone shut. The smallest real picture in tours 51147392375 and
  # 51154605182 was 332,841 bytes.
  bytes="$(wc -c < "$out/$picture.png" | tr -d ' ')"
  if (( bytes < 200000 )); then
    echo "::error::$picture is blank ($bytes bytes): the screen was off when it was photographed."
    failed=1
    continue
  fi
  sum="$(md5 -q "$out/$picture.png")"
  case " $seen " in
    *" $sum "*)
      echo "::error::$picture is the same picture as an earlier one in the App Store set."
      failed=1
      continue
      ;;
  esac
  seen="$seen $sum"
  size="$(sips -g pixelWidth -g pixelHeight "$out/$picture.png" | awk '/pixel/ { printf "%s ", $2 }')"
  case "$size" in
    "2007 2853 " | "2853 2007 " | "1398 2034 ") cp "$out/$picture.png" "$store/0$number-$picture.png" ;;
    *)
      echo "::error::$picture is $size pixels, not an iPhone Duo screenshot size."
      failed=1
      ;;
  esac
done

{
  echo "### Duo tour pictures"
  echo
  echo "| Picture | Pixels |"
  echo "|---|---|"
  for picture in "$out"/*-display*.png; do
    [[ -e "$picture" ]] || continue
    width="$(sips -g pixelWidth "$picture" | awk '/pixelWidth/ { print $2 }')"
    height="$(sips -g pixelHeight "$picture" | awk '/pixelHeight/ { print $2 }')"
    echo "| $(basename "$picture") | ${width}x${height} |"
  done
} >> "$summary"

exit "$failed"
