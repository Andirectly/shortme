#!/usr/bin/env bash
# Erzeugt $1/demo.mov (Sprache + Gesicht) und $1/words.json (echte Erkennung auf dem Mac). Ziel muss neu sein.
set -euo pipefail
OUT="${1:?Zielordner}"; HERE="$(cd "$(dirname "$0")" && pwd)"; APP="$HERE/../Shortme"
mkdir -p "$OUT"
VOICE="$(say -v '?' | grep 'de_DE' | grep -E '^(Anna|Markus|Petra|Viktor)' | head -1 | sed -E 's/ +de_DE.*//' || true)"
[ -n "$VOICE" ] || VOICE="$(say -v '?' | grep 'de_DE' | head -1 | sed -E 's/ +de_DE.*//')"
echo "Stimme: $VOICE"
say -v "$VOICE" -r 175 -f "$HERE/demo-de.txt" -o "$OUT/speech.aiff"
# Porträt der Astronautin Eileen Collins, NASA, gemeinfrei
[ -f "$OUT/face.png" ] || curl -fsSL -o "$OUT/face.png" https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/astronaut.png
mkdir -p "$OUT/src" && cp "$HERE/make-demo.swift" "$OUT/src/main.swift"
swiftc -O "$OUT/src/main.swift" -o "$OUT/make-demo"
"$OUT/make-demo" "$OUT/speech.aiff" "$OUT/face.png" "$OUT/demo.mov"
swiftc -O "$APP/Core/Models.swift" "$APP/Core/AppError.swift" "$APP/Core/Timeline.swift" "$APP/Core/Sentences.swift" "$APP/Engines/Captions.swift" "$APP/Engines/Speech.swift" "$HERE/speech-check/main.swift" -o "$OUT/speech-check"
"$OUT/speech-check" "$OUT/speech.aiff" de "$OUT/words.json" || echo "WARNUNG: Spracherkennung auf diesem Mac nicht verfügbar"
