import CoreGraphics
import CoreText
import Foundation

struct RGB: Codable, Hashable, Sendable {
    var r: Double, g: Double, b: Double
    init(_ hex: UInt32) { r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255 }
    static let white = RGB(0xFFFFFF), black = RGB(0x000000)
    func cg(_ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

/// Untertitel-Stil als reine Daten. Maße beziehen sich auf 1080 px Bildbreite; Vorschau und Export werten denselben Stil aus.
struct CaptionStyle: Codable, Hashable, Sendable, Identifiable {
    enum Appear: String, Codable, CaseIterable, Sendable { case none, fade, pop, slideUp }
    enum Active: String, Codable, CaseIterable, Sendable { case none, color, box }

    var id: String
    /// Nur eigene Vorlagen haben einen Namen.
    var name: String?
    var font: String
    var size: Double
    var upper = false
    var color = RGB.white
    var highlight = RGB(0xFFD60A)
    var maxWords = 3
    /// Vertikale Mitte, 0…1 der Bildhöhe.
    var y = 0.68
    /// Kontur in Prozent der Schriftgröße.
    var stroke = 8.0
    var shadow = 0.6
    /// Deckkraft der Fläche hinter der Zeile.
    var background = 0.0
    var tracking = 0.0
    var appear = Appear.fade
    var active = Active.color
    /// Wort erst zeigen, wenn es gesprochen wird.
    var wordByWord = false
    /// Hauptwörter groß, Füllwörter klein.
    var kinetic = false

    static let fonts = ["Poppins-Bold", "Montserrat-ExtraBold", "Anton-Regular", "Inter-Bold"]
    static let presets: [CaptionStyle] = [
        CaptionStyle(id: "clean", font: "Poppins-Bold", size: 70, maxWords: 4, stroke: 5, appear: .fade, active: .color),
        CaptionStyle(id: "social", font: "Anton-Regular", size: 92, upper: true, highlight: RGB(0xFFD400), maxWords: 3, stroke: 9, appear: .pop, active: .color, wordByWord: true),
        CaptionStyle(id: "highlight", font: "Montserrat-ExtraBold", size: 72, highlight: RGB(0x2F6BFF), maxWords: 3, stroke: 0, shadow: 0.7, appear: .slideUp, active: .box),
        CaptionStyle(id: "cinematic", font: "Inter-Bold", size: 46, color: RGB(0xF1F1EE), maxWords: 7, y: 0.8, stroke: 0, shadow: 0.8, tracking: 1.5, appear: .fade, active: .none),
        CaptionStyle(id: "kinetic", font: "Anton-Regular", size: 80, upper: true, highlight: RGB(0xFFD400), maxWords: 4, stroke: 8, appear: .pop, active: .color, wordByWord: true, kinetic: true)
    ]
}

/// Eine einzeilige Untertitelzeile mit fertig gemessenen Wortpositionen (Einheiten: 1080er-Raster, x relativ zur Zeilenmitte).
struct CaptionLine: Hashable, Sendable {
    struct Token: Hashable, Sendable {
        var text: String
        var start: Double
        var end: Double
        var x: Double
        var width: Double
        var size: Double
        var strong: Bool
    }
    var tokens: [Token]
    var start: Double
    var end: Double
    var width: Double
}

enum CaptionLayout {
    static let gapEm = 0.28
    private static let fillers: Set<String> = ["und", "oder", "aber", "also", "ja", "halt", "eben", "dann", "so", "mal", "nur", "ich", "du", "er", "sie", "es", "wir", "ihr", "der", "die", "das", "den", "dem", "ein", "eine", "ist", "sind", "war", "zu", "in", "im", "an", "am", "auf", "mit", "von", "für", "a", "an", "the", "and", "or", "but", "is", "are", "was", "to", "of", "on", "at", "for", "i", "you", "he", "she", "it", "we", "they"]

    static func width(_ text: String, font: String, size: Double, tracking: Double) -> Double {
        let line = CTLineCreateWithAttributedString(CaptionRenderer.attributed(text, font: font, size: size, tracking: tracking, color: CGColor(gray: 1, alpha: 1)))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// Wörter (Ausgabezeit) → Zeilen. Regeln wie `groupWords` der Desktop-App: Zeilenbreite, Satzende, Pause > 0,45 s, Wortzahl.
    static func lines(_ words: [Word], style s: CaptionStyle, frame: CGSize) -> [CaptionLine] {
        let usable = Double(frame.width) * 0.86
        let k = Double(min(frame.width, frame.height)) / 1080
        let text: (Word) -> String = { s.upper ? $0.text.uppercased() : $0.text }
        let norm: (String) -> String = { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
        func tokens(_ g: [Word]) -> (tokens: [CaptionLine.Token], width: Double) {
            // Hauptwort der Zeile: Zahl, sonst längstes Nicht-Füllwort
            let strong = s.kinetic ? g.indices.filter { !fillers.contains(norm(g[$0].text)) }.max { a, b in
                let ka = (g[a].text.contains(where: \.isNumber) ? 100 : 0) + g[a].text.count, kb = (g[b].text.contains(where: \.isNumber) ? 100 : 0) + g[b].text.count
                return (ka, -a) < (kb, -b)
            } : nil
            var x = 0.0
            var out: [CaptionLine.Token] = []
            for i in g.indices {
                let factor = !s.kinetic ? 1 : i == strong ? 1.5 : fillers.contains(norm(g[i].text)) ? 0.55 : 0.75
                let size = s.size * k * factor
                let w = width(text(g[i]), font: s.font, size: size, tracking: s.tracking * k)
                if i > g.startIndex { x += s.size * k * gapEm * (s.kinetic ? 0.7 : 1) }
                out.append(.init(text: text(g[i]), start: g[i].start, end: g[i].end, x: x, width: w, size: size, strong: i == strong))
                x += w
            }
            for i in out.indices { out[i].x -= x / 2 }
            return (out, x)
        }
        var groups: [[Word]] = []
        var cur: [Word] = []
        for w in words where !w.text.trimmingCharacters(in: .whitespaces).isEmpty {
            if let p = cur.last, cur.count >= max(1, s.maxWords) || w.start - p.end > 0.45 || w.start < p.start || tokens(cur + [w]).width > usable {
                groups.append(cur); cur = []
            }
            cur.append(w)
            if SentenceSplitter.isEnd(w.text) { groups.append(cur); cur = [] }
        }
        if !cur.isEmpty { groups.append(cur) }
        return groups.enumerated().map { i, g in
            var (t, w) = tokens(g)
            // Ein einzelnes überlanges Wort verkleinern statt es aus dem Bild laufen zu lassen
            if w > usable { let f = usable / w; t = t.map { var o = $0; o.x *= f; o.width *= f; o.size *= f; return o }; w = usable }
            let next = i + 1 < groups.count ? groups[i + 1][0].start - 0.02 : .infinity
            let end = max(g[0].start + 0.05, min(g[g.count - 1].end + 0.25, next))
            return CaptionLine(tokens: t, start: g[0].start, end: end, width: w)
        }
    }
}

/// Zustand einer Zeile zu einem Zeitpunkt. Hashbar, damit der Renderer unveränderte Bilder wiederverwenden kann.
struct CaptionFrame: Hashable, Sendable {
    struct Item: Hashable, Sendable {
        var token: CaptionLine.Token
        var opacity: Double
        var scale: Double
        var dy: Double
        var active: Bool
    }
    var items: [Item]
    var lineWidth: Double
    var lineOpacity: Double
}

/// Einzige Stelle, die Animation berechnet. Vorschau und Export rufen genau diese Funktion auf.
enum CaptionAnimator {
    static func easeOut(_ p: Double) -> Double { 1 - pow(1 - min(1, max(0, p)), 3) }
    /// Leicht federnd: erreicht 1 mit etwa 8 % Überschwingen.
    static func pop(_ p: Double) -> Double {
        let x = min(1, max(0, p)) - 1
        return 1 + 2.4 * x * x * x + 1.4 * x * x
    }

    static func frame(_ line: CaptionLine, style s: CaptionStyle, at t: Double) -> CaptionFrame {
        let dur = 0.16
        let step: (Double) -> Double = { ($0 * 60).rounded() / 60 } // auf Bildraster, sonst nie ein Cache-Treffer
        let items = line.tokens.enumerated().map { i, tok -> CaptionFrame.Item in
            let p = s.appear == .none ? 1 : min(1, step((t - (s.wordByWord ? tok.start : line.start)) / dur * 10) / 10)
            let visible = s.wordByWord ? t >= tok.start : true
            let nextStart = i + 1 < line.tokens.count ? line.tokens[i + 1].start : line.end
            let e = easeOut(p)
            return .init(token: tok,
                         opacity: visible ? (s.appear == .none ? 1 : e) : 0,
                         scale: s.appear == .pop ? 0.6 + 0.4 * pop(p) : 1,
                         dy: s.appear == .slideUp ? (1 - e) * 0.35 * tok.size : 0,
                         active: t >= tok.start && t < nextStart)
        }
        return CaptionFrame(items: items, lineWidth: line.width, lineOpacity: s.appear == .none ? 1 : easeOut(step((t - line.start) / dur * 10) / 10))
    }
}

enum CaptionRenderer {
    static func attributed(_ text: String, font: String, size: Double, tracking: Double, color: CGColor, stroke: Double = 0) -> CFAttributedString {
        var a: [CFString: Any] = [kCTFontAttributeName: CTFontCreateWithName(font as CFString, size, nil), kCTForegroundColorAttributeName: color, kCTKernAttributeName: tracking]
        if stroke > 0 { a[kCTStrokeWidthAttributeName] = stroke; a[kCTStrokeColorAttributeName] = color }
        return CFAttributedStringCreate(nil, text as CFString, a as CFDictionary)
    }

    /// Höhe des Bildstreifens, in den gezeichnet wird (Zeile plus Platz für Kontur, Schatten, Überschwingen).
    static func bandHeight(_ s: CaptionStyle, frame: CGSize) -> Double {
        (s.size * Double(min(frame.width, frame.height)) / 1080 * (s.kinetic ? 1.5 : 1) * 2.6).rounded(.up)
    }

    static func draw(_ f: CaptionFrame, style s: CaptionStyle, frame: CGSize) -> CGImage? {
        let h = bandHeight(s, frame: frame)
        guard let ctx = CGContext(data: nil, width: Int(frame.width), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = Double(min(frame.width, frame.height)) / 1080
        let cx = Double(frame.width) / 2
        let base = CTFontCreateWithName(s.font as CFString, s.size * k * (s.kinetic ? 1.5 : 1), nil)
        // Grundlinie so, dass die Versalhöhe mittig sitzt
        let baseline = h / 2 - CTFontGetCapHeight(base) / 2
        if s.background > 0 {
            let padX = s.size * k * 0.35, boxH = s.size * k * 1.5
            ctx.setFillColor(RGB.black.cg(s.background * f.lineOpacity))
            ctx.addPath(CGPath(roundedRect: CGRect(x: cx - f.lineWidth / 2 - padX, y: h / 2 - boxH / 2, width: f.lineWidth + 2 * padX, height: boxH), cornerWidth: boxH * 0.28, cornerHeight: boxH * 0.28, transform: nil))
            ctx.fillPath()
        }
        for it in f.items where it.opacity > 0.001 {
            let tok = it.token
            ctx.saveGState()
            ctx.setAlpha(it.opacity)
            let mid = CGPoint(x: cx + tok.x + tok.width / 2, y: h / 2 - it.dy)
            ctx.translateBy(x: mid.x, y: mid.y)
            ctx.scaleBy(x: it.scale, y: it.scale)
            let origin = CGPoint(x: -tok.width / 2, y: baseline - h / 2)
            if s.active == .box, it.active {
                let pad = tok.size * 0.16
                ctx.setFillColor(s.highlight.cg())
                ctx.addPath(CGPath(roundedRect: CGRect(x: -tok.width / 2 - pad, y: -tok.size * 0.62, width: tok.width + 2 * pad, height: tok.size * 1.24), cornerWidth: tok.size * 0.24, cornerHeight: tok.size * 0.24, transform: nil))
                ctx.fillPath()
            }
            let color = (s.active == .color && it.active) || tok.strong ? s.highlight.cg() : s.color.cg()
            let tracking = s.tracking * k
            if s.shadow > 0 { ctx.setShadow(offset: .zero, blur: tok.size * 0.16, color: RGB.black.cg(s.shadow)) }
            if s.stroke > 0 {
                ctx.setLineJoin(.round)
                ctx.textPosition = origin
                CTLineDraw(CTLineCreateWithAttributedString(attributed(tok.text, font: s.font, size: tok.size, tracking: tracking, color: RGB.black.cg(), stroke: s.stroke * 2)), ctx)
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
            }
            ctx.textPosition = origin
            CTLineDraw(CTLineCreateWithAttributedString(attributed(tok.text, font: s.font, size: tok.size, tracking: tracking, color: color)), ctx)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }
}
