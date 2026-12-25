# Stand iOS V0.1

Geprüft auf GitHub-Runner `macos-26` (macOS 26.7.3, Xcode 26.6, Swift 6.3.3, iOS-26.5-SDK), Simulator iPhone 17 Pro. **Noch nie auf einem echten iPhone gelaufen.**

## Abnahme (docs/VALIDATION.md)
| Kriterium | Ergebnis | Nachweis |
|---|---|---|
| Kompiliert, startet | PASS (Simulator) | CI-Jobs `test`, `device` |
| Import, Wiedergabe, Kürzen echter Videos | PASS (Simulator) | `MediaTests`, `FlowTests` |
| Nicht unterstützte/kaputte Dateien | PASS | `testRejectsUnsupportedFilesWithoutLeftovers` |
| Bleibt nach Neustart erhalten | PASS | `testImportPersistsAndDeletes`, `testUndoRedoAndPersistence`, `FlowTests` |
| Lokales Transkript, Deutsch | PARTIAL | Dieselbe Klasse `AppleSpeech` auf dem Mac: 109 Wörter, 45,3 s Ton in 30,2 s (Diktiermodell, VM ohne Neural Engine). Simulator hat keine Erkennung; iPhone NOT TESTED |
| Lokales Transkript, Englisch | NOT TESTED | gleicher Code, anderes Sprachmodell |
| Bearbeitbare Wortzeiten | PASS | Text und Zeiten je Wort im Editor |
| Clipvorschläge mit Begründung | PASS | `testCandidates…` (regelbasiert, reproduzierbar) |
| 9:16-Export mit animierten Untertiteln und synchronem Ton | PASS (Simulator) | `testExportHasRightLengthSizeContentAndSync`; auch 4:5, 1:1, 16:9, HEVC |
| Vorschau = Export | PASS | `testPreviewMatchesExport`, 5 Stile × 3 Zeitpunkte, 288 Felder je Bild |
| Automatischer Ausschnitt, eine Person | PASS (Simulator) | `testFaceIsFoundAndKeptInFrame` mit echtem Gesicht, `testReframe…` |
| Handkorrektur | PASS (Logik), NOT TESTED (Geste) | `testReframeCutsHardAtShotAndHonoursOverride` |
| Hochkant gefilmt, variable Bildrate, Ton mit Versatz | PASS | `testRotatedAndVariableFrameRateSource`, `testAudioExtractionKeepsTimeOffset` |
| Abbruch, Fehler, wenig Speicher | PASS / PASS / NOT TESTED | `testCancelLeavesNothingBehind`; Speicherprüfung nur im Code |
| Keine Cloud | PASS | Netz nur für einen Video-Link, den du selbst einfügst, und für das einmalige Sprachmodell von iOS |
| Video-Link laden | PARTIAL | Prüfung des Links: `testLinks`; echter Download NOT TESTED. YouTube/Twitch gehen auf dem iPhone nicht, die App sagt das |
| Reproduzierbarer Bau | PASS | BUILD.md, CI |
| Signierte IPA | NOT TESTED | braucht deine Apple-ID: `scripts/archive.sh` |
| Tempo, RAM, Wärme, Akku, lange Clips auf dem Gerät | NOT TESTED | kein Gerät verbunden |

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
