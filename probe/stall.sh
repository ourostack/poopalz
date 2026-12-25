#!/bin/bash
# stall.sh <after> <hold>: pauses each new ContactsViewService <after> seconds after it starts, for <hold> seconds.
seen=" "
while true; do
  for pid in $(pgrep -f 'ContactsViewService'); do
    case "$seen" in *" $pid "*) ;; *) seen="$seen$pid "
      ( sleep "$1"; kill -STOP "$pid" && echo "$(date -u +%T) stopped $pid"; sleep "$2"; kill -CONT "$pid" && echo "$(date -u +%T) went on $pid" ) & ;;
    esac
  done
  sleep 0.05
done
