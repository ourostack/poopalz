#!/bin/bash
# Builds Packages/PoopalzPages into the app, for each kind of phone named: x86_64 (the emulator), aarch64, armv7.
# With PRESS=1, a link that says ?as=sam signs in somebody made up (PressedBrain.swift).
set -eo pipefail
cd "$(dirname "$0")/../.."
ndk=${ANDROID_NDK_HOME:?}
tools=$ndk/toolchains/llvm/prebuilt/linux-x86_64
for cpu in "$@"; do
  case $cpu in armv7) abi=armeabi-v7a libs=arm-linux-androideabi ;; aarch64) abi=arm64-v8a libs=aarch64-linux-android ;; x86_64) abi=x86_64 libs=x86_64-linux-android ;; esac
  swift build -c release --package-path Packages/PoopalzPages --scratch-path .build/pages-$cpu --product PagesDoor \
    --swift-sdk swift-6.4.4-RELEASE_android --triple $cpu-unknown-linux-android28 -Xswiftc -Osize ${PRESS:+-Xswiftc -DPRESS}
  into=pages/android/app/src/main/jniLibs/$abi
  rm -rf $into && mkdir -p $into
  cp "$(find .build/pages-$cpu/ -name libPagesDoor.so -type f | head -1)" $into/
  swift_libs=$(dirname "$(find ~/.config/swiftpm/swift-sdks ~/.swiftpm -path "*$cpu*" -name libswiftCore.so 2>/dev/null | head -1)")
  # Whatever those need that isn't the phone's own, until nothing more is.
  more=yes
  while [ $more = yes ]; do
    more=no
    for need in $($tools/bin/llvm-readelf -d $into/*.so | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | sort -u); do
      [ -f $into/$need ] && continue
      for dir in $swift_libs $tools/sysroot/usr/lib/$libs; do
        if [ -f "$dir/$need" ]; then cp "$dir/$need" $into/; more=yes; break; fi
      done
    done
  done
  $tools/bin/llvm-strip $into/*.so
  echo "$abi: $(ls $into | tr '\n' ' ')$(cat $into/* | wc -c) bytes"
done
