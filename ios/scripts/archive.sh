#!/usr/bin/env bash
# Gerätearchiv und IPA. Benötigt dein Apple-Team: SHORTME_TEAM=ABCDE12345 ./scripts/archive.sh [development|app-store-connect]
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SHORTME_TEAM:?Setze SHORTME_TEAM auf deine Team-ID (Xcode › Settings › Accounts)}"
METHOD="${1:-development}"; OUT=build/archive; mkdir -p "$OUT"
ID=(); [ -n "${SHORTME_BUNDLE_ID:-}" ] && ID=("SHORTME_BUNDLE_ID=$SHORTME_BUNDLE_ID")
xcodebuild archive -project Shortme.xcodeproj -scheme Shortme -destination 'generic/platform=iOS' -archivePath "$OUT/Shortme.xcarchive" -allowProvisioningUpdates SHORTME_TEAM="$SHORTME_TEAM" ${ID[@]+"${ID[@]}"}
cat > "$OUT/export.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>method</key><string>$METHOD</string><key>teamID</key><string>$SHORTME_TEAM</string><key>signingStyle</key><string>automatic</string></dict></plist>
P
xcodebuild -exportArchive -archivePath "$OUT/Shortme.xcarchive" -exportOptionsPlist "$OUT/export.plist" -exportPath "$OUT/ipa" -allowProvisioningUpdates
ls -la "$OUT/ipa"
