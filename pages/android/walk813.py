"""Signs in as Sam, who is made up, against our own server on this computer; closes the app, opens it, signs out."""
import os, re, subprocess, time, urllib.request
import xml.etree.ElementTree as ET
APP = "com.poopalz.pages"; OUT = "pages/android/walk"; os.makedirs(OUT, exist_ok=True)
def adb(*a, raw=False):
    r = subprocess.run(["adb", *a], capture_output=True, timeout=90)
    return r.stdout if raw else (r.stdout + r.stderr).decode(errors="replace")
def sh(c): return adb("shell", c)
def nodes():
    for _ in range(5):
        sh("rm -f /sdcard/w.xml; uiautomator dump /sdcard/w.xml")
        text = adb("exec-out", "cat", "/sdcard/w.xml", raw=True).decode(errors="replace")
        try: return list(ET.fromstring(text[text.index("<"):]).iter("node"))
        except Exception: time.sleep(1)
    return []
def words(ns): return [w for n in ns for w in (n.get("text"), n.get("content-desc")) if w]
def middle(n):
    a, b, c, d = map(int, re.findall(r"\d+", n.get("bounds"))); return (a + c) // 2, (b + d) // 2
def find(what, wait=40, cls=None, must=True):
    end = time.time() + wait
    while True:
        ns = nodes()
        for n in ns:
            said = (n.get("text") or "", n.get("content-desc") or "")
            if (cls and cls in n.get("class", "")) or (what and any(re.fullmatch(what, s) for s in said)): return n
        if time.time() > end:
            if must: picture("failed"); raise SystemExit(f"never saw {what or cls}; saw {words(ns)}")
            return None
        time.sleep(1)
def tap(n): x, y = middle(n); sh(f"input tap {x} {y}"); time.sleep(1.5)
count = 0
def picture(name):
    global count; count += 1
    open(f"{OUT}/{count:02}-{name}.png", "wb").write(adb("exec-out", "screencap", "-p", raw=True))
def kept(name):
    """Everything the app has on the phone."""
    open(f"{OUT}/{name}.tar", "wb").write(adb("exec-out", "tar", "-C", f"/data/data/{APP}", "-cf", "-", ".", raw=True))
    os.makedirs(f"{OUT}/{name}", exist_ok=True); subprocess.run(["tar", "-xf", f"{OUT}/{name}.tar", "-C", f"{OUT}/{name}"], check=False)
    print(f"== kept {name}", flush=True)
    for at, _, files in os.walk(f"{OUT}/{name}"):
        for f in sorted(files):
            p = os.path.join(at, f)
            if "/cache" in p or "/code_cache" in p or "profile" in p: continue
            data = open(p, "rb").read()
            print(p.split(name, 1)[1], len(data), data[:3000].decode(errors="replace") if len(data) < 20000 else "", flush=True)
def start(link=None):
    print(sh(f"am start -W -a android.intent.action.VIEW -d poopalz-pages://open/{link} {APP}" if link else f"am start -W -n {APP}/.PagesActivity"), flush=True)
def close():
    time.sleep(20)  # A start soon after the last counts as a bad one.
    sh("input keyevent KEYCODE_HOME"); time.sleep(3); sh(f"am force-stop {APP}"); time.sleep(3)
def say(w): print("SEEN:", w, flush=True)

print(adb("root")); time.sleep(3); adb("wait-for-device"); print(adb("reverse", "tcp:8791", "tcp:8791"))
start()
tap(find("Say hi to the pals")); say("first run, with nobody signed in")
field = find(None, cls="EditText"); find("Who goes there\\?")
tap(field); sh("input text sam.script@example.com"); time.sleep(2); picture("address")
tap(find("Email me a code")); find("Check your email"); picture("code")
code = None
for _ in range(40):
    try: code = urllib.request.urlopen("http://127.0.0.1:8790/code?to=sam.script@example.com", timeout=5).read().decode()
    except Exception: time.sleep(1)
    if code and code != os.environ.get("OLD_CODE"): break
field = find(None, cls="EditText", wait=10, must=False)
if field is not None: tap(field)
sh(f"input text {code}")
no = find("Not now", wait=40, must=False)
if no is not None: time.sleep(1.5); tap(no)
title = find("To .*|No pals yet.*", wait=60); picture("drop"); say(f"signed in, on Drop: {title.get('text')}")
send = find("Send|Log it", wait=5, must=False)
if send is not None: tap(send); time.sleep(10); picture("after-send"); print(words(nodes()))
kept("signed-in")
close(); start()
find("To .*|No pals yet.*", wait=60); ns = words(nodes()); picture("opened-again")
print("words on Drop:", ns)
assert any("Sam" in w for w in ns), "Drop doesn't say Sam"
say("still signed in after closing, on Drop, with Sam's name")
kept("opened-again")
start("settings"); find("Settings")
for _ in range(14):
    out = find("Sign out", wait=2, must=False)
    if out is not None and middle(out)[1] < 1900: break
    sh("input swipe 540 1500 540 800 300"); time.sleep(1)
picture("settings"); tap(out); find("Sign out\\?"); time.sleep(1.5); picture("sign-out")
outs = [n for n in nodes() if "Sign out" in (n.get("text"), n.get("content-desc"))]
tap(outs[-1]); find("Who goes there\\?", wait=60); picture("signed-out"); say("signed out")
time.sleep(3); kept("signed-out")
close(); start(); find("Say hi to the pals", wait=60); picture("first-run"); say("first run again after signing out")
