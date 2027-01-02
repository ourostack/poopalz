#!/bin/bash
# Installs the app on the phone or emulator that's connected, presses each page and keeps the pictures.
cd "$(dirname "$0")"
mkdir -p pictures
adb install -r app/build/outputs/apk/release/app-release.apk
adb install -r press/build/outputs/apk/press/press-press.apk
adb shell am instrument -w -e listener com.poopalz.pages.test.WhenItFails com.poopalz.pages.test/androidx.test.runner.AndroidJUnitRunner > >(tee pictures/said.txt) &
press=$!
# The slowest page takes under three minutes, so a press that has said nothing for six is stuck.
said=-1
while kill -0 $press 2>/dev/null; do
  sleep 2
  now=$(wc -c < pictures/said.txt)
  if [ "$now" != "$said" ]; then said=$now; since=$SECONDS; fi
  [ $((SECONDS - since)) -lt "${QUIET:-360}" ] && continue
  echo; echo "::error::Stuck in $(tail -1 pictures/said.txt) What the phone was doing is in the android artifact, in stuck/."
  bash stuck.sh pictures/stuck
  kill $press
  exit 1
done
for picture in $(adb shell ls /sdcard/ | tr -d '\r' | grep -E '^([a-z-]+-(light|dark)|failed-)'); do adb pull "/sdcard/$picture" pictures/; done
grep -q '^OK (' pictures/said.txt && exec ../look.sh seen android
adb logcat -d | tail -500 > pictures/log.txt
exit 1
