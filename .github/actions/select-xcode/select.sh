#!/usr/bin/env bash
# Picks the Xcode a job builds with.
#   select.sh pick <applications-dir> [prefer]   print the path of the Xcode to use
#   select.sh at-least <version> <minimum>       exit 0 when version >= minimum (major.minor)
#
# pick: the Xcode whose version is exactly <prefer> (default 27.1, the first SDK with the iPhone Duo's hinge APIs)
# when the runner has it, else the newest Xcode_<version>.app, else Xcode.app. The xcode-27 runners carry several
# Xcodes and not every machine has the same newest one, so the tour pins the one they all have. Beta and release
# candidate apps (Xcode_27.2_beta.app) are never picked.
set -euo pipefail

versions() {
  # "<version> <path>" for every Xcode_<digits and dots>.app in the directory, oldest first.
  local dir="$1" app name
  for app in "$dir"/Xcode_*.app; do
    [[ -e "$app" ]] || continue
    name="$(basename "$app" .app)"
    name="${name#Xcode_}"
    [[ "$name" =~ ^[0-9]+(\.[0-9]+)*$ ]] || continue
    echo "$name $app"
  done | sort -t. -k1,1n -k2,2n -k3,3n
}

same_version() {
  # 27.1 and 27.1.0 are the same Xcode.
  local a="$1" b="$2"
  [[ "$a" == "$b" || "$a" == "$b.0" || "$a.0" == "$b" ]]
}

case "${1:-}" in
  pick)
    dir="${2:?usage: select.sh pick <applications-dir> [prefer]}"
    prefer="${3:-27.1}"
    chosen=""
    newest=""
    while read -r version app; do
      [[ -n "$version" ]] || continue
      newest="$app"
      if same_version "$version" "$prefer"; then chosen="$app"; fi
    done < <(versions "$dir")
    if [[ -z "$chosen" ]]; then chosen="$newest"; fi
    if [[ -z "$chosen" && -e "$dir/Xcode.app" ]]; then chosen="$dir/Xcode.app"; fi
    [[ -n "$chosen" ]] || { echo "No Xcode in $dir." >&2; exit 1; }
    echo "$chosen"
    ;;
  at-least)
    version="${2:?usage: select.sh at-least <version> <minimum>}"
    minimum="${3:?usage: select.sh at-least <version> <minimum>}"
    awk -v version="$version" -v minimum="$minimum" 'BEGIN {
      split(version, have, "."); split(minimum, need, ".");
      exit !((have[1] + 0) > (need[1] + 0) || ((have[1] + 0) == (need[1] + 0) && (have[2] + 0) >= (need[2] + 0)))
    }'
    ;;
  *)
    echo "usage: select.sh pick <applications-dir> [prefer] | at-least <version> <minimum>" >&2
    exit 64
    ;;
esac
