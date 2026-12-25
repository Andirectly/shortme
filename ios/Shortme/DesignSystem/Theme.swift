import SwiftUI
import UIKit

/// Farbwerte nach bencho.dev/tokens.css (MIT, © 2026 Lorenzo Cabra), hell und dunkel.
enum Theme {
    private static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { t in
            let h = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
        })
    }
    static let bg = dyn(0xFFFFFF, 0x000000)
    static let tile = dyn(0xF1F1F0, 0x141414)
    static let card = dyn(0xFFFFFF, 0x202020)
    static let sunken = dyn(0xE6E5E1, 0x2B2B2B)
    static let ink = dyn(0x17181A, 0xFFFFFF)
    static let ink2 = dyn(0x5C5B56, 0xB4B4B4)
    static let ink3 = dyn(0x6F6E68, 0x9A9A9A)
    static let onInk = dyn(0xFFFFFF, 0x0E0F11)
    static let line = dyn(0xE3E2DE, 0x2A2A2A)
    /// Einziger Akzent: Auswahl und Schnittrahmen.
    static let trim = Color(red: 1, green: 0.74, blue: 0.09)
    static let danger = dyn(0xB8431C, 0xFF7A4D)

    static let tileRadius = 28.0, cardRadius = 20.0, gutter = 16.0
    static let spring = Animation.spring(duration: 0.35, bounce: 0.18)
}

/// Überschrift aus dünner und fetter Schrift.
struct DuoTitle: View {
    var light: LocalizedStringKey
    var bold: LocalizedStringKey
    var body: some View {
        (Text(light).fontWeight(.light) + Text(verbatim: "\n") + Text(bold).fontWeight(.bold))
            .font(.largeTitle).tracking(-1.2).foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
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
            .background(kind == .ink ? Theme.ink : Theme.tile, in: .capsule)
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
                .foregroundStyle(filled ? Theme.onInk : Theme.ink).background(filled ? Theme.ink : Theme.tile, in: .circle)
        }
        .buttonStyle(PressStyle()).opacity(enabled ? 1 : 0.35).accessibilityLabel(label)
    }
}

extension View {
    func tile(_ padding: Double = 16) -> some View { self.padding(padding).background(Theme.tile, in: .rect(cornerRadius: Theme.tileRadius)) }
    func innerCard(_ padding: Double = 14) -> some View { self.padding(padding).background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius)) }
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
                        .foregroundStyle(selection == o.value ? Theme.ink : Theme.ink3)
                        .frame(maxWidth: .infinity, minHeight: 36).contentShape(.rect)
                        .background { if selection == o.value { Capsule().fill(Theme.card).matchedGeometryEffect(id: "thumb", in: ns) } }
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

func clock(_ t: Double, tenths: Bool = false) -> String {
    let t = max(0, tenths ? (t * 10).rounded(.down) / 10 : t.rounded(.down))
    let m = Int(t) / 60, s = Int(t) % 60
    let base = m >= 60 ? String(format: "%d:%02d:%02d", m / 60, m % 60, s) : String(format: "%d:%02d", m, s)
    return tenths ? base + String(format: ",%d", Int((t * 10).rounded()) % 10) : base
}
