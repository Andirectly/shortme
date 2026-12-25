import AVFoundation
import Photos
import SwiftUI

struct EditorScreen: View {
    var projectID: UUID
    var clipID: UUID
    @Environment(ProjectStore.self) private var store
    @State private var model: EditorModel?
    var body: some View {
        ZStack { if let model { EditorView(model: model) } else { Theme.bg } }
            .onAppear { if model == nil { model = EditorModel(store: store, projectID: projectID, clipID: clipID) }; model?.open() }
            .onDisappear { model?.close() }
    }
}

struct PlayerSurface: UIViewRepresentable {
    var player: AVPlayer
    final class Layer: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Layer {
        let v = Layer()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }
    func updateUIView(_ v: Layer, context: Context) {}
}

struct EditorView: View {
    enum Tool: String, CaseIterable { case cut, text, style, frame, audio }
    @Bindable var model: EditorModel
    @State private var tool = Tool.cut
    @State private var exporting = false
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @Environment(\.dismiss) private var dismiss
    @Namespace private var ns

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                CircleButton(symbol: "chevron.left", label: "Zurück") { dismiss() }
                Spacer()
                CircleButton(symbol: "arrow.uturn.backward", label: "Rückgängig") { model.undo() }.disabled(model.undoStack.isEmpty).accessibilityIdentifier("undo")
                CircleButton(symbol: "arrow.uturn.forward", label: "Wiederholen") { model.redo() }.disabled(model.redoStack.isEmpty).accessibilityIdentifier("redo")
                Button("Export") { model.pause(); exporting = true }.buttonStyle(.ink).accessibilityIdentifier("export")
            }
            .padding(.horizontal, Theme.gutter)
            preview
            transport
            TimelineView(model: model)
            panel
            tools
        }
        .background(Theme.bg).toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $exporting) { if let c = model.clip { ExportSheet(editor: model, clip: c) } }
    }

    private var preview: some View {
        let size = model.edit.crop.aspect.size
        return GeometryReader { g in
            PlayerSurface(player: model.player)
                .aspectRatio(size.width / size.height, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 18))
                .overlay { if tool == .frame { grid.clipShape(.rect(cornerRadius: 18)) } }
                .contentShape(.rect)
                .onTapGesture { model.toggle() }
                .gesture(cropDrag(g.size, size), isEnabled: tool == .frame && model.edit.crop.mode != .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Theme.spring, value: size.width / size.height)
                .overlay(alignment: .top) { status.fixedSize(horizontal: model.error == nil, vertical: true).padding(10) }
        }
        .padding(.horizontal, Theme.gutter).layoutPriority(1)
        .accessibilityElement(children: .contain).accessibilityLabel("Vorschau").accessibilityIdentifier("preview")
    }

    private var grid: some View {
        Canvas { c, s in
            for k in 1...2 {
                c.fill(Path(CGRect(x: s.width * Double(k) / 3, y: 0, width: 1, height: s.height)), with: .color(.white.opacity(0.45)))
                c.fill(Path(CGRect(x: 0, y: s.height * Double(k) / 3, width: s.width, height: 1)), with: .color(.white.opacity(0.45)))
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var status: some View {
        if let e = model.error {
            Text(e).font(.caption).padding(10).background(.black.opacity(0.7), in: .rect(cornerRadius: 12)).foregroundStyle(.white)
        } else if let t = model.tracking {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(.white)
                Text("Gesichter suchen \(Int(t * 100)) %").font(.caption.monospacedDigit().weight(.medium))
            }
            .padding(.horizontal, 12).padding(.vertical, 7).background(.black.opacity(0.6), in: .capsule).foregroundStyle(.white)
        }
    }

    private func cropDrag(_ area: CGSize, _ out: CGSize) -> some Gesture {
        let s = min(area.width / out.width, area.height / out.height)
        let shown = CGSize(width: out.width * s, height: out.height * s)
        return SimultaneousGesture(
            DragGesture(minimumDistance: 3).onChanged { d in
                if dragStart == nil { dragStart = model.cropCenter; model.pause() }
                model.dragCrop(from: dragStart!, by: CGSize(width: d.translation.width / shown.width, height: d.translation.height / shown.height))
            }.onEnded { _ in dragStart = nil; model.endGesture() },
            MagnifyGesture().onChanged { v in
                if zoomStart == nil { zoomStart = model.edit.crop.zoom }
                model.live { $0.crop.zoom = min(3, max(1, zoomStart! * v.magnification)) }
            }.onEnded { _ in zoomStart = nil; model.endGesture() }
        )
    }

    private var transport: some View {
        HStack {
            Text(clock(model.time, tenths: true)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("time")
            CircleButton(symbol: model.playing ? "pause.fill" : "play.fill", label: model.playing ? "Pause" : "Abspielen", filled: true) { model.toggle() }.accessibilityIdentifier("play")
            Text(clock(model.duration, tenths: true)).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, alignment: .trailing).accessibilityIdentifier("duration")
        }
        .font(.footnote.monospaced().weight(.medium)).padding(.horizontal, Theme.gutter)
    }

    private var tools: some View {
        HStack(spacing: 0) {
            ForEach(Tool.allCases, id: \.self) { t in
                Button { withAnimation(Theme.spring) { tool = t } } label: {
                    VStack(spacing: 3) {
                        Image(systemName: symbol(t)).font(.body.weight(.medium)).frame(height: 22)
                        Text(name(t)).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(tool == t ? Theme.onInk : Theme.ink2).frame(maxWidth: .infinity, minHeight: 50)
                    .background { if tool == t { RoundedRectangle(cornerRadius: 20).fill(Theme.ink).matchedGeometryEffect(id: "tool", in: ns) } }
                }
                .buttonStyle(.plain).accessibilityAddTraits(tool == t ? .isSelected : []).accessibilityIdentifier("tool-\(t.rawValue)")
            }
        }
        .padding(5).background(Theme.tile, in: .rect(cornerRadius: 25)).padding(.horizontal, Theme.gutter).sensoryFeedback(.selection, trigger: tool)
    }

    private func symbol(_ t: Tool) -> String { switch t { case .cut: "scissors"; case .text: "text.quote"; case .style: "textformat"; case .frame: "crop"; case .audio: "waveform" } }
    private func name(_ t: Tool) -> LocalizedStringKey { switch t { case .cut: "Schnitt"; case .text: "Text"; case .style: "Stil"; case .frame: "Bild"; case .audio: "Ton" } }

    private var panel: some View {
        Group {
            switch tool {
            case .cut: CutPanel(model: model)
            case .text: TextPanel(model: model)
            case .style: StylePanel(model: model)
            case .frame: FramePanel(model: model)
            case .audio: AudioPanel(model: model)
            }
        }
        .frame(height: tool == .cut ? 122 : 196, alignment: .top)
    }
}

struct CutPanel: View {
    var model: EditorModel
    var body: some View {
        VStack(spacing: 10) {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                action("Teilen", "square.split.2x1") { model.split() }.accessibilityIdentifier("split")
                action("Löschen", "trash") { model.deleteSelected() }.disabled(model.selected == nil || model.edit.segments.count < 2).accessibilityIdentifier("delete")
                action("Pausen raus", "waveform.path.badge.minus") { model.removeSilence() }.disabled(model.words.count < 3).accessibilityIdentifier("silence")
                action("Nach links", "arrow.left") { model.moveSelected(-1) }.disabled((model.selected ?? 0) == 0)
                action("Nach rechts", "arrow.right") { model.moveSelected(1) }.disabled(model.selected.map { $0 >= model.edit.segments.count - 1 } ?? true)
            }
            .padding(.horizontal, Theme.gutter)
        }
        .scrollIndicators(.hidden)
        Text(model.selected == nil ? "Tippe ein Stück an, um es zu bearbeiten." : "Zieh an den gelben Kanten zum Kürzen.")
            .font(.footnote).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, Theme.gutter).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func action(_ name: LocalizedStringKey, _ symbol: String, _ run: @escaping () -> Void) -> some View { ActionTile(name: name, symbol: symbol, run: run) }
}

struct ActionTile: View {
    var name: LocalizedStringKey
    var symbol: String
    var run: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var taps = 0
    var body: some View {
        Button { taps += 1; withAnimation(Theme.spring) { run() } } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title3.weight(.medium)).frame(height: 26)
                Text(name).font(.caption.weight(.semibold))
            }
            .frame(minWidth: 84).frame(height: 84).padding(.horizontal, 6).foregroundStyle(Theme.ink).background(Theme.tile, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(PressStyle()).opacity(enabled ? 1 : 0.4).sensoryFeedback(.impact(weight: .light), trigger: taps)
    }
}

/// Gesprochener Text: antippen springt, gedrückt halten schneidet oder korrigiert.
struct TextPanel: View {
    var model: EditorModel
    @State private var editing: Word?
    var body: some View {
        let words = model.words, current = model.currentWord
        Group {
            if words.isEmpty {
                Text("Kein Text für diesen Bereich. Starte im Projekt die Analyse, dann erscheinen hier die gesprochenen Wörter.")
                    .font(.subheadline).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, alignment: .leading).tile().padding(.horizontal, Theme.gutter)
            } else {
                ScrollViewReader { r in
                    ScrollView {
                        Flow(spacing: 4) {
                            ForEach(words) { w in
                                Text(w.text).font(.body.weight(w.id == current ? .semibold : .regular))
                                    .foregroundStyle(w.id == current ? Theme.onInk : Theme.ink)
                                    .underline((w.confidence ?? 1) < 0.4 && w.id != current, pattern: .dot, color: Theme.ink3)
                                    .padding(.horizontal, 7).padding(.vertical, 5).background(w.id == current ? Theme.ink : .clear, in: .rect(cornerRadius: 9)).contentShape(.rect)
                                    .onTapGesture { model.pause(); if let o = model.map.outputs(of: TimeSpan(start: w.start, end: w.end)).first { model.seek(o.span.start + 0.01) } }
                                    .contextMenu {
                                        Button("Bearbeiten", systemImage: "pencil") { editing = w }
                                        Button("Aus dem Clip schneiden", systemImage: "scissors", role: .destructive) { model.cut(w) }
                                    }
                                    .accessibilityAddTraits(.isButton).accessibilityAction(named: "Bearbeiten") { editing = w }.accessibilityAction(named: "Aus dem Clip schneiden") { model.cut(w) }
                                    .id(w.id)
                            }
                        }
                        .padding(14)
                    }
                    .background(Theme.tile, in: .rect(cornerRadius: Theme.tileRadius)).padding(.horizontal, Theme.gutter)
                    .onChange(of: current) { _, c in if model.playing, let c { withAnimation(.easeOut(duration: 0.25)) { r.scrollTo(c, anchor: .center) } } }
                }
            }
        }
        .sheet(item: $editing) { w in WordSheet(word: w) { model.updateWord($0) } }
    }
}

struct WordSheet: View {
    @State var word: Word
    var save: (Word) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let original = word
        VStack(alignment: .leading, spacing: 20) {
            Text("Wort bearbeiten").font(.title3.weight(.semibold))
            TextField("Wort", text: $word.text).font(.title2).padding(16).background(Theme.tile, in: .rect(cornerRadius: 18)).autocorrectionDisabled()
            stepper("Beginn", $word.start, 0...max(0, word.end - 0.04))
            stepper("Ende", $word.end, (word.start + 0.04)...(word.start + 5))
            Button("Übernehmen") { save(word); dismiss() }.buttonStyle(.inkWide).disabled(original.text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(24).presentationDetents([.height(380)]).presentationBackground(Theme.bg)
    }
    private func stepper(_ l: LocalizedStringKey, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        HStack {
            Text(l).foregroundStyle(Theme.ink2)
            Spacer()
            CircleButton(symbol: "minus", label: "Früher") { v.wrappedValue = max(r.lowerBound, v.wrappedValue - 0.04) }
            Text(verbatim: String(format: "%.2f s", v.wrappedValue)).font(.body.monospacedDigit().weight(.semibold)).contentTransition(.numericText(value: v.wrappedValue)).frame(minWidth: 86)
            CircleButton(symbol: "plus", label: "Später") { v.wrappedValue = min(r.upperBound, v.wrappedValue + 0.04) }
        }
        .animation(.snappy, value: v.wrappedValue)
    }
}

struct StylePanel: View {
    var model: EditorModel
    static let colors: [UInt32] = [0xFFFFFF, 0xFFD60A, 0xFF7A1A, 0xFF4D6D, 0x2F6BFF, 0x35C759, 0xD27CF2, 0x17181A]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Toggle("Untertitel", isOn: .init(get: { model.edit.captions.enabled }, set: { v in model.apply { $0.captions.enabled = v } })).font(.subheadline.weight(.semibold)).tint(Theme.ink)
                if model.edit.captions.enabled {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) { ForEach(CaptionStyle.presets) { p in preset(p) } }.padding(.horizontal, Theme.gutter)
                    }
                    .scrollIndicators(.hidden).padding(.horizontal, -Theme.gutter)
                    slider("Größe", \.size, 36...130) { "\(Int($0))" }
                    slider("Position", \.y, 0.12...0.9) { "\(Int($0 * 100)) %" }
                    slider("Kontur", \.stroke, 0...16) { "\(Int($0))" }
                    slider("Schatten", \.shadow, 0...1) { "\(Int($0 * 100)) %" }
                    slider("Hintergrund", \.background, 0...1) { "\(Int($0 * 100)) %" }
                    colorRow("Schriftfarbe", \.color)
                    colorRow("Hervorhebung", \.highlight)
                    row("Wörter pro Zeile") {
                        SegmentPicker(options: [(1, "1"), (2, "2"), (3, "3"), (4, "4"), (7, "7")], selection: bind(\.maxWords))
                    }
                    row("Schrift") {
                        SegmentPicker(options: [("Poppins-Bold", "Poppins"), ("Montserrat-ExtraBold", "Montserrat"), ("Anton-Regular", "Anton"), ("Inter-Bold", "Inter")], selection: bind(\.font))
                    }
                    row("Erscheinen") { SegmentPicker(options: [(.none, "Ohne"), (.fade, "Blende"), (.pop, "Pop"), (.slideUp, "Hoch")], selection: bind(\.appear)) }
                    row("Aktives Wort") { SegmentPicker(options: [(.none, "Ohne"), (.color, "Farbe"), (.box, "Fläche")], selection: bind(\.active)) }
                    Toggle("Großbuchstaben", isOn: bind(\.upper)).font(.subheadline).tint(Theme.ink)
                    Toggle("Wort für Wort", isOn: bind(\.wordByWord)).font(.subheadline).tint(Theme.ink)
                }
            }
            .padding(.horizontal, Theme.gutter).padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func bind<T>(_ k: WritableKeyPath<CaptionStyle, T>) -> Binding<T> { .init(get: { model.edit.captions.style[keyPath: k] }, set: { v in model.apply { $0.captions.style[keyPath: k] = v } }) }
    private func slider(_ l: LocalizedStringKey, _ k: WritableKeyPath<CaptionStyle, Double>, _ r: ClosedRange<Double>, _ f: @escaping (Double) -> String) -> some View {
        WakeSlider(label: l, value: .init(get: { model.edit.captions.style[keyPath: k] }, set: { v in model.live { $0.captions.style[keyPath: k] = v } }), range: r, format: f) { $0 ? model.beginGesture() : model.endGesture() }
    }
    private func row(_ l: LocalizedStringKey, @ViewBuilder _ c: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(l).font(.footnote.weight(.medium)).foregroundStyle(Theme.ink2); c() }
    }
    private func colorRow(_ l: LocalizedStringKey, _ k: WritableKeyPath<CaptionStyle, RGB>) -> some View {
        row(l) {
            HStack(spacing: 0) {
                ForEach(Self.colors, id: \.self) { h in
                    let c = RGB(h), on = model.edit.captions.style[keyPath: k] == c
                    Button { model.apply { $0.captions.style[keyPath: k] = c } } label: {
                        Circle().fill(Color(cgColor: c.cg())).overlay(Circle().strokeBorder(Theme.line, lineWidth: 1)).frame(width: 30, height: 30)
                            .padding(4).overlay(Circle().strokeBorder(on ? Theme.ink : .clear, lineWidth: 2.5)).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(PressStyle()).accessibilityLabel(l).accessibilityValue(String(format: "#%06X", h)).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
    private func preset(_ p: CaptionStyle) -> some View {
        let on = model.edit.captions.style.id == p.id
        return Button { withAnimation(Theme.spring) { model.apply { $0.captions.style = p } } } label: {
            VStack(spacing: 8) {
                CaptionSample(style: p).frame(width: 120, height: 62).clipShape(.rect(cornerRadius: 14))
                Text(Self.name(p.id)).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
            }
            .padding(8).background(Theme.tile, in: .rect(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(on ? Theme.trim : .clear, lineWidth: 2.5))
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("preset-\(p.id)")
    }
    static func name(_ id: String) -> LocalizedStringKey {
        switch id { case "clean": "Klar"; case "social": "Social"; case "highlight": "Markiert"; case "cinematic": "Kino"; case "kinetic": "Kinetisch"; default: LocalizedStringKey(id) }
    }
}

/// Vorschau eines Stils, gezeichnet vom echten Untertitel-Renderer.
struct CaptionSample: View {
    var style: CaptionStyle
    var body: some View {
        let frame = CGSize(width: 1080, height: 1920)
        let text = [String(localized: "Dein"), String(localized: "Text"), String(localized: "hier")]
        let words = text.enumerated().map { Word(id: $0.offset, text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.9) }
        ZStack {
            Color(white: 0.32)
            if let l = CaptionLayout.lines(words, style: style, frame: frame).first,
               let i = CaptionRenderer.draw(CaptionAnimator.frame(l, style: style, at: min(l.end - 0.01, 2.5)), style: style, frame: frame) {
                // Zeile auf die Kachelbreite einpassen
                Image(uiImage: UIImage(cgImage: i)).resizable().scaledToFill().scaleEffect(min(1.5, 1080 * 0.86 / l.width) * 0.62)
            }
        }
        .accessibilityHidden(true)
    }
}

struct FramePanel: View {
    var model: EditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(OutputAspect.allCases, id: \.self) { a in
                    let on = model.edit.crop.aspect == a
                    Button { withAnimation(Theme.spring) { model.apply { $0.crop.aspect = a } } } label: {
                        VStack(spacing: 6) {
                            // Gleiche Fläche in jedem Format (Idee: „Aspect ratio“, bencho.dev, MIT)
                            let r = (a.size.width / a.size.height).squareRoot()
                            RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Theme.onInk : Theme.ink, lineWidth: 2).frame(width: 22 * r, height: 22 / r).frame(height: 32)
                            Text(verbatim: a.rawValue).font(.caption.monospacedDigit().weight(.semibold))
                        }
                        .foregroundStyle(on ? Theme.onInk : Theme.ink).frame(maxWidth: .infinity, minHeight: 68).background(on ? Theme.ink : Theme.tile, in: .rect(cornerRadius: 20))
                    }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("aspect-\(a.rawValue)")
                }
            }
            SegmentPicker(options: [(.auto, "Automatisch"), (.manual, "Von Hand"), (.fit, "Ganzes Bild")], selection: .init(get: { model.edit.crop.mode }, set: { v in model.apply { $0.crop.mode = v } }))
            HStack {
                Text(hint).font(.footnote).foregroundStyle(Theme.ink2)
                Spacer()
                if !model.edit.crop.overrides.isEmpty, model.edit.crop.mode == .auto {
                    Button("Zurücksetzen") { model.apply { $0.crop.overrides = [] } }.font(.footnote.weight(.semibold)).frame(minHeight: 32)
                }
            }
            Toggle("Bild bei Schnitten leicht zoomen", isOn: .init(get: { model.edit.crop.punchIn }, set: { v in model.apply { $0.crop.punchIn = v } })).font(.subheadline).tint(Theme.ink).disabled(model.edit.crop.mode == .fit)
        }
        .padding(.horizontal, Theme.gutter)
    }
    private var hint: LocalizedStringKey {
        switch model.edit.crop.mode {
        case .auto: "Folgt der Person. Zieh im Bild, um die aktuelle Einstellung zu korrigieren."
        case .manual: "Zieh im Bild zum Verschieben, zwei Finger zum Zoomen."
        case .fit: "Zeigt das ganze Bild vor unscharfem Hintergrund."
        }
    }
}

struct AudioPanel: View {
    var model: EditorModel
    @State private var picking = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Toggle("Lautstärke angleichen", isOn: .init(get: { model.edit.audio.normalize }, set: { v in model.apply { $0.audio.normalize = v } })).font(.subheadline.weight(.semibold)).tint(Theme.ink)
                WakeSlider(label: "Stimme", value: .init(get: { model.edit.audio.voiceVolume }, set: { v in model.live { $0.audio.voiceVolume = v } }), range: 0...1, format: { "\(Int($0 * 100)) %" }) { $0 ? model.beginGesture() : model.endGesture() }
                if let m = model.edit.audio.music {
                    HStack {
                        Label { Text(m.title).lineLimit(1) } icon: { Image(systemName: "music.note") }.font(.subheadline.weight(.semibold))
                        Spacer()
                        CircleButton(symbol: "trash", label: "Musik entfernen") { model.apply { $0.audio.music = nil } }
                    }
                    WakeSlider(label: "Musik", value: .init(get: { model.edit.audio.music?.volume ?? 0 }, set: { v in model.live { $0.audio.music?.volume = v } }), range: 0...1, format: { "\(Int($0 * 100)) %" }) { $0 ? model.beginGesture() : model.endGesture() }
                    Toggle("Unter Sprache leiser", isOn: .init(get: { m.ducking }, set: { v in model.apply { $0.audio.music?.ducking = v } })).font(.subheadline).tint(Theme.ink)
                } else {
                    Button { picking = true } label: { Label("Musik hinzufügen", systemImage: "music.note") }.buttonStyle(.soft)
                }
            }
            .padding(.horizontal, Theme.gutter)
        }
        .scrollIndicators(.hidden)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { if case .success(let u) = $0 { model.setMusic(u) } }
    }
}

@MainActor @Observable
final class ExportModel {
    private(set) var progress: Double?
    private(set) var result: URL?
    private(set) var error: String?
    private(set) var saved = false
    private var task: Task<Void, Never>?

    func start(_ m: EditorModel, _ c: Clip, _ o: ExportOptions) {
        guard task == nil else { return }
        progress = 0; error = nil; result = nil; saved = false
        UIApplication.shared.isIdleTimerDisabled = true
        let safe = c.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|\n")).joined().trimmingCharacters(in: .whitespaces).prefix(60)
        let dest = Paths.exports.appending(path: "\(safe.isEmpty ? "Clip" : String(safe))-\(c.id.uuidString.prefix(4)).mp4")
        task = Task {
            defer { task = nil; progress = nil; UIApplication.shared.isIdleTimerDisabled = false }
            do {
                await m.finishTracking()
                try Task.checkCancellation()
                let p = m.project, l = m.levels
                try await Task.detachedCancellable { try await Exporter.export(project: p, clip: c, levels: l, options: o, to: dest) { v in Task { @MainActor in if self.progress != nil { self.progress = v } } } }
                result = dest
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
    func cancel() { task?.cancel() }

    func saveToPhotos() async {
        guard let result else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: result) }
            saved = true
        } catch { self.error = String(localized: "Konnte nicht in Fotos sichern. Erlaube den Zugriff in den iOS-Einstellungen oder teile die Datei.") }
    }
}

struct ExportSheet: View {
    var editor: EditorModel
    var clip: Clip
    @State private var model = ExportModel()
    @State private var options = ExportOptions()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let size = clip.edit.crop.aspect.size
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                DuoTitle(light: "Als Video", bold: model.result == nil ? "exportieren." : "fertig.")
                Spacer()
                CircleButton(symbol: "xmark", label: "Schließen") { model.cancel(); dismiss() }
            }
            Text(verbatim: "\(Int(size.width))×\(Int(size.height))  ·  \(clock(TimeMap(clip.edit.segments).total, tenths: true))").font(.footnote.monospaced()).foregroundStyle(Theme.ink2)
            if let url = model.result {
                Text(ByteCountFormatter.string(fromByteCount: Paths.size(url), countStyle: .file)).font(.footnote.monospaced()).foregroundStyle(Theme.ink2).accessibilityIdentifier("export-size")
                ShareLink(item: url) { Label("Video teilen", systemImage: "square.and.arrow.up") }.buttonStyle(.inkWide).accessibilityIdentifier("share")
                Button { Task { await model.saveToPhotos() } } label: { Label(model.saved ? "In Fotos gesichert" : "In Fotos sichern", systemImage: model.saved ? "checkmark" : "photo.badge.arrow.down") }.buttonStyle(PillStyle(wide: true)).disabled(model.saved)
            } else if let e = model.progress {
                let searching = editor.tracking != nil
                let p = editor.tracking ?? e
                VStack(alignment: .leading, spacing: 10) {
                    Text(searching ? "Gesichter suchen" : "Video rendern").font(.subheadline.weight(.semibold))
                    Text(p, format: .percent.precision(.fractionLength(0))).font(.system(size: 54, weight: .semibold).monospacedDigit()).tracking(-2).contentTransition(.numericText(value: p)).animation(.snappy, value: Int(p * 100))
                    ProgressView(value: p).tint(Theme.ink)
                    Text("Lass die App geöffnet, bis der Export fertig ist.").font(.footnote).foregroundStyle(Theme.ink2)
                }
                Button("Abbrechen") { model.cancel() }.buttonStyle(PillStyle(wide: true))
            } else {
                SegmentPicker(options: ExportOptions.Codec.allCases.map { ($0, LocalizedStringKey($0.rawValue)) }, selection: $options.codec)
                SegmentPicker(options: [(nil, "Wie Original"), (30, "30 fps"), (60, "60 fps")], selection: $options.fps)
                Text(options.codec == .h264 ? "Läuft überall." : "Etwa 40 % kleiner, für neuere Geräte.").font(.footnote).foregroundStyle(Theme.ink2)
                Button("Exportieren") { model.start(editor, clip, options) }.buttonStyle(.inkWide).accessibilityIdentifier("start-export")
            }
            if let e = model.error { Label(e, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger) }
        }
        .foregroundStyle(Theme.ink).padding(24).frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.medium, .large]).presentationBackground(Theme.bg).interactiveDismissDisabled(model.progress != nil)
        .sensoryFeedback(.success, trigger: model.result)
    }
}
