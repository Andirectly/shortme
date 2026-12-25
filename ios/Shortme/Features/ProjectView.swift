import SwiftUI

/// Analyse eines Projekts: Ton → Text → Clips. Fortschritt nur aus tatsächlich verarbeiteter Zeit.
@MainActor @Observable
final class Analysis {
    enum Step: Int, CaseIterable { case audio, model, speech, clips }
    private(set) var step: Step?
    private(set) var progress = 0.0
    private(set) var error: String?
    private var task: Task<Void, Never>?
    var running: Bool { task != nil }

    func start(_ id: UUID, store: ProjectStore, speech: any SpeechBackend = AppleSpeech()) {
        guard task == nil, let p = store.project(id) else { return }
        error = nil
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            let audio = URL.temporaryDirectory.appending(path: "\(id).caf")
            defer {
                try? FileManager.default.removeItem(at: audio)
                task = nil; step = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                set(.audio, 0)
                let levels = try await Task.detachedCancellable { try await AudioExtractor.extract(Paths.media(p), to: audio) { v in Task { @MainActor in self.set(.audio, v) } } }
                try levels.save(Paths.levels(id))
                set(.speech, 0)
                let words = try await speech.transcribe(audio, language: p.language) { s in
                    Task { @MainActor in switch s { case .downloadingModel(let v): self.set(.model, v); case .transcribing(let v): self.set(.speech, v) } }
                }
                set(.clips, 0)
                let duration = p.media.duration
                let clips = await Task.detached { CandidateFinder.clips(words: words, levels: levels.rms, hop: AudioLevels.hop, duration: duration) }.value
                try Task.checkCancellation()
                store.update(id) { q in
                    q.words = words; q.transcribed = true
                    // Neue Vorschläge ersetzen alte Vorschläge; von Hand angelegte Clips bleiben
                    q.clips = q.clips.filter { $0.score == nil } + clips
                }
            } catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }

    private func set(_ s: Step, _ v: Double) { if task != nil || step == nil { step = s; progress = v } }
    func cancel() { task?.cancel() }
}

extension Task where Failure == Error, Success: Sendable {
    /// Abseits des Hauptthreads, aber mit weitergereichtem Abbruch.
    static func detachedCancellable(_ work: @escaping @Sendable () async throws -> Success) async throws -> Success {
        let t = Task<Success, Error>.detached(operation: work)
        return try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
    }
}

struct ProjectView: View {
    var id: UUID
    @Binding var path: [Route]
    @Environment(ProjectStore.self) private var store
    @State private var analysis = Analysis()
    @State private var support: AppleSpeech.Support?

    var body: some View {
        if let p = store.project(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(p)
                    if analysis.running { steps(p) } else { analyzeTile(p) }
                    if let e = analysis.error { Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger) }
                    clips(p)
                    if p.transcribed { transcript(p) }
                }
                .padding(Theme.gutter)
            }
            .background(Theme.bg).navigationTitle(p.title).navigationBarTitleDisplayMode(.inline)
            .task(id: p.language) { support = await AppleSpeech.support(p.language) }
            .onDisappear { if path.isEmpty { analysis.cancel() } }
        }
    }

    private func header(_ p: Project) -> some View {
        Color.clear.frame(height: 200).overlay { if let i = UIImage(contentsOfFile: Paths.thumb(p.id).path) { Image(uiImage: i).resizable().scaledToFill() } else { Theme.sunken } }
            .clipShape(.rect(cornerRadius: Theme.tileRadius))
            .overlay(alignment: .bottomLeading) {
                Text(verbatim: "\(clock(p.media.duration))  ·  \(Int(p.media.width))×\(Int(p.media.height))  ·  \(Int(p.media.fps.rounded())) fps")
                    .font(.caption.monospaced().weight(.medium)).padding(.horizontal, 12).padding(.vertical, 7).background(.black.opacity(0.6), in: .capsule).foregroundStyle(.white).padding(12)
            }
    }

    private func analyzeTile(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(p.transcribed ? "Erneut analysieren" : "Clips finden").font(.headline)
            Text("Transkribiert das Video auf diesem Gerät und schlägt Stellen vor. Nichts wird hochgeladen.").font(.subheadline).foregroundStyle(Theme.ink2)
            SegmentPicker(options: [("de", "Deutsch"), ("en", "Englisch")], selection: .init(get: { p.language }, set: { l in store.update(id) { $0.language = l } }))
            if !p.media.hasAudio {
                Text("Dieses Video hat keine Tonspur.").font(.footnote).foregroundStyle(Theme.ink2)
            } else if support == .unavailable {
                Text("Die lokale Spracherkennung ist auf diesem Gerät nicht verfügbar. Schneiden, Ausschnitt und Export funktionieren weiterhin.").font(.footnote).foregroundStyle(Theme.ink2)
            } else if support == .downloadable {
                Text("Beim ersten Mal lädt iOS das Sprachmodell, danach geht es offline.").font(.footnote).foregroundStyle(Theme.ink2)
            }
            HStack(spacing: 8) {
                Button { analysis.start(id, store: store) } label: { Label("Analysieren", systemImage: "waveform") }.buttonStyle(.ink).disabled(!p.media.hasAudio || support == .unavailable)
                Button { newClip(p) } label: { Label("Selbst schneiden", systemImage: "scissors") }.buttonStyle(PillOnTile()).accessibilityIdentifier("manual-clip")
            }
        }
        .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).tile(18)
    }

    private func newClip(_ p: Project) {
        let c = Clip(title: String(localized: "Eigener Clip"), edit: ClipEdit(segments: [TimeSpan(start: 0, end: p.media.duration)]))
        store.update(id) { $0.clips.insert(c, at: 0) }
        path.append(.editor(id, c.id))
    }

    private func steps(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Analysis.Step.allCases.filter { $0 != .model || analysis.step == .model }, id: \.self) { s in
                let current = analysis.step == s
                let done = (analysis.step?.rawValue ?? 0) > s.rawValue
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(Theme.line, lineWidth: 2)
                        if done { Circle().fill(Theme.ink); Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(Theme.onInk) }
                        if current { Circle().trim(from: 0, to: max(0.03, analysis.progress)).stroke(Theme.ink, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
                    }
                    .frame(width: 22, height: 22)
                    Text(name(s)).font(.subheadline.weight(current ? .semibold : .regular)).foregroundStyle(current || done ? Theme.ink : Theme.ink3)
                    Spacer()
                    if current, s != .clips { Text(analysis.progress, format: .percent.precision(.fractionLength(0))).font(.footnote.monospacedDigit()).foregroundStyle(Theme.ink2).contentTransition(.numericText()) }
                }
                .frame(minHeight: 40).accessibilityElement(children: .combine)
            }
            Button("Abbrechen") { analysis.cancel() }.buttonStyle(PillOnTile()).padding(.top, 8)
        }
        .animation(Theme.spring, value: analysis.step).tile(18)
    }

    private func name(_ s: Analysis.Step) -> LocalizedStringKey {
        switch s {
        case .audio: "Ton lesen"
        case .model: "Sprachmodell laden"
        case .speech: "Sprache erkennen"
        case .clips: "Clips auswählen"
        }
    }

    @ViewBuilder private func clips(_ p: Project) -> some View {
        if !p.clips.isEmpty {
            Text("Clips").font(.title2.weight(.semibold)).tracking(-0.5).accessibilityAddTraits(.isHeader)
            LazyVStack(spacing: 10) {
                ForEach(p.clips) { c in
                    Button { path.append(.editor(p.id, c.id)) } label: { ClipRow(project: p, clip: c) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("clip-row")
                        .contextMenu {
                            Button("Duplizieren", systemImage: "plus.square.on.square") { store.update(p.id) { q in var d = c; d.id = UUID(); d.score = nil; q.clips.insert(d, at: 0) } }
                            Button("Clip löschen", systemImage: "trash", role: .destructive) { store.update(p.id) { $0.clips.removeAll { $0.id == c.id } } }
                        }
                }
            }
        } else if p.transcribed {
            Text("Keine passende Stelle gefunden. Du kannst das Video trotzdem selbst schneiden.").font(.subheadline).foregroundStyle(Theme.ink2)
        }
    }

    private func transcript(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Transkript").font(.title2.weight(.semibold)).tracking(-0.5).accessibilityAddTraits(.isHeader)
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(SentenceSplitter.split(p.words), id: \.first) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(clock(s.span.start)).font(.caption.monospaced()).foregroundStyle(Theme.ink3).frame(width: 46, alignment: .leading)
                        Text(s.text).font(.subheadline).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .foregroundStyle(Theme.ink).tile(18)
        }
    }
}

struct ClipRow: View {
    var project: Project
    var clip: Clip
    var body: some View {
        HStack(spacing: 14) {
            Thumb(project: project, time: clip.edit.segments.first.map { $0.start + min(1, $0.duration / 2) } ?? 0)
                .frame(width: 58, height: 92).clipShape(.rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 6) {
                Text(clip.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(verbatim: "\(clock(clip.edit.segments.first?.start ?? 0))  ·  \(Int(TimeMap(clip.edit.segments).total.rounded())) s").font(.caption.monospaced()).foregroundStyle(Theme.ink2)
                Flow(spacing: 5) {
                    ForEach(clip.reasons.prefix(3), id: \.self) { r in
                        Text(Self.reason(r)).font(.caption2.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 4).background(Theme.card, in: .capsule)
                    }
                }
            }
            Spacer(minLength: 0)
            if let s = clip.score { Text(verbatim: "\(s)").font(.title3.monospacedDigit().weight(.semibold)).accessibilityLabel("Bewertung \(s) von 100") }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink3).accessibilityHidden(true)
        }
        .foregroundStyle(Theme.ink).tile(12).accessibilityElement(children: .combine)
    }

    static func reason(_ r: String) -> LocalizedStringKey {
        switch r {
        case "hook.question": "Beginnt mit Frage"
        case "hook.strong": "Starker Einstieg"
        case "hook.number": "Zahl im Einstieg"
        case "hook.address": "Spricht direkt an"
        case "standalone": "Eigenständig"
        case "weak.start": "Einstieg braucht Kontext"
        case "ending.pause": "Klares Ende"
        case "dense": "Dicht gesprochen"
        case "energy": "Lebhafter Ton"
        default: LocalizedStringKey(r)
        }
    }
}
