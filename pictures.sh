#!/bin/bash
# <result> <folder>: every picture under the name the test gave it.
xcrun xcresulttool export attachments --path "$1" --output-path "$2.all" >/dev/null || exit 0
mkdir -p "$2"
jq -r '.[].attachments[] | "\(.exportedFileName)\t\(.suggestedHumanReadableName)"' "$2.all/manifest.json" | while IFS=$'\t' read -r f n; do
  n="$(echo "$n" | sed -E 's/_[0-9]+_[0-9A-F-]+(\.[a-z]+)$/\1/')"
  case "$f" in *.png|*.jpg|*.jpeg|*.heic) sips -s format jpeg --resampleWidth 600 "$2.all/$f" --out "$2/${n%.*}.jpg" >/dev/null;; *.txt) cp "$2.all/$f" "$2/$n";; esac
done
rm -rf "$2.all"
