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
                let clips = await Task.detached { CandidateFinder.clips(words: words, levels: levels.rms, hop: AudioLevels.hop, duration: duration, style: TemplateStore.defaultStyle) }.value
                try Task.checkCancellation()
                store.update(id) { q in
                    q.words = words; q.transcribed = true
                    // Neue Vorschläge ersetzen alte Vorschläge; von Hand angelegte Clips bleiben
                    q.clips = clips + q.clips.filter { $0.score == nil }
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
    enum Filter: CaseIterable { case all, open, approved }
    var id: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(Nav.self) private var nav
    @State private var analysis = Analysis()
    @State private var support: AppleSpeech.Support?
    @State private var filter = Filter.all
    @State private var again = false
    @State private var transcript = false
    @State private var reviewing = false
    @State private var renaming = false
    @State private var title = ""

    var body: some View {
        if let p = store.project(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(p)
                    if analysis.running { steps(p) } else if p.clips.isEmpty || again { analyzeTile(p) }
                    if let e = analysis.error { Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger) }
                    if !p.clips.isEmpty { clips(p) }
                    else if p.transcribed, !analysis.running { Text("Keine passende Stelle gefunden. Du kannst das Video trotzdem selbst schneiden.").font(.subheadline).foregroundStyle(Theme.ink2) }
                }
                .foregroundStyle(Theme.ink).padding(Theme.gutter)
            }
            .background(Theme.bg).toolbar(.hidden, for: .navigationBar)
            .task(id: p.language) { support = await AppleSpeech.support(p.language) }
            .onChange(of: analysis.running) { _, r in if !r, analysis.error == nil { again = false } }
            .fullScreenCover(isPresented: $reviewing) { ReviewView(projectID: id, ids: reviewIDs(p)) }
            .sheet(isPresented: $transcript) { TranscriptSheet(words: p.words) }
            .alert("Projekt umbenennen", isPresented: $renaming) {
                TextField("Name", text: $title)
                Button("Sichern") { let t = title.trimmingCharacters(in: .whitespaces); if !t.isEmpty { store.update(id) { $0.title = t } } }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }

    /// Offene Clips; sind alle entschieden, noch einmal alle.
    private func reviewIDs(_ p: Project) -> [UUID] {
        let open = p.clips.filter { $0.review == .open }
        return (open.isEmpty ? p.clips : open).map(\.id)
    }

    private func header(_ p: Project) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CircleButton(symbol: "chevron.left", label: "Zurück") { nav.path.removeLast() }
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.title2.weight(.bold)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Text(clipCount(p.clips.count)).font(.subheadline).foregroundStyle(Theme.ink2)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Eigener Clip", systemImage: "scissors") { newClip(p) }
                if p.transcribed { Button("Transkript", systemImage: "text.quote") { transcript = true } }
                if !p.clips.isEmpty, p.media.hasAudio { Button("Erneut analysieren", systemImage: "waveform") { withAnimation(Theme.spring) { again = true } } }
                Button("Umbenennen", systemImage: "pencil") { title = p.title; renaming = true }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44).background(Theme.tile, in: .circle).overlay { Circle().strokeBorder(Theme.line) }
            }
            .accessibilityLabel("Mehr").accessibilityIdentifier("project-menu")
        }
    }

    private func analyzeTile(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Poster(project: p).frame(height: 170).clipShape(.rect(cornerRadius: 12)).overlay(alignment: .bottomLeading) { DurationTag(seconds: p.media.duration) }
            Text(p.transcribed ? "Erneut analysieren" : "Clips finden").font(.title3.weight(.semibold))
            Text("Transkribiert das Video auf diesem Gerät und schlägt Stellen vor. Nichts wird hochgeladen.").font(.subheadline).foregroundStyle(Theme.ink2)
            SegmentPicker(options: [("de", "Deutsch"), ("en", "Englisch")], selection: .init(get: { p.language }, set: { l in store.update(id) { $0.language = l } }))
            if !p.media.hasAudio {
                Text("Dieses Video hat keine Tonspur.").font(.footnote).foregroundStyle(Theme.ink2)
            } else if support == .unavailable {
                Text("Die lokale Spracherkennung ist auf diesem Gerät nicht verfügbar. Schneiden, Ausschnitt und Export funktionieren weiterhin.").font(.footnote).foregroundStyle(Theme.ink2)
            } else if support == .downloadable {
                Text("Beim ersten Mal lädt iOS das Sprachmodell, danach geht es offline.").font(.footnote).foregroundStyle(Theme.ink2)
            }
            Button { analysis.start(id, store: store) } label: { Label("Analysieren", systemImage: "waveform") }.buttonStyle(.inkWide).disabled(!p.media.hasAudio || support == .unavailable)
            Button { newClip(p) } label: { Label("Selbst schneiden", systemImage: "scissors") }.buttonStyle(PillStyle(wide: true)).accessibilityIdentifier("manual-clip")
        }
        .frame(maxWidth: .infinity, alignment: .leading).tile(16)
    }

    private func newClip(_ p: Project) {
        let c = Clip(title: String(localized: "Eigener Clip"), edit: ClipEdit(segments: [TimeSpan(start: 0, end: p.media.duration)], captions: CaptionSettings(style: TemplateStore.defaultStyle)))
        store.update(id) { $0.clips.append(c) }
        nav.path.append(.editor(id, c.id))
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
            Button("Abbrechen") { analysis.cancel() }.buttonStyle(.soft).padding(.top, 8)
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
        Button { reviewing = true } label: { Label("Review starten", systemImage: "play.fill") }.buttonStyle(.inkWide).accessibilityIdentifier("review")
        HStack(spacing: 10) {
            Chip(label: "Alle", on: filter == .all) { withAnimation(Theme.spring) { filter = .all } }
            Chip(label: "Offen", on: filter == .open) { withAnimation(Theme.spring) { filter = .open } }
            Chip(label: "Freigegeben", on: filter == .approved) { withAnimation(Theme.spring) { filter = .approved } }
        }
        .sensoryFeedback(.selection, trigger: filter)
        let shown = p.clips.enumerated().filter { filter == .all || (filter == .open ? $0.element.review == .open : $0.element.review == .approved) }
        if shown.isEmpty { Text(filter == .open ? "Alles entschieden." : "Noch nichts freigegeben.").font(.subheadline).foregroundStyle(Theme.ink2) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
            ForEach(shown, id: \.element.id) { i, c in
                ClipCard(project: p, clip: c, rank: i + 1) { store.update(p.id) { $0.clips[i].review = c.review == .approved ? .open : .approved } } open: { nav.path.append(.editor(p.id, c.id)) }
                    .contextMenu {
                        Button("Duplizieren", systemImage: "plus.square.on.square") { store.update(p.id) { q in var d = c; d.id = UUID(); d.score = nil; d.review = .open; q.clips.append(d) } }
                        Button("Clip löschen", systemImage: "trash", role: .destructive) { store.update(p.id) { $0.clips.removeAll { $0.id == c.id } } }
                    }
            }
        }
    }
}

struct ClipCard: View {
    var project: Project
    var clip: Clip
    var rank: Int
    var toggle: () -> Void
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                Thumb(project: project, time: clip.edit.segments.first.map { $0.start + min(1, $0.duration / 2) } ?? 0, height: 640, focus: RenderPlan(project: project, edit: clip.edit, orientation: .up).cropRect(atOutput: 1).midX).aspectRatio(0.89, contentMode: .fit)
                    .overlay(alignment: .bottomLeading) { DurationTag(seconds: TimeMap(clip.edit.segments).total) }
                    .overlay(alignment: .topLeading) { Text(verbatim: "#\(rank)").font(.footnote.weight(.bold)).foregroundStyle(Theme.onInk).padding(.horizontal, 10).padding(.vertical, 4).background(.white, in: .capsule).padding(9) }
                    .opacity(clip.review == .rejected ? 0.35 : 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(clip.title).font(.subheadline.weight(.semibold)).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    Group { if clip.review == .rejected { Text("Verworfen") } else if let r = clip.reasons.first { Text(Self.reason(r)) } else { Text("Eigener Schnitt") } }.font(.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Theme.ink).clipShape(.rect(cornerRadius: 16)).panel(16).accessibilityElement(children: .combine)
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("clip-card")
        .overlay(alignment: .topTrailing) {
            Button(action: toggle) {
                Image(systemName: clip.review == .approved ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 3).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel(clip.review == .approved ? "Freigabe zurücknehmen" : "Freigeben").accessibilityIdentifier("approve-\(rank)").sensoryFeedback(.success, trigger: clip.review == .approved)
        }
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

struct TranscriptSheet: View {
    var words: [Word]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack { Text("Transkript").font(.title2.weight(.bold)); Spacer(); CircleButton(symbol: "xmark", label: "Schließen") { dismiss() } }
                ForEach(SentenceSplitter.split(words), id: \.first) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(clock(s.span.start)).font(.caption.monospacedDigit()).foregroundStyle(Theme.ink3).frame(width: 46, alignment: .leading)
                        Text(s.text).font(.subheadline).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .foregroundStyle(Theme.ink).padding(24)
        }
        .presentationBackground(Color(white: 0.09))
    }
}
