import AVFoundation
import XCTest
@testable import Shortme

/// Läuft über echte Dateien, echten Import, echten Renderer und echten Encoder.
@MainActor
final class MediaTests: XCTestCase {
    private var made: [UUID] = []
    private var store: ProjectStore!

    override func setUp() async throws { _ = Fonts.register; store = ProjectStore() }
    override func tearDown() async throws { made.forEach(store.delete) }

    private func project(_ url: URL) async throws -> Project {
        let id = try await store.importVideo(from: url, title: "Test", move: false)
        made.append(id)
        return store.project(id)!
    }
    private func out() -> URL { URL.temporaryDirectory.appending(path: "out-\(UUID().uuidString).mp4") }
    private func rms(_ url: URL) async throws -> AudioLevels { try await AudioExtractor.extract(url, to: URL.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")) { _ in } }

    func testImportPersistsAndDeletes() async throws {
        let p = try await project(try await Fixture.video())
        XCTAssertEqual(p.media.duration, 4, accuracy: 0.1)
        XCTAssertEqual(p.media.width, 640)
        store.update(p.id) { $0.title = "Umbenannt"; $0.clips = [Clip(title: "c", edit: ClipEdit(segments: [TimeSpan(start: 1, end: 2)]))] }
        let again = ProjectStore() // wie nach einem Neustart
        XCTAssertEqual(again.project(p.id)?.title, "Umbenannt")
        XCTAssertEqual(again.project(p.id)?.clips.first?.edit.segments.first?.start, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: Paths.thumb(p.id).path))
        store.delete(p.id)
        XCTAssertNil(ProjectStore().project(p.id))
    }

    func testRejectsUnsupportedFilesWithoutLeftovers() async throws {
        let bad = URL.temporaryDirectory.appending(path: "kaputt.mp4")
        try Data(repeating: 7, count: 5000).write(to: bad)
        let before = try FileManager.default.contentsOfDirectory(atPath: Paths.root.path).count
        do { _ = try await store.importVideo(from: bad, move: false); XCTFail("muss scheitern") } catch { XCTAssertEqual(error as? AppError, .unreadable) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: Paths.root.path).count, before)
    }

    func testCorruptProjectFileIsKept() async throws {
        let p = try await project(try await Fixture.video(seconds: 1))
        let f = Paths.project(p.id).appending(path: "project.json")
        try Data("{".utf8).write(to: f)
        let s = ProjectStore()
        XCTAssertNil(s.project(p.id)); XCTAssertEqual(s.unreadable, 1)
        XCTAssertEqual(try Data(contentsOf: f), Data("{".utf8))
    }

    func testAudioExtractionKeepsTimeOffset() async throws {
        let l = try await rms(try await Fixture.video(seconds: 3, audioDelay: 1))
        XCTAssertEqual(Double(l.rms.count) * AudioLevels.hop, 3, accuracy: 0.2)
        let onset = Double(l.rms.firstIndex { $0 > 0.05 }!) * AudioLevels.hop
        XCTAssertEqual(onset, 1, accuracy: 0.1, "Ton, der 1 s später beginnt, muss auch so ankommen")
    }

    func testExportHasRightLengthSizeContentAndSync() async throws {
        let p0 = try await project(try await Fixture.video(size: CGSize(width: 1280, height: 720), seconds: 6, cutAt: 3))
        store.update(p0.id) { $0.words = Fixture.words([("Hallo", 1, 1.6), ("Welt.", 1.7, 2.4)]) }
        let p = store.project(p0.id)!
        var e = ClipEdit(segments: [TimeSpan(start: 1, end: 2.5), TimeSpan(start: 4, end: 5)])
        e.crop.mode = .manual; e.crop.x = 0.1
        let dest = out()
        let ticks = Counter()
        try await Exporter.export(project: p, clip: Clip(title: "x", edit: e), levels: nil, options: .init(), to: dest) { v in ticks.add(v) }
        XCTAssertEqual(ticks.last, 1); XCTAssertGreaterThan(ticks.count, 10)
        let info = try await MediaProbe.info(dest)
        XCTAssertEqual(info.duration, 2.5, accuracy: 0.05)
        XCTAssertEqual([info.width, info.height], [1080, 1920]); XCTAssertTrue(info.hasAudio)
        let audio = try await AVURLAsset(url: dest).loadTracks(withMediaType: .audio)[0].load(.timeRange)
        XCTAssertEqual(audio.duration.seconds, 2.5, accuracy: 0.06)
        // Linker Rand der Quelle: erst rot, im zweiten Stück grün
        let a = average(try await frame(dest, at: 0.2), CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.2))
        XCTAssertGreaterThan(a.r, 0.6); XCTAssertLessThan(a.b, 0.2)
        let b = average(try await frame(dest, at: 2), CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.2))
        XCTAssertGreaterThan(b.g, 0.6); XCTAssertLessThan(b.r, 0.3)
        // Untertitel: hell im Band bei „Hallo“, weg im zweiten Stück
        let band = CGRect(x: 0.35, y: 0.66, width: 0.3, height: 0.04)
        let spoken = try await frame(dest, at: 0.4), silent = try await frame(dest, at: 2)
        XCTAssertGreaterThan(average(spoken, band).g, 0.15)
        XCTAssertLessThan(average(spoken, CGRect(x: 0.35, y: 0.4, width: 0.3, height: 0.04)).g, 0.1)
        XCTAssertLessThan(average(silent, band).r, 0.3)
    }

    func testPreviewMatchesExport() async throws {
        let p0 = try await project(try await Fixture.video(size: CGSize(width: 1280, height: 720), seconds: 4))
        store.update(p0.id) { $0.words = Fixture.speech("Das hier muss in Vorschau und Export gleich aussehen.") }
        let p = store.project(p0.id)!
        for st in CaptionStyle.presets {
            var e = ClipEdit(segments: [TimeSpan(start: 0, end: 3)])
            e.captions.style = st; e.crop.mode = .manual; e.crop.x = 0.5; e.crop.punchIn = true
            let dest = out()
            try await Exporter.export(project: p, clip: Clip(title: "x", edit: e), levels: nil, options: .init(fps: 30), to: dest) { _ in }
            let pre = try await CompositionBuilder.build(project: p, edit: e, levels: nil, fps: 30, scale: 0.5)
            for t in [0.1, 0.7, 1.5] {
                let a = try await frame(dest, at: t), b = try await frame(dest, at: t, composition: pre.video, asset: pre.asset)
                XCTAssertEqual(b.width, 540)
                var worst = 0.0
                for gy in 0..<24 { for gx in 0..<12 {
                    let r = CGRect(x: Double(gx) / 12, y: Double(gy) / 24, width: 1 / 12, height: 1 / 24)
                    let u = average(a, r), v = average(b, r)
                    worst = max(worst, abs(u.r - v.r), abs(u.g - v.g), abs(u.b - v.b))
                } }
                XCTAssertLessThan(worst, 0.12, "\(st.id) bei \(t) s")
                if t == 0.7 { let at = XCTAttachment(image: UIImage(cgImage: a)); at.name = "export-\(st.id)"; at.lifetime = .keepAlways; add(at) }
            }
        }
    }

    func testRotatedAndVariableFrameRateSource() async throws {
        // Hochkant gefilmt: Sensor quer, Rotation 90° in den Metadaten. Oben muss links der Sensorfläche sein (rot).
        let url = try await Fixture.video(size: CGSize(width: 640, height: 360), seconds: 2, transform: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 360, ty: 0), variableRate: true)
        let p = try await project(url)
        XCTAssertEqual([p.media.width, p.media.height], [360, 640])
        var e = ClipEdit(segments: [TimeSpan(start: 0, end: 2)])
        e.crop.mode = .manual
        let dest = out()
        try await Exporter.export(project: p, clip: Clip(title: "x", edit: e), levels: nil, options: .init(codec: .hevc), to: dest) { _ in }
        let i = try await frame(dest, at: 1)
        XCTAssertGreaterThan(average(i, CGRect(x: 0.2, y: 0.05, width: 0.6, height: 0.3)).r, 0.6)
        XCTAssertGreaterThan(average(i, CGRect(x: 0.2, y: 0.65, width: 0.6, height: 0.3)).b, 0.6)
        let desc = try await AVURLAsset(url: dest).loadTracks(withMediaType: .video)[0].load(.formatDescriptions)[0]
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(desc), kCMVideoCodecType_HEVC)
    }

    func testAspectsAndFitMode() async throws {
        let p = try await project(try await Fixture.video(seconds: 1))
        for a in OutputAspect.allCases {
            var e = ClipEdit(segments: [TimeSpan(start: 0, end: 0.8)])
            e.crop.aspect = a; e.crop.mode = .fit
            let dest = out()
            try await Exporter.export(project: p, clip: Clip(title: "x", edit: e), levels: nil, options: .init(), to: dest) { _ in }
            let i = try await frame(dest, at: 0.3)
            XCTAssertEqual(CGSize(width: i.width, height: i.height), a.size)
            XCTAssertGreaterThan(average(i, CGRect(x: 0.02, y: 0.48, width: 0.1, height: 0.04)).r, 0.6, "ganzes Bild sichtbar: \(a.rawValue)")
            XCTAssertGreaterThan(average(i, CGRect(x: 0.88, y: 0.48, width: 0.1, height: 0.04)).b, 0.6)
        }
    }

    func testNormalizationIsAudibleInFile() async throws {
        let p = try await project(try await Fixture.video(seconds: 3, amplitude: 0.05))
        let levels = try await rms(Paths.media(p))
        var e = ClipEdit(segments: [TimeSpan(start: 0, end: 3)])
        var got: [Double] = []
        for on in [false, true] {
            e.audio.normalize = on
            let dest = out()
            try await Exporter.export(project: p, clip: Clip(title: "x", edit: e), levels: levels, options: .init(), to: dest) { _ in }
            let r = try await rms(dest).rms.sorted()
            got.append(Double(r[r.count / 2]))
        }
        // Gemessen 0,035 → Ziel −16 dBFS (0,158), Verstärkung auf Faktor 4 begrenzt
        XCTAssertEqual(got[1] / got[0], 4, accuracy: 0.6, "vorher \(got[0]), nachher \(got[1])")
    }

    func testMusicDucksUnderSpeech() async throws {
        let p0 = try await project(try await Fixture.video(seconds: 6, audio: false))
        let music = try await Fixture.video(seconds: 2, amplitude: 0.5)
        let m = try store.importMusic(music, into: p0.id)
        store.update(p0.id) { $0.words = Fixture.words([("eins", 0.2, 1), ("zwei", 1.1, 2)]) }
        var e = ClipEdit(segments: [TimeSpan(start: 0, end: 6)])
        e.audio.music = m; e.audio.music?.volume = 1
        let dest = out()
        try await Exporter.export(project: store.project(p0.id)!, clip: Clip(title: "x", edit: e), levels: nil, options: .init(), to: dest) { _ in }
        let l = try await rms(dest).rms
        let at: (Double) -> Double = { Double(l[Int($0 / AudioLevels.hop)]) }
        XCTAssertEqual(at(1) / at(3.5), 0.28, accuracy: 0.06)
        XCTAssertGreaterThan(at(4.5), 0.2, "kurze Musik wird wiederholt")
    }

    func testCancelLeavesNothingBehind() async throws {
        let p = try await project(try await Fixture.video(size: CGSize(width: 1280, height: 720), seconds: 10))
        let dest = out()
        let t = Task { try await Exporter.export(project: p, clip: Clip(title: "x", edit: ClipEdit(segments: [TimeSpan(start: 0, end: 10)])), levels: nil, options: .init(), to: dest) { _ in } }
        try await Task.sleep(for: .milliseconds(400))
        t.cancel()
        do { try await t.value; XCTFail("muss abbrechen") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dest.path))
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: URL.temporaryDirectory.path).contains { $0.hasPrefix("export-") })
    }

    func testShotCutIsFoundExactly() async throws {
        let v = try await VisionEngine.analyze(try await Fixture.video(seconds: 4, cutAt: 2.5), spans: [TimeSpan(start: 0, end: 4)], existing: .init()) { _ in }
        XCTAssertEqual(v.shotCuts.count, 1)
        XCTAssertEqual(v.shotCuts.first ?? 0, 2.5, accuracy: 0.04)
        XCTAssertEqual(v.covered, [TimeSpan(start: 0, end: 4)])
    }

    /// Nach Abbruch oder Verlängern geht die Suche dort weiter, wo sie aufgehört hat; ein Schnitt an der Naht darf nicht fehlen.
    func testAnalysisResumesWhereItStopped() async throws {
        let url = try await Fixture.video(seconds: 4, cutAt: 2.5)
        let first = try await VisionEngine.analyze(url, spans: [TimeSpan(start: 0, end: 2.5)], existing: .init()) { _ in }
        let v = try await VisionEngine.analyze(url, spans: [TimeSpan(start: 0, end: 4)], existing: first) { _ in }
        XCTAssertEqual(v.covered, [TimeSpan(start: 0, end: 4)])
        XCTAssertEqual(v.shotCuts.count, 1)
        XCTAssertEqual(v.shotCuts.first ?? 0, 2.5, accuracy: 0.04)
        XCTAssertEqual(v.samples.filter { $0.time < 2.3 }, first.samples.filter { $0.time < 2.3 }, "Anfang nicht neu untersucht")
    }

    /// Video mit echtem Gesicht aus scripts/make-demo.sh (nur wenn vorhanden).
    func testFaceIsFoundAndKeptInFrame() async throws {
        guard let d = ProcessInfo.processInfo.environment["SHORTME_DEMO"], FileManager.default.fileExists(atPath: d) else { throw XCTSkip("kein Demo-Video") }
        let p0 = try await project(URL(filePath: d))
        let span = TimeSpan(start: 0, end: min(20, p0.media.duration))
        let v = try await VisionEngine.analyze(Paths.media(p0), spans: [span], existing: .init()) { _ in }
        let hit = Double(v.samples.filter { !$0.faces.isEmpty }.count) / Double(v.samples.count)
        XCTAssertGreaterThan(hit, 0.9, "Gesicht in \(Int(hit * 100)) % der Stichproben")
        store.update(p0.id) { $0.visual = v }
        let plan = RenderPlan(project: store.project(p0.id)!, edit: ClipEdit(segments: [span]), orientation: .up)
        for s in v.samples { for f in s.faces.prefix(1) {
            let r = plan.cropRect(atOutput: s.time)
            XCTAssertTrue(r.minX <= f.x + 0.02 && r.maxX >= f.x + f.width - 0.02, "Gesicht bei \(s.time) s abgeschnitten: \(f.x)–\(f.x + f.width) in \(r.minX)–\(r.maxX)")
        } }
    }

    /// Nach dem Austausch der Vorschau (Stil geändert, Gesichtssuche fertig) muss die Wiedergabe weiter starten.
    func testPlaysAfterPreviewChange() async throws {
        let p = try await project(try await Fixture.video(size: CGSize(width: 1280, height: 720), seconds: 8, audio: false)) // ohne Ton: unabhängig von der Tonausgabe des Macs
        let c = Clip(title: "c", edit: ClipEdit(segments: [TimeSpan(start: 0, end: 8)]))
        store.update(p.id) { $0.clips = [c] }
        let m = try XCTUnwrap(EditorModel(store: store, projectID: p.id, clipID: c.id))
        m.open()
        defer { m.close() }
        func plays(_ what: String) async throws {
            m.seek(0); m.toggle()
            for _ in 0..<50 where m.time < 0.5 { try await Task.sleep(for: .milliseconds(100)) }
            XCTAssertGreaterThan(m.time, 0.4, "\(what): Status \(m.player.timeControlStatus.rawValue), \(m.player.reasonForWaitingToPlay?.rawValue ?? "-"), Item \(m.player.currentItem?.status.rawValue ?? -1), \(String(describing: m.player.currentItem?.error))")
            m.pause()
        }
        for _ in 0..<150 where m.player.currentItem == nil || m.tracking != nil { try await Task.sleep(for: .milliseconds(100)) }
        try await plays("unverändert")
        m.apply { $0.captions.style.y = 0.5 }
        try await Task.sleep(for: .seconds(1))
        try await plays("nach Stiländerung")
        m.apply { $0.crop.aspect = .square }
        try await plays("nach Formatwechsel")
    }

    func testUndoRedoAndPersistence() async throws {
        let p = try await project(try await Fixture.video())
        let c = Clip(title: "c", edit: ClipEdit(segments: [TimeSpan(start: 0, end: 4)]))
        store.update(p.id) { $0.clips = [c] }
        let m = try XCTUnwrap(EditorModel(store: store, projectID: p.id, clipID: c.id))
        m.time = 2; m.split()
        XCTAssertEqual(m.edit.segments.count, 2)
        for v in stride(from: 0.4, to: 0.8, by: 0.05) { m.live { $0.captions.style.y = v } }
        m.endGesture()
        XCTAssertEqual(m.undoStack.count, 2, "eine Ziehgeste = ein Schritt")
        m.undo(); m.undo()
        XCTAssertEqual(m.edit, c.edit)
        m.redo()
        XCTAssertEqual(ProjectStore().project(p.id)?.clips.first?.edit.segments.count, 2, "Stand ist nach Neustart da")
        m.undo(); m.selected = 0; m.deleteSelected()
        XCTAssertEqual(m.edit.segments.count, 1)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var v: [Double] = []
    func add(_ x: Double) { lock.withLock { v.append(x) } }
    var last: Double? { lock.withLock { v.last } }
    var count: Int { lock.withLock { v.count } }
}
