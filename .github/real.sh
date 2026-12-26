# #267: what the phone logged while the finger swiped, 23:00:34 to 23:00:38 UTC.
set -u
mkdir -p out r.xcresult d; gh api repos/ourostack/poopalz/actions/artifacts/17940922097/zip > r.zip; unzip -q r.zip -d r.xcresult
date -u -r 1798326035 > out/when.txt
xcrun xcresulttool export diagnostics --path r.xcresult --output-path d > /dev/null
find d -name '*.logarchive' > out/archives.txt; cp out/archives.txt out/archives.txt.copy
n=0; while read -r a; do n=$((n+1))
  TZ=UTC log show --archive "$a" --style compact --info --debug --start "$(date -u -r 1798326034 '+%Y-%m-%d %H:%M:%S+0000')" --end "$(date -u -r 1798326038 '+%Y-%m-%d %H:%M:%S+0000')" > all$n.txt 2>&1
  wc -l all$n.txt >> out/archives.txt
  awk '$2>"23:00:35.850" && $2<"23:00:37.6"' all$n.txt > end.txt
  grep -E " backboardd\[.*TouchEvents|(gesture|transition|appear|cancel).*(Poopalz|SpringBoard)|(Poopalz|SpringBoard)\[.*(gesture|ransition|ppear|ancel)" end.txt | grep -v "send gesture actions\|systemGestureStateChange: 0" | cut -c1-520 | head -90 > out/end$n.txt
  grep " Poopalz\[" end.txt | grep -E "EventDispatch|UIKit" | cut -c1-200 | head -70 > out/app$n.txt
  # The same swipe a run earlier in the same test bundle, for how a whole one ends: how long each finger was down.
  TZ=UTC log show --archive "$a" --style compact --predicate 'process == "backboardd" AND category == "TouchEvents" AND (eventMessage CONTAINS "presence" OR eventMessage CONTAINS "disappear")' --start "2026-12-26 23:00:26+0000" --end "2026-12-26 23:00:45+0000" | cut -c1-420 > out/fingers$n.txt
done < out/archives.txt.copy 2>/dev/null || true
ls -l out
