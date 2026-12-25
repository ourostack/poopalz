#!/bin/bash
# Lets the real app notify in a simulator, sends it the server's real payloads and photographs them.
set -uo pipefail
O=$PWD/notes; mkdir -p "$O"
(cd api && npm ci --ignore-scripts >/dev/null 2>&1; npm rebuild esbuild >/dev/null 2>&1)
cat > "$O/payloads.ts" <<'T'
import { buildCompanyPush, buildDropPush, buildPalPush, buildReactionPush } from "@push";
import { writeFileSync } from "node:fs";
const all = {
  "a0": buildPalPush({ id: "1", name: "Theo" }, "ask", 1), "a1": buildPalPush({ id: "2", name: "Nina" }, "pal", 1),
  "a2": buildReactionPush("Felix", "🦄", "d1", "picture", 1), "a3": buildReactionPush("Nina", "🔥", "d1", "reaction", 3), "a4": buildReactionPush("Felix", "🙌", "d1", "reaction", 2),
  "b0": buildCompanyPush(["Sam"], "d1", 0), "b1": buildCompanyPush(["Nina", "Sam"], "d1", 1), "b2": buildDropPush("Sam", "coffee", "d2", { line: 1 }, { too: true }),
  "b3": buildReactionPush("Felix", "🙌", "d1", "reaction", 0, 7), "b4": buildPalPush({ id: "3", name: "" }, "signup", 0),
};
// No threads here, so the phone shows them one by one instead of in piles.
for (const [n, m] of Object.entries(all) as any) { delete m.payload.aps["thread-id"]; writeFileSync(`${process.argv[2]}/${n}.apns`, JSON.stringify(m.payload)); }
T
api/node_modules/.bin/esbuild "$O/payloads.ts" --bundle --platform=node --alias:@push="$PWD/api/src/push.ts" --outfile="$O/payloads.cjs" --log-level=error && node "$O/payloads.cjs" "$O" || exit 1
python3 - <<'P'
p="PoopalzUITests/FirstDropUITests.swift"; s=open(p).read()
a="    /// Sending your first invite is when you're asked about notifications, before anyone can join.\n"; assert s.count(a)==1
i=s.index(a); body=s[s.index("    func testTheFirstInviteAsksAboutNotifications() {",i):]; body=body[:body.index('        proof("first-invite-notifications")')]
body=body.replace("testTheFirstInviteAsksAboutNotifications","testNotesShot")+'''        app.buttons["onboarding.notify"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 20)); allow.tap(); sleep(2)
    }

'''
open(p,"w").write(s[:i]+body+s[i:])
P
xcodegen generate
D=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
for k in sorted((k for k in d if "iOS" in k), key=lambda k:[int(x) for x in k.split("iOS-")[-1].split("-")], reverse=True):
    for x in d[k]:
        if x["name"]=="iPhone 17 Pro": print(x["udid"]); sys.exit()')
xcrun simctl bootstatus "$D" -b >/dev/null
xcodebuild test -quiet -project Poopalz.xcodeproj -scheme Poopalz -destination "id=$D" -resultBundlePath "$O/r.xcresult" CODE_SIGNING_ALLOWED=NO -only-testing:PoopalzUITests/FirstDropUITests/testNotesShot || exit 1
xcrun simctl terminate "$D" com.poopalz.app; xcrun simctl status_bar "$D" override --time 9:41 --batteryLevel 100
for n in a0 a1 a2 a3 a4 b0 b1 b2 b3 b4; do
  xcrun simctl push "$D" com.poopalz.app "$O/$n.apns"; sleep 2.5; xcrun simctl io "$D" screenshot "$O/$n.png"; sleep 6
done
