#!/bin/bash
# Prépare une version TestFlight de Résumo pour iPhone (+ Apple Watch) — amélioration #4.
#
# CE SCRIPT N'A PAS ENCORE ÉTÉ LANCÉ. Avant la 1re fois :
#  1. App Store Connect (appstoreconnect.apple.com) › Apps › « + » › Nouvelle app :
#     plateforme iOS, identifiant de lot com.munker.resumo (créé automatiquement par Xcode).
#  2. CloudKit Console (icloud.developer.apple.com) › conteneur iCloud.com.munker.resumo ›
#     « Deploy Schema Changes… » : copie le schéma Development vers Production.
#     Sans ça, la version TestFlight (environnement Production) ne voit aucune note.
#  3. Xcode › Réglages › Comptes : ton identifiant Apple doit être connecté (équipe A9AJ3Z2J9K).
#
# L'app Mac n'est pas concernée : elle n'est pas dans le bac à sable (App Sandbox),
# obligatoire pour TestFlight / Mac App Store. Elle reste installée en direct.
#
# Usage : ./scripts/testflight.sh          (archive + envoi à App Store Connect)
#         ./scripts/testflight.sh --local  (archive + export .ipa sans envoi)
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/resumo-testflight"
ARCHIVE="$OUT/Resumo.xcarchive"
mkdir -p "$OUT"

DESTINATION="upload"
if [ "${1:-}" = "--local" ]; then DESTINATION="export"; fi

# Numéro de version de build unique (date + heure), exigé par App Store Connect.
BUILD_NUMBER="$(date +%Y%m%d%H%M)"

/opt/homebrew/bin/xcodegen -q

xcodebuild archive \
  -scheme Resumo \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>teamID</key><string>A9AJ3Z2J9K</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates

if [ "$DESTINATION" = "upload" ]; then
  echo "Envoyé à App Store Connect (build $BUILD_NUMBER). Il apparaît dans TestFlight après le traitement d'Apple (10 à 30 min)."
else
  echo "IPA prête dans $OUT/export (non envoyée)."
fi
