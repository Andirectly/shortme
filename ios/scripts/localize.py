#!/usr/bin/env python3
"""Deutsch ist Quellsprache. Schreibt Shortme/Resources/Localizable.xcstrings aus der Tabelle unten und meldet fehlende/überflüssige Texte.
Mit Argument: Ordner einer `xcodebuild -exportLocalizations`-Ausgabe, dann ist deren en.xliff die Referenz."""
import json, pathlib, re, sys, xml.etree.ElementTree as ET
EN = {
"Lange Videos.":"Long videos.","Kurze Clips.":"Short clips.","Einstellungen":"Settings","Neues Video":"New video","Video wird übernommen …":"Importing video …","Fotos":"Photos","Dateien":"Files",
"Noch keine Clips":"No clips yet","%lld Clips":"%lld clips","Projekt löschen":"Delete project","Projekt löschen?":"Delete project?","„%@“ löschen":"Delete “%@”",
"Video-Kopie, Transkript und Clips werden entfernt. Fertige Exporte und dein Original bleiben erhalten.":"Removes the video copy, transcript and clips. Finished exports and your original stay.",
"%lld Projekte konnten nicht gelesen werden. Die Dateien sind unverändert erhalten.":"%lld projects could not be read. Their files are untouched.","Video vom %@":"Video from %@",
"Clips finden":"Find clips","Erneut analysieren":"Analyze again","Transkribiert das Video auf diesem Gerät und schlägt Stellen vor. Nichts wird hochgeladen.":"Transcribes the video on this device and suggests moments. Nothing is uploaded.",
"Deutsch":"German","Englisch":"English","Analysieren":"Analyze","Selbst schneiden":"Cut myself","Beim ersten Mal lädt iOS das Sprachmodell, danach geht es offline.":"iOS downloads the language model once, then it works offline.",
"Dieses Video hat keine Tonspur.":"This video has no audio track.","Die lokale Spracherkennung ist auf diesem Gerät nicht verfügbar. Schneiden, Ausschnitt und Export funktionieren weiterhin.":"On-device speech recognition isn’t available here. Cutting, framing and export still work.",
"Eigener Clip":"My clip","Ton lesen":"Read audio","Sprachmodell laden":"Download language model","Sprache erkennen":"Recognize speech","Clips auswählen":"Pick clips","Abbrechen":"Cancel","Clips":"Clips",
"Duplizieren":"Duplicate","Clip löschen":"Delete clip","Keine passende Stelle gefunden. Du kannst das Video trotzdem selbst schneiden.":"No fitting moment found. You can still cut the video yourself.","Transkript":"Transcript","Bewertung %lld von 100":"Score %lld of 100",
"Beginnt mit Frage":"Opens with a question","Starker Einstieg":"Strong opening","Zahl im Einstieg":"Number up front","Spricht direkt an":"Speaks to you","Eigenständig":"Stands alone","Einstieg braucht Kontext":"Opening needs context","Klares Ende":"Clear ending","Dicht gesprochen":"No dead air","Lebhafter Ton":"Lively voice",
"Zurück":"Back","Rückgängig":"Undo","Wiederholen":"Redo","Export":"Export","Vorschau":"Preview","Gesichter suchen %lld %%":"Finding faces %lld %%","Gesichtssuche fehlgeschlagen: %@":"Face search failed: %@","Pause":"Pause","Abspielen":"Play",
"Schnitt":"Cut","Text":"Text","Stil":"Style","Bild":"Frame","Ton":"Sound","Teilen":"Split","Löschen":"Delete","Pausen raus":"Cut pauses","Nach links":"Move left","Nach rechts":"Move right",
"Tippe ein Stück an, um es zu kürzen, zu verschieben oder zu löschen.":"Tap a piece to trim, move or delete it.","Zieh an den gelben Kanten, um das Stück zu kürzen oder zu verlängern.":"Drag the yellow edges to shorten or extend the piece.",
"Kein Text für diesen Bereich. Starte im Projekt die Analyse, dann erscheinen hier die gesprochenen Wörter.":"No text for this part. Run the analysis in the project and the spoken words appear here.","Bearbeiten":"Edit","Aus dem Clip schneiden":"Cut from clip","Wort bearbeiten":"Edit word","Wort":"Word","Beginn":"Start","Ende":"End","Übernehmen":"Apply","Früher":"Earlier","Später":"Later",
"Untertitel":"Captions","Größe":"Size","Position":"Position","Kontur":"Outline","Schatten":"Shadow","Hintergrund":"Background","Schriftfarbe":"Text color","Hervorhebung":"Highlight","Wörter pro Zeile":"Words per line","Schrift":"Font","Erscheinen":"Appear","Aktives Wort":"Active word","Ohne":"None","Blende":"Fade","Pop":"Pop","Hoch":"Up","Farbe":"Color","Fläche":"Box","Großbuchstaben":"Uppercase","Wort für Wort":"Word by word",
"Klar":"Clean","Social":"Social","Markiert":"Marker","Kino":"Cinema","Kinetisch":"Kinetic","Dein":"Your","hier":"here",
"Automatisch":"Automatic","Von Hand":"By hand","Ganzes Bild":"Whole frame","Zurücksetzen":"Reset","Bild bei Schnitten leicht zoomen":"Slight zoom on cuts","Folgt der Person. Zieh im Bild, um die aktuelle Einstellung zu korrigieren.":"Follows the person. Drag the picture to correct the current shot.","Zieh im Bild zum Verschieben, zwei Finger zum Zoomen.":"Drag the picture to move it, pinch to zoom.","Zeigt das ganze Bild vor unscharfem Hintergrund.":"Shows the whole frame on a blurred background.",
"Lautstärke angleichen":"Even out loudness","Stimme":"Voice","Musik":"Music","Musik entfernen":"Remove music","Unter Sprache leiser":"Quieter under speech","Musik hinzufügen":"Add music",
"Als Video":"Export as","exportieren.":"video.","fertig.":"video, done.","Schließen":"Close","Video teilen":"Share video","In Fotos gesichert":"Saved to Photos","In Fotos sichern":"Save to Photos","Lass die App geöffnet, bis der Export fertig ist.":"Keep the app open until the export is done.","Wie Original":"As source","30 fps":"30 fps","60 fps":"60 fps","Läuft überall.":"Plays everywhere.","Etwa 40 % kleiner, für neuere Geräte.":"About 40 % smaller, for newer devices.","Exportieren":"Export","Konnte nicht in Fotos sichern. Erlaube den Zugriff in den iOS-Einstellungen oder teile die Datei.":"Couldn’t save to Photos. Allow access in iOS Settings or share the file.",
"Zeitleiste":"Timeline","Stück %lld, %@ Sekunden":"Piece %lld, %@ seconds","Anfang ziehen":"Drag start","Ende ziehen":"Drag end",
"Speicher":"Storage","Exporte und Zwischendateien löschen":"Delete exports and temporary files","Exporte und Zwischendateien löschen?":"Delete exports and temporary files?","Projekte bleiben erhalten. In Fotos gesicherte Videos auch.":"Projects stay. So do videos saved to Photos.","Spracherkennung":"Speech recognition","Die Modelle gehören zu iOS und vergrößern Shortme nicht. Dein Ton verlässt das Gerät nie.":"The models belong to iOS and don’t make Shortme bigger. Your audio never leaves the device.","Gerät":"Device","System":"System","Arbeitsspeicher":"Memory","Temperatur":"Temperature","Version":"Version","Projekte":"Projects","Exporte":"Exports","Zwischendateien":"Temporary files","Frei auf dem Gerät":"Free on device","Bereit, offline":"Ready, offline","Wird beim ersten Mal geladen":"Downloads on first use","Nicht verfügbar":"Not available","Normal":"Normal","Leicht erhöht":"Slightly raised","Kritisch":"Critical","Hoch (Temperatur)":"High",
"Bedienelemente angelehnt an Bencho (MIT, © 2026 Lorenzo Cabra). Schriften: Anton, Inter, Montserrat, Poppins (SIL Open Font License).":"Controls inspired by Bencho (MIT, © 2026 Lorenzo Cabra). Fonts: Anton, Inter, Montserrat, Poppins (SIL Open Font License).",
"Diese Datei enthält kein Video.":"This file contains no video.","Diese Datei kann nicht abgespielt werden. Das Format wird nicht unterstützt oder die Datei ist beschädigt.":"This file can’t be played. The format isn’t supported or the file is damaged.","Zu wenig freier Speicher. Benötigt werden etwa %@.":"Not enough free storage. About %@ is needed.","Für die Sprache „%@“ gibt es auf diesem Gerät kein Sprachmodell.":"There is no speech model for “%@” on this device.","Export fehlgeschlagen: %@":"Export failed: %@",
}
root = pathlib.Path(__file__).resolve().parent.parent
strings = {k: {"localizations": {"en": {"stringUnit": {"state": "translated", "value": v}}}} for k, v in sorted(EN.items())}
strings["Hoch (Temperatur)"]["extractionState"] = "manual"
strings["Hoch (Temperatur)"]["localizations"]["de"] = {"stringUnit": {"state": "translated", "value": "Hoch"}}
(root / "Shortme/Resources/Localizable.xcstrings").write_text(json.dumps({"sourceLanguage": "de", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=1) + "\n")
if len(sys.argv) > 1:
    keys = set()
    for f in pathlib.Path(sys.argv[1]).rglob("en.xliff"):
        ns = "{urn:oasis:names:tc:xliff:document:1.2}"
        for file in ET.parse(f).iter(ns + "file"):
            if file.get("original", "").endswith("Localizable.xcstrings"): keys |= {u.find(ns + "source").text or "" for u in file.iter(ns + "trans-unit")}
    technical = {k for k in keys if not re.search(r"[A-Za-zÄÖÜäöü]{3,}", re.sub(r"%\S*", "", k)) or k in {"Anton", "Inter", "Montserrat", "Poppins"}}
    missing = sorted(keys - set(EN) - technical); unused = sorted(set(EN) - keys)
    print("Fehlt:", missing); print("Unbenutzt:", unused)
    sys.exit(1 if missing else 0)
