import AVFoundation
import SwiftUI

/// Kleine Bilder aus der Quelle, auf halbe Sekunden gerundet und zwischengespeichert.
actor ThumbCache {
    static let shared = ThumbCache()
    private let cache = NSCache<NSString, UIImage>()
    private var generators: [String: AVAssetImageGenerator] = [:]

    init() { cache.countLimit = 400 }

    func image(_ p: Project, at t: Double, height: Double) async -> UIImage? {
        let q = (t * 2).rounded() / 2
        let key = "\(p.id)-\(q)-\(height)" as NSString
        let gkey = "\(p.id)-\(height)"
        if let i = cache.object(forKey: key) { return i }
        let g = generators[gkey] ?? MediaProbe.generator(Paths.media(p), maxHeight: height)
        generators = generators.filter { $0.key.hasPrefix(p.id.uuidString) } // nur das aktuelle Projekt offen halten
        generators[gkey] = g
        guard let i = try? await g.image(at: CMTime(seconds: min(q, max(0, p.media.duration - 0.1)), preferredTimescale: 600)).image else { return nil }
        let u = UIImage(cgImage: i)
        cache.setObject(u, forKey: key)
        return u
    }
}

struct Thumb: View {
    var project: Project
    var time: Double
    var height = 200.0
    /// Waagerechte Bildmitte (0…1), etwa das Gesicht.
    var focus = 0.5
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { g in
            if let image {
                let s = max(g.size.width / image.size.width, g.size.height / image.size.height)
                let w = image.size.width * s, h = image.size.height * s
                Image(uiImage: image).resizable().frame(width: w, height: h).offset(x: min(0, max(g.size.width - w, g.size.width / 2 - focus * w)), y: (g.size.height - h) / 2)
            } else { Theme.sunken }
        }
        .clipped()
            .task(id: (time * 2).rounded()) { if let i = await ThumbCache.shared.image(project, at: time, height: height) { image = i } }
            .accessibilityHidden(true)
    }
}
