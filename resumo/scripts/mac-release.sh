#!/bin/bash
# Version Mac de Résumo signée « Developer ID » et notarisée par Apple :
# s'installe sur n'importe quel Mac (ex. celui d'un proche) sans câble ni enregistrement,
# et utilise l'iCloud « Production », comme la version TestFlight de l'iPhone.
#
# Résultat : dist/Resumo-Mac-<version>.zip, à envoyer par AirDrop ou iCloud Drive.
# La personne dézippe, glisse Résumo dans Applications, puis l'ouvre.
#
# Prérequis (une fois) : schéma CloudKit déployé en Production (CloudKit Console).
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/resumo-mac-release"
ARCHIVE="$OUT/ResumoMac.xcarchive"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"
rm -rf "$OUT"
mkdir -p "$OUT" dist

/opt/homebrew/bin/xcodegen -q

echo "1/4 Archive…"
xcodebuild archive \
  -scheme ResumoMac \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)"

cat > "$OUT/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>A9AJ3Z2J9K</string>
  <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST

echo "2/4 Signature Developer ID + envoi à Apple pour notarisation…"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/upload" \
  -allowProvisioningUpdates | grep -E "error:|EXPORT (SUCCEEDED|FAILED)|Upload"

echo "3/4 Attente de la réponse d'Apple (quelques minutes en général)…"
for i in $(seq 1 60); do
  if xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$OUT/notarized" >/dev/null 2>&1; then
    break
  fi
  sleep 20
done
APP="$OUT/notarized/Resumo.app"
[ -d "$APP" ] || { echo "Notarisation pas terminée ou refusée : voir Xcode › Organizer."; exit 1; }

echo "4/4 Vérification et paquet…"
spctl --assess --type execute --verbose "$APP"
xcrun stapler validate "$APP"
ZIP="dist/Resumo-Mac-$BUILD_NUMBER.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Prêt : $(pwd)/$ZIP"
