# #267: what the phone logged while the finger swiped, 23:00:34 to 23:00:38 UTC.
set -u
mkdir -p out r.xcresult d; gh api repos/ourostack/poopalz/actions/artifacts/17940922097/zip > r.zip; unzip -q r.zip -d r.xcresult
date -u -r 1798326035 > out/when.txt
xcrun xcresulttool export diagnostics --path r.xcresult --output-path d > /dev/null
find d -name '*.logarchive' > out/archives.txt; cp out/archives.txt out/archives.txt.copy
n=0; while read -r a; do n=$((n+1))
  TZ=UTC log show --archive "$a" --style compact --info --debug --start "$(date -u -r 1798326034 '+%Y-%m-%d %H:%M:%S+0000')" --end "$(date -u -r 1798326038 '+%Y-%m-%d %H:%M:%S+0000')" > all$n.txt 2>&1
  wc -l all$n.txt >> out/archives.txt
  awk '$2>"23:00:35.20" && $2<"23:00:37.0"' all$n.txt > w.txt
  grep " Poopalz\[" w.txt | grep -v "EventDispatch\|dt.xctest\|send gesture actions" | cut -c1-300 | head -120 > out/app$n.txt
  grep " SpringBoard\[" w.txt | grep -v "EventDispatch\|dt.xctest\|send gesture actions" | cut -c1-260 | head -60 > out/home$n.txt
  grep " Poopalz\[" w.txt | grep "Evaluating" | cut -c18-23 | uniq -c > out/pace$n.txt
  cut -c12-19 w.txt | uniq -c > out/busy$n.txt
done < out/archives.txt.copy 2>/dev/null || true
ls -l out
