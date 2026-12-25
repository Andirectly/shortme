#!/usr/bin/env python3
"""Testfotos verkleinert als Base64 ins Protokoll schreiben (für Umgebungen ohne Zugriff auf den Artefaktspeicher)."""
import base64, json, pathlib, subprocess, sys
root = pathlib.Path(sys.argv[1])
for m in root.rglob("manifest.json"):
    for t in json.loads(m.read_text()):
        for a in t.get("attachments", []):
            f, name = m.parent / a["exportedFileName"], a.get("suggestedHumanReadableName", "bild").split("_")[0]
            if f.suffix.lower() not in {".png", ".jpg", ".jpeg", ".heic"} or not f.exists(): continue
            out = root / f"{name}.small.jpg"
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "62", "-Z", "1180", str(f), "--out", str(out)], check=True, capture_output=True)
            print(f"SHOT {name} {base64.b64encode(out.read_bytes()).decode()}")
