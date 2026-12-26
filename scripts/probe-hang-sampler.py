"""Leaves the app alone until Send has gone unanswered for 15 s, then samples it once and prints the main thread."""
import os, subprocess, sys, time
log, seen, since = sys.argv[1], 0, None
while True:
    time.sleep(1)
    try: text = open(log, errors="replace").read()
    except FileNotFoundError: continue
    sent, ended = text.count("PROBE sent"), text.count("' failed (") + text.count("' passed (")
    answered = text.count("PROBE answered")
    if sent > seen and answered < sent and ended < sent: since = since or time.time()
    else: since = None
    if since and time.time() - since > 15:
        seen, since = sent, None
        pid = subprocess.run(["pgrep", "-n", "-x", "Poopalz"], capture_output=True, text=True).stdout.strip()
        print(f"=== Send {sent} unanswered for 15 s at {time.strftime('%H:%M:%S')}, load {os.getloadavg()[0]:.0f}, app {pid}", flush=True)
        try: out = subprocess.run(["sample", pid, "2", "20", "-mayDie"], capture_output=True, text=True, timeout=100).stdout
        except subprocess.TimeoutExpired: print("sample took over 100 s", flush=True); continue
        at = out.find("Call graph:")
        print("\n".join(l[:210] for l in out[at:].splitlines()[:220]), flush=True)
    if sent > seen and (answered >= sent or ended >= sent): seen = sent
