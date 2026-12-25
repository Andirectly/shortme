import AVFoundation
import Observation
import SwiftUI

/// Bearbeitungszustand eines Clips samt Wiedergabe. Jede Änderung ersetzt den ganzen `ClipEdit`-Wert; Rückgängig setzt den alten wieder ein.
@MainActor @Observable
final class EditorModel {
    let store: ProjectStore
    let projectID: UUID
    let clipID: UUID
    private(set) var edit: ClipEdit
    private(set) var undoStack: [ClipEdit] = []
    private(set) var redoStack: [ClipEdit] = []
    private(set) var levels: AudioLevels?
    var selected: Int?
    var time = 0.0
    private(set) var playing = false
    private(set) var error: String?
    /// nil = keine Gesichtssuche aktiv.
    private(set) var tracking: Double?

    let player = AVPlayer()
    private var built: (segments: [TimeSpan], audio: AudioSettings, duration: Double)?
    private var gesture: ClipEdit?
    private var reload: Task<Void, Never>?
    private var trackTask: Task<Void, Never>?
    private var observer: Any?
    private var ended: Task<Void, Never>?

    init?(store: ProjectStore, projectID: UUID, clipID: UUID) {
        guard let c = store.project(projectID)?.clips.first(where: { $0.id == clipID }) else { return nil }
        self.store = store
        self.projectID = projectID
        self.clipID = clipID
        edit = c.edit
        levels = AudioLevels.load(Paths.levels(projectID))
    }

    var project: Project { store.project(projectID)! }
    var clip: Clip? { store.project(projectID)?.clips.first { $0.id == clipID } }
    var map: TimeMap { TimeMap(edit.segments) }
    var duration: Double { map.total }
    /// Wörter dieses Clips (Quellzeit) in Quellreihenfolge. Nur bei Änderungen neu berechnet, nicht bei jedem Bild.
    private(set) var words: [Word] = []
    var currentWord: Int? {
        let t = map.source(atOutput: time)
        return words.last { $0.start <= t + 0.02 }?.id
    }

    // MARK: Lebenszyklus

    func open(autoplay: Bool = false) {
        playing = autoplay
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, self.playing { self.time = min(t.seconds, self.duration) } }
        }
        ended = Task { [weak self] in
            for await n in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification) {
                guard let self else { return }
                if (n.object as? AVPlayerItem) === self.player.currentItem { self.playing = false; self.time = self.duration }
            }
        }
        rebuild()
        loadLevels()
        track()
    }

    func close() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        ended?.cancel(); reload?.cancel(); trackTask?.cancel()
        player.replaceCurrentItem(with: nil)
        persist()
    }

    /// Pegel für Wellenform und Normalisierung, falls das Projekt nie analysiert wurde.
    private func loadLevels() {
        guard levels == nil, project.media.hasAudio else { return }
        let p = project
        Task {
            let tmp = URL.temporaryDirectory.appending(path: "levels-\(UUID().uuidString).caf")
            defer { try? FileManager.default.removeItem(at: tmp) }
            if let l = try? await Task.detachedCancellable({ try await AudioExtractor.extract(Paths.media(p), to: tmp) { _ in } }) {
                try? l.save(Paths.levels(p.id))
                levels = l; built = nil
                rebuild()
            }
        }
    }

    // MARK: Ändern

    func apply(_ change: (inout ClipEdit) -> Void) {
        var e = edit
        change(&e)
        guard e != edit else { return }
        undoStack.append(edit)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack = []
        set(e)
        persist()
    }

    /// Ziehgesten: viele Zwischenwerte, aber nur ein Rückgängig-Schritt.
    func beginGesture() { if gesture == nil { gesture = edit } }
    func live(_ change: (inout ClipEdit) -> Void) {
        beginGesture()
        var e = edit
        change(&e)
        if e != edit { set(e) }
    }
    func endGesture() {
        guard let g = gesture else { return }
        gesture = nil
        guard g != edit else { return }
        undoStack.append(g); redoStack = []
        persist()
        rebuild()
        track()
    }

    func undo() { guard let e = undoStack.popLast() else { return }; redoStack.append(edit); set(e); persist() }
    func redo() { guard let e = redoStack.popLast() else { return }; undoStack.append(edit); set(e); persist() }

    private func set(_ e: ClipEdit) {
        edit = e
        if let s = selected, !e.segments.indices.contains(s) { selected = nil }
        time = min(time, duration)
        rebuild()
        if gesture == nil { track() }
    }

    private func persist() {
        let e = edit
        store.update(projectID) { p in if let i = p.clips.firstIndex(where: { $0.id == clipID }) { p.clips[i].edit = e } }
    }

    func rename(_ t: String) { store.update(projectID) { p in if let i = p.clips.firstIndex(where: { $0.id == clipID }) { p.clips[i].title = t } } }

    func updateWord(_ w: Word) {
        store.update(projectID) { p in if let i = p.words.firstIndex(where: { $0.id == w.id }) { p.words[i] = w } }
        rebuild()
    }

    // MARK: Vorschau

    private var sameMedia: Bool { built.map { $0.segments == edit.segments && $0.audio == edit.audio } ?? false }

    private func rebuild() {
        reload?.cancel()
        let e = edit, p = project, l = levels
        words = p.words.filter { w in e.segments.contains { $0.contains((w.start + w.end) / 2) } }
        let sameMedia = sameMedia
        // Beim Ziehen an Schnittkanten zeigt der Player das Quellbild (scrubSource), erst danach wird neu zusammengesetzt
        if gesture != nil, !sameMedia { return }
        reload = Task {
            do {
                if sameMedia, let item = player.currentItem {
                    guard let track = (item.asset as? AVComposition)?.tracks(withMediaType: .video).first else { return }
                    let o = try await CompositionBuilder.orientation(p)
                    try Task.checkCancellation()
                    item.videoComposition = CompositionBuilder.videoComposition(plan: RenderPlan(project: p, edit: e, orientation: o), trackID: track.trackID, duration: item.asset.duration, fps: 30, scale: 0.5)
                    if !playing { await seekNow(time) }
                } else {
                    let b = try await CompositionBuilder.build(project: p, edit: e, levels: l, fps: 30, scale: 0.5)
                    try Task.checkCancellation()
                    let item = AVPlayerItem(asset: b.asset)
                    item.videoComposition = b.video
                    item.audioMix = b.audio
                    built = (e.segments, e.audio, b.duration)
                    player.replaceCurrentItem(with: item)
                    await seekNow(time)
                    if playing { player.play() }
                }
                error = nil
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }

    private func seekNow(_ t: Double) async { await player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }

    private var seekTarget: Double?
    func seek(_ t: Double) {
        time = min(max(0, t), duration)
        let running = seekTarget != nil
        seekTarget = time
        guard !running else { return }
        // Nur der jeweils neueste Wunsch wird angesteuert, sonst staut sich schnelles Ziehen
        Task {
            while let t = seekTarget { await seekNow(t); if seekTarget == t { seekTarget = nil } }
        }
    }

    func toggle() {
        if playing { player.pause(); playing = false; return }
        if time >= duration - 0.05 { time = 0; Task { await seekNow(0); player.play() } } else { player.play() }
        playing = true
    }
    func pause() { if playing { player.pause(); playing = false } }

    // MARK: Schnitt

    func split() { apply { $0.segments = TimelineOps.split($0.segments, atOutput: time) } }
    func deleteSelected() { guard let s = selected else { return }; apply { $0.segments = TimelineOps.delete($0.segments, at: s) }; selected = nil }
    func moveSelected(_ d: Int) {
        guard let s = selected, edit.segments.indices.contains(s + d) else { return }
        apply { $0.segments = TimelineOps.move($0.segments, from: s, by: d) }
        selected = s + d
    }
    func removeSilence() { let w = project.words; apply { $0.segments = SilenceRemover.apply($0.segments, words: w) }; selected = nil }
    func cut(_ w: Word) { apply { $0.segments = TimelineOps.cut($0.segments, source: TimeSpan(start: w.start, end: w.end)) } }

    // MARK: Ausschnitt

    /// Ziehen im Bild. Im Automatik-Modus gilt die Korrektur nur für die aktuelle Einstellung.
    func dragCrop(from start: CGPoint, by d: CGSize) {
        let f = CropGeometry.fraction(source: CGSize(width: project.media.width, height: project.media.height), output: edit.crop.aspect.size)
        let w = f.width / max(1, edit.crop.zoom), h = f.height / max(1, edit.crop.zoom)
        let x = min(max(w / 2, start.x - d.width * w), 1 - w / 2), y = min(max(h / 2, start.y - d.height * h), 1 - h / 2)
        let src = map.source(atOutput: time)
        let shot = Reframer.shots(project.visual).first { $0.contains(src) }
        live { e in
            if e.crop.mode == .auto, let shot {
                e.crop.overrides.removeAll { $0.span.overlap(shot) > 0 }
                e.crop.overrides.append(CropOverride(span: shot, x: x))
            } else { e.crop.x = x }
            e.crop.y = y
        }
    }

    var cropCenter: CGPoint {
        let r = RenderPlan(project: project, edit: edit, orientation: .up).cropRect(atOutput: time)
        return CGPoint(x: r.midX, y: r.midY)
    }

    /// Gesichter für alle Bereiche dieses Clips suchen, die noch nicht untersucht sind.
    private func track() {
        guard edit.crop.mode == .auto, trackTask == nil else { return }
        let p = project, spans = edit.segments
        guard spans.contains(where: { s in !p.visual.covered.contains { $0.start <= s.start + 0.05 && $0.end >= s.end - 0.05 } }) else { return }
        tracking = 0
        trackTask = Task {
            do {
                let v = try await Task.detachedCancellable {
                    // Zwischenstände sofort zeigen, damit der Ausschnitt nicht bis zum Ende falsch sitzt
                    try await VisionEngine.analyze(Paths.media(p), spans: spans, existing: p.visual, partial: { v in Task { @MainActor in if self.tracking != nil { self.store.update(self.projectID) { $0.visual = v }
                        // Einen laufenden Aufbau nicht abbrechen, sonst bleibt das Bild bis zum Ende der Suche schwarz
                        if self.sameMedia { self.rebuild() } } } }) { f in Task { @MainActor in if self.tracking != nil { self.tracking = f } } }
                }
                store.update(projectID) { $0.visual = v }
                rebuild()
            } catch is CancellationError {} catch { self.error = String(localized: "Gesichtssuche fehlgeschlagen: \(error.localizedDescription)") }
            tracking = nil
            trackTask = nil
        }
    }

    /// Vor dem Export: Gesichtssuche zu Ende führen, sonst säße der Ausschnitt im Rest des Clips falsch.
    /// Neu gestartet, damit sie nur noch die Stücke untersucht, die wirklich im Clip sind.
    func finishTracking() async {
        trackTask?.cancel()
        await trackTask?.value
        track()
        await trackTask?.value
    }

    // MARK: Ton

    func setMusic(_ url: URL) {
        do { let m = try store.importMusic(url, into: projectID); apply { $0.audio.music = m } } catch { self.error = error.localizedDescription }
    }
}
