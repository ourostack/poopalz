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
xcodegen generate
xcodebuild build-for-testing -project OuroAppExample.xcodeproj -scheme OuroAppExample -only-testing:OuroAppHostTests \
  -destination generic/platform=iOS -derivedDataPath ../../../dd AD_HOC_CODE_SIGNING_ALLOWED=YES > ../../../build.log 2>&1 \
  || { grep -E "error:" ../../../build.log | sort -u | head -40; tail -20 ../../../build.log; exit 1; }
cd ../../../dd/Build/Products
run=$(ls *.xctestrun)
plutil -p "$run"
codesign --verify --deep --verbose Debug-iphoneos/OuroAppExample.app
zip -qry ../../../test.zip Debug-iphoneos "$run"
ls -l ../../../test.zip
