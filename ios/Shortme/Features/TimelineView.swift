import SwiftUI

/// Zeitleiste mit festem Abspielkopf in der Mitte: Scrollen = Zeit. Ausgewähltes Stück bekommt den gelben Schnittrahmen.
struct TimelineView: View {
    @Bindable var model: EditorModel
    @State private var pps = 60.0
    @State private var pinchBase: Double?
    @State private var position = ScrollPosition(x: 0)
    @State private var userScrolling = false
    @State private var trimBase: TimeSpan?
    private let height = 74.0

    var body: some View {
        GeometryReader { g in
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 6) {
                    ruler
                    HStack(spacing: 0) {
                        ForEach(Array(model.edit.segments.enumerated()), id: \.offset) { i, s in segment(i, s) }
                    }
                    captionTrack
                }
                .padding(.horizontal, g.size.width / 2)
            }
            .scrollIndicators(.hidden).scrollPosition($position).scrollDisabled(trimBase != nil)
            .onScrollPhaseChange { _, phase in
                userScrolling = phase == .interacting || phase == .decelerating || phase == .tracking
                if phase == .interacting { model.pause() }
            }
            .onScrollGeometryChange(for: Double.self, of: { $0.contentOffset.x }) { _, x in
                if userScrolling { model.seek(x / pps) }
            }
            // Eigene Teilansicht: nur sie wird bei jedem Bild neu ausgewertet, nicht die ganze Zeitleiste
            .background(TimeFollower(model: model) { t in if !userScrolling, trimBase == nil { position.scrollTo(x: t * pps) } })
            .onChange(of: pps) { position.scrollTo(x: model.time * pps) }
            .overlay {
                Capsule().fill(Theme.ink).frame(width: 2.5).shadow(color: Theme.bg, radius: 1.5).allowsHitTesting(false)
            }
            .simultaneousGesture(MagnifyGesture().onChanged { v in
                if pinchBase == nil { pinchBase = pps; userScrolling = false }
                pps = min(240, max(12, pinchBase! * v.magnification))
            }.onEnded { _ in pinchBase = nil })
        }
        .frame(height: height + 56)
        .accessibilityElement(children: .contain).accessibilityLabel("Zeitleiste")
    }

    private var ruler: some View {
        let step = pps > 120 ? 1.0 : pps > 45 ? 2 : pps > 20 ? 5 : 10
        return Canvas { ctx, size in
            for i in 0...max(1, Int(model.duration / step)) {
                let x = Double(i) * step * pps
                ctx.fill(Path(CGRect(x: x, y: size.height - 4, width: 1, height: 4)), with: .color(Theme.ink3))
                ctx.draw(Text(clock(Double(i) * step)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.ink3), at: CGPoint(x: x + 3, y: 5), anchor: .leading)
            }
        }
        .frame(width: max(1, model.duration * pps) + 40, height: 16).padding(.trailing, -40).accessibilityHidden(true)
    }

    private func segment(_ i: Int, _ s: TimeSpan) -> some View {
        let w = max(4, s.duration * pps)
        let selected = model.selected == i
        let tiles = max(1, Int((w / 44).rounded(.up)))
        return ZStack(alignment: .bottom) {
            LazyHStack(spacing: 0) {
                ForEach(0..<tiles, id: \.self) { k in
                    Thumb(project: model.project, time: s.start + (Double(k) + 0.5) * 44 / pps).frame(width: 44, height: height)
                }
            }
            .frame(width: w, height: height, alignment: .leading).clipped()
            if let l = model.levels {
                Waveform(levels: l.rms, span: s, color: .white).equatable().frame(height: 26).padding(.bottom, 2).background(.black.opacity(0.45))
            }
        }
        .frame(width: w, height: height).clipShape(.rect(cornerRadius: 10))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.trim, lineWidth: 3)
            } else { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.bg, lineWidth: 1.5) }
        }
        .contentShape(.rect)
        .onTapGesture { withAnimation(Theme.spring) { model.selected = selected ? nil : i } }
        .overlay(alignment: .leading) { if selected { handle(i, start: true) } }
        .overlay(alignment: .trailing) { if selected { handle(i, start: false) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stück \(i + 1), \(clock(s.duration, tenths: true)) Sekunden").accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("segment-\(i)")
        .accessibilityAction { model.selected = selected ? nil : i }
    }

    private func handle(_ i: Int, start: Bool) -> some View {
        Image(systemName: start ? "chevron.compact.left" : "chevron.compact.right").font(.body.weight(.bold)).foregroundStyle(.black)
            .frame(width: 18, height: height).background(Theme.trim, in: .rect(topLeadingRadius: start ? 10 : 0, bottomLeadingRadius: start ? 10 : 0, bottomTrailingRadius: start ? 0 : 10, topTrailingRadius: start ? 0 : 10))
            .padding(.horizontal, 10).contentShape(.rect).padding(.horizontal, -10)
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { d in
                if trimBase == nil { trimBase = model.edit.segments[i]; model.pause(); model.beginGesture() }
                let delta = d.translation.width / pps
                model.live { e in
                    e.segments[i] = trimBase!
                    e.segments = TimelineOps.trim(e.segments, at: i, start: start ? trimBase!.start + delta : nil, end: start ? nil : trimBase!.end + delta, duration: model.project.media.duration)
                }
            }.onEnded { _ in
                trimBase = nil
                model.endGesture()
                let m = model.map
                if m.starts.indices.contains(i) { model.seek(start ? m.starts[i] : m.starts[i] + m.segments[i].duration - 0.05) }
            })
            .accessibilityLabel(start ? "Anfang ziehen" : "Ende ziehen")
    }

    @ViewBuilder private var captionTrack: some View {
        if !model.lines.isEmpty {
            let lines = model.lines
            Canvas { ctx, size in
                for l in lines {
                    let r = CGRect(x: l.start * pps + 1, y: 0, width: max(2, (l.end - l.start) * pps - 2), height: size.height)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(Theme.tile))
                    ctx.drawLayer { c in
                        c.clip(to: Path(r.insetBy(dx: 3, dy: 0)))
                        c.draw(Text(l.tokens.map(\.text).joined(separator: " ")).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.ink2), at: CGPoint(x: r.minX + 6, y: size.height / 2), anchor: .leading)
                    }
                }
            }
            .frame(width: max(1, model.duration * pps), height: 20).accessibilityHidden(true)
        }
    }
}

private struct TimeFollower: View {
    var model: EditorModel
    var follow: (Double) -> Void
    var body: some View { Color.clear.onChange(of: model.time) { _, t in follow(t) } }
}
