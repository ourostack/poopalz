#!/bin/bash
# What the phone was doing when a press got stuck, in the folder given. Each question has its own limit, because the phone may have stopped answering.
cd "$(dirname "$0")"
mkdir -p "$1"
ask() { timeout -k 5 20 adb "${@:2}" > "$stuck/$1" 2>&1 || echo "(no answer: $?)" >> "$stuck/$1"; }
stuck=$1
ask devices.txt devices -l
ask processes.txt shell ps -A -o PID,PPID,USER,STAT,ETIME,WCHAN,ARGS
ask activities.txt shell dumpsys activity activities
ask windows.txt shell dumpsys window
ask screen.png exec-out screencap -p
ask log.txt logcat -d
# Where each thread is. Only the phone's own administrator can ask.
ask root.txt root
timeout 20 adb wait-for-device
for name in com.poopalz.pages.test com.poopalz.pages system_server; do
  ask "threads-$name.txt" shell "for p in \$(pidof $name); do debuggerd -j \$p; done"
done
true
