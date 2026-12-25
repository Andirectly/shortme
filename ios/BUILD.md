# Bauen und testen

Voraussetzung: Mac mit Xcode 26.4 oder neuer (geprüft mit 26.6, iOS-26.5-SDK). Keine Pakete, keine weiteren Werkzeuge.

## Auf dein iPhone (iOS 26 oder neuer)
1. `open ios/Shortme.xcodeproj`
2. Links das Projekt „Shortme“ anklicken › Target „Shortme“ › *Signing & Capabilities* › bei *Team* deine Apple-ID wählen (Xcode › Settings › Accounts › „+“). Meldet Xcode, die Bundle-ID sei vergeben, eine eigene eintragen, z. B. `com.deinname.shortme`.
3. iPhone per Kabel verbinden, oben als Ziel wählen, ▶ drücken. Beim ersten Mal am iPhone: Einstellungen › Datenschutz & Sicherheit › Entwicklermodus einschalten; danach Einstellungen › Allgemein › VPN & Geräteverwaltung › deiner Apple-ID vertrauen.

Mit kostenloser Apple-ID läuft die App 7 Tage, dann erneut ▶. Mit Apple Developer Program (99 $/Jahr) ein Jahr bzw. über TestFlight.

## Befehle (in `ios/`)
| Zweck | Befehl |
|---|---|
| Alle Tests im Simulator | `./scripts/test.sh` |
| Nur Logik/Medien bzw. nur Bedienung | `./scripts/test.sh unit` · `./scripts/test.sh ui` |
| Anderer Simulator, englische Oberfläche | `SIM="iPhone 17e" APP_LANG=en ./scripts/test.sh ui` |
| Demo-Video mit Sprache und Gesicht | `./scripts/make-demo.sh "$PWD/build/demo"` |
| Release-Bau ohne Signatur | `xcodebuild build -project Shortme.xcodeproj -scheme Shortme -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO` |
| Archiv und IPA | `SHORTME_TEAM=ABCDE12345 SHORTME_BUNDLE_ID=com.deinname.shortme ./scripts/archive.sh development` |
| Englische Texte schreiben / prüfen | `python3 scripts/localize.py` |

Dasselbe läuft bei jedem Push auf GitHubs macOS-Rechnern (`.github/workflows/ios.yml`); Bildschirmfotos liegen dort als Artefakt `ios-ui`.
