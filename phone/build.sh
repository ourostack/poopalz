#!/bin/bash
# Builds the speed test's app and its test for 32-bit and 64-bit phones and the emulator, on a GitHub Linux machine.
# Leaves phone/app.apk and phone/test.apk.
cd "$(dirname "$0")/.."
curl -fsSO https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz && tar xzf swiftly-$(uname -m).tar.gz
./swiftly init --quiet-shell-followup --assume-yes --skip-install
. ~/.local/share/swiftly/env.sh
swiftly install 6.4.4 --use --assume-yes --post-install-file post.sh; hash -r; sudo apt-get update -q >/dev/null; if [ -f post.sh ]; then sudo bash post.sh || true; fi
B=https://download.swift.org/swift-6.4.4-release
swift sdk install $B/android-sdk/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE_android.artifactbundle.tar.gz --checksum 02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770
swift sdk list
curl -fsSo ndk.zip https://dl.google.com/android/repository/android-ndk-r30-Linux.zip && unzip -qo ndk.zip; export ANDROID_NDK_HOME=$PWD/android-ndk-r30
B=$(find ~/.config/swiftpm/swift-sdks ~/.swiftpm -name 'swift-sdk.json' 2>/dev/null | grep -i android | head -1); echo "TRIPLES $(grep -oE '"[a-z0-9_]+-unknown-linux-android(eabi)?[0-9]*"' "$B" | sort -u | tr '\n' ' ')"
export PATH=$PATH:$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin
for t in x86_64-unknown-linux-android28 aarch64-unknown-linux-android28 armv7-unknown-linux-android28; do
  a=${t%%-*}; for x in DoorTry Speed; do swift build -c release --swift-sdk swift-6.4.4-RELEASE_android --triple $t --scratch-path .a-$a --product $x -Xswiftc -Osize 2>&1 | grep -E "error|Build" | tail -4 | sed "s/^/$a $x: /"; done
  mkdir -p out-$a; for x in DoorTry Speed; do f=$(find .a-$a -name $x -type f -perm -u+x | head -1); [ -n "$f" ] && cp $f out-$a/; done
  L=$(dirname "$(find ~/.config/swiftpm/swift-sdks ~/.swiftpm -path "*$a*" -name libswiftCore.so 2>/dev/null | head -1)"); N=$(find $ANDROID_NDK_HOME -name libc++_shared.so -path "*/${a%v7}-linux*" | head -1)
  for r in 1 2 3 4 5; do for f in out-$a/*; do for n in $(llvm-readelf -d $f 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p'); do [ -f "$L/$n" ] && [ ! -f out-$a/$n ] && cp $L/$n out-$a/; [ $n = libc++_shared.so ] && cp $N out-$a/; done; done; done
  llvm-strip out-$a/*; abi=$(case $a in armv7) echo armeabi-v7a;; aarch64) echo arm64-v8a;; *) echo $a;; esac); J=phone/app/src/main/jniLibs/$abi; mkdir -p $J; for f in out-$a/*; do n=$(basename $f); case $n in *.so) cp $f $J/;; *) cp $f $J/lib$n.so;; esac; done; echo "BUILT $a: $(file -b out-$a/Speed | cut -c1-60), $(cat out-$a/* | wc -c) bytes, zipped $(cat out-$a/* | gzip -9 | wc -c)"
done
for abi in armeabi-v7a arm64-v8a x86_64; do for x in DoorTry Speed; do [ -f phone/app/src/main/jniLibs/$abi/lib$x.so ] || { echo "$x is missing for $abi"; exit 1; }; done; done
set -e
(cd phone && bash ./gradlew --no-daemon -q :app:assembleDebug :app:assembleDebugAndroidTest)
cp phone/app/build/outputs/apk/debug/app-debug.apk phone/app.apk
cp phone/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk phone/test.apk
ls -l phone/*.apk
