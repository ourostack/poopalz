# #267: what the phone logged while the finger swiped, 23:00:34 to 23:00:38 UTC.
set -u
mkdir -p out r.xcresult d; gh api repos/ourostack/poopalz/actions/artifacts/17940922097/zip > r.zip; unzip -q r.zip -d r.xcresult
date -u -r 1798326035 > out/when.txt
xcrun xcresulttool export diagnostics --path r.xcresult --output-path d > /dev/null
find d -name '*.logarchive' > out/archives.txt; cp out/archives.txt out/archives.txt.copy
n=0; while read -r a; do n=$((n+1))
  TZ=UTC log show --archive "$a" --style compact --info --debug --start "$(date -u -r 1798326034 '+%Y-%m-%d %H:%M:%S+0000')" --end "$(date -u -r 1798326038 '+%Y-%m-%d %H:%M:%S+0000')" > all$n.txt 2>&1
  wc -l all$n.txt >> out/archives.txt
  grep -E " (backboardd|Poopalz|SpringBoard)\[" all$n.txt | grep -iE "TouchEvents|digitizer|gesture|cancel.*(touch|path|event)|touching|hang|unresponsive|presence:|appear" | cut -c1-420 | head -150 > out/touch$n.txt
  grep " Poopalz\[" all$n.txt | cut -c1-260 | head -80 > out/app$n.txt
done < out/archives.txt.copy 2>/dev/null || true
ls -l out
