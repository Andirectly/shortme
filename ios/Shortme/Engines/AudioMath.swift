import Foundation

/// Lautstärke-Verläufe als Stützpunkte (Zeit, Wert). AVFoundation wirft bei überlappenden Rampen eine Ausnahme, daher hier strikt aufsteigend.
enum AudioMath {
    struct Node: Hashable, Sendable { var time: Double; var value: Double }

    /// Verstärkung für die Stimme: Ziel −16 dBFS über die lauten Fenster, begrenzt durch die Spitze (kein Übersteuern, kein Limiter nötig).
    static func normalizationGain(rms: [Float], peak: Float, target: Double = -16) -> Double {
        let loud = rms.map(Double.init).filter { $0 > 0.003 }.sorted()
        guard loud.count > 4, peak > 0 else { return 1 }
        let top = loud[(loud.count / 2)...]
        let mean = (top.reduce(0) { $0 + $1 * $1 } / Double(top.count)).squareRoot()
        let gain = pow(10, target / 20) / mean
        return min(max(gain, 0.25), 4, 0.95 / Double(peak))
    }

    /// Stimme: konstante Verstärkung mit kurzer Absenkung an jeder Schnittnaht gegen Knackser.
    static func voiceEnvelope(cuts: [Double], total: Double, gain: Double, fade: Double = 0.008) -> [Node] {
        var n = [Node(time: 0, value: gain)]
        for c in cuts where c > 3 * fade && c < total - 3 * fade && c - n.last!.time > 2 * fade {
            n += [Node(time: c - fade, value: gain), Node(time: c, value: 0), Node(time: c + fade, value: gain)]
        }
        n += [Node(time: max(n.last!.time + 0.001, total - 0.03), value: gain), Node(time: max(n.last!.time + 0.002, total), value: 0)]
        return n
    }

    /// Musik: unter Sprache absenken, in Pausen > 1 s wieder anheben, am Ende ausblenden.
    static func musicEnvelope(speech: [TimeSpan], total: Double, volume: Double, ducking: Bool, ramp: Double = 0.3) -> [Node] {
        let low = volume * 0.28
        var n = [Node(time: 0, value: volume)]
        if ducking {
            var merged: [TimeSpan] = []
            for s in speech.sorted(by: { $0.start < $1.start }) {
                if let l = merged.last, s.start - l.end < 1 { merged[merged.count - 1].end = max(l.end, s.end) } else { merged.append(s) }
            }
            for s in merged {
                if s.start - ramp <= n.last!.time + 0.001 {
                    if n.count == 1 { n[0].value = low } else { n.append(Node(time: n.last!.time + ramp / 2, value: low)) }
                } else { n += [Node(time: s.start - ramp, value: volume), Node(time: s.start, value: low)] }
                if s.end > n.last!.time { n += [Node(time: s.end, value: low), Node(time: s.end + ramp, value: volume)] }
            }
        }
        let fade = min(1, total / 4)
        n = n.filter { $0.time < total - fade }
        let v = n.last?.value ?? volume
        return n + [Node(time: total - fade, value: v), Node(time: total, value: 0)]
    }
}
