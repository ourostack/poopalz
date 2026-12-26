# Which processes crashed, and why.
d="$(mktemp -d)"; xcrun xcresulttool export diagnostics --path "$1" --output-path "$d" >/dev/null 2>&1
find "$d" \( -name '*.ips' -o -name '*.crash' -o -iname '*crash*' \) | sed "s|$d/||" | head -20
find "$d" -name '*.ips' | while read -r f; do echo "--- $f" | sed "s|$d/||"; tail -n +2 "$f" | python3 -c '
import json,sys
j=json.load(sys.stdin); print(j.get("procName"),j.get("captureTime"),j.get("exception"),j.get("termination"),j.get("asi"))
t=[t for t in j.get("threads",[]) if t.get("triggered")]
for x in (t[0]["frames"][:22] if t else []): print("  ",j["usedImages"][x["imageIndex"]].get("name"),x.get("symbol"))' 2>&1 | cut -c1-300; done
a="$(find "$d" -name '*.logarchive' | head -1)"
[ -n "$a" ] && TZ=UTC log show --archive "$a" --style compact --start "2026-12-26 19:36:20" --end "2026-12-26 19:37:05" --predicate 'process == "launchd_sim" OR process == "ReportCrash" OR eventMessage CONTAINS "SpringBoard" OR (process == "SpringBoard" AND messageType == fault)' | grep -iE "exit|crash|abort|signal|watchdog|fault|kill|terminat" | cut -c1-330 | tail -40
true
