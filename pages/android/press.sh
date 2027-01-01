#!/bin/bash
# Installs the app on the phone or emulator that's connected, presses each page and keeps the pictures.
cd "$(dirname "$0")"
mkdir -p pictures
adb install -r app/build/outputs/apk/release/app-release.apk
adb install -r press/build/outputs/apk/press/press-press.apk
adb shell am instrument -w -e listener com.poopalz.pages.test.FailedPicture com.poopalz.pages.test/androidx.test.runner.AndroidJUnitRunner | tee pictures/said.txt
for picture in $(adb shell ls /sdcard/ | tr -d '\r' | grep -E '^(failed-|[a-z-]+-(light|dark))'); do adb pull "/sdcard/$picture" pictures/; done
grep -q '^OK (' pictures/said.txt && exec ../look.sh seen android
adb exec-out screencap -p > pictures/failed.png
adb logcat -d | tail -500 > pictures/log.txt
exit 1
