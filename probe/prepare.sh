set -euo pipefail
echo "PROBE: the app is $(git log -1 --format='%H %cI %s'), $1"
at="https://raw.githubusercontent.com/ourostack/poopalz/$GITHUB_SHA/probe"
for f in TwoPhones DeleteRow ShareSheet; do curl -fsSL --retry 5 -o "PoopalzTwoPhones/$f.swift" "$at/$f.swift"; done
for f in walk-api slow-wire; do curl -fsSL --retry 5 -o "scripts/$f.mjs" "$at/$f.mjs"; done
echo "PROBE: changed from the release, checks only:"; git status --short
xcodegen generate
(cd api && npm ci --no-audit --no-fund --ignore-scripts)
