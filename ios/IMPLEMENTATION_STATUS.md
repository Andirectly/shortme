# Stand iOS V0.1

Neuer Look geprüft am 25.12.2026 lokal auf dem Mac (macOS 26.5.2, Xcode 26.6), Simulatoren iPhone 17 Pro und iPhone 17 (iOS 26.5): alle 32 Logik-/Medientests und beide Bedien-Tests grün, aber nicht alle in einem Lauf (siehe „Beobachtet“), dazu Bildschirmfotos aller Reiter, Review, Editor-Werkzeuge und Export angesehen. **Noch nie auf einem echten iPhone gelaufen.**

## Abnahme (docs/VALIDATION.md)
| Kriterium | Ergebnis | Nachweis |
|---|---|---|
| Kompiliert, startet | PASS (Simulator); Release-Bau für iPhone kompiliert | `test.sh`, Release-Bau ohne Signatur |
| Import, Wiedergabe, Kürzen echter Videos | PASS (Simulator) | `MediaTests`, `FlowTests` |
| Nicht unterstützte/kaputte Dateien | PASS | `testRejectsUnsupportedFilesWithoutLeftovers` |
| Bleibt nach Neustart erhalten | PASS | `testImportPersistsAndDeletes`, `testUndoRedoAndPersistence`, `FlowTests` |
| Lokales Transkript, Deutsch | PARTIAL | Dieselbe Klasse `AppleSpeech` auf dem Mac: 110 Wörter, 45,2 s Ton in 1,5 s (`SpeechTranscriber`). Simulator hat keine Erkennung; iPhone NOT TESTED |
| Lokales Transkript, Englisch | NOT TESTED | gleicher Code, anderes Sprachmodell |
| Bearbeitbare Wortzeiten | PASS | Text und Zeiten je Wort im Editor |
| Clipvorschläge mit Begründung | PASS | `testCandidates…` (regelbasiert, reproduzierbar) |
| 9:16-Export mit animierten Untertiteln und synchronem Ton | PASS (Simulator) | `testExportHasRightLengthSizeContentAndSync`; auch 4:5, 1:1, 16:9, HEVC |
| Vorschau = Export | PASS | `testPreviewMatchesExport`, 5 Stile × 3 Zeitpunkte, 288 Felder je Bild |
| Wiedergabe startet nach Stil-/Formatwechsel | PASS (Simulator, ohne Ton) | `testPlaysAfterPreviewChange` |
| Automatischer Ausschnitt, eine Person | PASS (Simulator) | `testFaceIsFoundAndKeptInFrame` mit echtem Gesicht, `testReframe…` |
| Handkorrektur | PASS (Logik), NOT TESTED (Geste) | `testReframeCutsHardAtShotAndHonoursOverride` |
| Hochkant gefilmt, variable Bildrate, Ton mit Versatz | PASS | `testRotatedAndVariableFrameRateSource`, `testAudioExtractionKeepsTimeOffset` |
| Abbruch, Fehler, wenig Speicher | PASS / PASS / NOT TESTED | `testCancelLeavesNothingBehind`; Speicherprüfung nur im Code |
| Keine Cloud | PASS | Netz nur für einen Video-Link, den du selbst einfügst, und für das einmalige Sprachmodell von iOS |
| Video-Link laden | PARTIAL | Prüfung des Links: `testLinks`; echter Download NOT TESTED. YouTube/Twitch gehen auf dem iPhone nicht, die App sagt das |
| Review zeigt den Clip schon während der ersten Gesichtssuche | PASS (Simulator) | `FlowTests` (Bildhelligkeit) |
| Reproduzierbarer Bau | PASS | BUILD.md, lokal; GitHub-Lauf des neuen Looks hier nicht ausgewertet |
| Signierte IPA | NOT TESTED | braucht deine Apple-ID: `scripts/archive.sh` |
| Tempo, RAM, Wärme, Akku, lange Clips auf dem Gerät | NOT TESTED | kein Gerät verbunden |

## Beobachtet
- Wiedergabe mit Ton: am neuen Look einmal grün (`FlowTests`, 12:28 Uhr). Danach hing die Tonausgabe des Test-Macs (auch `afplay` blieb stehen) und `FlowTests` scheiterte an der Wiedergabe. Der zusammengeführte Endstand ist deshalb nur mit einem Demo-Video ohne Tonspur durchgelaufen.
- `testCancelLeavesNothingBehind` scheiterte einmal (Restdatei `export-…` im temporären Ordner), allein wiederholt grün. Ursache nicht geklärt.
- Unter hoher Last hing der Editor während der Gesichtssuche einmal 260 s, ähnlich wie auf GitHub. Seitdem sucht der Simulator nur 1×/s; danach nicht mehr aufgetreten.
- Nicht einzeln angesehen: Vollbild, Transkript, Wort bearbeiten, Musikauswahl, Analyse-Fortschritt, iPad.

## Phasen
A Import/Schnitt/Export: fertig · B Transkript/Pausen/Vorschläge: fertig · C Untertitel: fertig, 5 Stile · D Ein-Personen-Ausschnitt: fertig · E Ton angleichen, Musik absenken, Speicherverwaltung: fertig.

## Nicht enthalten
- Mehrere Sprecher automatisch unterscheiden (die Kamera bleibt bei der dominanten Person; Korrektur von Hand je Einstellung)
- B-Roll, Soundeffekte, lernende Rangfolge, Titel durch ein Sprachmodell
- Export läuft nur bei geöffneter App

## Entscheidungen
- **Sprache:** Apple `SpeechTranscriber`, auf älteren Chips `DictationTranscriber`. Offline, Wortzeiten, Konfidenz, Deutsch/Englisch, 0 MB in der App. WhisperKit/FluidAudio/Parakeet würden 0,1–1,5 GB kosten und sind hinter `SpeechBackend` nachrüstbar.
- **Bild:** Vision-Gesichtsrechtecke 5×/s statt LR-ASD (im Simulator 1×/s, dort fehlt die Neural Engine); Kameraschnitte aus jedem Bild.
- **Rendern:** eigener `AVVideoCompositing` mit Core Image, Untertitel mit Core Text; HDR wird nach SDR gewandelt.
- **Mindestversion iOS 26**, weil die Sprach-API erst dort existiert.
- **Oberfläche:** nach dem Entwurf des Nutzers: dunkel, Glasflächen, Reiter Start/Projekte/Vorlagen/Mehr, Review, Editor mit vier Werkzeugen. Balken-Regler und Formatwähler nach Bencho (MIT). Kein fremder Code übernommen.
