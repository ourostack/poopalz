# Picks the two failed tests' pictures and steps out of one run's results.
set -u
mkdir -p out r; gh run download 51999631082 -R ourostack/poopalz -n test-results -D r; find r -maxdepth 3 | head
X=$(find r -name '*.xcresult' | head -1); [ -d "$X" ] || X=r
xcrun xcresulttool get test-results tests --path "$X" > all.json
for t in DuoUITests/testACrowdFitsOnEveryScreen FirstDropUITests/testSomethingsBrewing; do
  id=$(jq -r --arg t "$t()" '..|objects|select(.nodeIdentifier? == $t)|.nodeIdentifier' all.json | head -1); echo "$t -> $id"
  n=$(basename $t)
  xcrun xcresulttool get test-results activities --path "$X" --test-id "$id" > $n.json
  jq -r '[.. | objects | select(.title? != null) | "\(.startTime // "") \(.title)"] | .[]' $n.json | cut -c1-260 | tail -90 > out/$n.txt
  mkdir -p at/$n; xcrun xcresulttool export attachments --path "$X" --test-id "$id" --output-path at/$n > /dev/null
  jq -r '.[].attachments[]|"\(.exportedFileName)\t\(.suggestedHumanReadableName)"' at/$n/manifest.json | while IFS=$'\t' read -r f s; do
    case "$s" in *tall-30*|*brewing-*|*Screenshot*|*Failure*) case "$f" in *.png|*.jpg|*.jpeg|*.heic) sips -Z 900 -s format jpeg -s formatOptions 55 at/$n/$f --out "out/$n-$(echo "$s" | tr -c 'A-Za-z0-9\n' '-' | cut -c1-50).jpg" > /dev/null;; esac;; esac
    case "$s" in *ierarchy*|*ebug*escription*) cut -c1-300 at/$n/$f | head -200 > "out/$n-tree.txt";; esac
  done
  jq -r '.[].attachments[].suggestedHumanReadableName' at/$n/manifest.json | tail -40 >> out/$n-names.txt
done
ls -l out | head -60; du -sh out
