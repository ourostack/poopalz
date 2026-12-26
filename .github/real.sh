# real.sh <bundle>: what ci-ui-infra.sh says of a real failed run, from its results alone.
R="$1"
xcrun xcresulttool get test-results summary --path "$R" | python3 -c '
import json,sys
for f in json.load(sys.stdin).get("testFailures",[]): print("/x.swift:1: error: -[%s] : %s" % (f["testIdentifierString"].replace("/"," ").replace("()",""), f["failureText"].split("\n")[0]))' > real.log
cut -c1-200 real.log
time python3 -I .github/ci-lost-taps.py "$R"
sh .github/ci-ui-infra.sh real.log "$R"; echo "real: exit $?"
