#!/bin/bash
# Builds ouro-ui-apple's OuroApp tests for a real iPhone and leaves phone/test.zip. Test Lab signs it again with its own certificate.
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode_26.2.app
xcodebuild -version
git clone -q --depth 1 --branch card-af0e3cfd66de https://github.com/ourostack/ouro-ui-apple.git kit
git -C kit log -1 --format='KIT %H'
(cd kit && scripts/install-xcodegen.sh --prefix "$PWD/../tools")
# The installer puts it on PATH only for the job's later steps.
export PATH="$PWD/tools/bin:$PATH"
cd kit/Examples/OuroAppExample
# Test Lab runs every test the plan names and wants everything in the zip signed, so the plan gets the app and these tests only.
sed -i '' -e '/^        OuroAppExamplePush: all$/d' -e 's/^      targets: \[OuroAppHostTests, OuroAppExampleUITests\]$/      targets: [OuroAppHostTests]/' project.yml
xcodegen generate
xcodebuild build-for-testing -project OuroAppExample.xcodeproj -scheme OuroAppExample -only-testing:OuroAppHostTests \
  -destination generic/platform=iOS -derivedDataPath ../../../dd CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO > ../../../build.log 2>&1 \
  || { grep -E "error:" ../../../build.log | sort -u | head -40; tail -20 ../../../build.log; exit 1; }
cd ../../../dd/Build/Products
run=$(ls *.xctestrun)
plutil -p "$run"
if plutil -p "$run" | grep -qE 'UITests|Push'; then echo "The plan still names more than these tests"; exit 1; fi
# Xcode signs for a real iPhone only with a provisioning profile, so it builds unsigned and this signs it, the inside first.
app=Debug-iphoneos/OuroAppExample.app
cat > ../../debug.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>get-task-allow</key><true/></dict></plist>
PLIST
find "$app" -depth \( -name '*.dylib' -o -name '*.framework' -o -name '*.xctest' -o -name '*.appex' \) -print0 \
  | xargs -0 -n 1 codesign --force --sign - --timestamp=none
codesign --force --sign - --timestamp=none --entitlements ../../debug.entitlements "$app"
codesign --verify --deep --strict --verbose "$app"
[ -d "$app/PlugIns/OuroAppHostTests.xctest" ] || { echo "The app holds no tests"; find "$app" -maxdepth 2; exit 1; }
# Only the app goes along: what's beside it is what it was made from, and isn't signed.
find Debug-iphoneos -mindepth 1 -maxdepth 1 ! -name OuroAppExample.app -exec rm -rf {} +
zip -qry ../../../test.zip Debug-iphoneos "$run"
ls -l ../../../test.zip
