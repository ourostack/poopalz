#!/bin/bash
# Copies Ouro UI's screen into src, at the release named here. It's theirs, so git leaves it out.
set -eo pipefail
cd "$(dirname "$0")"
kit=v1.3.1468
[ -f components.json ] || npx --yes shadcn@latest init --base base --preset nova --yes --no-monorepo
npx --yes shadcn@latest add ourostack/ouro-ui/ouro-base#$kit --yes
npx --yes shadcn@latest add ourostack/ouro-ui/ouro-screen#$kit --yes
