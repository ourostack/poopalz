#!/bin/bash
# Signs made-up people in with each browser, on a GitHub Linux machine that has run build.sh. The app and the server run here at
# their own addresses, so the browsers hold both to the rules they'd have there.
set -eo pipefail
cd "$(dirname "$0")"
(cd ../../api && npm ci --no-audit --no-fund)
npx playwright install --with-deps chromium firefox webkit
echo "127.0.0.1 app.poopalz.com api.poopalz.com" | sudo tee -a /etc/hosts
sudo sysctl net.ipv4.ip_unprivileged_port_start=443
trap 'sudo sed -i /poopalz.com/d /etc/hosts' EXIT
node signin.mjs
