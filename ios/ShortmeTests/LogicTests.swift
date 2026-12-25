import AVFoundation
import XCTest
import Speech
@testable import Shortme

final class LogicTests: XCTestCase {
    private func s(_ a: Double, _ b: Double) -> TimeSpan { TimeSpan(start: a, end: b) }

    func testTimeMapBothWays() {
        let m = TimeMap([s(10, 14), s(30, 32), s(10, 11)])
        XCTAssertEqual(m.total, 7)
        XCTAssertEqual(m.source(atOutput: 0), 10)
        XCTAssertEqual(m.source(atOutput: 5), 31)
        XCTAssertEqual(m.source(atOutput: 6.5), 10.5)
        XCTAssertEqual(m.source(atOutput: 99), 11)
        // 10–11 kommt zweimal vor (wiederholter Einstieg)
        XCTAssertEqual(m.outputs(of: s(10.2, 10.4)).count, 2)
        XCTAssertEqual(m.words([Word(id: 0, text: "a", start: 30.5, end: 30.9), Word(id: 1, text: "b", start: 20, end: 21)]).map(\.start), [4.5])
    }

    func testTimelineOps() {
        let a = [s(0, 10)]
        let b = TimelineOps.split(a, atOutput: 4)
        XCTAssertEqual(b, [s(0, 4), s(4, 10)])
        XCTAssertEqual(TimelineOps.split(a, atOutput: 0.05), a, "Kein Splitter kürzer als das Minimum")
        XCTAssertEqual(TimelineOps.delete(b, at: 0), [s(4, 10)])
        XCTAssertEqual(TimelineOps.delete(a, at: 0), a, "Letztes Stück bleibt")
        XCTAssertEqual(TimelineOps.trim(b, at: 1, end: 99, duration: 12)[1], s(4, 12))
        XCTAssertEqual(TimelineOps.trim(b, at: 1, start: 50, duration: 12)[1].duration, TimelineOps.minPiece, accuracy: 1e-9)
        XCTAssertEqual(TimelineOps.move(b, from: 0, by: 1), [s(4, 10), s(0, 4)])
        XCTAssertEqual(TimelineOps.cut(a, source: s(3, 5)), [s(0, 3), s(5, 10)])
        XCTAssertEqual(TimelineOps.cut(a, source: s(0, 10)), a, "Clip nie leeren")
    }

    func testSilenceRemoval() {
        let w = Fixture.words([("Hallo", 1, 1.4), ("ähm", 1.5, 1.8), ("das", 2, 2.2), ("ist", 2.3, 2.5), ("gut.", 2.6, 3), ("Und", 7, 7.3), ("jetzt", 7.4, 7.8), ("weiter", 7.9, 8.4), ("damit.", 8.5, 9)])
        let k = SilenceRemover.keep(s(0, 12), words: w)
        XCTAssertEqual(k.count, 2)
        XCTAssertEqual(k[0].start, 0.7, accuracy: 1e-9)
        XCTAssertEqual(k[1].start, 6.82, accuracy: 1e-9)
        XCTAssertEqual(k[1].end, 9.7, accuracy: 1e-9)
        for x in w where !SilenceRemover.isFiller(x.text) { XCTAssertTrue(k.contains { $0.start <= x.start && $0.end >= x.end }, "\(x.text) angeschnitten") }
        XCTAssertEqual(SilenceRemover.keep(s(20, 30), words: w), [s(20, 30)], "Ohne Sprache nichts entfernen")
    }

    func testSentences() {
        let t = SentenceSplitter.split(Fixture.speech("Das ist z.B. ein Test. Ich bin Dr. Meier! Geht das? Ja"))
        XCTAssertEqual(t.map(\.text), ["Das ist z.B. ein Test.", "Ich bin Dr. Meier!", "Geht das?", "Ja"])
    }

    func testCandidatesPreferStrongStartAndDoNotOverlap() {
        let filler = String(repeating: "Und dann war da noch etwas anderes was wir gemacht haben. ", count: 12)
        let strong = "Warum machen 90 Prozent diesen Fehler immer wieder? " + String(repeating: "Dein Körper braucht am Anfang eine klare Struktur und Ruhe. ", count: 7)
        let w = Fixture.speech(filler + strong + filler)
        let c = CandidateFinder.find(words: w, levels: [], hop: 0.05)
        XCTAssertGreaterThan(c.count, 1)
        XCTAssertEqual(w[c[0].first].text, "Warum")
        XCTAssertTrue(c[0].reasons.contains("hook.question") && c[0].reasons.contains("hook.number"))
        for i in c.indices { for j in c.indices where i < j { XCTAssertLessThan(c[i].span.overlap(c[j].span) / min(c[i].span.duration, c[j].span.duration), 0.3) } }
        XCTAssertTrue(c.allSatisfy { $0.span.duration >= 15 && $0.span.duration <= 60 })
        XCTAssertEqual(c.map(\.span), CandidateFinder.find(words: w, levels: [], hop: 0.05).map(\.span), "Gleiche Eingabe, gleiches Ergebnis")
        XCTAssertTrue(CandidateFinder.find(words: [], levels: [], hop: 0.05).isEmpty)
        // Kurzes Video: ein Vorschlag über alles Gesprochene
        XCTAssertEqual(CandidateFinder.find(words: Fixture.speech("Kurz. Und fertig."), levels: [], hop: 0.05).count, 1)
    }

    func testCandidatesScaleToLongVideo() {
        let w = Fixture.speech(String(repeating: "Das ist ein ganz normaler Satz über irgendein Thema. ", count: 2200)) // ≈ 2,2 h
        let t = Date()
        XCTAssertFalse(CandidateFinder.find(words: w, levels: [Float](repeating: 0.1, count: 160_000), hop: 0.05).isEmpty)
        XCTAssertLessThan(Date().timeIntervalSince(t), 6)
    }

    func testCaptionLinesFitAndBreak() {
        _ = Fonts.register
        let w = Fixture.speech("Donaudampfschifffahrtsgesellschaftskapitänsmützenabzeichen ist lang. Danach kommen ganz normale Wörter ohne Ende.")
        for st in CaptionStyle.presets {
            let l = CaptionLayout.lines(w, style: st, frame: CGSize(width: 1080, height: 1920))
            XCTAssertEqual(l.flatMap(\.tokens).count, w.count, st.id)
            XCTAssertTrue(l.allSatisfy { $0.width <= 1080 * 0.86 + 0.5 && $0.tokens.count <= st.maxWords }, st.id)
            for (a, b) in zip(l, l.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start, "\(st.id): Zeilen überlappen") }
        }
    }

    func testCaptionAnimatorHighlightsSpokenWord() {
        let st = CaptionStyle.presets[1]
        let l = CaptionLayout.lines(Fixture.words([("eins", 0, 0.4), ("zwei", 0.5, 0.9)]), style: st, frame: CGSize(width: 1080, height: 1920))[0]
        let a = CaptionAnimator.frame(l, style: st, at: 0.3), b = CaptionAnimator.frame(l, style: st, at: 0.8)
        XCTAssertEqual(a.items.map(\.active), [true, false])
        XCTAssertEqual(a.items[1].opacity, 0, "Wort für Wort: noch nicht gesprochen")
        XCTAssertEqual(b.items.map(\.active), [false, true])
        XCTAssertEqual(b.items[0].scale, 1, accuracy: 1e-9)
        XCTAssertEqual(CaptionAnimator.frame(l, style: st, at: 0.75), CaptionAnimator.frame(l, style: st, at: 0.76), "Ruhiges Bild ist wiederverwendbar")
    }

    func testAudioEnvelopesAreStrictlyIncreasing() {
        let speech = [s(0.1, 2), s(2.3, 4), s(8, 9), s(9.9, 10)]
        for n in [AudioMath.musicEnvelope(speech: speech, total: 10, volume: 0.5, ducking: true), AudioMath.musicEnvelope(speech: [], total: 0.4, volume: 0.5, ducking: true), AudioMath.voiceEnvelope(cuts: [0.001, 2, 2.004, 5, 9.999], total: 10, gain: 1.5), AudioMath.voiceEnvelope(cuts: [], total: 0.02, gain: 1)] {
            for (a, b) in zip(n, n.dropFirst()) { XCTAssertLessThan(a.time, b.time, "\(n)") }
            XCTAssertEqual(n.last!.value, 0)
        }
        let m = AudioMath.musicEnvelope(speech: speech, total: 10, volume: 0.5, ducking: true)
        XCTAssertTrue(m.contains { $0.time == 4 && abs($0.value - 0.14) < 1e-9 }, "leise unter Sprache")
        XCTAssertTrue(m.contains { abs($0.time - 4.3) < 1e-9 && $0.value == 0.5 }, "laut in der Pause")
    }

    func testNormalizationNeverClips() {
        XCTAssertEqual(AudioMath.normalizationGain(rms: [Float](repeating: 0.02, count: 50), peak: 0.9), 0.95 / 0.9, accuracy: 1e-6)
        XCTAssertGreaterThan(AudioMath.normalizationGain(rms: [Float](repeating: 0.05, count: 50), peak: 0.2), 2)
        XCTAssertEqual(AudioMath.normalizationGain(rms: [], peak: 0), 1)
    }

    func testCropStaysInsideAndKeepsAspect() {
        let src = CGSize(width: 1920, height: 1080)
        for a in OutputAspect.allCases {
            for x in [-1.0, 0, 0.5, 2] {
                let r = CropGeometry.rect(center: CGPoint(x: x, y: 0.9), zoom: 1.5, source: src, output: a.size)
                XCTAssertTrue(r.minX >= 0 && r.minY >= 0 && r.maxX <= 1 + 1e-9 && r.maxY <= 1 + 1e-9)
                XCTAssertEqual(r.width * 1920 / (r.height * 1080), a.size.width / a.size.height, accuracy: 1e-6)
            }
        }
    }

    private func analysis(_ x: (Double) -> [Double], to: Double = 10, cuts: [Double] = []) -> VisualAnalysis {
        VisualAnalysis(covered: [s(0, to)], shotCuts: cuts, samples: stride(from: 0, to: to, by: 0.2).map { t in FaceSample(time: t, faces: x(t).map { FaceBox(x: $0 - 0.05, y: 0.3, width: 0.1, height: 0.18) }) })
    }

    func testReframeIsStillForJitterAndFollowsRealMovement() {
        let still = Reframer.path(analysis { t in [0.4 + 0.01 * sin(t * 9)] }, settings: CropSettings(), cropW: 0.32, cropH: 1)
        XCTAssertEqual(still.shots[0].keys.count, 1, "Zittern bewegt die Kamera nicht")
        let walk = Reframer.path(analysis { t in [0.2 + 0.06 * t] }, settings: CropSettings(), cropW: 0.32, cropH: 1)
        XCTAssertEqual(walk.center(at: 9.8)!.x, 0.788, accuracy: 0.1)
        let xs = stride(from: 0.0, to: 9.8, by: 1.0 / 30).map { walk.center(at: $0)!.x }
        XCTAssertLessThan(zip(xs, xs.dropFirst()).map { abs($1 - $0) }.max()!, 0.02, "keine Sprünge innerhalb einer Einstellung")
    }

    func testReframeCutsHardAtShotAndHonoursOverride() {
        let v = analysis({ t in t < 5 ? [0.25] : [0.75] }, cuts: [5])
        let p = Reframer.path(v, settings: CropSettings(), cropW: 0.32, cropH: 1)
        XCTAssertEqual(p.center(at: 4.98)!.x, 0.25, accuracy: 0.01)
        XCTAssertEqual(p.center(at: 5.01)!.x, 0.75, accuracy: 0.01)
        var c = CropSettings()
        c.overrides = [CropOverride(span: s(5, 10), x: 0.6)]
        let q = Reframer.path(v, settings: c, cropW: 0.32, cropH: 1)
        XCTAssertEqual(q.center(at: 7)!.x, 0.6)
        XCTAssertEqual(q.center(at: 2)!.x, 0.25, accuracy: 0.01)
    }

    func testReframeStaysWithOnePerson() {
        let p = Reframer.path(analysis { t in Int(t * 5) % 3 == 0 ? [0.8] : [0.25, 0.8] }, settings: CropSettings(), cropW: 0.32, cropH: 1)
        XCTAssertEqual(p.shots[0].keys.count, 1, "kein Pendeln zwischen zwei Gesichtern")
        XCTAssertTrue(Reframer.path(analysis { _ in [] }, settings: CropSettings(), cropW: 0.32, cropH: 1).center(at: 3)!.x == 0.5, "ohne Gesicht: gewählte Mitte")
    }

    func testSpeechRunsBecomeWords() {
        var a = AttributedString("Hallo Welt")
        a.audioTimeRange = CMTimeRange(start: CMTime(seconds: 1, preferredTimescale: 600), end: CMTime(seconds: 2, preferredTimescale: 600))
        var b = AttributedString("!")
        b.audioTimeRange = CMTimeRange(start: CMTime(seconds: 2, preferredTimescale: 600), duration: .zero)
        var out: [Word] = []
        AppleSpeech.append(a + b, to: &out)
        XCTAssertEqual(out.map(\.text), ["Hallo", "Welt!"])
        XCTAssertEqual(out[0].start, 1); XCTAssertEqual(out[1].end, 2, accuracy: 1e-6)
        XCTAssertEqual(out[0].end, out[1].start, accuracy: 1e-6)
    }

    func testLinks() throws {
        XCTAssertEqual(try LinkDownload.validate(" https://example.com/a.mp4\n").absoluteString, "https://example.com/a.mp4")
        for u in ["https://www.youtube.com/watch?v=1", "https://youtu.be/1", "https://m.twitch.tv/videos/1"] { XCTAssertThrowsError(try LinkDownload.validate(u)) { XCTAssertEqual($0 as? LinkDownload.Failure, .platform) } }
        for u in ["", "hallo", "http://example.com/a.mp4", "file:///etc/passwd", "https://localhost/a.mp4"] { XCTAssertThrowsError(try LinkDownload.validate(u), u) { XCTAssertEqual($0 as? LinkDownload.Failure, .invalid) } }
        XCTAssertNoThrow(try LinkDownload.validate("https://notyoutube.com/a.mp4"))
    }
}
