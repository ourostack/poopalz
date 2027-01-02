#!/bin/bash
# Builds the web app into dist, on a GitHub Linux machine that has run pages/swift.sh wasm.
set -eo pipefail
cd "$(dirname "$0")"
pages=../../Packages/PoopalzPages
swift build -c release --build-system native --package-path $pages --product PagesWeb --swift-sdk swift-6.4.4-RELEASE_wasm -Xswiftc -Osize
cp $pages/.build/release/PagesWeb.wasm src/
npm ci --no-audit --no-fund
./kit.sh
VITE_BUILD=$(git rev-parse --short=12 HEAD) npm run build
