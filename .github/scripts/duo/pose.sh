#!/usr/bin/env bash
# Stands the iPhone Duo simulator in a pose by pressing Device Hub's buttons with ouro-devicehub
# (Ouro UI for Apple).
#   pose.sh wait [seconds]   wait until Device Hub shows its pose buttons (default 180 s)
#   pose.sh <pose>           closed | open-wide | book-half | open-tall | tabletop
#   pose.sh plan <pose> <quarter-turns>   print the presses for a pose, without pressing (the tests use this)
#
# Needs DUO_HUB (the ouro-devicehub binary) and DUO_STATE (a file that remembers how far the phone is turned).
# A new iPhone Duo starts wide, with its fold upright. "Rotate Right" is a quarter turn: one turn from wide is tall.
#
#   closed      shut, the cover screen upright (closed from wide; closed from tall would leave it sideways)
#   open-wide   open flat and wide: a book
#   book-half   wide and half open, like a book held in two hands
#   open-tall   open flat and tall, the fold across the middle
#   tabletop    tall and half open, standing like a small laptop
set -euo pipefail

# plan <pose> <quarter-turns-now>: one press per line, then "turns <n>" for the state file.
plan() {
  local pose="$1" turns="$2" want hinge
  case "$pose" in
    closed) want=0; hinge="Closed" ;;
    open-wide) want=0; hinge="" ;;
    book-half) want=0; hinge="Partially Open" ;;
    open-tall) want=1; hinge="" ;;
    tabletop) want=1; hinge="Partially Open" ;;
    *) echo "unknown pose: $pose (closed, open-wide, book-half, open-tall, tabletop)" >&2; return 64 ;;
  esac
  # Always open flat first: the phone turns reliably only when open, and every pose is then reached the same way.
  echo "Open"
  while (( turns % 4 != want )); do
    echo "Rotate Right"
    turns=$(( turns + 1 ))
  done
  if [[ -n "$hinge" ]]; then echo "$hinge"; fi
  echo "turns $(( turns % 4 ))"
}

case "${1:-}" in
  plan)
    plan "${2:?pose}" "${3:?quarter turns}"
    ;;
  wait)
    : "${DUO_HUB:?set DUO_HUB to the ouro-devicehub binary}"
    limit="${2:-180}"
    waited=0
    until "$DUO_HUB" dump 2>/dev/null | grep -q "Partially Open"; do
      if (( waited >= limit )); then
        echo "Device Hub showed no pose buttons within $limit seconds. What it shows:" >&2
        "$DUO_HUB" dump >&2 || true
        exit 1
      fi
      sleep 5
      waited=$(( waited + 5 ))
    done
    echo "Device Hub is ready after about $waited seconds."
    ;;
  closed | open-wide | book-half | open-tall | tabletop)
    : "${DUO_HUB:?set DUO_HUB to the ouro-devicehub binary}"
    : "${DUO_STATE:?set DUO_STATE to a file that remembers the turns}"
    turns=0
    if [[ -s "$DUO_STATE" ]]; then turns="$(cat "$DUO_STATE")"; fi
    while IFS= read -r step; do
      case "$step" in
        "turns "*) echo "${step#turns }" > "$DUO_STATE" ;;
        "Rotate Right") "$DUO_HUB" press "$step"; sleep 3 ;;
        *) "$DUO_HUB" press "$step"; sleep 6 ;;
      esac
    done < <(plan "$1" "$turns")
    echo "The Duo is now: $1"
    ;;
  *)
    echo "usage: pose.sh wait [seconds] | closed | open-wide | book-half | open-tall | tabletop | plan <pose> <turns>" >&2
    exit 64
    ;;
esac
