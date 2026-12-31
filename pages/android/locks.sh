#!/bin/bash
# Runs the tests of Packages/PoopalzPages/Tests/LocksTests on the phone or emulator that's connected. `build` makes them
# first, without one.
set -eo pipefail
cd "$(dirname "$0")/../.."
cpu=x86_64
made=.build/tests-android
on=/data/local/tmp/locks
if [ "$1" = build ]; then
  swift build --build-tests --package-path Packages/PoopalzPages --scratch-path $made --swift-sdk swift-6.4.4-RELEASE_android --triple $cpu-unknown-linux-android28
  rm -rf $made/phone && mkdir -p $made/phone
  cp "$(find $made/ -name PoopalzPagesPackageTests.xctest -type f | head -1)" $made/phone/tests
  find $made/ -name '*.so' -type f -not -path '*/phone/*' -exec cp {} $made/phone/ \;
  swift_libs=$(dirname "$(find ~/.config/swiftpm/swift-sdks ~/.swiftpm -path "*$cpu*" -name libswiftCore.so 2>/dev/null | head -1)")
  cp "$swift_libs"/*.so $made/phone/
  cp "${ANDROID_NDK_HOME:?}/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/$cpu-linux-android/libc++_shared.so" $made/phone/
  cp api/test/log-vectors.json $made/phone/
  exit
fi
adb shell rm -rf $on
adb push $made/phone $on >/dev/null
adb shell "cd $on && chmod +x tests && LOG_VECTORS=$on/log-vectors.json LD_LIBRARY_PATH=$on ./tests --testing-library swift-testing --filter LocksTests" | tee .build/said.txt
grep -q 'Test run with [1-9].* passed' .build/said.txt
