#!/bin/bash
# =============================================================================
# Installation de Résumo (iPhone + Mac). Usage, dans le Terminal :
#     cd chemin/vers/Blue/resumo && bash setup-mac.sh
#
# Le script : vérifie Xcode, installe Homebrew et XcodeGen si besoin,
# personnalise l'identifiant de l'appli, génère et ouvre le projet Xcode.
# Il ne peut PAS faire à ta place : te connecter à ton compte développeur,
# choisir l'équipe de signature, brancher/autoriser l'iPhone.
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"

ok()   { printf "\033[32m✔ %s\033[0m\n" "$1"; }
info() { printf "\033[36m➜ %s\033[0m\n" "$1"; }
stop() { printf "\033[31m✘ %s\033[0m\n" "$1"; exit 1; }

[[ "$(uname)" == "Darwin" ]] || stop "Ce script doit être lancé sur un Mac."
[[ "$(uname -m)" == "arm64" ]] || stop "Résumo demande un Mac à puce Apple (M1 ou plus récent)."

# 1. Xcode -------------------------------------------------------------------
if [[ ! -d /Applications/Xcode.app ]]; then
  info "Xcode n'est pas installé. Ouverture de l'App Store…"
  open "macappstore://apps.apple.com/app/xcode/id497799835" || true
  stop "Installe Xcode (version 26 ou plus récente), ouvre-le une fois, puis relance : bash setup-mac.sh"
fi
if [[ "$(xcode-select -p 2>/dev/null)" != /Applications/Xcode.app/* ]]; then
  info "Sélection de Xcode comme outil de développement (mot de passe du Mac demandé)…"
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
fi
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  info "Finalisation de l'installation de Xcode (mot de passe du Mac demandé)…"
  sudo xcodebuild -license accept
  sudo xcodebuild -runFirstLaunch
fi
xcode_major="$(xcodebuild -version | head -1 | awk '{print $2}' | cut -d. -f1)"
[[ "$xcode_major" -ge 26 ]] || stop "Xcode 26 ou plus récent est nécessaire (installé : $(xcodebuild -version | head -1))."
ok "Xcode prêt : $(xcodebuild -version | head -1)"

# 2. Homebrew + XcodeGen -----------------------------------------------------------
if ! command -v brew >/dev/null 2>&1; then
  for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do [[ -x $p ]] && eval "$($p shellenv)"; done
fi
if ! command -v brew >/dev/null 2>&1; then
  info "Installation de Homebrew…"
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  for p in /opt/homebrew/bin/brew /usr/local/bin/brew; do [[ -x $p ]] && eval "$($p shellenv)"; done
fi
command -v xcodegen >/dev/null 2>&1 || { info "Installation de XcodeGen…"; brew install xcodegen; }
ok "XcodeGen prêt"

# 3. Identifiant unique de l'appli ---------------------------------------------------
if grep -q "com.tonprenom.resumo" project.yml; then
  default_id="com.$(id -un | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]').resumo"
  read -r -p "Identifiant de l'appli [$default_id] : " bundle_id
  bundle_id="${bundle_id:-$default_id}"
  [[ "$bundle_id" =~ ^[a-z0-9]+(\.[a-z0-9-]+)+$ ]] || stop "Identifiant invalide (ex. com.munker.resumo)."
  sed -i '' "s/com\.tonprenom\.resumo/$bundle_id/" project.yml
  ok "Identifiant : $bundle_id   (conteneur iCloud : iCloud.$bundle_id)"
else
  ok "Identifiant déjà personnalisé : $(grep BUNDLE_ID_BASE: project.yml | awk '{print $2}')"
fi

# 4. Génération et ouverture du projet ----------------------------------------------
xcodegen generate
ok "Projet généré"
open Resumo.xcodeproj

cat <<'TXT'

──────────────── Il reste quelques gestes à faire dans Xcode ────────────────
1. Xcode › Settings › Accounts : ton identifiant Apple du compte développeur payant.
2. Projet « Resumo » › pour CHAQUE cible (Resumo, ResumoWidgets, ResumoMac) :
   onglet « Signing & Capabilities » → « Automatically manage signing » → ton Team.
   Xcode crée tout seul le conteneur iCloud, l'App Group et les notifications.
3. iPhone : branche-le, choisis-le en haut de Xcode, cible « Resumo », puis ▶︎.
   (Réglages › Confidentialité et sécurité › Mode développeur → activer.)
4. Mac : choisis la cible « ResumoMac » et « My Mac », puis ▶︎.
   Au premier enregistrement, autorise : Micro, Enregistrement de l'écran et de
   l'audio système (pour le son des visios), Accessibilité (collage de la dictée).
5. Pour TestFlight : Product › Archive, puis « Distribute App » › TestFlight.
──────────────────────────────────────────────────────────────────────────────
En cas d'erreur, copie le message rouge de Xcode et envoie-le moi.
TXT
