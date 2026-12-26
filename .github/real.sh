# #267: did the swipe reach the phone, and had Settings finished sliding in? Read from the first try's results, by id.
set -u
mkdir -p out r at; gh api repos/ourostack/poopalz/actions/artifacts/17940922097/zip > r.zip; unzip -q r.zip -d r
mv r r.xcresult; X=r.xcresult; ls r.xcresult | head > out/files.txt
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
# The swipe itself, every frame time kept: ffmpeg lists each frame's own time, and the sheet shows 20 a second.
"$F" -v error -ss 13.5 -i "at/$v" -t 6 -vf "fps=20,crop=iw:ih*0.45:0:0,scale=110:-1,tile=12x10" -frames:v 1 out/close.png
"$F" -ss 13.5 -copyts -i "at/$v" -t 6 -vf showinfo -f null - 2>&1 | grep -o 'pts_time:[0-9.]*' | cut -d: -f2 | tr '\n' ' ' > out/frames.txt
ls -l out
