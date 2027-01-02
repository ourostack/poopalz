#!/bin/bash
# Runs the tests of Packages/PoopalzLog on the phone or emulator that's connected. `build` makes them first, without one.
set -eo pipefail
cd "$(dirname "$0")/../.."
cpu=x86_64
made=.build/log-android
on=/data/local/tmp/locks
if [ "$1" = build ]; then
  swift build --build-tests --package-path Packages/PoopalzLog --scratch-path $made --swift-sdk swift-6.4.4-RELEASE_android --triple $cpu-unknown-linux-android28
  rm -rf $made/phone && mkdir -p $made/phone
  products=$(dirname "$(find $made/ -name 'LogTests-test-runner' -type f | head -1)")
  find "$products" -maxdepth 1 -type f -exec cp {} $made/phone/ \;
  swift_libs=$(dirname "$(find ~/.config/swiftpm/swift-sdks ~/.swiftpm -path "*$cpu*" -name libswiftCore.so 2>/dev/null | head -1)")
  cp "$swift_libs"/*.so $made/phone/
  cp "${ANDROID_NDK_HOME:?}/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/$cpu-linux-android/libc++_shared.so" $made/phone/
  cp -R api/test/log-vectors.json pages/saved $made/phone/
  exit
fi
adb shell rm -rf $on
adb push $made/phone $on >/dev/null
adb shell "cd $on && chmod +x LogTests-test-runner && LOG_VECTORS=$on/log-vectors.json SAVED_SETS=$on/saved LD_LIBRARY_PATH=$on ./LogTests-test-runner --testing-library swift-testing" 2>&1 | tee $made/said.txt
grep -q 'Test run with [1-9].* passed' $made/said.txt
