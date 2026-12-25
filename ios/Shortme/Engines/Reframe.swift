import CoreGraphics
import Foundation

struct CropKey: Hashable, Sendable {
    var time: Double
    var x: Double
    var y: Double
}

/// Ausschnittspfad in Quellzeit. Innerhalb einer Einstellung wird interpoliert, über einen Kameraschnitt hinweg nie.
struct CropPath: Hashable, Sendable {
    var shots: [(span: TimeSpan, keys: [CropKey])]

    static func == (a: CropPath, b: CropPath) -> Bool { a.shots.map(\.span) == b.shots.map(\.span) && a.shots.map(\.keys) == b.shots.map(\.keys) }
    func hash(into h: inout Hasher) { for s in shots { h.combine(s.span); h.combine(s.keys) } }

    func center(at t: Double) -> CGPoint? {
        guard let shot = shots.first(where: { $0.span.contains(t) }) ?? shots.last(where: { $0.span.end <= t }) ?? shots.first, let f = shot.keys.first, let l = shot.keys.last else { return nil }
        if t <= f.time { return CGPoint(x: f.x, y: f.y) }
        if t >= l.time { return CGPoint(x: l.x, y: l.y) }
        let i = shot.keys.lastIndex { $0.time <= t }!
        let a = shot.keys[i], b = shot.keys[i + 1]
        let p = (t - a.time) / max(1e-6, b.time - a.time)
        return CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
    }
}

/// Eine Person im Bild halten: ruhige Kamera mit Totzone, harter Wechsel nur am Kameraschnitt.
enum Reframer {
    /// Einstellungen (Bereiche zwischen Kameraschnitten) innerhalb der untersuchten Spannen.
    static func shots(_ v: VisualAnalysis) -> [TimeSpan] {
        v.covered.sorted { $0.start < $1.start }.flatMap { c -> [TimeSpan] in
            let cuts = [c.start] + v.shotCuts.filter { $0 > c.start + 0.05 && $0 < c.end - 0.05 }.sorted() + [c.end]
            return zip(cuts, cuts.dropFirst()).map { TimeSpan(start: $0, end: $1) }
        }
    }

    /// Hauptperson je Bild: Fläche, Nähe zum letzten Ort und Bildmitte; so springt die Spur nicht zwischen zwei Gesichtern.
    static func track(_ samples: [FaceSample]) -> [(time: Double, face: FaceBox)] {
        guard !samples.isEmpty else { return [] }
        // Start bei der über die ganze Einstellung dominanten Person: Gesichter nach Ort gruppieren, Gesamtfläche entscheidet
        var groups: [(x: Double, weight: Double)] = []
        for f in samples.flatMap(\.faces) {
            if let i = groups.firstIndex(where: { abs($0.x - f.midX) < 0.15 }) {
                let w = groups[i].weight + f.area
                groups[i] = ((groups[i].x * groups[i].weight + f.midX * f.area) / w, w)
            } else { groups.append((f.midX, f.area)) }
        }
        guard var last = groups.max(by: { $0.weight < $1.weight })?.x else { return [] }
        return samples.compactMap { s in
            guard let f = s.faces.min(by: { abs($0.midX - last) < abs($1.midX - last) }), abs(f.midX - last) < 0.3 else { return nil }
            last = f.midX
            return (s.time, f)
        }
    }

    /// `cropW`: Breite des Ausschnitts relativ zum Bild (1 = volle Breite).
    static func path(_ v: VisualAnalysis, settings c: CropSettings, cropW: Double, cropH: Double) -> CropPath {
        CropPath(shots: shots(v).map { span in
            if let o = c.overrides.last(where: { $0.span.overlap(span) > 0.5 * min($0.span.duration, span.duration) }) {
                return (span, [CropKey(time: span.start, x: o.x, y: c.y)])
            }
            let t = track(v.samples.filter { span.contains($0.time) })
            // Ohne Gesicht: der von Hand gewählte Mittelpunkt, keine geratene Position
            guard !t.isEmpty else { return (span, [CropKey(time: span.start, x: c.x, y: c.y)]) }
            let ys = t.map(\.face.midY).sorted()
            // Gesicht im oberen Drittel des Ausschnitts, über die ganze Einstellung konstant
            let y = ys[ys.count / 2] + cropH * 0.12
            return (span, smooth(t.map { ($0.time, $0.face.midX) }, deadZone: cropW * 0.12).map { CropKey(time: $0.0, x: $0.1, y: y) })
        })
    }

    static func smooth(_ xs: [(Double, Double)], deadZone: Double) -> [(Double, Double)] {
        guard let first = xs.first else { return [] }
        let sorted = xs.map(\.1).sorted()
        let median = sorted[sorted.count / 2]
        // Person bleibt (fast) am Ort → völlig ruhiger Ausschnitt
        if sorted[Int(Double(sorted.count - 1) * 0.95)] - sorted[Int(Double(sorted.count - 1) * 0.05)] <= deadZone * 2 { return [(first.0, median)] }
        var cam = xs.prefix(5).map(\.1).reduce(0, +) / Double(min(5, xs.count))
        var moving = false
        var prev = first.0
        return xs.map { t, x in
            let dt = max(0, min(0.5, t - prev)); prev = t
            if abs(x - cam) > deadZone { moving = true } else if abs(x - cam) < deadZone * 0.15 { moving = false }
            if moving { cam += (x - cam) * (1 - exp(-dt * 3.5)) }
            return (t, cam)
        }
    }
}

/// Sichtbarer Quellbereich für einen Zeitpunkt. Einzige Geometriequelle für Vorschau und Export.
enum CropGeometry {
    /// Anteil des Quellbilds, den der Ausschnitt bei Zoom 1 zeigt.
    static func fraction(source: CGSize, output: CGSize) -> CGSize {
        let s = max(output.width / source.width, output.height / source.height)
        return CGSize(width: output.width / s / source.width, height: output.height / s / source.height)
    }

    /// Normiertes Rechteck (Ursprung oben links), immer vollständig im Bild.
    static func rect(center: CGPoint, zoom: Double, source: CGSize, output: CGSize) -> CGRect {
        let f = fraction(source: source, output: output)
        let w = f.width / max(1, zoom), h = f.height / max(1, zoom)
        return CGRect(x: min(max(0, center.x - w / 2), 1 - w), y: min(max(0, center.y - h / 2), 1 - h), width: w, height: h)
    }
}
