#!/bin/bash
# Copies Ouro UI's screen into src, at the release named here, and makes the pages' look and lists. None of it is ours to edit, so git
# leaves them out.
# Its tokens (ouro-base) are in src/index.css already: add those again by hand when the release changes.
set -eo pipefail
cd "$(dirname "$0")"
npx shadcn add ourostack/ouro-ui/{ouro-screen,page-shell,lib-crash-reports}#card-cd668f5c65e9 --yes
../../pages/look.sh web
node ../../pages/lists.mjs web
