#!/bin/bash
# The pages' look is chosen once, in look.json. This makes one platform's theme from it, or checks its pictures show it:
#   pages/look.sh web        pages/look.sh seen ../sites/app
# ouro-look.mts is Ouro UI core's, copied as it is, so never edit it: take a newer one from a core release that has it.
# What a look can say: https://github.com/ourostack/ouro-ui-core/blob/main/standard/hx/look.md
set -eo pipefail
cd "$(dirname "$0")"
case $1 in
  web) node ouro-look.mts write look.json --web ../sites/app/src/look.css ;;
  android) node ouro-look.mts write look.json --kotlin android/app/src/main/kotlin/com/poopalz/pages/Look.kt --package com.poopalz.pages ;;
  iphone) node ouro-look.mts write look.json --swift iphone/Sources/Look.swift ;;
  seen) node ouro-look.mts seen look.json "$2"/pictures/toilet-*.png ;;
  *) echo "Say web, android, iphone, or seen and the folder with pictures/ in it." >&2; exit 2 ;;
esac
