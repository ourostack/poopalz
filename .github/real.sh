# Which screen did the shut Duo's two stalled tests stop on? Run 52029858320, by artifact id.
set -u
mkdir -p out r; gh api repos/ourostack/poopalz/actions/artifacts/17946361754/zip > r.zip; unzip -q r.zip -d r
find r -maxdepth 4 | head -60 > out/files.txt
if [ -f r/Info.plist ]; then mv r r.xcresult; fi
n=0; find . -name '*.xcresult' -maxdepth 6 | while read -r X; do n=$((n+1)); echo "$n $X" >> out/bundles.txt
  xcrun xcresulttool get test-results summary --path "$X" | jq -r '.testFailures[]?|"\(.testIdentifierString) \(.failureText)"' | cut -c1-300 > out/fail$n.txt
  for t in testEveryScreenReadsWell testFirstRunReadsWell; do
    xcrun xcresulttool get test-results activities --path "$X" --test-id "FeelUITests/$t()" 2>/dev/null | jq -r '[.. | objects | select(.title? != null) | "\(.startTime // "") \(.title)"] | .[]' | cut -c1-200 > a.txt
    wc -l a.txt >> out/bundles.txt; tail -45 a.txt > out/$t$n.txt
    awk '{t=$1+0; if (p && t-p>15) print int(t-p) "s before: " $0 "   after: " l; if(t){p=t;l=$0}}' a.txt | cut -c1-330 | head -30 > out/slow-$t$n.txt
  done
done
ls -l out
