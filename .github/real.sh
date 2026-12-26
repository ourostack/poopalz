# #267: did the swipe reach the phone, and had Settings finished sliding in? Read from the first try's results, by id.
set -u
mkdir -p out r at; gh api repos/ourostack/poopalz/actions/artifacts/17940922097/zip > r.zip; unzip -q r.zip -d r
X=$(find r -name '*.xcresult' | head -1); find r -maxdepth 3 | head -30 > out/files.txt
id='FirstDropUITests/testSettingsHasTheSwitchesAndTheWayOut()'
xcrun xcresulttool get test-results activities --path "$X" --test-id "$id" > a.json
jq -r '[.. | objects | select(.title? != null) | "\(.startTime // "") \(.title)"] | .[]' a.json | cut -c1-240 > all.txt
n=$(grep -n "me.backup" all.txt | head -1 | cut -d: -f1); tail -n +"${n:-1}" all.txt | head -90 > out/steps.txt
xcrun xcresulttool export attachments --path "$X" --test-id "$id" --output-path at > /dev/null
jq -r '.[].attachments[]|"\(.exportedFileName)\t\(.suggestedHumanReadableName)\t\(.timestamp)"' at/manifest.json > out/names.tsv
python3 -m pip install --break-system-packages imageio-ffmpeg==0.6.0 2>&1 | tail -1; F=$(python3 -c 'import imageio_ffmpeg as i;print(i.get_ffmpeg_exe())')
v=$(grep -i 'Screen Recording' out/names.tsv | tail -1 | cut -f1)
"$F" -i "at/$v" 2>&1 | grep Duration > out/length.txt
# The swipe comes in the first minute; then nothing happens for three.
"$F" -v error -i "at/$v" -t 60 -vf "fps=3,scale=130:-1,tile=18x10" -frames:v 1 out/film.png
# What the phone logged about touches around it.
find r \( -name '*.log' -o -name '*.txt' \) -size +1k | xargs ls -l > out/logs.txt 2>/dev/null
ls -l out
