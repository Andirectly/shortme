import SwiftUI

/// Shortme-Logo. from: Andirectly/shortme/src/renderer/src/shortme/Logo.tsx
struct Logo: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width / 830, r.height / 810)
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        var x = Path()
        x.move(to: p(462.7, 326.1))
        x.addCurve(to: p(470.4, 325.9), control1: p(465.2, 326.0), control2: p(467.8, 326.0))
        x.addCurve(to: p(670.4, 355.4), control1: p(549.7, 325.1), control2: p(595.4, 324.3))
        x.addCurve(to: p(653.0, 776.4), control1: p(859.2, 432.6), control2: p(842.8, 711.9))
        x.addCurve(to: p(494.6, 791.3), control1: p(596.4, 795.6), control2: p(552.8, 791.3))
        x.addLine(to: p(357.2, 791.3))
        x.addLine(to: p(16.8, 791.6))
        x.addCurve(to: p(33.9, 701.0), control1: p(17.4, 763.6), control2: p(25.4, 727.7))
        x.addCurve(to: p(224.7, 529.5), control1: p(61.4, 610.3), control2: p(130.5, 545.9))
        x.addCurve(to: p(365.8, 523.2), control1: p(271.8, 521.2), control2: p(318.1, 522.8))
        x.addCurve(to: p(414.5, 508.4), control1: p(380.1, 523.3), control2: p(409.2, 525.8))
        x.addCurve(to: p(462.7, 326.1), control1: p(432.7, 448.3), control2: p(445.2, 386.5))
        x.closeSubpath()
        x.move(to: p(427.1, 16.5))
        x.addLine(to: p(812.2, 16.8))
        x.addCurve(to: p(720.6, 222.6), control1: p(808.2, 95.5), control2: p(780.7, 169.4))
        x.addCurve(to: p(461.0, 283.4), control1: p(642.9, 291.4), control2: p(556.6, 283.9))
        x.addCurve(to: p(422.3, 288.0), control1: p(449.3, 283.4), control2: p(432.5, 281.8))
        x.addCurve(to: p(412.9, 300.7), control1: p(417.1, 291.3), control2: p(414.8, 294.8))
        x.addCurve(to: p(401.2, 345.6), control1: p(408.4, 315.1), control2: p(405.0, 331.0))
        x.addLine(to: p(374.9, 451.0))
        x.addLine(to: p(366.4, 481.9))
        x.addCurve(to: p(284.9, 480.8), control1: p(339.2, 480.9), control2: p(312.5, 482.4))
        x.addCurve(to: p(85.4, 404.3), control1: p(210.9, 476.6), control2: p(140.0, 457.5))
        x.addCurve(to: p(23.3, 252.1), control1: p(44.3, 364.3), control2: p(23.5, 308.9))
        x.addCurve(to: p(91.1, 85.5), control1: p(22.6, 189.7), control2: p(47.0, 129.7))
        x.addCurve(to: p(240.6, 18.0), control1: p(129.0, 47.7), control2: p(187.4, 22.2))
        x.addCurve(to: p(318.4, 16.8), control1: p(264.4, 16.1), control2: p(294.1, 16.8))
        x.addLine(to: p(427.1, 16.5))
        x.closeSubpath()
        return x
    }
}
