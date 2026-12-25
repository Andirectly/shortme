import Foundation

/// Abbildung Quellzeit ↔ Ausgabezeit für die geordneten Stücke eines Clips.
struct TimeMap: Hashable, Sendable {
    let segments: [TimeSpan]
    let starts: [Double]
    let total: Double

    init(_ segments: [TimeSpan]) {
        self.segments = segments
        var t = 0.0
        starts = segments.map { s in defer { t += s.duration }; return t }
        total = t
    }

    func index(atOutput t: Double) -> Int? {
        guard !segments.isEmpty else { return nil }
        return starts.lastIndex { $0 <= max(0, t) + 1e-6 }
    }

    func source(atOutput t: Double) -> Double {
        guard let i = index(atOutput: t) else { return 0 }
        return min(segments[i].end, segments[i].start + max(0, t - starts[i]))
    }

    /// Alle Ausgabebereiche einer Quellspanne (mehrere, wenn ein Stück doppelt vorkommt).
    func outputs(of span: TimeSpan) -> [(segment: Int, span: TimeSpan)] {
        segments.enumerated().compactMap { i, s in
            let a = max(s.start, span.start), b = min(s.end, span.end)
            return b > a ? (i, TimeSpan(start: starts[i] + a - s.start, end: starts[i] + b - s.start)) : nil
        }
    }

    /// Wörter in Ausgabezeit. Ein Wort zählt zu einem Stück, wenn seine Mitte darin liegt.
    func words(_ words: [Word]) -> [Word] {
        segments.enumerated().flatMap { i, s in
            words.filter { s.contains(($0.start + $0.end) / 2) }.map { w in
                var o = w
                o.start = starts[i] + max(w.start, s.start) - s.start
                o.end = starts[i] + min(w.end, s.end) - s.start
                return o
            }
        }
    }
}

/// Schnittoperationen auf den Stücken eines Clips. Alle rein, damit Rückgängig und Tests trivial bleiben.
enum TimelineOps {
    static let minPiece = 0.15

    static func split(_ segs: [TimeSpan], atOutput t: Double) -> [TimeSpan] {
        let map = TimeMap(segs)
        guard let i = map.index(atOutput: t) else { return segs }
        let at = map.source(atOutput: t)
        guard at - segs[i].start >= minPiece, segs[i].end - at >= minPiece else { return segs }
        var out = segs
        out.replaceSubrange(i...i, with: [TimeSpan(start: segs[i].start, end: at), TimeSpan(start: at, end: segs[i].end)])
        return out
    }

    /// Das letzte Stück bleibt immer stehen: ein leerer Clip ist nicht abspielbar.
    static func delete(_ segs: [TimeSpan], at i: Int) -> [TimeSpan] {
        guard segs.count > 1, segs.indices.contains(i) else { return segs }
        var out = segs
        out.remove(at: i)
        return out
    }

    static func trim(_ segs: [TimeSpan], at i: Int, start: Double? = nil, end: Double? = nil, duration: Double) -> [TimeSpan] {
        guard segs.indices.contains(i) else { return segs }
        var out = segs
        if let start { out[i].start = min(max(0, start), out[i].end - minPiece) }
        if let end { out[i].end = max(min(duration, end), out[i].start + minPiece) }
        return out
    }

    static func move(_ segs: [TimeSpan], from i: Int, by delta: Int) -> [TimeSpan] {
        guard segs.indices.contains(i), segs.indices.contains(i + delta) else { return segs }
        var out = segs
        out.swapAt(i, i + delta)
        return out
    }

    /// Quellspanne (z. B. ein Wort) aus allen Stücken entfernen.
    static func cut(_ segs: [TimeSpan], source span: TimeSpan) -> [TimeSpan] {
        let out = segs.flatMap { s -> [TimeSpan] in
            guard s.overlap(span) > 0 else { return [s] }
            return [TimeSpan(start: s.start, end: span.start), TimeSpan(start: span.end, end: s.end)].filter { $0.duration >= minPiece }
        }
        return out.isEmpty ? segs : out
    }
}

/// Pausen und Füllwörter entfernen. from: Andirectly/shortme/src/shared/tighten.ts
enum SilenceRemover {
    static let maxPause = 0.7, preRoll = 0.18, postRoll = 0.3, headRoll = 0.3, tailRoll = 0.7
    static let minRemoval = 0.35, minKept = 1.2, bridgeMaxGap = 1.5
    static let fillers: Set<String> = ["um", "uh", "uhm", "umm", "erm", "er", "ah", "mmm", "hmm", "mhm", "äh", "ähm", "öh", "öhm", "hm"]

    static func isFiller(_ w: String) -> Bool { fillers.contains(w.lowercased().filter(\.isLetter)) }

    static func apply(_ segs: [TimeSpan], words: [Word]) -> [TimeSpan] { segs.flatMap { keep($0, words: words) } }

    static func keep(_ span: TimeSpan, words all: [Word]) -> [TimeSpan] {
        let words = all.filter { span.contains(($0.start + $0.end) / 2) && !isFiller($0.text) }.sorted { $0.start < $1.start }
        guard words.count >= 3 else { return [span] }
        var iv = words.map { TimeSpan(start: max(span.start, $0.start - preRoll), end: min(span.end, $0.end + postRoll)) }
        iv[0].start = max(span.start, words[0].start - headRoll)
        iv[iv.count - 1].end = min(span.end, words[words.count - 1].end + tailRoll)
        var merged: [TimeSpan] = []
        for s in iv {
            if let last = merged.last, s.start - last.end < max(minRemoval, maxPause - preRoll - postRoll) {
                merged[merged.count - 1].end = max(last.end, s.end)
            } else { merged.append(s) }
        }
        // Kurze Reste über kleine Lücken hinweg behalten, sonst entsteht ein Zucken aus vielen Sprungschnitten
        var out: [TimeSpan] = []
        for s in merged {
            if let prev = out.last, s.duration < minKept, s.start - prev.end <= bridgeMaxGap { out[out.count - 1].end = s.end } else { out.append(s) }
        }
        return out
    }
}
