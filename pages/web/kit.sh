#!/bin/bash
# Copies Ouro UI's screen into src, at the release named here. It's theirs, so git leaves it out.
# Its tokens (ouro-base) are in src/index.css already: add those again by hand when the release changes.
set -eo pipefail
cd "$(dirname "$0")"
npx shadcn add ourostack/ouro-ui/ouro-screen#v1.3.1468 --yes
