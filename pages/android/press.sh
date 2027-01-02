#!/bin/bash
# Installs the app on the phone or emulator that's connected, presses each page and keeps the pictures.
# With PART=2/3, only the second of three parts (part.mjs). What it says then ends in the part's number, so the parts' pictures fit in one folder.
cd "$(dirname "$0")"
mkdir -p pictures
of=${PART:+-${PART%%/*}}
only=()
if [ -n "$PART" ]; then
  classes=$(node part.mjs "$PART") || exit 1
  only=(-e class "$classes")
  echo "Pressing $classes"
fi
adb install -r app/build/outputs/apk/release/app-release.apk
adb install -r press/build/outputs/apk/press/press-press.apk
adb shell am instrument -w -e listener com.poopalz.pages.test.WhenItFails "${only[@]}" com.poopalz.pages.test/androidx.test.runner.AndroidJUnitRunner > >(tee "pictures/said$of.txt") &
press=$!
# The slowest page takes about three minutes, so a press that has said nothing for six is stuck.
said=-1
while kill -0 $press 2>/dev/null; do
  sleep 2
  now=$(wc -c < "pictures/said$of.txt")
  if [ "$now" != "$said" ]; then said=$now; since=$SECONDS; fi
  [ $((SECONDS - since)) -lt "${QUIET:-360}" ] && continue
  echo; echo "::error::Stuck in $(tail -1 "pictures/said$of.txt") What the phone was doing is in the android artifact, in stuck$of/."
  bash stuck.sh "pictures/stuck$of"
  kill $press
  exit 1
done
for picture in $(adb shell ls /sdcard/ | tr -d '\r' | grep -E '^([a-z-]+-(light|dark)|failed-)'); do adb pull "/sdcard/$picture" pictures/; done
if ! grep -q '^OK ([1-9]' "pictures/said$of.txt"; then
  adb logcat -d | tail -500 > "pictures/log$of.txt"
  exit 1
fi
# A part may not have the pictures this reads, so the-toilet.yml reads them once all the parts are in.
[ -n "$PART" ] || ../look.sh seen android
