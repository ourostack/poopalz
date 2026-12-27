# What held the two reads? The spindumps XCUITest saved, Poopalz's main thread first.
set -u
mkdir -p out r at; gh api repos/ourostack/poopalz/actions/artifacts/17946361754/zip > r.zip; unzip -q r.zip -d r
X=r/feel-attempt-1.xcresult
for t in testEveryScreenReadsWell testFirstRunReadsWell; do
  mkdir -p at/$t; xcrun xcresulttool export attachments --path $X --test-id "FeelUITests/$t()" --output-path at/$t > /dev/null
  jq -r '.[].attachments[]|"\(.exportedFileName)\t\(.suggestedHumanReadableName)\t\(.timestamp)"' at/$t/manifest.json > out/names-$t.tsv
  grep -i spindump out/names-$t.tsv | cut -f1 | while read -r f; do
    s=at/$t/$f; file $s >> out/kinds.txt; ls -l $s >> out/kinds.txt
    case "$f" in *.gz) gunzip -c $s > dump.txt;; *) cp $s dump.txt;; esac
    head -60 dump.txt | cut -c1-200 > out/head-$t.txt
    grep -nE "^Process: +(Poopalz|SpringBoard|backboardd|testmanagerd|PoopalzUITests)|CPU Time:|^Note:|Time Since Fork" dump.txt | head -60 > out/procs-$t.txt
    awk '/^Process: +Poopalz \[/{p=1} p&&/^Process:/&&!/Poopalz \[/{exit} p' dump.txt | cut -c1-210 | head -150 > out/poopalz-$t.txt
    # The busiest processes, by the time each used while it was sampled.
    awk '/^Process:/{n=$2" "$3} /^CPU Time:/{print $3, n}' dump.txt | sort -rn | head -14 > out/busiest-$t.txt
  done
done
ls -l out
