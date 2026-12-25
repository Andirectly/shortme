# Shortme für iPhone

Nativer Offline-Editor: langes Video importieren, lokal transkribieren, Clips vorschlagen lassen, schneiden, Ausschnitt der Person folgen lassen, animierte Untertitel, Export als 9:16.
SwiftUI, AVFoundation, Speech (iOS 26), Vision, Core Image, Core Text. Keine Fremdbibliotheken, kein Server.

- Bauen: [BUILD.md](BUILD.md) · Stand: [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) · Vorgaben: [docs/](docs)
- `Core/` Modelle, Schnittlogik, Clipauswahl, Speichern · `Engines/` Medien, Sprache, Bild, Untertitel, Render · `Features/` Bildschirme · `DesignSystem/`
- Vorschau = Export: beide benutzen `RenderPlan` + `ShortCompositor`; Animation berechnet nur `CaptionAnimator`, Geometrie nur `CropGeometry`.
- Aus der Desktop-App übertragen: Pausenschnitt (`tighten.ts`), Satzgrenzen (`sentences.ts`), Zeilenregeln (`captions.ts`).
