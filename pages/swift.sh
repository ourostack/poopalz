#!/bin/bash
# Swift on a GitHub Linux machine, with the kit that builds for `android` or `wasm`, or with neither.
# The tests and the web then name the native build system, because 6.4.4's new one crashed on Linux. Android can't: the
# native one doesn't find jni.h.
set -eo pipefail
version=6.4.4
from=https://download.swift.org
cd "$(mktemp -d)"
curl -fsSO $from/swiftly/linux/swiftly-$(uname -m).tar.gz
tar xzf swiftly-$(uname -m).tar.gz
./swiftly init --quiet-shell-followup --assume-yes --skip-install
. ~/.local/share/swiftly/env.sh
swiftly install $version --use --assume-yes --post-install-file needs.sh
if [ -f needs.sh ]; then sudo apt-get update -q >/dev/null; sudo bash needs.sh >/dev/null; fi
case "$1" in
  android) sum=02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770 ;;
  wasm) sum=01e9c7af493f398d545050d5279901fff0fd9f3d0bd2fb345fd5ea862063a734 ;;
esac
if [ -n "$1" ]; then
  swift sdk install $from/swift-$version-release/$1-sdk/swift-$version-RELEASE/swift-$version-RELEASE_$1.artifactbundle.tar.gz --checksum $sum
fi
echo "$SWIFTLY_BIN_DIR" >> "$GITHUB_PATH"
