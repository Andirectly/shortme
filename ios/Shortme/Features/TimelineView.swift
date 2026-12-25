import SwiftUI

/// Zeitleiste mit festem Abspielkopf in der Mitte: Scrollen = Zeit. Ausgewähltes Stück bekommt den gelben Schnittrahmen.
struct TimelineView: View {
    @Bindable var model: EditorModel
    /// Ohne Tonspur, damit neben einem offenen Werkzeug mehr Platz für die Vorschau bleibt.
    var compact = false
    @State private var pps = 60.0
    @State private var pinchBase: Double?
    @State private var position = ScrollPosition(x: 0)
    @State private var userScrolling = false
    @State private var trimBase: TimeSpan?
    private let strip = 56.0
    private var wave: Double { compact ? 0 : 60 }
    private var height: Double { strip + wave }

    var body: some View {
        GeometryReader { g in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(model.edit.segments.enumerated()), id: \.offset) { i, s in segment(i, s) }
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
                Capsule().fill(.white).frame(width: 3.5).padding(.vertical, -6).shadow(color: .black.opacity(0.6), radius: 2).allowsHitTesting(false)
            }
            .simultaneousGesture(MagnifyGesture().onChanged { v in
                if pinchBase == nil { pinchBase = pps; userScrolling = false }
                pps = min(240, max(12, pinchBase! * v.magnification))
            }.onEnded { _ in pinchBase = nil })
        }
        .frame(height: height).padding(.vertical, 8).background(Theme.tile).clipShape(.rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line).allowsHitTesting(false) }
        .accessibilityElement(children: .contain).accessibilityLabel("Zeitleiste")
    }

    private func segment(_ i: Int, _ s: TimeSpan) -> some View {
        let w = max(4, s.duration * pps)
        let selected = model.selected == i
        let tiles = max(1, Int((w / 44).rounded(.up)))
        return VStack(spacing: 0) {
            LazyHStack(spacing: 0) {
                ForEach(0..<tiles, id: \.self) { k in
                    Thumb(project: model.project, time: s.start + (Double(k) + 0.5) * 44 / pps).frame(width: 44, height: strip)
                }
            }
            .frame(width: w, height: strip, alignment: .leading).clipped()
            if !compact { Waveform(levels: model.levels?.rms ?? [], span: s, color: Theme.ink2).equatable().padding(.vertical, 8).frame(width: w, height: wave) }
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
        .accessibilityLabel("Stück \(i + 1), \(String(format: "%.1f", s.duration)) Sekunden").accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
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
}

private struct TimeFollower: View {
    var model: EditorModel
    var follow: (Double) -> Void
    var body: some View { Color.clear.onChange(of: model.time) { _, t in follow(t) } }
}
