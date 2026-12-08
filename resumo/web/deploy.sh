#!/bin/bash
# Déploie le site privé sur Cloudflare Pages.
# Prérequis : config.js rempli, Node.js installé, compte Cloudflare (gratuit).
# La PROTECTION (Cloudflare Access) se règle une fois dans le tableau de bord : voir README.
set -euo pipefail
cd "$(dirname "$0")"
[[ -f config.js ]] || { echo "✘ config.js manquant : cp config.example.js config.js puis remplis-le."; exit 1; }
grep -q "REMPLACE_PAR_TON_JETON" config.js && { echo "✘ Remplis le jeton d'API dans config.js."; exit 1; }
PROJECT="${1:-resumo-notes}"
npx --yes wrangler@latest pages deploy . --project-name "$PROJECT" --branch main --commit-dirty=true
echo "✔ Déployé. Vérifie que Cloudflare Access protège bien https://$PROJECT.pages.dev ET *.$PROJECT.pages.dev"
