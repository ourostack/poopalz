# film.sh <xctestrun> <out> [display]: each walk, filmed, with a sheet of the frames in which something changed.
run="$1"; out="$2"; mkdir -p "$out"; T="${RUNNER_TEMP:?}"
python3 -m venv "$T/ff"; "$T/ff/bin/pip" install -q imageio-ffmpeg==0.6.0
ff="$("$T/ff/bin/python" -c 'import imageio_ffmpeg as f; print(f.get_ffmpeg_exe())')"
show="${3:+--display=$3}"
if [ "$3" = largest ]; then
  xcrun simctl io "$UDID" enumerate | grep -iE "display|size|port" | head -40
  best=0; show=""
  for d in "" 0 1 2 3 4; do
    rm -f "$T/try.mov"
    xcrun simctl io "$UDID" recordVideo ${d:+--display=$d} --codec=h264 --force "$T/try.mov" > "$T/try.log" 2>&1 &
    pid=$!; sleep 4; kill -INT $pid 2>/dev/null; wait $pid
    size="$("$ff" -i "$T/try.mov" 2>&1 | grep -oE "[0-9]{3,5}x[0-9]{3,5}" | head -1)"
    echo "screen '${d:-none}': ${size:-nothing} $(tail -1 "$T/try.log")"
    [ -n "$size" ] && area=$(( ${size%x*} * ${size#*x} )) || area=0
    if [ "$area" -gt "$best" ]; then best=$area; show="${d:+--display=$d}"; fi
  done
  echo "filming with: ${show:-no screen named}"
fi
for which in Pals Brewing Alone BigText Elsewhere; do
 # simctl sometimes stops filming early, so a film that's too short is made once more.
 for go in 1 2; do
  film="$T/$which.mov"
  xcrun simctl io "$UDID" recordVideo $show --codec=h264 --force "$film" > "$T/film.log" 2>&1 &
  pid=$!
  xcodebuild test-without-building -xctestrun "$run" -destination "id=$UDID" -parallel-testing-enabled NO \
    -only-testing:"PoopalzUITests/WholeWay/test$which" -resultBundlePath "$T/film-$which.xcresult" > "$T/$which.log" 2>&1
  kill -INT $pid; wait $pid
  secs="$("$ff" -i "$film" 2>&1 | sed -n 's/.*Duration: 00:\([0-9]*\):\([0-9]*\).*/\1 \2/p' | awk '{print $1 * 60 + $2}')"
  echo "$which, go $go: ${secs:-0} s"
  [ "${secs:-0}" -ge 30 ] && break
 done
  grep -E "whole-way|error:|Test Case.*(passed|failed)" "$T/$which.log" | cut -c1-250 | tee "$out/$which.txt"
  "$ff" -loglevel error -sseof -48 -i "$film" -vf "fps=12,scale=${WIDE:-300}:-2" -c:v libx264 -crf 32 -pix_fmt yuv420p "$out/$which.mp4"
  "$ff" -loglevel error -i "$out/$which.mp4" -vf "fps=6,mpdecimate=hi=1500:lo=600:frac=0.02,scale=180:-2,drawtext=text='%{pts}':x=3:y=3:fontsize=12:box=1,tile=10x5" -fps_mode vfr -q:v 6 "$out/$which-%d.jpg"
done
ls -l "$out"
true
