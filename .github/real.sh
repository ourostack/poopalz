# What was the app doing in each of the Duo check's stalls? Read-only: the results four runs already saved.
set -u
mkdir -p out
for pair in 3b90ee3:17924027315 baee57a:17925629420 69445d2:17930166579 51966a3:17946361754; do
  n=${pair%%:*}; a=${pair##*:}; mkdir -p "r/$n"
  gh api "repos/ourostack/poopalz/actions/artifacts/$a/zip" > r.zip && unzip -q r.zip -d "r/$n"; rm -f r.zip
done
python3 .github/stalls.py > out/stalls.txt 2>&1
wc -c out/*
