#!/bin/bash
# Copies Ouro UI's screen into src, at the release named here, and makes the pages' look and lists. None of it is ours to edit, so git
# leaves them out.
# Its tokens (ouro-base) are in src/index.css already: add those again by hand when the release changes.
set -eo pipefail
cd "$(dirname "$0")"
npx shadcn add ourostack/ouro-ui/{ouro-screen,page-shell}#v1.3.1521 --yes
# Until the release with ourostack/ouro-ui#8068 is out: the line above then adds lib-crash-reports too, and this goes.
for lib in app-database crash-reports; do curl -fsS "https://raw.githubusercontent.com/ourostack/ouro-ui/card-cd668f5c65e9/registry/ouro/lib/ouro/$lib.ts" | sed 's#@/registry/ouro/lib/#@/lib/#' > src/lib/ouro/$lib.ts; done
../../pages/look.sh web
node ../../pages/lists.mjs web
