# Did the app's log trickle or stop in each stall, and how much do passing checks print? Read-only.
set -u
mkdir -p out
for pair in STALL-baee57a:17925629420 STALL-69445d2:17930166579 STALL-51966a3:17946361754 STALL-3b90ee3:17924027315 PASS-3a3852e:17935947662 PASS-2e8cd46:17934691456 PASS-561ba0e:17915122583; do
  n=${pair%%:*}; a=${pair##*:}; mkdir -p "r/$n"
  gh api "repos/ourostack/poopalz/actions/artifacts/$a/zip" > r.zip && unzip -q r.zip -d "r/$n"; rm -f r.zip
done
python3 .github/reader.py > out/reader.txt 2>&1
wc -c out/*
