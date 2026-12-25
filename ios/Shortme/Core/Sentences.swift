import Foundation

struct Sentence: Hashable, Sendable {
    var first: Int
    var last: Int
    var span: TimeSpan
    var text: String
}

/// from: Andirectly/shortme/src/main/shortme/clips/sentences.ts
enum SentenceSplitter {
    private static let abbreviations: Set<String> = ["z.b", "u.a", "d.h", "bzw", "ca", "etc", "usw", "vgl", "ggf", "evtl", "inkl", "zzgl", "bspw", "o.ä", "u.ä", "i.d.r", "z.t", "s.o", "s.u", "dr", "prof", "nr", "str", "tel", "fr", "hr", "mr", "mrs", "ms", "st", "vs", "e.g", "i.e", "approx", "mio", "mrd", "max", "min", "std", "sek"]
    private static let closing = CharacterSet(charactersIn: "\"“”'’)]»«")

    static func isEnd(_ word: String) -> Bool {
        let w = word.trimmingCharacters(in: closing)
        guard let last = w.last, ".!?…".contains(last) else { return false }
        if last != "." { return true }
        let body = String(w.dropLast()).lowercased()
        if body.isEmpty || body.contains(where: { "!?…".contains($0) }) { return true }
        if body.allSatisfy(\.isNumber) || body.count == 1 { return false }
        return !abbreviations.contains(body)
    }

    static func split(_ words: [Word], gap: Double = 0.9) -> [Sentence] {
        var out: [Sentence] = []
        var first = 0
        for i in words.indices {
            let isLast = i == words.count - 1
            guard isLast || isEnd(words[i].text) || words[i + 1].start - words[i].end >= gap else { continue }
            out.append(Sentence(first: first, last: i, span: TimeSpan(start: words[first].start, end: words[i].end), text: words[first...i].map(\.text).joined(separator: " ")))
            first = i + 1
        }
        return out
    }
}

/// Clipvorschläge aus Transkript und Tonpegel, vollständig regelbasiert: gleiche Eingabe = gleiche Ausgabe, jede Note ist begründet.
enum CandidateFinder {
    struct Options: Sendable {
        var minSec = 15.0
        var maxSec = 60.0
        var wanted: Int?
    }

    private static let dependentStarts: Set<String> = ["und", "aber", "oder", "also", "weil", "dass", "denn", "deshalb", "deswegen", "dann", "danach", "außerdem", "trotzdem", "er", "sie", "es", "das", "dies", "diese", "dieser", "damit", "davon", "and", "but", "or", "so", "because", "then", "that", "which", "it", "he", "she", "they", "this", "these", "also"]
    private static let questionStarts: Set<String> = ["warum", "wieso", "weshalb", "wie", "was", "wer", "wann", "wo", "why", "how", "what", "who", "when", "where", "did", "do", "have"]
    private static let hookWords: Set<String> = ["nie", "niemals", "immer", "niemand", "jeder", "geheimnis", "fehler", "problem", "wahrheit", "falsch", "krass", "verrückt", "unglaublich", "wichtig", "wichtigste", "beste", "schlimmste", "plötzlich", "stell", "never", "always", "nobody", "everyone", "secret", "mistake", "problem", "truth", "wrong", "crazy", "insane", "important", "best", "worst", "suddenly", "imagine", "stop"]
    private static let address: Set<String> = ["du", "dich", "dir", "dein", "deine", "ihr", "euch", "you", "your"]

    private static func tokens(_ s: String) -> [String] {
        s.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    struct Scored: Sendable { var span: TimeSpan; var first: Int; var last: Int; var score: Int; var reasons: [String] }

    static func score(_ s: ArraySlice<Sentence>, nextStart: Double?, energy: (TimeSpan) -> Double) -> Scored {
        let first = s.first!, last = s.last!
        let span = TimeSpan(start: first.span.start, end: last.span.end)
        let head = tokens(first.text)
        var points = 30.0
        var reasons: [String] = []
        // Einstieg
        var hook = 0.0
        if first.text.contains("?") || questionStarts.contains(head.first ?? "") { hook += 14; reasons.append("hook.question") }
        if head.contains(where: hookWords.contains) { hook += 10; reasons.append("hook.strong") }
        if head.contains(where: { $0.contains(where: \.isNumber) }) { hook += 6; reasons.append("hook.number") }
        if head.contains(where: address.contains) { hook += 5; reasons.append("hook.address") }
        if head.count > 24 { hook -= 6 }
        points += min(24, hook)
        // Eigenständigkeit
        if dependentStarts.contains(head.first ?? "") { points -= 14; reasons.append("weak.start") } else { points += 10; reasons.append("standalone") }
        // Ende
        if SentenceSplitter.isEnd(last.text.split(separator: " ").last.map(String.init) ?? "") { points += 8 } else { points -= 8 }
        if let nextStart, nextStart - span.end >= 0.6 { points += 6; reasons.append("ending.pause") }
        // Sprechdichte: lange Löcher machen einen Clip zäh
        let speech = s.reduce(0) { $0 + $1.span.duration } / max(0.1, span.duration)
        points += (speech - 0.75) * 24
        if speech > 0.9 { reasons.append("dense") }
        // Tonpegel gegenüber dem ganzen Video
        let e = energy(span)
        points += max(-8, min(12, e * 8))
        if e > 0.5 { reasons.append("energy") }
        // Länge: 20–45 s bevorzugt
        points += span.duration < 20 ? (span.duration - 20) * 0.6 : span.duration > 45 ? (45 - span.duration) * 0.35 : 6
        return Scored(span: span, first: first.first, last: last.last, score: Int(max(0, min(100, points)).rounded()), reasons: reasons)
    }

    /// `levels`: RMS je Fenster (0…1), `hop`: Fensterlänge in Sekunden.
    static func find(words: [Word], levels: [Float], hop: Double, options o: Options = .init()) -> [Scored] {
        let sentences = SentenceSplitter.split(words)
        guard !sentences.isEmpty else { return [] }
        let mean = levels.isEmpty ? 0 : Double(levels.reduce(0, +)) / Double(levels.count)
        let variance = levels.isEmpty ? 0 : levels.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(levels.count)
        let sd = max(1e-6, variance.squareRoot())
        // Präfixsummen: jeder Bereich in O(1), auch bei zwei Stunden Material
        var prefix = [0.0]; prefix.reserveCapacity(levels.count + 1)
        for l in levels { prefix.append(prefix.last! + Double(l)) }
        let energy: (TimeSpan) -> Double = { s in
            guard levels.count > 1 else { return 0 }
            let a = min(levels.count - 1, max(0, Int(s.start / hop))), b = min(levels.count, max(a + 1, Int(s.end / hop)))
            return ((prefix[b] - prefix[a]) / Double(b - a) - mean) / sd
        }
        var all: [Scored] = []
        for a in sentences.indices {
            for b in a..<sentences.count {
                let d = sentences[b].span.end - sentences[a].span.start
                if d > o.maxSec { break }
                if d < o.minSec { continue }
                all.append(score(sentences[a...b], nextStart: b + 1 < sentences.count ? sentences[b + 1].span.start : nil, energy: energy))
            }
        }
        // Kurzes Material: lieber den ganzen gesprochenen Teil anbieten als nichts
        if all.isEmpty, let f = sentences.first, let l = sentences.last, l.span.end - f.span.start <= o.maxSec {
            all = [score(sentences[...], nextStart: nil, energy: energy)]
        }
        all.sort { ($0.score, -$0.span.start, -$0.span.duration) > ($1.score, -$1.span.start, -$1.span.duration) }
        let total = (words.last?.end ?? 0) - (words.first?.start ?? 0)
        let wanted = o.wanted ?? max(1, min(12, Int((total / 90).rounded(.up))))
        var picked: [Scored] = []
        for c in all where picked.count < wanted {
            // Überlappung am kürzeren Clip messen, nicht IoU (Lehre aus Engine 4 der Desktop-App)
            if picked.allSatisfy({ $0.span.overlap(c.span) / min($0.span.duration, c.span.duration) < 0.3 }) { picked.append(c) }
        }
        return picked
    }

    static func title(_ words: ArraySlice<Word>) -> String {
        var out = ""
        for w in words {
            if out.count + w.text.count > 48 { return out + " …" }
            out += (out.isEmpty ? "" : " ") + w.text
            if SentenceSplitter.isEnd(w.text) { break }
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: ".,;: "))
    }

    /// Fertige Clips mit etwas Luft an den Rändern, ohne in Nachbarwörter zu schneiden.
    static func clips(words: [Word], levels: [Float], hop: Double, duration: Double, style: CaptionStyle = CaptionStyle.presets[0], options: Options = .init()) -> [Clip] {
        find(words: words, levels: levels, hop: hop, options: options).map { c in
            let before = c.first > 0 ? words[c.first - 1].end : 0
            let after = c.last + 1 < words.count ? words[c.last + 1].start : duration
            let span = TimeSpan(start: max(before, c.span.start - 0.2, 0), end: min(after, c.span.end + 0.35, duration))
            return Clip(title: title(words[c.first...c.last]), score: c.score, reasons: c.reasons, edit: ClipEdit(segments: [span], captions: CaptionSettings(style: style)))
        }
    }
}
