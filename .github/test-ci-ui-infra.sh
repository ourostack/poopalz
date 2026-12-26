#!/bin/sh
# Checks scripts/ci-ui-infra.sh against sample logs, offline: sh scripts/test-ci-ui-infra.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
failures=0
# check <what> <expected: retry|fail> <log lines...>
check() {
  what="$1"; want="$2"; shift 2
  printf '%s\n' "$@" > "$work/log"
  cause="$(sh "$here/ci-ui-infra.sh" "$work/log")" && got=retry || got=fail
  if [ "$got" = "$want" ]; then echo "ok: $what${cause:+ ($cause)}"; else echo "FAIL: $what (wanted $want, got $got)"; failures=$((failures + 1)); fi
}
E="/Users/runner/work/x/UITests/FeelCatchesTests.swift:66: error: -[FeelCatchesTests testAPushFilmedInTheApp] : failed - FAIL snap"
check "testmanagerd lost" retry "Lost connection to testmanagerd" "** TEST FAILED **"
check "accessibility lost mid-run (#84)" retry \
  "<unknown>:0: error: -[OuroFeelFixtureUITests.FeelCatchesTests testFlicker] : Failed to get list of active applications: Error Domain=XCTDaemonErrorDomain Code=13" \
  "Test Case '-[OuroFeelFixtureUITests.FeelCatchesTests testFlicker]' failed (75.274 seconds)."
A="<unknown>:0: error: -[FeelCatchesTests testATurnLaysOutLikeAFreshLaunch] : Invalid usage accessing unfinished future result from nested run loop. (NSInternalInconsistencyException)"
L="<unknown>:0: error: -[FeelCatchesTests testAPushUnderATabBar] : Failed to get list of active applications: Accessibility error kAXErrorIPCTimeout from AXUIElementCopyMultipleAttributeValues for 1102"
check "accessibility timed out and XCUITest tripped over it in the next test (run 51289122114)" retry "$L" "$A"
check "the same next to a real assertion" fail "$L" "$A" "$E"
check "XCUITest tripping with no machine failure before it" fail "$A"
check "accessibility never loaded, so the runner never started (#289)" retry \
  "Testing failed:" \
  "	OuroFeelFixtureUITests-Runner (5323) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out waiting for AX loaded notification))" \
  "** TEST EXECUTE FAILED **"
check "accessibility never loaded, in other words (poopalz run 51539325780)" retry \
  "Testing failed:" \
  "	PoopalzUITests-Runner (15038) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out while loading Accessibility.))" \
  "** TEST FAILED **"
check "only screenshot timeouts (#43)" retry \
  "<unknown>:0: error: -[G testA] : Failed to get screenshot: Timed out while requesting screenshot"
check "only an unanswered read of the screen" retry \
  "<unknown>:0: error: -[G testA] : Failed to get matching snapshots: Timed out while evaluating UI query."
check "a read of an app that hung (#393)" fail \
  "<unknown>:0: error: -[G testA] : Failed to get matching snapshots: Unable to perform work on main run loop, process main thread busy for 30.0s"
check "an unanswered read of the screen next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to get matching snapshots: Timed out while evaluating UI query." "$E"
check "a screenshot timeout next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to get screenshot: Timed out while requesting screenshot" "$E"
check "an app launch the simulator timed out, and an app it never handed back" retry \
  "<unknown>:0: error: -[FeelCatchesTests testAPushUnderATabBar] : Failed to launch <XCUIApplicationImpl: 0x1 bot.ouro.feel.fixture> via Xcode: Timed out while launching application via Xcode." \
  "<unknown>:0: error: -[FeelCatchesTests testLateOrLingeringChrome] : Failed to get background assertion for target app with pid 0: No failure details provided"
check "an app launch the simulator never reported on (#267)" retry \
  "<unknown>:0: error: -[OuroHXGalleryUITests.ComponentClaimTests testAnEmptyStatesSymbolSitsAboveItsTitle] : Failed to get launch progress for <XCUIApplicationImpl: 0x106bcfa40 bot.ouro.hx.gallery at /Users/runner/work/x/OuroHXGallery.app>: Timed out while requesting launch progress."
check "a launch it never reported on next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to get launch progress for <XCUIApplicationImpl: 0x1 bot.ouro.hx.gallery>" "$E"
check "a launch timeout next to a real assertion" fail \
  "<unknown>:0: error: -[G testA] : Failed to launch <X> via Xcode: Timed out while launching application via Xcode." "$E"
P="<unknown>:0: error: -[G testA] : Application 'bot.ouro.gatefold' does not have a process ID"
check "a launch that never gave the app a process (anyhoo run 51401678408)" retry "$P"
check "a launch with no process next to a real assertion" fail "$P" "$E"
check "xcodebuild hung and the watch stopped it (#164)" retry \
  "<unknown>:0: error: -[G testA] : Failed to launch <X> via Xcode: Timed out while launching application via Xcode." \
  "Details:  DTServiceHub - Error resuming pid 6807 'Error Domain=DTXMessage Code=1 \"Failed to send signal 19 to process 6807: 3\"'" \
  "ci-quiet-watch: xcodebuild wrote nothing for 600 s; stopped it (#164)"
check "only a key press the simulator never took (#385)" retry \
  "<unknown>:0: error: -[G testA] : Failed to synthesize event: Timed out while synthesizing event."
check "a query it never answered (run 51270230617)" retry \
  "<unknown>:0: error: -[G testA] : Failed to resolve query: Timed out while evaluating UI query."
check "a test runner the simulator didn't know (run 51693362658, #420)" retry \
  "2026-12-25 02:25:43.153 xcodebuild[7884:29195] [MT] IDELaunchReport: x:Launching XrayProbeUITests Finished with error: Simulator device failed to launch bot.ouro.ax.xray-probe-uitests.xctrunner."
check "a test runner that crashed before any test (run 51327979674, #420)" retry "Testing failed:" \
  "	XrayProbeUITests-Runner (7729) encountered an error (The test runner crashed while preparing to run tests: XrayProbeUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:])"
check "an app that crashed under its own unit tests" fail "Testing failed:" \
  "	OuroHXGallery (7729) encountered an error (The test runner crashed while preparing to run tests: OuroHXGallery at main)"
check "an app the simulator didn't know" fail \
  "2026-12-25 02:25:43.153 xcodebuild[7884:29195] [MT] IDELaunchReport: x:Launching G Finished with error: Simulator device failed to launch bot.ouro.hx.gallery."
check "a turn it never confirmed and a launch it never made" retry \
  "<unknown>:0: error: -[G testA] : Failed to set device orientation: Timed out waiting for confirmation of orientation change." \
  "<unknown>:0: error: -[G testB] : Failed to launch bot.ouro.feel.fixture: Timed out attempting to launch app."
check "an app it could not end" retry \
  "<unknown>:0: error: -[G testA] : Failed to terminate bot.ouro.feel.fixture:5711: Failed to terminate bot.ouro.feel.fixture:0"
check "a control the app doesn't have" fail \
  "<unknown>:0: error: -[G testA] : Failed to tap \"Like\" Button: No matches found for Elements matching predicate"
check "a run stopped for its length (#199)" retry "ci-quiet-watch: xcodebuild was still running after 2700 s; stopped it (#164, #199)"
for machine in "Lost connection to testmanagerd" "ci-quiet-watch: xcodebuild wrote nothing for 600 s; stopped it" \
  "ci-quiet-watch: xcodebuild was still running after 2700 s; stopped it"; do
  check "a real assertion before: $machine (#393)" fail "$E" "$machine"
  check "a real assertion after: $machine (#393)" fail "$machine" "$E"
done
check "an assertion whose own words name a timeout" fail \
  "/x/T.swift:1: error: -[G testA] : failed - Failed to load: Timed out while waiting for the page"
check "two causes on one line" retry "Failed to get list of active applications: Lost connection to testmanagerd"
if [ "$(sh "$here/ci-ui-infra.sh" "$work/log" | wc -l)" -eq 1 ]; then echo "ok: one line of cause"; else echo "FAIL: more than one line of cause cuts the requeue mark off its warning"; failures=$((failures + 1)); fi
M="/x/FoldPostureTests.swift:163: error: -[FoldPostureTests testFold] : failed - The Mac stalled: a 90 s wait took 1263 s. The posture driver did not answer \"Open\" within 90 seconds."
C="/x/FoldPostureTests.swift:33: error: -[FoldPostureTests testFold] : failed: caught error: \"The Mac stalled: a 90 s wait took 1263 s. The posture driver did not answer \"Open\" within 90 seconds.\""
check "a Mac that stopped for 21 minutes, and the error that ends its test (#425)" retry "$M" "$C"
check "the same next to a real assertion" fail "$M" "$E"
check "a posture driver that didn't answer in time" fail \
  "/x/FoldPostureTests.swift:163: error: -[FoldPostureTests testFold] : failed - The posture driver did not answer \"Open\" within 90 seconds."
check "a real assertion" fail "$E" "** TEST FAILED **"
check "a run that passed" fail "** TEST SUCCEEDED **"
# A tap the simulator lost (#532): real lines from phones' logs, behind a pretend xcrun and log.
mkdir -p "$work/phone" "$work/taps.xcresult"
cat > "$work/phone/xcrun" <<'XCRUN'
#!/bin/sh
case "$*" in
  *summary*) cat "$PHONE/summary.json" ;;
  *export*) for out; do :; done; [ -e "$PHONE/no-log" ] || mkdir -p "$out/system.logarchive" ;;
  *activities*) case "$*" in *testA*) cat "$PHONE/a.json" ;; *) cat "$PHONE/b.json" ;; esac ;;
esac
XCRUN
printf '#!/bin/sh\ncat "$PHONE/touches"\n' > "$work/phone/log"; chmod +x "$work"/phone/*
T="2026-12-26 16:17:"; B="Df backboardd[1887:2aa8c] [com.apple.BackBoard:TouchEvents]"
# touches <second> <sender> <healthy|cancelled|empty>
touches() {
  echo "$T$1.796 $B digitizer attached (sender $2) service:<BKIOHIDService: 0x1145d8780>"
  echo "$T$1.797 $B init: <BKDirectTouchState: 0x114415340; touchScreen; builtin; senderID: 0x$2; contacts: contacts: []; destinations: []>"
  [ "$3" = empty ] || echo "$T$1.798 $B contact 2 presence: touching"
  if [ "$3" = healthy ]; then echo "$T$1.850 $B contact 2 presence: none"; fi
  if [ "$3" = cancelled ]; then
    echo "$T$1.966 $B cancel -- digitizer did disappear:<BKDirectTouchState: 0x114414700; senderID: 0x$2; contacts: contacts: [pathIndex: 2; touchIdentifier: 140; touching; locked]>"
  fi
  echo "$T$1.968 $B cancel -- digitizer did disappear:<BKDirectTouchState: 0x114415340; senderID: 0x$2; contacts: contacts: []; destinations: []>"
}
# went <file> <second> <step>: a test that ran for ten seconds from there and made that one step in its third.
went() {
  start=$((1798301820 + $2))
  printf '{"testRuns":[{"activities":[{"title":"Start Test","startTime":%s},{"title":"%s","startTime":%s,"childActivities":[{"title":"Synthesize event","startTime":%s.7}]},{"title":"Tear Down","startTime":%s}]}]}' \
    "$start" "$3" "$((start + 2))" "$((start + 2))" "$((start + 10))" > "$work/phone/$1.json"
}
# taps <what> <expected> <log lines...>: `check`, with a bundle.
taps() {
  what="$1"; want="$2"; shift 2; printf '%s\n' "$@" > "$work/log"
  cause="$(PHONE="$work/phone" PATH="$work/phone:$PATH" sh "$here/ci-ui-infra.sh" "$work/log" "$work/taps.xcresult")" && got=retry || got=fail
  if [ "$got" = "$want" ]; then echo "ok: $what${cause:+ ($cause)}"; else echo "FAIL: $what (wanted $want, got $got)"; failures=$((failures + 1)); fi
}
FA="/x/T.swift:427: error: -[U.G testA] : XCTAssertTrue failed"; FB="/x/T.swift:9: error: -[U.G testB] : XCTAssertTrue failed"
echo '{"testFailures":[{"testIdentifierString":"G/testA()"},{"testIdentifierString":"G/testB()"}]}' > "$work/phone/summary.json"
went a 0 'Tap \"Flush\" Button'; went b 20 'Tap \"Send\" Button'
{ touches 02 105F65E000097 cancelled; touches 22 105F65E000098 healthy; } > "$work/phone/touches"
taps "a tap cancelled with the finger down (poopalz runs 51906739089 and 51970032227)" retry "$FA"
taps "the same, in the results' own words" retry "UITests: error: -[G/testA()] : XCTAssertTrue failed"
taps "the same beside an unanswered read" retry "$FA" "<unknown>:0: error: -[U.G testC] : Failed to get matching snapshots: Timed out while evaluating UI query."
taps "a healthy tap, then a failed assertion" fail "$FB"
taps "a lost tap in one test and a real failure in another (#393)" fail "$FA" "$FB"
{ touches 02 105F65E000097 empty; touches 22 105F65E000098 healthy; } > "$work/phone/touches"
taps "a tap whose finger never landed (poopalz run 51948388206)" retry "$FA"
{ touches 02 105F65E000097 empty; touches 04 105F65E000099 healthy; } > "$work/phone/touches"
taps "more touch screens than steps, so which one was the tap is unknown" fail "$FA"
{ touches 02 105F65E000097 empty; touches 22 105F65E000098 healthy; } > "$work/phone/touches"
went a 0 'Type into \"Name\" TextField'
taps "typing, which has no finger either" fail "$FA"
went a 0 'Tap \"Flush\" Button'; touch "$work/phone/no-log"
taps "a phone log that isn't there" fail "$FA"
mv "$work/phone/no-log" "$work/phone/had-no-log"; printf '#!/bin/sh\nexit 1\n' > "$work/phone/log"
taps "a phone log that can't be read" fail "$FA"
# Nothing here may sample or photograph the machine the test runs on.
mkdir -p "$work/idle"; for tool in xcrun sample screencapture pgrep; do printf '#!/bin/sh\nexit 1\n' > "$work/idle/$tool"; done
chmod +x "$work"/idle/*; PATH="$work/idle:$PATH"
# The watch itself: a command that goes quiet is stopped with 124 and the line above; one that finishes keeps its status.
OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 2 "$work/quiet.log" sh -c 'echo started; exec sleep 30'; got=$?
if [ "$got" -eq 124 ] && grep -q "wrote nothing for 2 s" "$work/quiet.log" && sh "$here/ci-ui-infra.sh" "$work/quiet.log" >/dev/null; then
  echo "ok: a quiet command is stopped and earns its retry"
else echo "FAIL: a quiet command (status $got)"; failures=$((failures + 1)); fi
OURO_RUN_LIMIT=2 OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 5 "$work/long.log" sh -c 'while :; do echo busy; sleep 1; done'; got=$?
if [ "$got" -eq 124 ] && sh "$here/ci-ui-infra.sh" "$work/long.log" >/dev/null; then
  echo "ok: a command that runs too long is stopped and earns its retry"
else echo "FAIL: a command that runs too long (status $got)"; failures=$((failures + 1)); fi
OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 5 "$work/busy.log" sh -c 'echo one; sleep 2; echo two; exit 3'; got=$?
if [ "$got" -eq 3 ] && grep -q two "$work/busy.log" && ! grep -q "wrote nothing" "$work/busy.log"; then
  echo "ok: a command that finishes keeps its status and output"
else echo "FAIL: a command that finishes (status $got)"; failures=$((failures + 1)); fi

# The watch samples the app that stopped answering, not the test runner or iOS's own apps, and once for each time (#477).
mkdir -p "$work/stuck"
printf '#!/bin/sh\nprintf "11\\t0\\tUIKitApplication:com.a.app[1]\\n12\\t0\\tUIKitApplication:com.a.xctrunner[1]\\n13\\t0\\tUIKitApplication:com.apple.b[1]\\n14\\t0\\tcom.a.daemon\\n"\n' > "$work/stuck/xcrun"
printf '#!/bin/sh\necho "sampled $1"\n' > "$work/stuck/sample"; chmod +x "$work/stuck/xcrun" "$work/stuck/sample"
PATH="$work/stuck:$PATH" OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 9 "$work/stuck.log" sh -c 'echo "process main thread busy for 30.0s"; sleep 4'
if [ "$(cat "$work"/stuck-stuck-*.txt | grep sampled)" = "sampled 11" ]; then echo "ok: an app that stops answering is sampled once"
else echo "FAIL: an app that stops answering is sampled once"; failures=$((failures + 1)); fi

# A run that goes quiet leaves what was stuck beside its log, even when one process never answers (#518).
printf '#!/bin/sh\necho 21; echo 22\n' > "$work/stuck/pgrep"; printf '#!/bin/sh\necho picture > "$2"\n' > "$work/stuck/screencapture"
printf '#!/bin/sh\n[ "$1" = 22 ] && exec sleep 90\necho "sampled $1"\n' > "$work/stuck/sample"; chmod +x "$work"/stuck/*
began="$(date +%s)"
PATH="$work/stuck:$PATH" OURO_QUIET_WATCH_KEEP=5 OURO_QUIET_WATCH_NAP=1 sh "$here/ci-quiet-watch.sh" 2 "$work/halt.log" sleep 60; got=$?
if [ "$got" -eq 124 ] && grep -q "sampled 21" "$work/halt-stopped-21.txt" && grep -q "sampled 11" "$work"/halt-stuck-*.txt &&
  [ -s "$work/halt-stopped.png" ] && [ -s "$work/halt-stopped.txt" ] && [ $(($(date +%s) - began)) -lt 40 ]; then
  echo "ok: a stopped run keeps what was stuck"
else echo "FAIL: a stopped run keeps what was stuck (status $got)"; ls "$work"; failures=$((failures + 1)); fi

# phone <what> <expected: pass|fail|fresh> <first go: exit, log> <second go: exit, log>: the step feel-phones.yml runs its
# tests in, with a pretend xcodebuild that says each go's log in turn. `fresh` is a pass that asks for a fresh runner.
awk '/^        run: \|/ { on = 1; body = ""; next } on && /[^ ]/ && !/^          / { if (body ~ /set_aside 2/) printf "%s", body; on = 0 } on { body = body substr($0, 11) "\n" }' \
  "$here/../.github/workflows/feel-phones.yml" > "$work/step.sh"
mkdir -p "$work/bin" "$work/products" "$work/tooling"; ln -s "$here" "$work/tooling/scripts"; : > "$work/products/a.xctestrun"
printf '#!/bin/sh\nexit 0\n' > "$work/bin/xcrun"
printf '#!/bin/sh\nn=$(($(cat "%s/goes") + 1)); echo $n > "%s/goes"; cat "%s/go$n"; exit "$(cat "%s/exit$n")"\n' "$work" "$work" "$work" "$work" > "$work/bin/xcodebuild"
chmod +x "$work/bin/xcrun" "$work/bin/xcodebuild"
phone() {
  what="$1"; want="$2"; echo "$3" > "$work/exit1"; printf '%b' "$4" > "$work/go1"; echo "$5" > "$work/exit2"; printf '%b' "$6" > "$work/go2"
  echo 0 > "$work/goes"; : > "$work/env"; rm -rf "$work/feel"
  if (cd "$work" && PATH="$work/bin:$PATH" RUNNER_TEMP="$work" PRODUCTS="$work/products" ONLY_TESTING="" APP_NAME=App UDID=U OURO_SIM_DEVICE=Phone \
    OURO_REQUEUED=0 OURO_QUIET_WATCH_NAP=1 GITHUB_ENV="$work/env" GITHUB_STEP_SUMMARY=/dev/null bash step.sh > "$work/said" 2>&1); then
    if grep -q OURO_BROKEN_RUNNER=1 "$work/env"; then got=fresh; else got=pass; fi
  else got=fail; fi
  if [ "$got" = "$want" ]; then echo "ok: $what"; else echo "FAIL: $what (wanted $want, got $got)"; cat "$work/said"; failures=$((failures + 1)); fi
}
six="[ouro-feel] clear: ok\n$(for t in 1 2 3 4 5 6; do printf "%s" "Test Case '-[U.Feel test$t]' passed (1 seconds).\n"; done)"
lost="${six}Lost connection to testmanagerd\nExecuted 7 tests, with 1 failure\n"
phone "six pass, the seventh loses the simulator, and the second go runs nothing (#393)" fresh 65 "$lost" 0 "Executed 0 tests, with 0 failures\n"
phone "the same, and the seventh passes on the second go" pass 65 "$lost" 0 "Executed 1 test, with 0 failures\n"
phone "the same, and the seventh finds jank on the second go" fail 65 "$lost" 65 "$E\nExecuted 1 test, with 1 failure\n"
phone "a selector that matches nothing" fail 0 "Executed 0 tests, with 0 failures\n" 0 ""
test "$failures" -eq 0
