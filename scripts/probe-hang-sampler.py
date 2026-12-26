"""Samples Poopalz's main thread every few seconds and prints it when it has been busy three times running."""
import os, re, subprocess, time
busy, was = [], None
while True:
    time.sleep(3)
    pid = subprocess.run(["pgrep", "-n", "-x", "Poopalz"], capture_output=True, text=True).stdout.strip()
    if pid != was: busy, was = [], pid
    if not pid: continue
    try: out = subprocess.run(["sample", pid, "1", "5", "-mayDie"], capture_output=True, text=True, timeout=90).stdout
    except subprocess.TimeoutExpired: print(time.strftime("%H:%M:%S"), pid, "sample took over 90 s", flush=True); continue
    main = re.search(r"Thread_\w+.*?main-thread.*?\n(.*?)(?=\n    \d+ Thread_|\n\nTotal)", out, re.S)
    load = os.getloadavg()[0]
    if not main: print(time.strftime("%H:%M:%S"), pid, f"load {load:.0f} no main thread in the sample", flush=True); busy = []; continue
    total = sum(int(n) for n in re.findall(r"^    (\d+) Thread_\w+.*main-thread", out, re.M)) or 1
    idle = sum(int(n) for n in re.findall(r"(\d+) mach_msg2?_trap", main.group(1)))
    share = 1 - min(1, idle / total)
    if share > 0.5:
        busy.append(main.group(1))
        print(time.strftime("%H:%M:%S"), pid, f"load {load:.0f} main thread {share:.0%} busy, {len(busy)} in a row", flush=True)
        if len(busy) in (3, 6): print("\n".join(line[:200] for line in busy[-1].splitlines()[:170]), flush=True)
    else: busy = []
