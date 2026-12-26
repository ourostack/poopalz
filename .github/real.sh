# The sideways test on an iPhone 13 mini: which screen's words moved 2 pt, and its film around the drag.
set -u
mkdir -p out r at; gh run download 52012454704 -R ourostack/poopalz -n feel-Poopalz-iPhone-13-mini -D r
X=$(find r -name '*.xcresult' | head -1); find r -maxdepth 3 | head -40 > out/files.txt
id='FeelUITests/testNothingPansSideways()'
xcrun xcresulttool get test-results activities --path "$X" --test-id "$id" > a.json
jq -r '[.. | objects | select(.title? != null) | "\(.startTime // "") \(.title)"] | .[]' a.json | cut -c1-220 > all.txt
grep -vE "Get all elements|Find the|Requesting snapshot|Checking existence|Capturing" all.txt | head -400 > out/steps.txt
xcrun xcresulttool export attachments --path "$X" --test-id "$id" --output-path at > /dev/null
jq -r '.[].attachments[]|"\(.exportedFileName)\t\(.suggestedHumanReadableName)\t\(.timestamp)"' at/manifest.json > out/names.tsv
python3 -m pip install --break-system-packages imageio-ffmpeg==0.6.0 2>&1 | tail -1; F=$(python3 -c 'import imageio_ffmpeg as i;print(i.get_ffmpeg_exe())')
v=$(grep -i 'Screen Recording' out/names.tsv | tail -1 | cut -f1)
"$F" -i "at/$v" 2>&1 | grep Duration > out/length.txt
"$F" -v error -i "at/$v" -vf "fps=1,scale=130:-1,tile=15x8" -frames:v 1 out/whole.png
# The loo comes second, so its drag is somewhere in the first 45 seconds.
"$F" -v error -ss 8 -t 40 -i "at/$v" -vf "fps=3,scale=200:-1,tile=12x10" -frames:v 1 out/loo.png
ls -l out
