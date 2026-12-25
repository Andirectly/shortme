import SwiftUI
import UIKit

/// Dunkel mit Glasflächen wie die Desktop-App (src/renderer/src/shortme/tokens.css).
enum Theme {
    static let bg = Color(red: 0.024, green: 0.024, blue: 0.031)
    static let tile = Color.white.opacity(0.07)
    static let card = Color.white.opacity(0.12)
    static let sunken = Color.white.opacity(0.09)
    static let ink = Color.white.opacity(0.96)
    static let ink2 = Color.white.opacity(0.64)
    static let ink3 = Color.white.opacity(0.46)
    static let onInk = Color(red: 0.04, green: 0.04, blue: 0.05)
    static let line = Color.white.opacity(0.14)
    /// Einziger Akzent: Auswahl und Schnittrahmen.
    static let trim = Color(red: 1, green: 0.84, blue: 0.04)
    static let danger = Color(red: 1, green: 0.48, blue: 0.36)

    static let tileRadius = 20.0, cardRadius = 14.0, gutter = 18.0
    static let spring = Animation.spring(duration: 0.35, bounce: 0.18)
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.96 : 1).opacity(c.isPressed ? 0.85 : 1).animation(.spring(duration: 0.2), value: c.isPressed)
    }
}

/// Pille. `ink` = Hauptaktion (höchstens eine je Bereich).
struct PillStyle: ButtonStyle {
    enum Kind { case ink, soft, danger }
    var kind = Kind.soft
    var wide = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 18).frame(minHeight: 44).frame(maxWidth: wide ? .infinity : nil)
            .foregroundStyle(kind == .ink ? Theme.onInk : kind == .danger ? Theme.danger : Theme.ink)
            .background(kind == .ink ? Theme.ink : Theme.tile, in: .capsule).overlay { if kind != .ink { Capsule().strokeBorder(Theme.line) } }
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(c.isPressed ? 0.96 : 1).animation(.spring(duration: 0.2), value: c.isPressed)
    }
}

extension ButtonStyle where Self == PillStyle {
    static var ink: PillStyle { .init(kind: .ink) }
    static var inkWide: PillStyle { .init(kind: .ink, wide: true) }
    static var soft: PillStyle { .init() }
    static var softDanger: PillStyle { .init(kind: .danger) }
}

struct CircleButton: View {
    var symbol: String
    var label: LocalizedStringKey
    var filled = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44)
                .foregroundStyle(filled ? Theme.onInk : Theme.ink).background(filled ? Theme.ink : Theme.tile, in: .circle).overlay { if !filled { Circle().strokeBorder(Theme.line) } }
        }
        .buttonStyle(PressStyle()).opacity(enabled ? 1 : 0.35).accessibilityLabel(label)
    }
}

extension View {
    func tile(_ padding: Double = 16) -> some View { self.padding(padding).panel(Theme.tileRadius) }
    /// Glasfläche mit feiner Kante.
    func panel(_ radius: Double) -> some View { background(Theme.tile, in: .rect(cornerRadius: radius)).overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.line).allowsHitTesting(false) } }
}

/// Umschalter mit gleitender Fläche.
struct SegmentPicker<T: Hashable>: View {
    var options: [(value: T, label: LocalizedStringKey)]
    @Binding var selection: T
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { o in
                Button { withAnimation(Theme.spring) { selection = o.value } } label: {
                    Text(o.label).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(selection == o.value ? Theme.onInk : Theme.ink2)
                        .frame(maxWidth: .infinity, minHeight: 36).contentShape(.rect)
                        .background { if selection == o.value { Capsule().fill(Theme.ink).matchedGeometryEffect(id: "thumb", in: ns) } }
                }
                .buttonStyle(.plain).accessibilityAddTraits(selection == o.value ? .isSelected : [])
            }
        }
        .padding(4).background(Theme.sunken, in: .capsule).sensoryFeedback(.selection, trigger: selection)
    }
}

/// Regler aus dünnen Balken ohne Griff; Balken nahe der Hand richten sich auf. Idee: „Wake slider“, bencho.dev (MIT).
struct WakeSlider: View {
    var label: LocalizedStringKey
    @Binding var value: Double
    var range: ClosedRange<Double>
    var format: (Double) -> String
    /// Für Rückgängig: Beginn und Ende des Ziehens.
    var editing: (Bool) -> Void = { _ in }
    @State private var dragging = false
    private let bars = 41

    private var p: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label).font(.footnote.weight(.medium)).foregroundStyle(Theme.ink2)
                Spacer()
                Text(format(value)).font(.footnote.monospacedDigit().weight(.semibold)).contentTransition(.numericText(value: value)).foregroundStyle(Theme.ink)
            }
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<bars, id: \.self) { i in
                        let x = Double(i) / Double(bars - 1)
                        let near = max(0, 1 - abs(x - p) * 9)
                        Capsule().fill(x <= p + 0.001 ? Theme.ink : Theme.sunken)
                            .frame(width: 3, height: 14 + near * (dragging ? 20 : 10)).frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity).contentShape(.rect)
                .animation(.spring(duration: 0.28, bounce: 0.35), value: dragging).animation(.spring(duration: 0.2), value: p)
                .gesture(DragGesture(minimumDistance: 4).onChanged { d in
                    if !dragging { dragging = true; editing(true) }
                    value = range.lowerBound + min(1, max(0, d.location.x / g.size.width)) * (range.upperBound - range.lowerBound)
                }.onEnded { _ in dragging = false; editing(false) })
            }
            .frame(height: 36)
        }
        .sensoryFeedback(.selection, trigger: Int(p * Double(bars - 1)))
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(format(value))
        .accessibilityAdjustableAction { d in
            editing(true)
            let step = (range.upperBound - range.lowerBound) / 20
            value = min(range.upperBound, max(range.lowerBound, value + (d == .increment ? step : -step)))
            editing(false)
        }
    }
}

/// Wellenform als Balken.
struct Waveform: View, Equatable {
    var levels: [Float]
    var span: TimeSpan
    var color: Color
    var body: some View {
        Canvas { ctx, size in
            guard !levels.isEmpty, span.duration > 0 else { return }
            let step = 4.0
            var path = Path()
            for i in 0..<Int(size.width / step) {
                let a = (span.start + Double(i) * step / size.width * span.duration) / AudioLevels.hop
                let b = max(a + 1, (span.start + Double(i + 1) * step / size.width * span.duration) / AudioLevels.hop)
                let lo = Int(a), hi = min(levels.count, Int(b.rounded(.up)))
                guard lo >= 0, lo < hi else { continue }
                let v = Double(levels[lo..<hi].max() ?? 0)
                let h = max(2, min(1, pow(v * 3.2, 0.7)) * size.height)
                path.addRoundedRect(in: CGRect(x: Double(i) * step + 1, y: (size.height - h) / 2, width: 2, height: h), cornerSize: CGSize(width: 1, height: 1))
            }
            ctx.fill(path, with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

/// Umbrechendes Layout für Wörter und Pillen.
struct Flow: Layout {
    var spacing = 6.0
    private func rows(_ width: Double, _ subviews: Subviews) -> (frames: [CGRect], height: Double) {
        var x = 0.0, y = 0.0, h = 0.0
        var out: [CGRect] = []
        for s in subviews {
            let z = s.sizeThatFits(.init(width: width, height: nil))
            if x > 0, x + z.width > width { x = 0; y += h + spacing; h = 0 }
            out.append(CGRect(x: x, y: y, width: z.width, height: z.height))
            x += z.width + spacing; h = max(h, z.height)
        }
        return (out, y + h)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        return CGSize(width: w, height: rows(w, subviews).height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, f) in zip(subviews, rows(b.width, subviews).frames) { s.place(at: CGPoint(x: b.minX + f.minX, y: b.minY + f.minY), proposal: .init(f.size)) }
    }
}

/// Filterpille wie „Alle / Offen / Freigegeben“.
struct Chip: View {
    var label: LocalizedStringKey
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label).font(.footnote.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 36).foregroundStyle(on ? Theme.onInk : Theme.ink)
                .background(on ? Theme.ink : Theme.tile, in: .capsule).overlay { if !on { Capsule().strokeBorder(Theme.line) } }.contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

func clock(_ t: Double, tenths: Bool = false) -> String {
    let t = max(0, tenths ? (t * 10).rounded(.down) / 10 : t.rounded(.down))
    let m = Int(t) / 60, s = Int(t) % 60
    let base = m >= 60 ? String(format: "%d:%02d:%02d", m / 60, m % 60, s) : String(format: "%02d:%02d", m, s)
    return tenths ? base + String(format: ",%d", Int((t * 10).rounded()) % 10) : base
}
