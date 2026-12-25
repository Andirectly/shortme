# Shortme iOS – Arbeitsregeln
- Auf dem Mac lokal bauen und testen (`BUILD.md`). Im Cloud-Container gibt es kein Xcode, dort nur über GitHub (`.github/workflows/ios.yml`, Jobs unit / ui / device). Nichts als „läuft“ melden, was nicht grün war.
- Vorschau = Export: Änderungen am Bild nur in `RenderPlan`/`ShortCompositor`, `CaptionAnimator`, `CropGeometry`.
- Neue Texte: Deutsch im Code, Englisch in `scripts/localize.py`, danach das Skript ausführen (der Job `device` prüft Vollständigkeit).
- Neue Dateien unter `Shortme/` nimmt Xcode automatisch auf; Dateinamen müssen im Target eindeutig sein.
- Testfotos stehen als `SHOT <name> <base64>` im Protokoll (`scripts/print-shots.py`).
- `IMPLEMENTATION_STATUS.md` nur mit Nachweis auf PASS setzen.
