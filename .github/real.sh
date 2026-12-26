# The brewing test: its steps up to the last tap, and its film's last seconds before the wait.
set -u
mkdir -p out r; gh run download 51999631082 -R ourostack/poopalz -n test-results -D r
X=$(find r -name '*.xcresult' | head -1); [ -d "$X" ] || X=r
id='FirstDropUITests/testSomethingsBrewing()'
xcrun xcresulttool get test-results activities --path "$X" --test-id "$id" > a.json
jq -r '[.. | objects | select(.title? != null) | "\(.startTime // "") \(.title)"] | .[]' a.json | cut -c1-200 > all.txt
grep -n 'Synthesize event\|Tap \|coordinate\|hit point\|interrupt\|Alert' all.txt | tail -30 > out/taps.txt
grep -n "celebration.done" all.txt | head -12 >> out/taps.txt
mkdir at; xcrun xcresulttool export attachments --path "$X" --test-id "$id" --output-path at > /dev/null
jq -r '.[].attachments[]|"\(.exportedFileName)\t\(.suggestedHumanReadableName)"' at/manifest.json > names.tsv
f=$(grep 'Debug description' names.tsv | tail -1 | cut -f1); head -40 "at/$f" | cut -c1-300 > out/last-button.txt
v=$(grep 'Screen Recording' names.tsv | tail -1 | cut -f1)
python3 -m pip install --break-system-packages imageio-ffmpeg==0.6.0 2>&1 | tail -1; F=$(python3 -c 'import imageio_ffmpeg as i;print(i.get_ffmpeg_exe())')
"$F" -v error -ss 12 -t 12 -i "at/$v" -vf "fps=2.5,scale=200:-1,tile=10x3" -frames:v 1 out/film.png
"$F" -v error -sseof -3 -i "at/$v" -frames:v 1 -vf scale=300:-1 out/end.png
ls -l out
