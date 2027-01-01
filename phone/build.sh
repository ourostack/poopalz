#!/bin/bash
# Builds ouro-ui-apple's RealPhoneTests for a real iPhone and leaves phone/test.zip. Test Lab signs it again with its own certificate.
# The tests run in a runner of their own, beside the example app. Inside the app, Xcode packs its test frameworks with them, and Test
# Lab then says only "Infrastructure error occurred". Without the frameworks and the arm64e part, an ad hoc signature was enough there:
# github.com/Mirzabaig313/framebind-mac, framebind/benchmarks/results/apple/2026-12-24-testlab-live-activity-probe.md
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode_26.2.app
xcodebuild -version
git clone -q --depth 1 --branch card-af0e3cfd66de https://github.com/ourostack/ouro-ui-apple.git kit
git -C kit log -1 --format='KIT %H'
(cd kit && scripts/install-xcodegen.sh --prefix "$PWD/../tools")
# The installer puts it on PATH only for the job's later steps.
export PATH="$PWD/tools/bin:$PATH"
here=$PWD
cat > kit/Examples/OuroAppExample/probe.yml <<'YML'
include: [project.yml]
name: Probe
targets:
  ProbeTests:
    type: bundle.ui-testing
    platform: iOS
    sources:
      - path: ../../Tests/OuroAppTests
        excludes: [ReferenceCaseTests.swift, Resources]
    dependencies:
      - target: OuroAppExample
      - package: OuroUIApple
        product: OuroApp
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: bot.ouro.app-example.probe
        TEST_TARGET_NAME: OuroAppExample
schemes:
  Probe:
    build:
      targets:
        OuroAppExample: all
        ProbeTests: [test]
    test:
      targets: [ProbeTests]
YML
(cd kit/Examples/OuroAppExample && xcodegen generate --spec probe.yml)

build() { # destination, folder
  xcodebuild build-for-testing -project kit/Examples/OuroAppExample/Probe.xcodeproj -scheme Probe -destination "$1" -derivedDataPath "$2" \
    CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -40; tail -20 build.log; exit 1; }
}
only() { # plan, tests
  python3 -I - "$@" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f: plan = plistlib.load(f)
plan["ProbeTests"]["OnlyTestIdentifiers"] = sys.argv[2:]
with open(sys.argv[1], "wb") as f: plistlib.dump(plan, f)
PY
}

# The phone's copy first: what's wrong with its shape shows without waiting for a simulator.
build generic/platform=iOS dd
cd dd/Build/Products
run=$(ls *.xctestrun)
only "$run" RealPhoneTests
plutil -p "$run"
cat > ../../debug.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>get-task-allow</key><true/></dict></plist>
PLIST
runner=Debug-iphoneos/ProbeTests-Runner.app app=Debug-iphoneos/OuroAppExample.app
[ -d "$runner/PlugIns/ProbeTests.xctest" ] || { echo "The runner holds no tests"; find Debug-iphoneos -maxdepth 3; exit 1; }
find Debug-iphoneos -mindepth 1 -maxdepth 1 ! -name "${app##*/}" ! -name "${runner##*/}" -exec rm -rf {} +
find Debug-iphoneos -name '*.dSYM' -prune -exec rm -rf {} +
# The phone has these frameworks already.
rm -rf "$runner/Frameworks"
binary="$runner/ProbeTests-Runner"
lipo -archs "$binary"
[ "$(lipo -archs "$binary")" = arm64 ] || { lipo "$binary" -thin arm64 -output "$binary.thin"; mv "$binary.thin" "$binary"; chmod +x "$binary"; }
for one in "$app" "$runner"; do
  find "$one" -depth \( -name '*.dylib' -o -name '*.framework' -o -name '*.xctest' \) -print0 | xargs -0 -n 1 codesign --force --sign - --timestamp=none
  codesign --force --sign - --timestamp=none --entitlements ../../debug.entitlements "$one"
  codesign --verify --deep --strict --verbose "$one"
done
find Debug-iphoneos -maxdepth 4 | sort
if find Debug-iphoneos \( -name 'XCT*.framework' -o -name 'Testing.framework' -o -name 'libXCTest*' \) | grep .; then echo "Xcode's test frameworks are still in there"; exit 1; fi
cd "$here"

# A phone run is scarce, so a simulator first shows that a runner of this kind finds and runs these tests. It skips RealPhoneTests by
# design, so PartsTests are there to be run.
build 'generic/platform=iOS Simulator' sim
plan=$(ls "$PWD"/sim/Build/Products/*.xctestrun)
only "$plan" RealPhoneTests PartsTests
phone=$(xcrun simctl list devices available -j | python3 -I -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print([p["udid"] for r in sorted(d) if "iOS-26-2" in r for p in d[r] if p["name"].startswith("iPhone")][-1])')
code=0
xcodebuild test-without-building -xctestrun "$plan" -destination "id=$phone" -parallel-testing-enabled NO > sim.log 2>&1 || code=$?
grep -aE 'Test .*(passed|failed|skipped)|Suite |Test run with|TEST ' sim.log | tail -60 || true
[ "$code" = 0 ] || { tail -60 sim.log; echo "The simulator's run ended with $code"; exit 1; }
grep -aqE '(aProtectedFileStaysProtectedWhenItIsWrittenOver|RealPhoneTests).* skipped' sim.log || { tail -60 sim.log; echo "The runner never found RealPhoneTests"; exit 1; }
grep -aqE 'Test run with [1-9][0-9]* tests?.* passed' sim.log || { echo "The runner ran no test"; exit 1; }

cd dd/Build/Products
zip -qry "$here/test.zip" Debug-iphoneos "$run"
ls -l "$here/test.zip"
