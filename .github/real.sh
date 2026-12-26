d="$(mktemp -d)"; xcrun xcresulttool export diagnostics --path "$1" --output-path "$d" >/dev/null 2>&1
for n in Poopalz SpringBoard; do for f in $(find "$d" -name "$n-*.ips" | tr ' ' '?'); do python3 -c '
import json,sys
raw=open(sys.argv[1]).read().split("\n",1)[1]; j=json.loads(raw)
print("##",j["procName"],"launched",j.get("procLaunch"),"captured",j["captureTime"],"uptime",j.get("uptime"))
for r in (j.get("termination") or {}).get("reasons",[]):
  for l in r.replace("\\n","\n").split("\n"):
    for i in range(0,len(l),280): print("R",l[i:i+280])
ts=j.get("threads",[])
main=[t for t in ts if t.get("triggered")] or ts[:1]
im=j["usedImages"]
for t in main[:1]:
  print("thread",t.get("id"),t.get("queue"),len(t["frames"]))
  for x in t["frames"]: print("F",im[x["imageIndex"]].get("name"),(x.get("symbol") or "")[:150],(x.get("sourceFile") or ""),x.get("sourceLine") or "")
' "$f"; done; done
a="$(find "$d" -name '*.logarchive' | head -1)"
TZ=UTC log show --archive "$a" --info --style compact --start "2026-12-26 19:34:50" --end "2026-12-26 19:37:02" --predicate 'process == "Poopalz" OR eventMessage CONTAINS "com.poopalz.app"' > l.txt; wc -l l.txt; cut -c1-19 l.txt | uniq -c | tail -60; grep -iE "watchdog|8badf00d|hang|scene-update|terminat" l.txt | cut -c1-500 | head -25; grep -E " Poopalz\[" l.txt | tail -12 | cut -c1-260
